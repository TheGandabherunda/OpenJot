import 'dart:collection';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/models/journal_entry.dart';
import 'package:open_jot/app/core/translations/app_translations.dart';
import 'package:open_jot/app/modules/home/home_controller.dart';
import 'package:open_jot/app/modules/read_journal/read_journal_bottom_sheet.dart';
import '../../utils/bloub_mood.dart';
import '../../utils/mood_helper.dart';

import '../../core/theme.dart';
import '../../core/widgets/journal_tile.dart';
import '../../core/widgets/segmented_datetime_pill.dart';

enum CalendarType { standard, media, mood }

class InsightsBottomSheet extends StatefulWidget {
  final DateTime? openOnThisDayDate;

  const InsightsBottomSheet({super.key, this.openOnThisDayDate});

  @override
  State<InsightsBottomSheet> createState() => _InsightsBottomSheetState();
}

class _InsightsBottomSheetState extends State<InsightsBottomSheet> {
  late DateTime _selectedYearDate;
  late DateTime _calendarDate;
  CalendarType _selectedCalendarType = CalendarType.standard;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedYearDate = now;
    _calendarDate = DateTime(now.year, now.month);

    if (widget.openOnThisDayDate != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showEntriesForDate(
          context,
          widget.openOnThisDayDate!,
          Get.find<HomeController>(),
        );
      });
    }
  }

  void _changeYear(int yearDelta) {
    setState(() {
      _selectedYearDate = DateTime(
        _selectedYearDate.year + yearDelta,
        _selectedYearDate.month,
        _selectedYearDate.day,
      );
    });
  }

  void _changeMonth(int monthDelta) {
    setState(() {
      _calendarDate = DateTime(
        _calendarDate.year,
        _calendarDate.month + monthDelta,
      );
    });
  }

  void _showEntriesForDate(
      BuildContext context, DateTime date, HomeController controller) {
    showCupertinoModalBottomSheet(
      context: context,
      expand: false,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return EntriesForDateBottomSheet(
          date: date,
          calendarType: _selectedCalendarType,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);
    final HomeController controller = Get.find();

    return Material(
      child: Scaffold(
        backgroundColor: appThemeColors.grey6,
        appBar: AppBar(
          backgroundColor: appThemeColors.grey6,
          elevation: 0,
          centerTitle: true,
          title: Text(
            AppConstants.insights.tr,
            style: TextStyle(
              color: appThemeColors.grey10,
              fontWeight: FontWeight.w600,
              fontSize: 17.sp,
              fontFamily: AppConstants.font,
              letterSpacing: -0.2,
            ),
          ),
          leading: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Container(
              decoration: BoxDecoration(
                color: appThemeColors.grey5,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.close),
                iconSize: 24,
                color: appThemeColors.grey10,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
        body: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Obx(() {
                if (controller.hideInsightsStats.value) {
                  return const SizedBox.shrink();
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildStatsSection(context, controller),
                    SizedBox(height: 32.h),
                  ],
                );
              }),
              _buildCalendarSection(context, controller),
              SizedBox(height: 32.h),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavButton({
    required BuildContext context,
    required AppThemeColors colors,
    required bool isPrevious,
    required VoidCallback onTap,
  }) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final iconData = isPrevious
        ? (isRtl ? Icons.chevron_right_rounded : Icons.chevron_left_rounded)
        : (isRtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 34.h,
        height: 34.h,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.grey5,
          shape: BoxShape.circle,
        ),
        child: Icon(
          iconData,
          color: colors.grey10,
          size: 20.sp,
        ),
      ),
    );
  }

  Widget _buildStatsSection(BuildContext context, HomeController controller) {
    final appThemeColors = AppTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppConstants.stats.tr,
          style: TextStyle(
            fontSize: 20.sp,
            fontWeight: FontWeight.bold,
            color: appThemeColors.grey10,
            fontFamily: AppConstants.font,
            letterSpacing: -0.2,
          ),
        ),
        SizedBox(height: 16.h),
        _buildYearlyEntriesChart(context, controller),
        SizedBox(height: 16.h),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 150.h,
                padding: EdgeInsets.all(16.w),
                decoration: BoxDecoration(
                  color: appThemeColors.grey7,
                  borderRadius: BorderRadius.circular(16.r),
                ),
                child: _buildStatItem(
                  AppConstants.wordsWritten.tr,
                  Obx(() => Text(controller.totalWordsWritten.toString())),
                  Icons.format_quote_rounded,
                  appThemeColors,
                ),
              ),
            ),
            SizedBox(width: 16.w),
            Expanded(
              child: Container(
                height: 150.h,
                padding: EdgeInsets.all(16.w),
                decoration: BoxDecoration(
                  color: appThemeColors.grey7,
                  borderRadius: BorderRadius.circular(16.r),
                ),
                child: _buildStatItem(
                  AppConstants.daysJournaled.tr,
                  Obx(() => Text(controller.daysJournaled.toString())),
                  Icons.calendar_today_rounded,
                  appThemeColors,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildYearlyEntriesChart(
      BuildContext context, HomeController controller) {
    final appThemeColors = AppTheme.colorsOf(context);
    final monthlyData =
    controller.getMonthlyEntriesForYear(_selectedYearDate.year);
    final totalEntries =
    monthlyData.values.fold(0, (sum, count) => sum + count);

    final allTimeMaxEntries =
        controller.allTimeMaxMonthlyEntries > 0 ? controller.allTimeMaxMonthlyEntries : 1;

    return Container(
      height: 162.h,
      width: double.infinity,
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: appThemeColors.grey7,
        borderRadius: BorderRadius.circular(16.r),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _buildNavButton(
                context: context,
                colors: appThemeColors,
                isPrevious: true,
                onTap: () => _changeYear(-1),
              ),
              Expanded(
                child: Center(
                  child: SegmentedPillPair(
                    leadingLabel: '${_selectedYearDate.year}',
                    trailingLabel:
                        '$totalEntries ${AppConstants.entriesSuffix.tr.trim()}',
                    trailingTextColor: appThemeColors.grey2,
                  ),
                ),
              ),
              _buildNavButton(
                context: context,
                colors: appThemeColors,
                isPrevious: false,
                onTap: () => _changeYear(1),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(12, (index) {
                final month = index + 1;
                final count = monthlyData[month] ?? 0;
                final double maxHeight = 50.h;
                final barHeight = (count / allTimeMaxEntries) * maxHeight;

                return Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      height: maxHeight + 16.h,
                      width: 24.w,
                      alignment: Alignment.bottomCenter,
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 12.w,
                            height: barHeight,
                            decoration: BoxDecoration(
                              color: appThemeColors.primary.withOpacity(0.8),
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(4.r),
                              ),
                            ),
                          ),
                          if (count > 0)
                            Positioned(
                              bottom: barHeight + 2.h,
                              child: Text(
                                count.toString(),
                                style: TextStyle(
                                  fontSize: 10.sp,
                                  color: appThemeColors.grey2,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: AppConstants.font,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      () {
                        final abbr = AppTranslations.formatDate(
                          DateTime(0, month),
                          'MMM',
                        );
                        return abbr.isNotEmpty ? abbr.substring(0, 1) : '';
                      }(),
                      style: TextStyle(
                        fontSize: 10.sp,
                        color: appThemeColors.grey2,
                        fontWeight: FontWeight.w600,
                        fontFamily: AppConstants.font,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(
      String label, Widget valueWidget, IconData icon, AppThemeColors colors) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(
          icon,
          color: colors.grey2,
          size: 32.sp,
        ),
        SizedBox(height: 8.h),
        DefaultTextStyle(
          style: TextStyle(
            fontFamily: AppConstants.font,
            fontWeight: FontWeight.bold,
            fontSize: 24.sp,
            color: colors.grey10,
            letterSpacing: -0.2,
          ),
          child: valueWidget,
        ),
        SizedBox(height: 4.h),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 14.sp,
            color: colors.grey2,
            fontFamily: AppConstants.font,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }

  Widget _buildCalendarSection(
      BuildContext context, HomeController controller) {
    final appThemeColors = AppTheme.colorsOf(context);
    final now = DateTime.now();
    final daysInMonth =
    DateUtils.getDaysInMonth(_calendarDate.year, _calendarDate.month);
    final firstDayOfMonth =
    DateTime(_calendarDate.year, _calendarDate.month, 1);
    final weekdayOfFirstDay =
    firstDayOfMonth.weekday == 7 ? 0 : firstDayOfMonth.weekday;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                AppConstants.calendar.tr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.bold,
                  color: appThemeColors.grey10,
                  fontFamily: AppConstants.font,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            SizedBox(width: 8.w),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 220.w),
              child: CupertinoSlidingSegmentedControl<CalendarType>(
                backgroundColor: appThemeColors.grey5,
                thumbColor: appThemeColors.grey7,
                groupValue: _selectedCalendarType,
                onValueChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _selectedCalendarType = value;
                    });
                  }
                },
                children: {
                  CalendarType.standard: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4.w),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        AppConstants.standard.tr,
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontFamily: AppConstants.font,
                          color: appThemeColors.grey10,
                        ),
                      ),
                    ),
                  ),
                  CalendarType.media: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4.w),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        AppConstants.media.tr,
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontFamily: AppConstants.font,
                          color: appThemeColors.grey10,
                        ),
                      ),
                    ),
                  ),
                  CalendarType.mood: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4.w),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        AppConstants.mood.tr,
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontFamily: AppConstants.font,
                          color: appThemeColors.grey10,
                        ),
                      ),
                    ),
                  ),
                },
              ),
            ),
          ],
        ),
        SizedBox(height: 16.h),
        Container(
          padding: EdgeInsets.all(16.w),
          decoration: BoxDecoration(
            color: appThemeColors.grey7,
            borderRadius: BorderRadius.circular(16.r),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  _buildNavButton(
                    context: context,
                    colors: appThemeColors,
                    isPrevious: true,
                    onTap: () => _changeMonth(-1),
                  ),
                  Expanded(
                    child: Center(
                      child: SegmentedPillPair(
                        leadingLabel:
                            AppConstants.months[_calendarDate.month - 1].tr,
                        trailingLabel: '${_calendarDate.year}',
                      ),
                    ),
                  ),
                  _buildNavButton(
                    context: context,
                    colors: appThemeColors,
                    isPrevious: false,
                    onTap: () => _changeMonth(1),
                  ),
                ],
              ),
              SizedBox(height: 16.h),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: AppTranslations.weekdayShortNames()
                    .map((day) => Text(day,
                    style: TextStyle(
                        color: appThemeColors.grey2,
                        fontWeight: FontWeight.bold,
                        fontFamily: AppConstants.font,
                        letterSpacing: -0.2)))
                    .toList(),
              ),
              SizedBox(height: 8.h),
              Obx(() {
                final entriesByDay = <int, List<JournalEntry>>{};
                for (final e in controller.journalEntries) {
                  if (e.createdAt.year == _calendarDate.year &&
                      e.createdAt.month == _calendarDate.month) {
                    entriesByDay.putIfAbsent(e.createdAt.day, () => []).add(e);
                  }
                }
                final totalCells = daysInMonth + weekdayOfFirstDay;
                final rowCount = (totalCells + 6) ~/ 7;
                final moodImagesSnapshot = controller.moodImages;

                return Column(
                  children: List.generate(rowCount, (row) {
                    return Row(
                      children: List.generate(7, (col) {
                        final index = row * 7 + col;
                        if (index < weekdayOfFirstDay || index >= totalCells) {
                          return const Expanded(
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: SizedBox.shrink(),
                            ),
                          );
                        }
                        final day = index - weekdayOfFirstDay + 1;
                        final currentDate = DateTime(
                          _calendarDate.year,
                          _calendarDate.month,
                          day,
                        );
                        final isToday = day == now.day &&
                            _calendarDate.month == now.month &&
                            _calendarDate.year == now.year;

                        final entriesForDay =
                            entriesByDay[day] ?? const <JournalEntry>[];
                        final hasJournalEntry = entriesForDay.isNotEmpty;

                        int? averageMood;
                        if (_selectedCalendarType == CalendarType.mood &&
                            hasJournalEntry) {
                          var sumMood = 0;
                          var moodCount = 0;
                          for (final e in entriesForDay) {
                            if (e.moodIndex != null) {
                              sumMood += e.moodIndex!;
                              moodCount++;
                            }
                          }
                          if (moodCount > 0) {
                            averageMood = (sumMood / moodCount).round();
                          }
                        }

                        final mediaPreview =
                            _selectedCalendarType == CalendarType.media &&
                                    hasJournalEntry
                                ? _buildMediaCell(entriesForDay)
                                : null;

                        return Expanded(
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: GestureDetector(
                              onTap: () => _showEntriesForDate(
                                  context, currentDate, controller),
                              child: Container(
                                margin: EdgeInsets.all(2.w),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8.r),
                                ),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    if (_selectedCalendarType ==
                                            CalendarType.standard &&
                                        hasJournalEntry)
                                      Container(
                                        decoration: BoxDecoration(
                                          color: appThemeColors.grey4,
                                          borderRadius:
                                              BorderRadius.circular(8.r),
                                        ),
                                      ),
                                    if (mediaPreview != null) mediaPreview,
                                    if (_selectedCalendarType ==
                                            CalendarType.mood &&
                                        averageMood != null)
                                      _buildMoodCell(
                                          averageMood, appThemeColors),
                                    Container(
                                      width: 32.w,
                                      height: 32.w,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: isToday &&
                                                _selectedCalendarType ==
                                                    CalendarType.standard
                                            ? appThemeColors.primary
                                                .withOpacity(0.8)
                                            : Colors.transparent,
                                        shape: BoxShape.circle,
                                        border: isToday &&
                                                _selectedCalendarType !=
                                                    CalendarType.standard
                                            ? Border.all(
                                                color: appThemeColors.primary,
                                                width: 2,
                                              )
                                            : null,
                                      ),
                                      child: Text(
                                        '$day',
                                        style: TextStyle(
                                          color: _selectedCalendarType !=
                                                      CalendarType.standard &&
                                                  hasJournalEntry
                                              ? Colors.white
                                              : (isToday &&
                                                      _selectedCalendarType ==
                                                          CalendarType.standard
                                                  ? appThemeColors.grey7
                                                  : appThemeColors.grey10),
                                          fontWeight: isToday
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                          fontFamily: AppConstants.font,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ),
                                    if (_selectedCalendarType ==
                                            CalendarType.mood &&
                                        averageMood != null)
                                      _buildMoodIconOverlay(
                                        averageMood,
                                        moodImagesSnapshot[averageMood],
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    );
                  }),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget? _buildMediaCell(List<JournalEntry> entries) {
    for (var entry in entries) {
      if (entry.galleryImages.isNotEmpty) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(8.r),
          child: Stack(
            fit: StackFit.expand,
            children: [
              MediaThumbnail(
                media: entry.galleryImages.first,
                maxDecodeSize: 120,
              ),
              ColoredBox(color: Colors.black.withValues(alpha: 0.34)),
            ],
          ),
        );
      }
      if (entry.cameraPhotos.isNotEmpty) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(8.r),
          child: Stack(
            fit: StackFit.expand,
            children: [
              MediaThumbnail(
                media: entry.cameraPhotos.first,
                maxDecodeSize: 120,
              ),
              ColoredBox(color: Colors.black.withValues(alpha: 0.34)),
            ],
          ),
        );
      }
    }
    return null;
  }

  Widget _buildMoodCell(int moodIndex, AppThemeColors colors) {
    final bgColor = MoodHelper.getAccentColor(moodIndex).withOpacity(0.6);

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8.r),
      ),
    );
  }

  Widget _buildMoodIconOverlay(int moodIndex, ui.Image? rasterizedImage) {
    return Positioned.fill(
      child: Padding(
        padding: EdgeInsets.all(4.w),
        child: Align(
          alignment: Alignment.topRight,
          child: rasterizedImage != null
              ? RawImage(
                  image: rasterizedImage,
                  width: 12.w,
                  height: 12.w,
                  filterQuality: ui.FilterQuality.medium,
                )
              : MoodHelper.buildMoodSvg(
                  moodIndex,
                  width: 12.w,
                  height: 12.w,
                ),
        ),
      ),
    );
  }
}

