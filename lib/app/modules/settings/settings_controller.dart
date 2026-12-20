import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/services/app_lock_service.dart';
import 'package:open_jot/app/core/services/hive_service.dart';
import 'package:open_jot/app/core/services/daily_you_migration_service.dart';
import 'package:open_jot/app/core/services/open_reflect/device_capability_service.dart';
import 'package:open_jot/app/core/translations/app_translations.dart';
import 'package:open_jot/app/modules/home/home_controller.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';

import '../../core/services/notification_service.dart';
import '../../core/theme.dart';
import '../../core/widgets/app_alert_dialog.dart';
import '../../utils/custom_toast.dart';
import '../app_lock/master_password_bottomsheet.dart';
import '../app_lock/set_pin_bottomsheet.dart';
import '../app_lock/verify_pin_bottomsheet.dart';

class SettingsScreenController extends GetxController {
  final _hiveService = Get.find<HiveService>();
  final _appLockService = Get.find<AppLockService>();
  final _notificationService = Get.find<NotificationService>();
  final _migrationService = Get.put(DailyYouMigrationService());

  var onThisDay = false.obs;
  var excludedOnThisDayEntries = <String>[].obs;
  var reminderTimes = <TimeOfDay>[].obs;
  var theme = AppConstants.themeSystem.obs;
  var pitchBlack = false.obs;
  var purpleTint = true.obs;
  var appLock = false.obs;
  var dbEncryption = false.obs;
  var biometricUnlock = false.obs;
  var canUseBiometrics = false.obs;
  var autoDeleteDraftsDays = 7.obs;
  var hideHomeStats = false.obs;
  var hideInsightsStats = false.obs;
  var openReflectEnabled = false.obs;

  /// False on phones the on-device model cannot run on (32-bit, x86,
  /// Android 7); the toggle is then shown disabled with an explanation.
  var openReflectSupported = true.obs;
  var localeCode = 'system'.obs;
  Timer? _draftReloadDebounce;

  @override
  void onInit() {
    super.onInit();
    _loadSettings();
    _refreshBiometricAvailability();
  }

  @override
  void onClose() {
    _draftReloadDebounce?.cancel();
    super.onClose();
  }

  Future<void> _refreshBiometricAvailability() async {
    canUseBiometrics.value = await _appLockService.isBiometricAvailable();
  }

  void _loadSettings() {
    onThisDay.value = _hiveService.onThisDay;
    excludedOnThisDayEntries.value = _hiveService.excludedOnThisDayEntries;
    autoDeleteDraftsDays.value = _hiveService.autoDeleteDraftsDays;
    reminderTimes.value = _hiveService.reminderTimes;
    theme.value = _hiveService.theme;
    pitchBlack.value = _hiveService.pitchBlack;
    purpleTint.value = _hiveService.purpleTint;
    appLock.value = _hiveService.appLockEnabled;
    dbEncryption.value = _hiveService.dbEncryptionEnabled;
    biometricUnlock.value = _hiveService.encryptionBiometricEnabled;
    hideHomeStats.value = _hiveService.hideHomeStats;
    hideInsightsStats.value = _hiveService.hideInsightsStats;
    openReflectEnabled.value = _hiveService.openReflectEnabled;
    localeCode.value = _hiveService.localeCode;
    unawaited(_loadOpenReflectSupport());
  }

  Future<void> _loadOpenReflectSupport() async {
    final capability = await DeviceCapability.detect();
    openReflectSupported.value = capability.supportsOpenReflect;
    if (!capability.supportsOpenReflect && openReflectEnabled.value) {
      // A backup restored from a supported phone must not leave a dead toggle on.
      toggleOpenReflect(false);
    }
  }

  void toggleOpenReflect(bool value) {
    if (value && !openReflectSupported.value) return;
    openReflectEnabled.value = value;
    unawaited(_hiveService.setOpenReflectEnabled(value));
    if (Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().loadSettings();
    }
  }

  Future<bool> checkAndRequestNotificationPermissions() async {
    final appColors = AppTheme.colorsOf(Get.context!);
    final bool permissionsGranted = await _notificationService.requestPermissions();
    if (!permissionsGranted) {
      CustomToast.showToast(
        AppConstants.notificationPermissionRequired.tr,
        backgroundColor: appColors.grey10,
        textColor: appColors.grey8,
      );
    }
    return permissionsGranted;
  }

  void addReminder(TimeOfDay time) {
    if (!reminderTimes.any((t) => t.hour == time.hour && t.minute == time.minute)) {
      reminderTimes.add(time);
      _updateReminders();
    }
  }

