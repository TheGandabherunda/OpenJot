import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:open_jot/app/core/services/hive_service.dart';
import 'package:open_jot/app/utils/mood_helper.dart';

import '../../core/constants.dart';
import '../../core/models/journal_entry.dart';

class HomeController extends GetxController {
  final _hiveService = Get.find<HiveService>();
  final journalEntries = <JournalEntry>[].obs;
  final draftEntries = <JournalEntry>[].obs;
  ValueListenable<Box<JournalEntry>>? _journalListenable;

  final audioPlayer = AudioPlayer();
  final plainTextCache = <String, String>{}.obs;

  // Pre-rasterized mood images for maximum scroll performance
  final moodImages = <int, ui.Image>{}.obs;

  // Reactive audio state
  final currentlyPlayingPath = RxnString();
  final playerState = Rx<PlayerState>(PlayerState.stopped);

  final currentSortType = 'time'.obs;
  final hideHomeStats = false.obs;
  final hideInsightsStats = false.obs;

  bool _statsDirty = true;
  int _cachedTotalEntriesThisYear = 0;
  int _cachedTotalWordsWritten = 0;
  int _cachedDaysJournaled = 0;
  Set<DateTime> _cachedJournaledDates = {};
  final Map<String, String> _sortTypeDisplayNames = {
    'time': AppConstants.entryTime,
    'bookmark': AppConstants.bookmarkFirst,
    'reflection': AppConstants.reflectionFirst,
    'media': AppConstants.withMediaFirst,
    'text': AppConstants.textOnlyFirst,
    'location': AppConstants.withLocationFirst,
    'mood': AppConstants.withMoodFirst,
    'tags': AppConstants.withTagsFirst,
  };

  List<String> get allUniqueTags {
    final tags = <String>{};
    for (var entry in journalEntries) {
      tags.addAll(entry.tags);
    }
    for (var entry in draftEntries) {
      tags.addAll(entry.tags);
    }
    return tags.toList();
  }

  String get currentSortTypeDisplayName =>
      (_sortTypeDisplayNames[currentSortType.value] ?? AppConstants.entryTime).tr;

  @override
  void onInit() {
    super.onInit();
    loadSettings();
    if (_hiveService.isJournalsBoxOpen) {
      attachJournalListener();
    }

    // Listen to audio player state changes globally
    audioPlayer.onPlayerStateChanged.listen((state) {
      playerState.value = state;
      if (state == PlayerState.completed) {
        currentlyPlayingPath.value = null;
      }
    });

    // Pre-cache mood SVGs to prevent scroll lag
    for (int i = 0; i < AppConstants.moods.length; i++) {
      final loader = SvgStringLoader(MoodHelper.getMoodSvgString(i));
      svg.cache.putIfAbsent(loader.cacheKey(null), () => loader.loadBytes(null));
    }
    // Also pre-cache app icon
    const iconLoader = SvgAssetLoader('assets/app_icon.svg');
    svg.cache.putIfAbsent(iconLoader.cacheKey(null), () => iconLoader.loadBytes(null));

    // Pre-rasterize mood icons for buttery smooth scrolling
    rasterizeMoodIcons();
  }

  void loadSettings() {
    hideHomeStats.value = _hiveService.hideHomeStats;
    hideInsightsStats.value = _hiveService.hideInsightsStats;
  }

  Future<void> rasterizeMoodIcons() async {
    await MoodHelper.init();

    for (int i = 0; i < AppConstants.moods.length; i++) {
      await reRasterizeMood(i);
    }
  }

  Future<void> reRasterizeMood(int moodIndex) async {
    // 3x scale for high-density displays (22w * 3 = 66 pixels)
    const double targetSizeSmall = 66.0;

    try {
      final loader = SvgStringLoader(MoodHelper.getMoodSvgString(moodIndex));
      final pictureInfo = await vg.loadPicture(loader, null);

      // Rasterize Small
      moodImages[moodIndex] = await _renderToImage(pictureInfo, targetSizeSmall);
    } catch (e) {
      // Failed to rasterize mood icon $moodIndex
    }
  }

