import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:get/get.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/services/hive_service.dart';
import 'package:open_jot/app/modules/insights/insights_bottomsheet.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_10y.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse notificationResponse) {
  if (kDebugMode) {
    print('notification(${notificationResponse.id}) action tapped: '
        '${notificationResponse.actionId} with'
        ' payload: ${notificationResponse.payload}');
  }

  if (notificationResponse.payload != null &&
      notificationResponse.payload!.isNotEmpty) {
    try {
      final payloadData =
      jsonDecode(notificationResponse.payload!) as Map<String, dynamic>;
      if (payloadData['type'] == 'on_this_day') {
        NotificationService.initialPayload = notificationResponse.payload;
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error decoding notification payload: $e');
      }
    }
  }
}

class NotificationService {
  static final NotificationService _notificationService =
  NotificationService._internal();

  factory NotificationService() {
    return _notificationService;
  }

  NotificationService._internal();

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
  FlutterLocalNotificationsPlugin();

  static String? initialPayload;
  Future<void>? _tzInitFuture;

  Future<void> ensureTimezoneInitialized() {
    return _tzInitFuture ??= _initTimezone();
  }

  Future<void> _initTimezone() async {
    tz.initializeTimeZones();
    try {
      final tzInfo = await FlutterTimezone.getLocalTimezone();
      String timeZoneName = tzInfo.identifier;

      if (timeZoneName == 'Asia/Calcutta') {
        timeZoneName = 'Asia/Kolkata';
      }
      tz.setLocalLocation(tz.getLocation(timeZoneName));
    } catch (e) {
      if (kDebugMode) {
        print('Could not find location: $e. Falling back to UTC.');
      }
      tz.setLocalLocation(tz.getLocation('Etc/UTC'));
    }
  }

  Future<NotificationService> init() async {
    if (kDebugMode) {
      print("[NotificationService] Initializing...");
    }
    const AndroidInitializationSettings initializationSettingsAndroid =
    AndroidInitializationSettings('@mipmap/ic_notification');

    const InitializationSettings initializationSettings =
    InitializationSettings(
      android: initializationSettingsAndroid,
    );

    await flutterLocalNotificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: onDidReceiveNotificationResponse,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    final notificationAppLaunchDetails =
    await flutterLocalNotificationsPlugin.getNotificationAppLaunchDetails();
    if (notificationAppLaunchDetails?.didNotificationLaunchApp ?? false) {
      initialPayload =
          notificationAppLaunchDetails!.notificationResponse?.payload;
    }

    if (kDebugMode) {
      print("[NotificationService] Initialization complete.");
    }
    return this;
  }

  void onDidReceiveNotificationResponse(
      NotificationResponse notificationResponse) async {
    if (notificationResponse.payload != null &&
        notificationResponse.payload!.isNotEmpty) {
      try {
        final payloadData =
        jsonDecode(notificationResponse.payload!) as Map<String, dynamic>;
        if (payloadData['type'] == 'on_this_day') {
          final dateStr = payloadData['date'] as String;
          final date = DateTime.parse(dateStr);
          handleOnThisDayTap(date);
        }
      } catch (e) {
        if (kDebugMode) {
          print('Error decoding notification payload: $e');
        }
      }
    }
  }

  static void handleOnThisDayTap(DateTime date) {
    if (Get.context != null) {
      showCupertinoModalBottomSheet(
        context: Get.context!,
        expand: false,
        backgroundColor: Colors.transparent,
        // FIX: Removed the undefined 'isOnThisDay' parameter.
        builder: (context) => EntriesForDateBottomSheet(
          date: date,
        ),
      );
    }
  }