  void removeReminder(int index) {
    if (index >= 0 && index < reminderTimes.length) {
      reminderTimes.removeAt(index);
      _updateReminders();
    }
  }

  void _updateReminders() {
    _hiveService.setReminderTimes(reminderTimes);
    _notificationService.scheduleMultipleReminders(reminderTimes);
  }

  void toggleOnThisDay(bool value) async {
    final appColors = AppTheme.colorsOf(Get.context!);
    if (value) {
      final bool permissionsGranted =
      await _notificationService.requestPermissions();
      if (permissionsGranted) {
        onThisDay.value = true;
        _hiveService.setOnThisDay(true);
        _notificationService.checkForOnThisDayMemories(force: true);
        CustomToast.showToast(
          AppConstants.onThisDayOn.tr,
          backgroundColor: appColors.grey10,
          textColor: appColors.grey8,
        );
      } else {
        onThisDay.value = false;
        CustomToast.showToast(
          AppConstants.notificationPermissionRequired.tr,
          backgroundColor: appColors.grey10,
          textColor: appColors.grey8,
        );
      }
    } else {
      onThisDay.value = false;
      _hiveService.setOnThisDay(false);
      _notificationService.cancelOnThisDayNotification();
      CustomToast.showToast(
        AppConstants.onThisDayOff.tr,
        backgroundColor: appColors.grey10,
        textColor: appColors.grey8,
      );
    }
  }

  void updateExcludedEntries(List<String> ids) {
    final appColors = AppTheme.colorsOf(Get.context!);
    excludedOnThisDayEntries.value = ids;
    _hiveService.setExcludedOnThisDayEntries(ids);

    if (onThisDay.value) {
      _notificationService.checkForOnThisDayMemories(force: true);
    }

    CustomToast.showToast(
      AppConstants.saveExclusions.tr,
      backgroundColor: appColors.grey10,
      textColor: appColors.grey8,
    );
  }

  void setAutoDeleteDrafts(
    int days, {
    bool showToast = true,
    bool debounceReload = false,
  }) {
    autoDeleteDraftsDays.value = days;
    _hiveService.setAutoDeleteDraftsDays(days);

    if (showToast && Get.context != null) {
      final appColors = AppTheme.colorsOf(Get.context!);
      final message = days == -1
          ? AppConstants.draftsNeverDeleted.tr
          : AppConstants.draftsDeletedAfterDays.tr.replaceFirst('%d', '$days');

      CustomToast.showToast(
        message,
        backgroundColor: appColors.grey10,
        textColor: appColors.grey8,
      );
    }

    _draftReloadDebounce?.cancel();
    void reloadHomeEntries() {
      if (Get.isRegistered<HomeController>()) {
        Get.find<HomeController>().loadJournalEntries();
      }
    }

    if (debounceReload) {
      _draftReloadDebounce =
          Timer(const Duration(milliseconds: 350), reloadHomeEntries);
    } else {
      reloadHomeEntries();
    }
  }

  void changeTheme(String themeValue, {bool showToast = true}) {
    theme.value = themeValue;
    _hiveService.setTheme(themeValue);

    ThemeMode themeMode;
    switch (themeValue) {
      case AppConstants.themeLight:
        themeMode = ThemeMode.light;
        break;
      case AppConstants.themeDark:
        themeMode = ThemeMode.dark;
        break;
      default:
        themeMode = ThemeMode.system;
        break;
    }
    Get.changeThemeMode(themeMode);

    if (showToast && Get.context != null) {
      final appColors = AppTheme.colorsOf(Get.context!);
      CustomToast.showToast(
        AppConstants.themeChanged.tr.replaceFirst('%s', themeValue.tr),
        backgroundColor: appColors.grey10,
        textColor: appColors.grey8,
      );
    }
  }

  void changeLanguage(String code) {
    final appColors = AppTheme.colorsOf(Get.context!);
    localeCode.value = code;
    _hiveService.setLocaleCode(code);

    final targetLocale = AppTranslations.resolveLocale(code);
    Get.updateLocale(targetLocale);

    final displayName = AppTranslations.displayNameForCode(code);
    CustomToast.showToast(
      AppConstants.languageChanged.tr.replaceFirst('%s', displayName),
      backgroundColor: appColors.grey10,
      textColor: appColors.grey8,
    );
  }

  void togglePitchBlack(bool value) {
    pitchBlack.value = value;
    unawaited(_hiveService.setPitchBlack(value));
  }

  void togglePurpleTint(bool value) {
    purpleTint.value = value;
    unawaited(_hiveService.setPurpleTint(value));
  }

