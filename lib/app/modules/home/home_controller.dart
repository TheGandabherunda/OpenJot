import 'dart:async';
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
  StreamSubscription<PlayerState>? _playerStateSubscription;

  final audioPlayer = AudioPlayer();
  final plainTextCache = <String, String>{}.obs;
  final Map<String, Object> _cachedContentIdentities = <String, Object>{};
  int _activeLocalWriteCount = 0;
  bool _isLoadingEntries = false;
  bool _pendingReload = false;
  bool _isClosed = false;
  Timer? _visualWarmupTimer;

  // Pre-rasterized mood images for maximum scroll performance
  final moodImages = <int, ui.Image>{}.obs;

  // Reactive audio state
  final currentlyPlayingPath = RxnString();
  final playerState = Rx<PlayerState>(PlayerState.stopped);

  final currentSortType = 'time'.obs;
  final hideHomeStats = false.obs;
  final hideInsightsStats = false.obs;
  final openReflectEnabled = false.obs;

  bool _statsDirty = true;
  bool _tagsDirty = true;
  int _cachedTotalEntriesThisYear = 0;
  int _cachedTotalWordsWritten = 0;
  int _cachedDaysJournaled = 0;
  Set<DateTime> _cachedJournaledDates = {};
  List<String> _cachedAllUniqueTags = const <String>[];
  final Map<int, Map<int, int>> _cachedMonthlyCountsByYear = {};
  int? _cachedAllTimeMaxMonthlyEntries;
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
    if (_tagsDirty) {
      final tags = <String>{};
      for (final entry in journalEntries) {
        tags.addAll(entry.tags);
      }
      for (final entry in draftEntries) {
        tags.addAll(entry.tags);
      }
      _cachedAllUniqueTags = tags.toList(growable: false);
      _tagsDirty = false;
    }
    return _cachedAllUniqueTags;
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
    _playerStateSubscription = audioPlayer.onPlayerStateChanged.listen((state) {
      playerState.value = state;
      if (state == PlayerState.completed) {
        currentlyPlayingPath.value = null;
      }
    });

    // Defer non-critical SVG caching and mood icon rasterization until after
    // the initial home frame settles so frame 1 stays free of shader/decode jank.
    _visualWarmupTimer = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(_warmUpVisualCaches()),
    );
  }

  void loadSettings() {
    hideHomeStats.value = _hiveService.hideHomeStats;
    hideInsightsStats.value = _hiveService.hideInsightsStats;
    openReflectEnabled.value = _hiveService.openReflectEnabled;
  }

  Future<void> _warmUpVisualCaches() async {
    if (_isClosed) return;
    await MoodHelper.init();
    if (_isClosed) return;

    const iconLoader = SvgAssetLoader('assets/app_icon.svg');
    svg.cache.putIfAbsent(iconLoader.cacheKey(null), () => iconLoader.loadBytes(null));

    for (int i = 0; i < AppConstants.moods.length; i++) {
      if (_isClosed) return;
      final loader = SvgStringLoader(MoodHelper.getMoodSvgString(i));
      svg.cache.putIfAbsent(loader.cacheKey(null), () => loader.loadBytes(null));
      await reRasterizeMood(i);
      if (i < AppConstants.moods.length - 1) {
        await Future<void>.delayed(Duration.zero);
      }
    }
  }

  Future<void> rasterizeMoodIcons() async {
    await MoodHelper.init();

    for (int i = 0; i < AppConstants.moods.length; i++) {
      if (_isClosed) return;
      await reRasterizeMood(i);
    }
  }

  Future<void> reRasterizeMood(int moodIndex) async {
    // 3x scale for high-density displays (22w * 3 = 66 pixels)
    const double targetSizeSmall = 66.0;

    try {
      final loader = SvgStringLoader(MoodHelper.getMoodSvgString(moodIndex));
      final pictureInfo = await vg.loadPicture(loader, null);
      try {
        // Rasterize Small
        moodImages[moodIndex] = await _renderToImage(pictureInfo, targetSizeSmall);
      } finally {
        pictureInfo.picture.dispose();
      }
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

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(
        targetSize.toInt(),
        targetSize.toInt(),
      );
    } finally {
      picture.dispose();
    }
  }

  @override
  void onClose() {
    _isClosed = true;
    _visualWarmupTimer?.cancel();
    _visualWarmupTimer = null;
    try {
      _journalListenable?.removeListener(_onJournalsBoxChanged);
    } catch (_) {}
    _playerStateSubscription?.cancel();
    audioPlayer.dispose();
    super.onClose();
  }

  void _onJournalsBoxChanged() {
    if (_activeLocalWriteCount > 0) return;
    unawaited(loadJournalEntries());
  }

  Future<void> _writeHiveQuietly(Future<void> Function() writeOp) async {
    _activeLocalWriteCount++;
    try {
      await writeOp();
      await Future<void>.delayed(Duration.zero);
    } finally {
      if (_activeLocalWriteCount > 0) {
        _activeLocalWriteCount--;
      }
    }
  }

  String _extractCachedPlainText(JournalEntry entry) {
    final prevIdentity = _cachedContentIdentities[entry.id];
    final prevText = plainTextCache[entry.id];
    if (prevText != null && identical(prevIdentity, entry.content)) {
      return prevText;
    }
    final text = entry.content.toPlainText().trim();
    _cachedContentIdentities[entry.id] = entry.content;
    return text;
  }

  void _invalidateCaches() {
    _statsDirty = true;
    _tagsDirty = true;
    _cachedMonthlyCountsByYear.clear();
    _cachedAllTimeMaxMonthlyEntries = null;
  }

  Future<void> loadJournalEntries() async {
    if (_isLoadingEntries) {
      _pendingReload = true;
      return;
    }
    _isLoadingEntries = true;
    try {
      do {
        _pendingReload = false;
        final entriesFromDb = _hiveService.getAllJournalEntries();

        // --- Auto-delete expired drafts logic (single batched DB delete) ---
        final autoDeleteDays = _hiveService.autoDeleteDraftsDays;
        if (autoDeleteDays > 0) {
          final now = DateTime.now();
          final expiredIds = <String>{};
          for (final e in entriesFromDb) {
            if (e.isDraft && now.difference(e.createdAt).inDays >= autoDeleteDays) {
              expiredIds.add(e.id);
            }
          }
          if (expiredIds.isNotEmpty) {
            entriesFromDb.removeWhere((e) => expiredIds.contains(e.id));
            await _writeHiveQuietly(
              () => _hiveService.deleteJournalEntries(expiredIds),
            );
          }
        }
        // ------------------------------------------------------------------

        final loadedEntries = await _hiveService.loadAssetEntities(entriesFromDb);

        final nextPlainText = <String, String>{};
        final regularEntries = <JournalEntry>[];
        final nextDrafts = <JournalEntry>[];
        for (final entry in loadedEntries) {
          nextPlainText[entry.id] = _extractCachedPlainText(entry);
          if (entry.isDraft) {
            nextDrafts.add(entry);
          } else {
            regularEntries.add(entry);
          }
        }

        _sortJournalList(regularEntries, currentSortType.value);
        nextDrafts.sort((a, b) => b.createdAt.compareTo(a.createdAt));

        plainTextCache.assignAll(nextPlainText);
        _invalidateCaches();
        journalEntries.assignAll(regularEntries);
        draftEntries.assignAll(nextDrafts);
      } while (_pendingReload);
    } finally {
      _isLoadingEntries = false;
    }
  }

  void addJournalEntry(JournalEntry entry) {
    unawaited(_writeHiveQuietly(() => _hiveService.addJournalEntry(entry)));
    final plainText = entry.content.toPlainText().trim();
    _cachedContentIdentities[entry.id] = entry.content;
    plainTextCache[entry.id] = plainText;
    _invalidateCaches();
    if (entry.isDraft) {
      draftEntries.insert(0, entry);
      draftEntries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } else {
      journalEntries.insert(0, entry);
      sortEntries(currentSortType.value);
    }
  }

  void updateJournalEntry(JournalEntry updatedEntry) {
    unawaited(_writeHiveQuietly(() => _hiveService.updateJournalEntry(updatedEntry)));

    final plainText = updatedEntry.content.toPlainText().trim();
    _cachedContentIdentities[updatedEntry.id] = updatedEntry.content;
    plainTextCache[updatedEntry.id] = plainText;
    _invalidateCaches();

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
      plainTextCache.remove(updatedEntry.id);
      _cachedContentIdentities.remove(updatedEntry.id);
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
    unawaited(_writeHiveQuietly(() => _hiveService.deleteJournalEntry(entryId)));
    journalEntries.removeWhere((e) => e.id == entryId);
    draftEntries.removeWhere((e) => e.id == entryId);
    plainTextCache.remove(entryId);
    _cachedContentIdentities.remove(entryId);
    _invalidateCaches();
  }

  void toggleBookmarkStatus(String entryId) {
    final index = journalEntries.indexWhere((e) => e.id == entryId);
    if (index != -1) {
      final entry = journalEntries[index];
      entry.isBookmarked = !entry.isBookmarked;
      unawaited(_writeHiveQuietly(() => _hiveService.updateJournalEntry(entry)));
      if (currentSortType.value == 'bookmark') {
        sortEntries('bookmark');
      } else {
        journalEntries.refresh();
      }
    }
  }

  void sortEntries(String sortType) {
    currentSortType.value = sortType;
    _sortJournalList(journalEntries, sortType);
    journalEntries.refresh();
  }

  void _sortJournalList(List<JournalEntry> entries, String sortType) {
    switch (sortType) {
      case 'time':
        entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
      case 'bookmark':
        entries.sort((a, b) {
          if (a.isBookmarked && !b.isBookmarked) return -1;
          if (!a.isBookmarked && b.isBookmarked) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'reflection':
        entries.sort((a, b) {
          if (a.isReflection && !b.isReflection) return -1;
          if (!a.isReflection && b.isReflection) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'media':
        entries.sort((a, b) {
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
        entries.sort((a, b) {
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
        entries.sort((a, b) {
          final aHasLocation = a.location != null;
          final bHasLocation = b.location != null;
          if (aHasLocation && !bHasLocation) return -1;
          if (!aHasLocation && bHasLocation) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'mood':
        entries.sort((a, b) {
          final aHasMood = a.moodIndex != null;
          final bHasMood = b.moodIndex != null;
          if (aHasMood && !bHasMood) return -1;
          if (!aHasMood && bHasMood) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'tags':
        entries.sort((a, b) {
          final aHasTags = a.tags.isNotEmpty;
          final bHasTags = b.tags.isNotEmpty;
          if (aHasTags && !bHasTags) return -1;
          if (!aHasTags && bHasTags) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
    }
  }

  Map<int, int> getMonthlyEntriesForYear(int year) {
    final _ = journalEntries.length;
    final cached = _cachedMonthlyCountsByYear[year];
    if (cached != null) return cached;

    final monthlyCounts = {for (var i = 1; i <= 12; i++) i: 0};
    for (final entry in journalEntries) {
      if (entry.createdAt.year == year) {
        final month = entry.createdAt.month;
        monthlyCounts[month] = (monthlyCounts[month] ?? 0) + 1;
      }
    }
    _cachedMonthlyCountsByYear[year] = monthlyCounts;
    return monthlyCounts;
  }

  int get allTimeMaxMonthlyEntries {
    final _ = journalEntries.length;
    if (_cachedAllTimeMaxMonthlyEntries != null) {
      return _cachedAllTimeMaxMonthlyEntries!;
    }
    final allTimeMonthlyCounts = <int, int>{};
    var maxCount = 0;
    for (final entry in journalEntries) {
      final ymKey = entry.createdAt.year * 16 + entry.createdAt.month;
      final next = (allTimeMonthlyCounts[ymKey] ?? 0) + 1;
      allTimeMonthlyCounts[ymKey] = next;
      if (next > maxCount) maxCount = next;
    }
    _cachedAllTimeMaxMonthlyEntries = maxCount;
    return maxCount;
  }

  static int _countWords(String text) {
    var count = 0;
    var inWord = false;
    for (var i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      final isSpace = code == 0x20 ||
          code == 0x0A ||
          code == 0x0D ||
          code == 0x09 ||
          code == 0x0B ||
          code == 0x0C ||
          code == 0xA0;
      if (isSpace) {
        inWord = false;
      } else if (!inWord) {
        inWord = true;
        count++;
      }
    }
    return count;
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
        wordCount += _countWords(text);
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
      _journalListenable?.removeListener(_onJournalsBoxChanged);
    } catch (_) {}
    _journalListenable = _hiveService.getJournalEntriesNotifier();
    _journalListenable!.addListener(_onJournalsBoxChanged);
    loadJournalEntries();
  }
}