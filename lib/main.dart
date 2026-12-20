import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/services/app_lock_service.dart';
import 'package:open_jot/app/core/services/hive_service.dart';
import 'package:open_jot/app/core/services/notification_service.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/core/translations/app_translations.dart';
import 'package:open_jot/app/core/widgets/progressive_edge_blur.dart';
import 'package:open_jot/app/routes/app_pages.dart';
import 'package:open_jot/app/utils/mood_helper.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([
    ProgressiveEdgeBlur.precache(),
    AppTranslations.ensureInitialized(),
    Get.putAsync<HiveService>(() async {
      final service = HiveService();
      await service.init();
      await MoodHelper.init();
      return service;
    }),
    Get.putAsync<NotificationService>(() async {
      final service = NotificationService();
      return service.init();
    }),
  ]);

  Get.lazyPut(AppLockService.new);

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarDividerColor: Colors.transparent,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarContrastEnforced: false,
  ));

  final hiveService = Get.find<HiveService>();
  String initialRoute;
  if (hiveService.shouldShowAppLock) {
    initialRoute = AppPages.APP_LOCK;
  } else if (hiveService.isFirstLaunch) {
    initialRoute = AppPages.INITIAL;
  } else {
    initialRoute = AppPages.HOME;
  }

  runApp(
    ScreenUtilInit(
      designSize: const Size(402, 874),
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (context, child) {
        return MyApp(initialRoute: initialRoute);
      },
    ),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, required this.initialRoute});

  final String initialRoute;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    handleInitialNotification();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_runPostFrameStartupTasks());
    });
  }

  Future<void> _runPostFrameStartupTasks() async {
    final notificationService = Get.find<NotificationService>();
    await notificationService.ensureRemindersScheduled();
    await notificationService.checkForOnThisDayMemories();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Get.find<NotificationService>().checkForOnThisDayMemories();
    }
  }

  void handleInitialNotification() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (NotificationService.initialPayload != null) {
        try {
          final payloadData = jsonDecode(NotificationService.initialPayload!)
          as Map<String, dynamic>;
          if (payloadData['type'] == 'on_this_day') {
            final dateStr = payloadData['date'] as String;
            final date = DateTime.parse(dateStr);
            NotificationService.handleOnThisDayTap(date);
          }
        } catch (e) {
          if (kDebugMode) {
            print('Error decoding initial payload: $e');
          }
        }
        NotificationService.initialPayload = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final hiveService = Get.find<HiveService>();

    return ValueListenableBuilder<int>(
      valueListenable: hiveService.themeRevision,
      builder: (context, _, __) {
        final ThemeMode themeMode;
        switch (hiveService.theme) {
          case 'Light':
            themeMode = ThemeMode.light;
            break;
          case 'Dark':
            themeMode = ThemeMode.dark;
            break;
          default:
            themeMode = ThemeMode.system;
        }
        return GetMaterialApp(
          title: 'OpenJot',
          debugShowCheckedModeBanner: false,
          initialRoute: widget.initialRoute,
          getPages: AppPages.routes,
          theme: AppTheme.lightTheme(
            isPitchBlack: hiveService.pitchBlack,
            usePurpleTint: hiveService.purpleTint,
          ),
          darkTheme: AppTheme.darkTheme(
            isPitchBlack: hiveService.pitchBlack,
            usePurpleTint: hiveService.purpleTint,
          ),
          themeMode: themeMode,
          translations: AppTranslations(),
          locale: AppTranslations.resolveLocale(hiveService.localeCode),
          fallbackLocale: const Locale('en', 'US'),
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            FallbackQuillLocalizationsDelegate(),
          ],
          supportedLocales: AppTranslations.supportedLocales,
        );
      },
    );
  }
}