  void toggleHideHomeStats(bool value) {
    hideHomeStats.value = value;
    _hiveService.setHideHomeStats(value);
    if (Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().loadSettings();
    }
  }

  void toggleHideInsightsStats(bool value) {
    hideInsightsStats.value = value;
    _hiveService.setHideInsightsStats(value);
    if (Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().loadSettings();
    }
  }

  void toggleAppLock(bool value) async {
    if (value) {
      final result = await Get.bottomSheet(
        const SetPinBottomSheet(),
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
      );
      if (result == true) {
        appLock.value = true;
      }
    } else {
      bool authenticated = false;

      if (await _appLockService.isBiometricAvailable()) {
        authenticated = await _appLockService.authenticate();
      }

      if (!authenticated) {
        final result = await Get.bottomSheet(
          const VerifyPinBottomSheet(),
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
        );
        if (result == true) {
          authenticated = true;
        }
      }

      if (authenticated) {
        await _hiveService.setAppLock(false);
        appLock.value = false;
      }
    }
  }

  void changePin() async {
    final appColors = AppTheme.colorsOf(Get.context!);
    bool authenticated = false;

    if (await _appLockService.isBiometricAvailable()) {
      authenticated = await _appLockService.authenticate();
    }

    if (!authenticated) {
      final result = await Get.bottomSheet(
        const VerifyPinBottomSheet(),
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
      );
      if (result == true) {
        authenticated = true;
      }
    }

    if (authenticated) {
      final result = await Get.bottomSheet(
        const SetPinBottomSheet(),
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
      );
      if (result == true) {
        CustomToast.showToast(
          AppConstants.pinChangedSuccess.tr,
          backgroundColor: appColors.grey10,
          textColor: appColors.grey8,
        );
      }
    }
  }

  Future<T?> _showBottomSheetWithKeyboardPush<T>(Widget child) {
    return showModalBottomSheet<T>(
      context: Get.context!,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => child,
    );
  }

  Future<void> toggleDatabaseEncryption(bool enable) async {
    final appColors = AppTheme.colorsOf(Get.context!);
    final result = await _showBottomSheetWithKeyboardPush<bool>(
      MasterPasswordBottomSheet(
        mode: enable
            ? MasterPasswordSheetMode.enableEncryption
            : MasterPasswordSheetMode.disableEncryption,
        canUseBiometrics: canUseBiometrics.value,
      ),
    );

    if (result == true) {
      _loadSettings();
      CustomToast.showToast(
        (enable
                ? AppConstants.databaseEncryptedSuccess
                : AppConstants.databaseDecryptedSuccess)
            .tr,
        backgroundColor: appColors.grey10,
        textColor: appColors.grey8,
      );
    }
  }

  Future<void> changeMasterPassword() async {
    final appColors = AppTheme.colorsOf(Get.context!);
    final result = await _showBottomSheetWithKeyboardPush<bool>(
      const MasterPasswordBottomSheet(
        mode: MasterPasswordSheetMode.changePassword,
      ),
    );

    if (result == true) {
      CustomToast.showToast(
        AppConstants.masterPasswordChangedSuccess.tr,
        backgroundColor: appColors.grey10,
        textColor: appColors.grey8,
      );
    }
  }

  Future<void> toggleBiometricUnlock(bool enable) async {
    if (!enable) {
      await _appLockService.setBiometricUnlockForEncryptedDb(enabled: false);
      biometricUnlock.value = false;
      return;
    }

    final result = await _showBottomSheetWithKeyboardPush<bool>(
      const MasterPasswordBottomSheet(
        mode: MasterPasswordSheetMode.verifyForBiometrics,
      ),
    );
    if (result == true) {
      biometricUnlock.value = true;
    }
  }

  final _loadingStatus = AppConstants.takingBackup.obs;

