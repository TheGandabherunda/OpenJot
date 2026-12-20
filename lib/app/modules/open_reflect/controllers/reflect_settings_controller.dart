import 'dart:async';
import 'dart:ui';

import 'package:get/get.dart';

import '../../../core/services/hive_service.dart';
import '../../../core/services/open_reflect/helpline_directory.dart';
import '../../../core/services/open_reflect/region_service.dart';
import 'chat_history_controller.dart';

/// OpenReflect's own settings, shown inside the sheet.
class ReflectSettingsController extends GetxController {
  final HiveService hive;
  final ChatHistoryController history;

  ReflectSettingsController({required this.hive, required this.history});

  final RxBool moodOrganization = true.obs;
  final RxBool defaultTemporary = false.obs;
  final RxInt autoDeleteDays = 0.obs;
  final RxBool autoSpeak = false.obs;
  final RxBool contextLookup = false.obs;
  final RxBool lookupWikipedia = true.obs;
  final RxBool lookupWikidata = true.obs;
  final RxBool lookupDuckDuckGo = true.obs;
  final RxBool lookupDictionary = true.obs;

  /// Manual helpline country, or null for automatic.
  final RxnString regionOverride = RxnString();

  /// What automatic detection found (null = unknown → global fallback).
  final RxnString detectedRegion = RxnString();
  final RxnString trustedContact = RxnString();
  final Rxn<HelplineDirectory> directory = Rxn<HelplineDirectory>();

  String? get effectiveRegion => regionOverride.value ?? detectedRegion.value;

  /// Never null: until the bundled directory has loaded (or if it cannot be
  /// read) the offline fallback card with the emergency number is used, so
  /// a crisis right after opening still gets a Support Card.
  CountryHelplines get helplines =>
      directory.value?.forCountry(effectiveRegion) ?? HelplineDirectory.offlineFallback;

  /// App language (or the phone language when it follows the system).
  Locale get _appLocale {
    final code = hive.localeCode;
    if (code == 'system') return PlatformDispatcher.instance.locale;
    final parts = code.split('_');
    return Locale(parts.first, parts.length > 1 ? parts[1] : null);
  }

  /// Recogniser locale such as 'kn-IN'; the region falls back to the
  /// helpline country so Indian English and Kannada pick Indian models.
  String? get speechLocale {
    final l = _appLocale;
    final region = l.countryCode ?? effectiveRegion;
    return region == null ? l.languageCode : '${l.languageCode}-$region';
  }

  /// Voice for Latin-script replies (Kannada/Hindi script picks its own).
  String get latinVoiceLanguage {
    final l = _appLocale;
    if (l.languageCode == 'en') {
      return effectiveRegion == 'IN' ? 'en-IN' : 'en-${l.countryCode ?? 'US'}';
    }
    return l.countryCode == null ? l.languageCode : '${l.languageCode}-${l.countryCode}';
  }

  @override
  void onInit() {
    super.onInit();
    moodOrganization.value = hive.openReflectMoodOrganization;
    defaultTemporary.value = hive.openReflectDefaultTemporary;
    autoDeleteDays.value = hive.openReflectAutoDeleteDays;
    autoSpeak.value = hive.openReflectAutoSpeak;
    contextLookup.value = hive.openReflectContextLookup;
    lookupWikipedia.value = hive.openReflectLookupWikipedia;
    lookupWikidata.value = hive.openReflectLookupWikidata;
    lookupDuckDuckGo.value = hive.openReflectLookupDuckDuckGo;
    lookupDictionary.value = hive.openReflectLookupDictionary;
    regionOverride.value = hive.openReflectHelplineRegion;
    trustedContact.value = hive.openReflectTrustedContact;
    unawaited(_loadRegion());
  }

  Future<void> _loadRegion() async {
    try {
      final loaded = await HelplineDirectory.load();
      if (!isClosed) directory.value = loaded;
    } catch (_) {
      // Keep the offline fallback; the Support Card still works.
    }
    try {
      final region = await RegionService.detect();
      if (!isClosed) detectedRegion.value = region;
    } catch (_) {}
  }

  Future<void> setMoodOrganization(bool v) async {
    moodOrganization.value = v;
    await hive.setOpenReflectMoodOrganization(v);
    history.refreshList();
  }

  Future<void> setDefaultTemporary(bool v) async {
    defaultTemporary.value = v;
    await hive.setOpenReflectDefaultTemporary(v);
  }

  Future<void> setAutoDeleteDays(int days) async {
    autoDeleteDays.value = days;
    await hive.setOpenReflectAutoDeleteDays(days);
    if (days > 0) await history.runAutoDelete();
  }

  Future<void> setAutoSpeak(bool v) async {
    autoSpeak.value = v;
    await hive.setOpenReflectAutoSpeak(v);
  }

  Future<void> setContextLookup(bool v) async {
    contextLookup.value = v;
    await hive.setOpenReflectContextLookup(v);
  }

  Future<void> setLookupWikipedia(bool v) async {
    lookupWikipedia.value = v;
    await hive.setOpenReflectLookupWikipedia(v);
  }

  Future<void> setLookupWikidata(bool v) async {
    lookupWikidata.value = v;
    await hive.setOpenReflectLookupWikidata(v);
  }

  Future<void> setLookupDuckDuckGo(bool v) async {
    lookupDuckDuckGo.value = v;
    await hive.setOpenReflectLookupDuckDuckGo(v);
  }

  Future<void> setLookupDictionary(bool v) async {
    lookupDictionary.value = v;
    await hive.setOpenReflectLookupDictionary(v);
  }

  Future<void> setRegionOverride(String? iso) async {
    regionOverride.value = iso;
    await hive.setOpenReflectHelplineRegion(iso);
  }

  Future<void> setTrustedContact(String? number) async {
    final clean = (number ?? '').trim();
    trustedContact.value = clean.isEmpty ? null : clean;
    await hive.setOpenReflectTrustedContact(trustedContact.value);
  }

  Future<int> deleteAllHistory() => history.deleteAll();
}