class EntriesForDateBottomSheet extends StatefulWidget {
  final DateTime date;
  final CalendarType calendarType;

  const EntriesForDateBottomSheet({
    super.key,
    required this.date,
    this.calendarType = CalendarType.standard,
  });

  @override
  State<EntriesForDateBottomSheet> createState() => _EntriesForDateBottomSheetState();
}

enum _ViewType { tiles, graph }

class _EntriesForDateBottomSheetState extends State<EntriesForDateBottomSheet> {
  _ViewType _selectedView = _ViewType.tiles;

  @override
  Widget build(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);
    final HomeController controller = Get.find();

    return Material(
      child: Scaffold(
        backgroundColor: appThemeColors.grey6,
        appBar: AppBar(
          backgroundColor: appThemeColors.grey6,
          elevation: 0,
          centerTitle: true,
          title: SegmentedPillPair(
            leadingLabel: AppTranslations.formatDate(widget.date, 'MMMM'),
            trailingLabel: AppTranslations.formatDate(widget.date, 'd'),
          ),
          leading: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Container(
              decoration: BoxDecoration(
                color: appThemeColors.grey5,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.close),
                iconSize: 24,
                color: appThemeColors.grey10,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
        body: Obx(() {
          final entriesToShow = controller.journalEntries.where((entry) {
            final isSameDay = entry.createdAt.month == widget.date.month &&
                entry.createdAt.day == widget.date.day;
            if (!isSameDay) return false;

            if (widget.calendarType == CalendarType.media) {
              return entry.galleryImages.isNotEmpty || entry.cameraPhotos.isNotEmpty;
            } else if (widget.calendarType == CalendarType.mood) {
              return entry.moodIndex != null;
            }
            return true;
          }).toList();

          if (entriesToShow.isEmpty) {
            return Center(
              child: Text(
                AppConstants.noEntriesForDate.tr,
                style: TextStyle(
                  color: appThemeColors.grey2,
                  fontSize: 16.sp,
                  fontFamily: AppConstants.font,
                  letterSpacing: -0.2,
                ),
              ),
            );
          }

          final hasMoods = entriesToShow.any((e) => e.moodIndex != null);
          final showTabs = hasMoods && widget.calendarType == CalendarType.mood;

          return Column(
            children: [
              if (showTabs)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
                  child: SizedBox(
                    width: double.infinity,
                    child: CupertinoSlidingSegmentedControl<_ViewType>(
                      backgroundColor: appThemeColors.grey5,
                      thumbColor: appThemeColors.grey7,
                      groupValue: _selectedView,
                      onValueChanged: (value) {
                        if (value != null) {
                          setState(() {
                            _selectedView = value;
                          });
                        }
                      },
                      children: {
                        _ViewType.tiles: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
                          child: Text(
                            AppConstants.tiles.tr,
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontFamily: AppConstants.font,
                              color: appThemeColors.grey10,
                            ),
                          ),
                        ),
                        _ViewType.graph: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
                          child: Text(
                            AppConstants.graph.tr,
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontFamily: AppConstants.font,
                              color: appThemeColors.grey10,
                            ),
                          ),
                        ),
                      },
                    ),
                  ),
                ),
              Expanded(
                child: _selectedView == _ViewType.tiles
                    ? _buildTilesView(entriesToShow, appThemeColors)
                    : _buildGraphView(entriesToShow, appThemeColors),
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _buildGraphView(List<JournalEntry> entries, AppThemeColors colors) {
    final groupedByYear = _groupEntriesByYear(entries);

    return ListView.builder(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
      itemCount: groupedByYear.length,
      itemBuilder: (context, index) {
        final year = groupedByYear.keys.elementAt(index);
        final entriesInYear = groupedByYear[year]!;

        final moods = entriesInYear.map((e) => e.moodIndex).whereType<int>().toList();
        final int? avgMoodIndex = moods.isNotEmpty
            ? (moods.reduce((a, b) => a + b) / moods.length).round()
            : null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: 24.h, top: index > 0 ? 32.h : 8.h),
              child: Text(
                year.toString(),
                style: TextStyle(
                  color: colors.grey1,
                  fontSize: 24.sp,
                  fontWeight: FontWeight.bold,
                  fontFamily: AppConstants.font,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            if (avgMoodIndex != null && widget.calendarType == CalendarType.mood) ...[
              Center(child: _buildCenteredMoodSummary(avgMoodIndex, AppConstants.averageForThisDay.tr, colors)),
              SizedBox(height: 32.h),
            ],
            Container(
              height: 220.h,
              width: double.infinity,
              padding: EdgeInsets.all(16.w),
              decoration: BoxDecoration(
                color: colors.grey7,
                borderRadius: BorderRadius.circular(20.r),
              ),
              child: MoodGraph(entries: entriesInYear),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCenteredMoodSummary(
      int moodIndex, String description, AppThemeColors colors) {
    final safeIdx = moodIndex.clamp(0, AppConstants.moods.length - 1);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBloubMood(
          moodProgress: safeIdx.toDouble(),
          size: 88.w,
          animate: false,
        ),
        SizedBox(height: 12.h),
        Text(
          "${AppConstants.mostly.tr} ${(AppConstants.moods[safeIdx]['label'] ?? '').tr}",
          style: TextStyle(
            color: colors.grey10,
            fontSize: 20.sp,
            fontWeight: FontWeight.bold,
            fontFamily: AppConstants.font,
            letterSpacing: -0.5,
          ),
        ),
        SizedBox(height: 4.h),
        Text(
          description,
          style: TextStyle(
            color: colors.grey2,
            fontSize: 14.sp,
            fontFamily: AppConstants.font,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildTilesView(List<JournalEntry> entriesToShow, AppThemeColors appThemeColors) {
    final groupedByYear = _groupEntriesByYear(entriesToShow);

    return ListView.builder(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
      itemCount: groupedByYear.length,
      itemBuilder: (context, index) {
        final year = groupedByYear.keys.elementAt(index);
        final entriesInYear = groupedByYear[year]!;

        var moodSum = 0;
        var moodCount = 0;
        for (final e in entriesInYear) {
          if (e.moodIndex != null) {
            moodSum += e.moodIndex!;
            moodCount++;
          }
        }
        final int? avgMoodIndex =
            moodCount > 0 ? (moodSum / moodCount).round() : null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(
                  bottom: 24.h, top: index > 0 ? 32.h : 8.h),
              child: Text(
                year.toString(),
                style: TextStyle(
                  color: appThemeColors.grey1,
                  fontSize: 24.sp,
                  fontWeight: FontWeight.bold,
                  fontFamily: AppConstants.font,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            if (avgMoodIndex != null && widget.calendarType == CalendarType.mood) ...[
              Center(child: _buildCenteredMoodSummary(avgMoodIndex, AppConstants.averageForThisDay.tr, appThemeColors)),
              SizedBox(height: 32.h),
            ],
            ...entriesInYear.map((entry) {
              return Padding(
                padding: EdgeInsets.only(bottom: 16.h),
                child: JournalTile(
                  reflectionBackground: appThemeColors.grey3,
                  backgroundColor: appThemeColors.grey5,
                  dividerColor: appThemeColors.grey3,
                  footerTextColor: appThemeColors.grey2,
                  entry: entry,
                  onTap: () => _onEntryTap(context, entry),
                ),
              );
            }),
          ],
        );
      },
    );
  }

  SplayTreeMap<int, List<JournalEntry>> _groupEntriesByYear(List<JournalEntry> entries) {
    final grouped = SplayTreeMap<int, List<JournalEntry>>.from({}, (a, b) => b.compareTo(a));
    for (final entry in entries) {
      final year = entry.createdAt.year;
      if (!grouped.containsKey(year)) {
        grouped[year] = [];
      }
      grouped[year]!.add(entry);
    }
    grouped.forEach((_, list) => list.sort((a, b) => a.createdAt.compareTo(b.createdAt)));
    return grouped;
  }

  void _onEntryTap(BuildContext context, JournalEntry entry) {
    Navigator.of(context).pop();
    showCupertinoModalBottomSheet(
      context: Get.context!,
      expand: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return SafeArea(
          bottom: false,
          child: ReadJournalBottomSheet(entry: entry),
        );
      },
    );
  }
}

class MoodGraph extends StatefulWidget {
  final List<JournalEntry> entries;

  const MoodGraph({super.key, required this.entries});

  @override
  State<MoodGraph> createState() => _MoodGraphState();
}

class _MoodGraphState extends State<MoodGraph> {
  int? _touchedIndex;
  OverlayEntry? _overlayEntry;
  final LayerLink _layerLink = LayerLink();
  late List<({int timeInMinutes, int moodIndex})> _processedData;

  @override
  void initState() {
    super.initState();
    _recomputeProcessedData();
  }

  @override
  void didUpdateWidget(covariant MoodGraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entries, widget.entries)) {
      _recomputeProcessedData();
    }
  }

  void _recomputeProcessedData() {
    if (widget.entries.isEmpty) {
      _processedData = const [];
      return;
    }
    final Map<int, List<int>> rawPoints = {};
    for (final entry in widget.entries) {
      if (entry.moodIndex == null) continue;
      final timeInMinutes = entry.createdAt.hour * 60 + entry.createdAt.minute;
      rawPoints.putIfAbsent(timeInMinutes, () => []).add(entry.moodIndex!);
    }
    final sortedTimes = rawPoints.keys.toList()..sort();
    _processedData = [
      for (final time in sortedTimes)
        (
          timeInMinutes: time,
          moodIndex:
              (rawPoints[time]!.reduce((a, b) => a + b) / rawPoints[time]!.length)
                  .round(),
        ),
    ];
  }

  @override
  void dispose() {
    _removeTooltip();
    super.dispose();
  }

  void _removeTooltip() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  @override
  Widget build(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);
    final processedData = _processedData;

    if (processedData.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return CompositedTransformTarget(
                link: _layerLink,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollUpdateNotification) {
                      _removeTooltip();
                    }
                    return false;
                  },
                  child: GestureDetector(
                    onTapDown: (details) => _handleTouch(details.localPosition, constraints.maxWidth, constraints.maxHeight, processedData, appThemeColors),
                    onPanUpdate: (details) => _handleTouch(details.localPosition, constraints.maxWidth, constraints.maxHeight, processedData, appThemeColors),
                    onPanEnd: (_) => _handleTouchEnd(),
                    onTapUp: (_) => _handleTouchEnd(),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size(constraints.maxWidth, constraints.maxHeight),
                        painter: _MoodGraphPainter(
                          data: processedData,
                          colors: appThemeColors,
                          touchedIndex: _touchedIndex,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(height: 12.h),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _timeLabel(AppTranslations.formatJm(DateTime(2024, 1, 1, 0, 0)), appThemeColors),
            _timeLabel(AppTranslations.formatJm(DateTime(2024, 1, 1, 6, 0)), appThemeColors),
            _timeLabel(AppTranslations.formatJm(DateTime(2024, 1, 1, 12, 0)), appThemeColors),
            _timeLabel(AppTranslations.formatJm(DateTime(2024, 1, 1, 18, 0)), appThemeColors),
            _timeLabel(AppTranslations.formatJm(DateTime(2024, 1, 1, 23, 59)), appThemeColors),
          ],
        ),
      ],
    );
  }

  void _handleTouch(Offset localPosition, double width, double height, List<({int timeInMinutes, int moodIndex})> data, AppThemeColors colors) {
    double minDistance = double.infinity;
    int closestIndex = -1;

    for (int i = 0; i < data.length; i++) {
      final x = (data[i].timeInMinutes / 1440.0) * width;
      final distance = (x - localPosition.dx).abs();
      if (distance < minDistance && distance < 30) { // Threshold for easier tapping
        minDistance = distance;
        closestIndex = i;
      }
    }

    if (closestIndex != -1 && closestIndex != _touchedIndex) {
      setState(() {
        _touchedIndex = closestIndex;
      });
      _showTooltip(closestIndex, data, width, height, colors);
    }
  }

  void _handleTouchEnd() {
    setState(() {
      _touchedIndex = null;
    });
    _removeTooltip();
  }

  void _showTooltip(int index, List<({int timeInMinutes, int moodIndex})> data, double width, double height, AppThemeColors colors) {
    _removeTooltip();
    if (index < 0 || index >= data.length) return;

    final item = data[index];
    final x = (item.timeInMinutes / 1440.0) * width;
    final y = height - (item.moodIndex / 6.0 * height);

    final RenderBox? renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return;

    final Offset globalTargetOffset = renderBox.localToGlobal(Offset.zero);
    final double screenWidth = MediaQuery.of(context).size.width;

    // Calculate clamped offset for the follower
    // Tooltip width is 120, so we center it by subtracting 60
    final double tooltipWidth = 120.w;
    final double localX = x - (tooltipWidth / 2);
    final double globalX = globalTargetOffset.dx + localX;
    
    final double clampedGlobalX = globalX.clamp(16.w, screenWidth - tooltipWidth - 16.w);
    final double followerOffsetX = clampedGlobalX - globalTargetOffset.dx;

    // Calculate arrow position relative to the tooltip box
    // x is the coordinate of the dot relative to the graph
    // followerOffsetX is the coordinate of the left edge of the tooltip relative to the graph
    // We clamp it slightly more to ensure it doesn't go outside the pill's curve
    final double arrowRelativeX = (x - followerOffsetX).clamp(16.w, tooltipWidth - 16.w);

    final hour = item.timeInMinutes ~/ 60;
    final minute = item.timeInMinutes % 60;
    final timeStr = AppTranslations.formatJm(DateTime(2024, 1, 1, hour, minute));
    final moodLabel = AppConstants.moods[item.moodIndex.clamp(0, 6)]['label']?.tr;

    final accentColor = MoodHelper.getAccentColor(item.moodIndex);

    _overlayEntry = OverlayEntry(
      builder: (context) => Stack(
        children: [
          CompositedTransformFollower(
            link: _layerLink,
            showWhenUnlinked: false,
            offset: Offset(followerOffsetX, y - 68.h),
            child: Material(
              color: Colors.transparent,
              child: SizedBox(
                width: tooltipWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
                      decoration: BoxDecoration(
                        color: accentColor,
                        borderRadius: BorderRadius.circular(24.r), // Pill shape
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.15),
                            blurRadius: 8,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            timeStr,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 11.sp,
                              fontFamily: AppConstants.font,
                            ),
                          ),
                          Text(
                            moodLabel!,
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.9),
                              fontSize: 10.sp,
                              fontFamily: AppConstants.font,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Padding(
                        padding: EdgeInsets.only(left: arrowRelativeX - 6.w),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: CustomPaint(
                            size: Size(12.w, 6.h),
                            painter: _TooltipArrowPainter(color: accentColor),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    Overlay.of(context).insert(_overlayEntry!);
  }

  Widget _timeLabel(String text, AppThemeColors colors) => Text(
    text,
    style: TextStyle(
      color: colors.grey2,
      fontSize: 9.sp,
      fontFamily: AppConstants.font,
      fontWeight: FontWeight.w600,
    ),
  );
}

class _TooltipArrowPainter extends CustomPainter {
  final Color color;

  _TooltipArrowPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final path = Path();
    path.moveTo(0, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width / 2, size.height);
    path.close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MoodGraphPainter extends CustomPainter {
  final List<({int timeInMinutes, int moodIndex})> data;
  final AppThemeColors colors;
  final int? touchedIndex;

  _MoodGraphPainter({
    required this.data,
    required this.colors,
    this.touchedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    // 1. Grid lines
    final gridPaint = Paint()
      ..color = colors.grey3.withOpacity(0.2)
      ..strokeWidth = 1.0;

    for (int i = 0; i <= 6; i++) {
      final y = size.height - (i / 6.0 * size.height);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // 2. Map data to offsets
    final List<Offset> points = data.map((d) {
      final x = (d.timeInMinutes / 1440.0) * size.width;
      final y = size.height - (d.moodIndex / 6.0 * size.height);
      return Offset(x, y);
    }).toList();

    if (points.length < 2) {
      _drawPoints(canvas, points);
      return;
    }

    // 3. Monotone Cubic Spline (PCHIP)
    final path = Path();
    path.moveTo(points.first.dx, points.first.dy);

    final List<double> h = [];
    final List<double> m = [];
    for (int i = 0; i < points.length - 1; i++) {
      final dx = points[i + 1].dx - points[i].dx;
      final dy = points[i + 1].dy - points[i].dy;
      h.add(dx);
      m.add(dy / dx);
    }

    final List<double> d = List.filled(points.length, 0.0);
    for (int i = 0; i < points.length; i++) {
      if (points.length == 2) {
        d[i] = m[0];
      } else if (i == 0) {
        final d0 = ((2 * h[0] + h[1]) * m[0] - h[0] * m[1]) / (h[0] + h[1]);
        d[i] = (d0 * m[0] <= 0) ? 0 : d0;
        if (m[0] * m[1] <= 0 && d[i].abs() > (3 * m[0]).abs()) d[i] = 3 * m[0];
      } else if (i == points.length - 1) {
        final n = points.length - 1;
        final dn = ((2 * h[n - 1] + h[n - 2]) * m[n - 1] - h[n - 1] * m[n - 2]) / (h[n - 1] + h[n - 2]);
        d[i] = (dn * m[n - 1] <= 0) ? 0 : dn;
        if (m[n - 1] * m[n - 2] <= 0 && d[i].abs() > (3 * m[n - 1]).abs()) d[i] = 3 * m[n - 1];
      } else {
        final m0 = m[i - 1];
        final m1 = m[i];
        if (m0 * m1 <= 0) {
          d[i] = 0;
        } else {
          final h0 = h[i - 1];
          final h1 = h[i];
          final w1 = 2 * h1 + h0;
          final w2 = h1 + 2 * h0;
          d[i] = (w1 + w2) / (w1 / m0 + w2 / m1);
        }
      }
    }

    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final dx = p1.dx - p0.dx;

      final cp1 = Offset(p0.dx + dx / 3.0, p0.dy + (d[i] * dx) / 3.0);
      final cp2 = Offset(p1.dx - dx / 3.0, p1.dy - (d[i + 1] * dx) / 3.0);

      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p1.dx, p1.dy);
    }

    // 4. Fill Gradient
    final fillPath = Path.from(path);
    fillPath.lineTo(points.last.dx, size.height);
    fillPath.lineTo(points.first.dx, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, size.height * 0.4),
        Offset(0, size.height),
        [
          colors.primary.withOpacity(0.12),
          colors.primary.withOpacity(0.0),
        ],
      )
      ..style = PaintingStyle.fill;
    canvas.drawPath(fillPath, fillPaint);

    // 5. Crisp soft halo without expensive blur filter during scrubbing
    canvas.drawPath(
      path,
      Paint()
        ..color = colors.primary.withValues(alpha: 0.14)
        ..strokeWidth = 6.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    // 6. Main Line
    final linePaint = Paint()
      ..color = colors.primary
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, linePaint);

    // 7. Draw dots
    _drawPoints(canvas, points);
  }

  void _drawPoints(Canvas canvas, List<Offset> points) {
    final borderPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = colors.grey7;
    final dotPaint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < points.length; i++) {
      final moodIndex = data[i].moodIndex.clamp(0, 6);
      final accentColor = MoodHelper.getAccentColor(moodIndex);

      final isTouched = i == touchedIndex;
      final radius = isTouched ? 6.r : 4.r;

      // Border
      canvas.drawCircle(points[i], radius + 1.5.r, borderPaint);
      // Inner dot
      canvas.drawCircle(points[i], radius, dotPaint..color = accentColor);
    }
  }

  @override
  bool shouldRepaint(covariant _MoodGraphPainter oldDelegate) {
    return oldDelegate.touchedIndex != touchedIndex || oldDelegate.data != data;
  }
}