  void _setLoadingOverlay(bool visible, [String status = '']) {
    if (status.isNotEmpty) {
      _loadingStatus.value = status;
    }
    if (visible) {
      if (Get.isDialogOpen ?? false) return;
      final appColors = AppTheme.colorsOf(Get.context!);
      final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
      final dialogBg = pitchBlack.value
          ? (isDark ? Colors.black : Colors.white)
          : appColors.grey6;

      Get.dialog(
        PopScope(
          canPop: false,
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 40),
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                decoration: BoxDecoration(
                  color: dialogBg,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Obx(
                  () => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CupertinoActivityIndicator(
                        radius: 15,
                        color: appColors.primary,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        _loadingStatus.value,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppConstants.font,
                          color: appColors.grey10,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        barrierDismissible: false,
      );
    } else {
      if (Get.isDialogOpen ?? false) {
        Get.back();
      }
    }
  }

  Future<void> backup() async {
    final option = await _showBottomSheetWithKeyboardPush<BackupExportOption>(
      const BackupOptionsBottomSheet(),
    );
    if (option == null) return;

    String? backupPassword;
    if (option == BackupExportOption.encrypted) {
      backupPassword = await _showBottomSheetWithKeyboardPush<String>(
        const MasterPasswordBottomSheet(
          mode: MasterPasswordSheetMode.createBackupPassword,
        ),
      );
      if (backupPassword == null || backupPassword.isEmpty) return;
    }

    _setLoadingOverlay(true, AppConstants.takingBackup.tr);
    try {
      await _hiveService.backupData(
        encryptionPassword: backupPassword,
        onStatusUpdate: (s) => _setLoadingOverlay(true, s),
      );
    } finally {
      _setLoadingOverlay(false);
    }
  }

  Future<void> launchURL(String url) async {
    final Uri uri = Uri.parse(url);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(
          uri,
          mode: LaunchMode.platformDefault,
        );
        return;
      }
    } catch (_) {
      // Handled via user toast below.
    }
    final ctx = Get.context;
    if (ctx != null) {
      final colors = AppTheme.colorsOf(ctx);
      CustomToast.showToast(
        AppConstants.couldNotLaunchUrl.tr,
        backgroundColor: colors.grey7,
        textColor: colors.grey10,
      );
    }
  }

  Future<void> restore() async {
    await showAppAlertDialog<void>(
      context: Get.context!,
      title: AppConstants.confirmRestoreTitle.tr,
      message: AppConstants.confirmRestoreMessage.tr,
      actionsBuilder: (dialogContext) => [
        AppAlertAction(
          label: AppConstants.cancel.tr,
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
        AppAlertAction(
          label: AppConstants.restoreButton.tr,
          isDefault: true,
          isDestructive: true,
          onPressed: () async {
            Navigator.of(dialogContext).pop();
            final bool success = await _hiveService.restoreData(
              onLoadingStateChanged: _setLoadingOverlay,
              onRequestBackupPassword: ({String? initialError}) async {
                return _showBottomSheetWithKeyboardPush<String>(
                  MasterPasswordBottomSheet(
                    mode: MasterPasswordSheetMode.enterBackupPassword,
                    initialError: initialError,
                  ),
                );
              },
            );

            if (success) {
              _loadSettings();
              changeTheme(theme.value);
              Get.updateLocale(AppTranslations.resolveLocale(localeCode.value));

              if (Get.isRegistered<HomeController>()) {
                Get.delete<HomeController>(force: true);
              }
              Get.put(HomeController());
            }
          },
        ),
      ],
    );
  }

  Future<void> importFromDailyYou() async {
    final appColors = AppTheme.colorsOf(Get.context!);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['zip'],
        dialogTitle: AppConstants.selectDailyYouBackup.tr,
      );

      if (file == null) return;

      _setLoadingOverlay(true, AppConstants.importingBackup.tr);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      String zipPath;
      if (file.path != null) {
        zipPath = file.path!;
      } else {
        final tempDir = await getTemporaryDirectory();
        final tempFile = File(p.join(tempDir.path, file.name.isNotEmpty ? file.name : 'daily_you_backup.zip'));
        await tempFile.writeAsBytes(await file.readAsBytes());
        zipPath = tempFile.path;
      }

      final importedCount = await _migrationService.importFromDailyYou(
        zipPath,
        onStatusUpdate: (status) {
          debugPrint("Migration status: $status");
          _setLoadingOverlay(true, status);
        },
      );

      _setLoadingOverlay(false);

      if (importedCount > 0) {
        CustomToast.showToast(
          AppConstants.importSuccess.tr.replaceFirst('%d', importedCount.toString()),
          backgroundColor: appColors.grey10,
          textColor: appColors.grey8,
        );
        if (Get.isRegistered<HomeController>()) {
          Get.find<HomeController>().loadJournalEntries();
        }
      } else {
        CustomToast.showToast(
          AppConstants.noEntriesToImport.tr,
          backgroundColor: appColors.grey10,
          textColor: appColors.grey8,
        );
      }
    } catch (e) {
      _setLoadingOverlay(false);
      CustomToast.showToast(
        AppConstants.importFailed.tr.replaceFirst('%s', e.toString()),
        backgroundColor: appColors.grey10,
        textColor: appColors.grey8,
      );
    }
  }
}