  Future<ui.Image> _renderToImage(PictureInfo pictureInfo, double targetSize) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);

    final scale = targetSize / pictureInfo.size.width;
    canvas.scale(scale);
    canvas.drawPicture(pictureInfo.picture);

    return recorder.endRecording().toImage(
          targetSize.toInt(),
          targetSize.toInt(),
        );
  }

  @override
  void onClose() {
    try {
      _journalListenable?.removeListener(loadJournalEntries);
    } catch (_) {}
    audioPlayer.dispose();
    super.onClose();
  }

  Future<void> loadJournalEntries() async {
    final entriesFromDb = _hiveService.getAllJournalEntries();

    // --- NEW: Auto-delete expired drafts logic ---
    final autoDeleteDays = _hiveService.autoDeleteDraftsDays;
    if (autoDeleteDays > 0) {
      final now = DateTime.now();
      final expiredDrafts = entriesFromDb.where((e) {
        if (e.isDraft) {
          final diff = now.difference(e.createdAt).inDays;
          return diff >= autoDeleteDays;
        }
        return false;
      }).toList();

      for (var draft in expiredDrafts) {
        _hiveService.deleteJournalEntry(draft.id);
        entriesFromDb.removeWhere((e) => e.id == draft.id);
      }
    }
    // ---------------------------------------------

    final loadedEntries = await _hiveService.loadAssetEntities(entriesFromDb);

    for (var entry in loadedEntries) {
      plainTextCache[entry.id] = entry.content.toPlainText().trim();
    }

    journalEntries.assignAll(loadedEntries.where((e) => !e.isDraft));
    draftEntries.assignAll(loadedEntries.where((e) => e.isDraft));
    _statsDirty = true;

    sortEntries(currentSortType.value);
    draftEntries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  void addJournalEntry(JournalEntry entry) {
    _hiveService.addJournalEntry(entry);
    plainTextCache[entry.id] = entry.content.toPlainText().trim();
    _statsDirty = true;
    if (entry.isDraft) {
      draftEntries.insert(0, entry);
      draftEntries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } else {
      journalEntries.insert(0, entry);
      sortEntries(currentSortType.value);
    }
  }

  void updateJournalEntry(JournalEntry updatedEntry) {
    _hiveService.updateJournalEntry(updatedEntry);

    final plainText = updatedEntry.content.toPlainText().trim();
    plainTextCache[updatedEntry.id] = plainText;
    _statsDirty = true;

    final isTextEmpty = plainText.isEmpty;
    final isMediaEmpty = updatedEntry.galleryImages.isEmpty &&
        updatedEntry.cameraPhotos.isEmpty &&
        updatedEntry.galleryAudios.isEmpty &&
        updatedEntry.recordings.isEmpty;
    final hasMetadata = updatedEntry.location != null ||
        updatedEntry.moodIndex != null ||
        updatedEntry.tags.isNotEmpty;

    if (isTextEmpty && isMediaEmpty && !hasMetadata && !updatedEntry.isDraft) {
      journalEntries.removeWhere((e) => e.id == updatedEntry.id);
      draftEntries.removeWhere((e) => e.id == updatedEntry.id);
    } else {
      // Remove from both to handle switching states easily
      journalEntries.removeWhere((e) => e.id == updatedEntry.id);
      draftEntries.removeWhere((e) => e.id == updatedEntry.id);

      if (updatedEntry.isDraft) {
        draftEntries.insert(0, updatedEntry);
        draftEntries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      } else {
        journalEntries.insert(0, updatedEntry);
        sortEntries(currentSortType.value);
      }
    }
  }

  void deleteJournalEntry(String entryId) {
    _hiveService.deleteJournalEntry(entryId);
    journalEntries.removeWhere((e) => e.id == entryId);
    draftEntries.removeWhere((e) => e.id == entryId);
    plainTextCache.remove(entryId);
    _statsDirty = true;
  }

  void toggleBookmarkStatus(String entryId) {
    final index = journalEntries.indexWhere((e) => e.id == entryId);
    if (index != -1) {
      final entry = journalEntries[index];
      entry.isBookmarked = !entry.isBookmarked;
      _hiveService.updateJournalEntry(entry);
      if (currentSortType.value == 'bookmark') {
        sortEntries('bookmark');
      }
      journalEntries.refresh();
    }
  }

  void sortEntries(String sortType) {
    currentSortType.value = sortType;
    switch (sortType) {
      case 'time':
        journalEntries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
      case 'bookmark':
        journalEntries.sort((a, b) {
          if (a.isBookmarked && !b.isBookmarked) return -1;
          if (!a.isBookmarked && b.isBookmarked) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'reflection':
        journalEntries.sort((a, b) {
          if (a.isReflection && !b.isReflection) return -1;
          if (!a.isReflection && b.isReflection) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'media':
        journalEntries.sort((a, b) {
          final aHasMedia = a.galleryImages.isNotEmpty ||
              a.cameraPhotos.isNotEmpty ||
              a.galleryAudios.isNotEmpty ||
              a.recordings.isNotEmpty;
          final bHasMedia = b.galleryImages.isNotEmpty ||
              b.cameraPhotos.isNotEmpty ||
              b.galleryAudios.isNotEmpty ||
              b.recordings.isNotEmpty;
          if (aHasMedia && !bHasMedia) return -1;
          if (!aHasMedia && bHasMedia) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'text':
        journalEntries.sort((a, b) {
          final aIsTextOnly = a.galleryImages.isEmpty &&
              a.cameraPhotos.isEmpty &&
              a.galleryAudios.isEmpty &&
              a.recordings.isEmpty;
          final bIsTextOnly = b.galleryImages.isEmpty &&
              b.cameraPhotos.isEmpty &&
              b.galleryAudios.isEmpty &&
              b.recordings.isEmpty;
          if (aIsTextOnly && !bIsTextOnly) return -1;
          if (!aIsTextOnly && bIsTextOnly) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'location':
        journalEntries.sort((a, b) {
          final aHasLocation = a.location != null;
          final bHasLocation = b.location != null;
          if (aHasLocation && !bHasLocation) return -1;
          if (!aHasLocation && bHasLocation) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'mood':
        journalEntries.sort((a, b) {
          final aHasMood = a.moodIndex != null;
          final bHasMood = b.moodIndex != null;
          if (aHasMood && !bHasMood) return -1;
          if (!aHasMood && bHasMood) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'tags':
        journalEntries.sort((a, b) {
          final aHasTags = a.tags.isNotEmpty;
          final bHasTags = b.tags.isNotEmpty;
          if (aHasTags && !bHasTags) return -1;
          if (!aHasTags && bHasTags) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
    }
    journalEntries.refresh();
  }

  Map<int, int> getMonthlyEntriesForYear(int year) {
    final monthlyCounts = {for (var i = 1; i <= 12; i++) i: 0};
    final yearlyEntries =
    journalEntries.where((entry) => entry.createdAt.year == year);
    for (final entry in yearlyEntries) {
      final month = entry.createdAt.month;
      monthlyCounts[month] = (monthlyCounts[month] ?? 0) + 1;
    }
    return monthlyCounts;
  }

  void _ensureStatsComputed() {
    // Always touch reactive journalEntries so Obx observers track list updates cleanly.
    final _ = journalEntries.length;
    if (!_statsDirty) return;
    final currentYear = DateTime.now().year;
    var yearCount = 0;
    var wordCount = 0;
    final dates = <DateTime>{};

    for (final entry in journalEntries) {
      final dt = entry.createdAt;
      if (dt.year == currentYear) {
        yearCount++;
      }
      dates.add(DateTime(dt.year, dt.month, dt.day));
      final text =
          plainTextCache[entry.id] ?? entry.content.toPlainText().trim();
      if (text.isNotEmpty) {
        wordCount += text.split(RegExp(r'\s+')).length;
      }
    }

    _cachedTotalEntriesThisYear = yearCount;
    _cachedTotalWordsWritten = wordCount;
    _cachedDaysJournaled = dates.length;
    _cachedJournaledDates = dates;
    _statsDirty = false;
  }

  int get totalEntriesThisYear {
    _ensureStatsComputed();
    return _cachedTotalEntriesThisYear;
  }

  int get totalWordsWritten {
    _ensureStatsComputed();
    return _cachedTotalWordsWritten;
  }

  int get daysJournaled {
    _ensureStatsComputed();
    return _cachedDaysJournaled;
  }

  Set<DateTime> get journaledDates {
    _ensureStatsComputed();
    return _cachedJournaledDates;
  }

  /// Attaches reactive UI listener to the currently open journals box.
  /// Called after initial launch, unlock, database encryption migration, or restore.
  void attachJournalListener() {
    if (!_hiveService.isJournalsBoxOpen) return;
    try {
      _journalListenable?.removeListener(loadJournalEntries);
    } catch (_) {}
    _journalListenable = _hiveService.getJournalEntriesNotifier();
    _journalListenable!.addListener(loadJournalEntries);
    loadJournalEntries();
  }
}