  Future<bool> requestPermissions() async {
    if (Platform.isAndroid) {
      if (kDebugMode) {
        print("[NotificationService] Requesting notification permissions...");
      }

      final PermissionStatus notificationStatus =
      await Permission.notification.request();
      if (kDebugMode) {
        print(
            "[NotificationService] Notification permission status: $notificationStatus");
      }
      if (notificationStatus.isDenied ||
          notificationStatus.isPermanentlyDenied) {
        return false;
      }

      final PermissionStatus scheduleExactAlarmStatus =
      await Permission.scheduleExactAlarm.request();
      if (kDebugMode) {
        print(
            "[NotificationService] Schedule exact alarm permission status: $scheduleExactAlarmStatus");
      }

      return scheduleExactAlarmStatus.isGranted;
    }
    return false;
  }

  Future<void> scheduleDailyJournalReminder(TimeOfDay time, {int id = 0}) async {
    await ensureTimezoneInitialized();
    final tz.TZDateTime scheduledDateTime = _nextInstanceOfTime(time);
    if (kDebugMode) {
      print(
          "[NotificationService] Scheduling daily reminder for: $scheduledDateTime with ID: $id");
    }
    await flutterLocalNotificationsPlugin.zonedSchedule(
      id: id,
      title: AppConstants.notificationTitle.tr,
      body: AppConstants.notificationBody.tr,
      scheduledDate: scheduledDateTime,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          AppConstants.notificationChannelId,
          AppConstants.notificationChannelName.tr,
          channelDescription: AppConstants.notificationChannelDescription.tr,
          importance: Importance.max,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
    if (kDebugMode) {
      print("[NotificationService] Reminder (ID: $id) scheduled successfully.");
    }
  }

  Future<void> scheduleMultipleReminders(List<TimeOfDay> times) async {
    await cancelAllDailyReminders();
    for (int i = 0; i < times.length; i++) {
      await scheduleDailyJournalReminder(times[i], id: 1000 + i);
    }
  }

  Future<void> cancelAllDailyReminders() async {
    if (kDebugMode) {
      print("[NotificationService] Cancelling all daily reminders.");
    }
    await Future.wait([
      flutterLocalNotificationsPlugin.cancel(id: 0), // Old single reminder
      for (int i = 0; i < 20; i++)
        flutterLocalNotificationsPlugin.cancel(id: 1000 + i),
    ]);
  }

  Future<void> ensureRemindersScheduled() async {
    await ensureTimezoneInitialized();
    final hiveService = Get.find<HiveService>();
    final times = hiveService.reminderTimes;
    if (times.isNotEmpty) {
      await scheduleMultipleReminders(times);
    } else {
      await cancelAllDailyReminders();
    }
  }

  bool _isCheckingOnThisDay = false;

  Future<void> checkForOnThisDayMemories({bool force = false}) async {
    if (_isCheckingOnThisDay) return;
    _isCheckingOnThisDay = true;

    try {
      final hiveService = Get.find<HiveService>();
      if (!hiveService.isJournalsBoxOpen) {
        return;
      }
      if (!hiveService.onThisDay) {
        if (kDebugMode) {
          print("[NotificationService] 'On This Day' is disabled. Skipping check.");
        }
        return;
      }

      await ensureTimezoneInitialized();

      final now = DateTime.now();
      final todayStr = "${now.year}-${now.month}-${now.day}";

      // Only skip if not forced and already processed for today
      if (!force && hiveService.lastOnThisDayNotificationDate == todayStr) {
        if (kDebugMode) {
          print("[NotificationService] Already processed 'On This Day' for today ($todayStr).");
        }
        return;
      }

      // Mark as processed
      await hiveService.setLastOnThisDayNotificationDate(todayStr);

      final allEntries = hiveService.getAllJournalEntries();
      final excludedIds = hiveService.excludedOnThisDayEntries;

      final memories = allEntries.where((entry) {
        if (excludedIds.contains(entry.id)) return false;
        if (entry.isDraft) return false;

        return entry.createdAt.month == now.month &&
            entry.createdAt.day == now.day &&
            entry.createdAt.year < now.year;
      }).toList();

      if (memories.isEmpty) {
        if (kDebugMode) {
          print("[NotificationService] No memories found for today ($todayStr).");
        }
        await cancelOnThisDayNotification();
        return;
      }

      memories.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final latestMemory = memories.first;

      // Schedule for the time the memory was originally created
      var scheduledDateTime = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day,
        latestMemory.createdAt.hour,
        latestMemory.createdAt.minute,
      );

      // If that time has already passed today, schedule for a short delay (e.g., 10 seconds)
      if (scheduledDateTime.isBefore(tz.TZDateTime.now(tz.local))) {
        if (kDebugMode) {
          print("[NotificationService] Memory time has passed. Scheduling for 10s from now.");
        }
        scheduledDateTime = tz.TZDateTime.now(tz.local).add(const Duration(seconds: 10));
      }

      if (kDebugMode) {
        print("[NotificationService] Scheduling 'On This Day' for $scheduledDateTime");
      }

      String title = AppConstants.onThisDayNotificationTitle.tr;
      String body;
      String? largeIconPath;

      final bool hasMedia = memories.any((e) => e.cameraPhotos.isNotEmpty || e.galleryImages.isNotEmpty);

      if (memories.length == 1) {
        body = (hasMedia
                ? AppConstants.onThisDaySingleEntryWithMedia
                : AppConstants.onThisDaySingleEntry)
            .tr;
        if (hasMedia) {
          final entryWithMedia = memories.firstWhere((e) => e.cameraPhotos.isNotEmpty || e.galleryImages.isNotEmpty);
          if (entryWithMedia.cameraPhotos.isNotEmpty) {
            largeIconPath = entryWithMedia.cameraPhotos.first.file.path;
          }
        }
      } else {
        body = AppConstants.onThisDayMultipleEntries.tr;
        title = AppConstants.onThisDayGroupedNotification.tr
            .replaceFirst('%d', memories.length.toString());
      }

      final payload = jsonEncode({
        'type': 'on_this_day',
        'date': now.toIso8601String(),
      });

      final androidDetails = AndroidNotificationDetails(
        AppConstants.onThisDayChannelId,
        AppConstants.onThisDayChannelName.tr,
        channelDescription: AppConstants.onThisDayChannelDescription.tr,
        importance: Importance.max,
        priority: Priority.high,
        largeIcon: largeIconPath != null ? FilePathAndroidBitmap(largeIconPath) : null,
        styleInformation: BigTextStyleInformation(body),
      );

      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: 1,
        title: title,
        body: body,
        scheduledDate: scheduledDateTime,
        notificationDetails: NotificationDetails(android: androidDetails),
        payload: payload,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        matchDateTimeComponents: null, // Critical: One-shot for today only.
      );
    } catch (e) {
      if (kDebugMode) {
        print("[NotificationService] Error checking for memories: $e");
      }
    } finally {
      _isCheckingOnThisDay = false;
    }
  }

  tz.TZDateTime _nextInstanceOfTime(TimeOfDay time) {
    if (kDebugMode) {
      print("[NotificationService] Current timezone: ${tz.local.name}");
    }
    final tz.TZDateTime now = tz.TZDateTime.now(tz.local);
    tz.TZDateTime scheduledDate = tz.TZDateTime(
        tz.local, now.year, now.month, now.day, time.hour, time.minute);
    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }
    return scheduledDate;
  }

  Future<void> cancelDailyReminder() async {
    await cancelAllDailyReminders();
  }

  Future<void> cancelOnThisDayNotification() async {
    if (kDebugMode) {
      print("[NotificationService] Cancelling 'On This Day' notification.");
    }
    await flutterLocalNotificationsPlugin.cancel(id: 1);
  }

  Future<void> cancelAllNotifications() async {
    if (kDebugMode) {
      print("[NotificationService] Cancelling all notifications.");
    }
    await flutterLocalNotificationsPlugin.cancelAll();
  }
}