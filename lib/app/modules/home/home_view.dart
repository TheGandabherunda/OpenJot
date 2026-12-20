import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:open_jot/app/modules/bookmarks/bookmarks_view.dart';
import 'package:open_jot/app/modules/drafts/drafts_view.dart';
import 'package:open_jot/app/modules/insights/insights_bottomsheet.dart';
import 'package:open_jot/app/modules/open_reflect/open_reflect_sheet.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_hold_ring.dart';
import 'package:open_jot/app/modules/read_journal/read_journal_bottom_sheet.dart';
import 'package:open_jot/app/modules/search/search_view.dart';
import 'package:open_jot/app/modules/settings/settings_bottomsheet.dart';
import 'package:open_jot/app/modules/write_journal/quick_entry_bottom_sheet.dart';
import 'package:open_jot/app/modules/write_journal/write_journal_bottom_sheet.dart';

import '../../core/constants.dart';
import '../../core/open_reflect_strings.dart';
import '../../core/services/shared_services.dart';
import '../../core/theme.dart';
import '../../core/translations/app_translations.dart';
import '../../core/widgets/app_alert_dialog.dart';
import '../../core/widgets/custom_icon_button.dart';
import '../../core/widgets/journal_tile.dart';
import '../../core/widgets/progressive_edge_blur.dart';
import '../reflection/reflection_bottom_sheet.dart';
import '../../utils/custom_toast.dart';
import 'home_controller.dart';

class HomeView extends GetView<HomeController> {
  const HomeView({super.key});

  @override
  Widget build(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);
    final Brightness brightness = Theme.of(context).brightness;

    final SystemUiOverlayStyle systemUiOverlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarBrightness:
          brightness == Brightness.dark ? Brightness.dark : Brightness.light,
      statusBarIconBrightness:
          brightness == Brightness.dark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          brightness == Brightness.dark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemUiOverlayStyle,
      child: CupertinoScaffold(
        body: Scaffold(
          backgroundColor: appThemeColors.grey7,
          resizeToAvoidBottomInset: false,
          body: _HomeScreenStack(controller: controller),
        ),
      ),
    );
  }
}




class _HomeScreenStack extends StatefulWidget {
  final HomeController controller;

  const _HomeScreenStack({required this.controller});

  @override
  State<_HomeScreenStack> createState() => _HomeScreenStackState();
}

class _HomeScreenStackState extends State<_HomeScreenStack>
    with TickerProviderStateMixin {
  // Fade top edge tint out completely by 62% of topBlurHeight (above the blur
  // layer) so dark/light backing stays concentrated behind the status bar and
  // header instead of darkening down to the bottom of the blur container.
  static const double _topTintFraction = 0.62;
  static const List<double> _topTintStops = [
    0.0,
    0.12 / _topTintFraction,
    0.26 / _topTintFraction,
    0.38 / _topTintFraction,
    0.48 / _topTintFraction,
    0.56 / _topTintFraction,
    1.0,
  ];

  final _shareService = ShareService();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listKey = GlobalKey();
  final GlobalKey _menuKey = GlobalKey();

  late final ValueNotifier<double> _appBarOffsetNotifier;
  late final ValueNotifier<bool> _isScrolledNotifier;
  late final ValueNotifier<bool> _isScrubbing;
  late final ValueNotifier<double> _scrollProgress;
  late final ValueNotifier<bool> _canScroll;
  late final ValueNotifier<DateTime?> _scrubDate;
  final ValueNotifier<bool> _isMenuOpen = ValueNotifier<bool>(false);
  late final AnimationController _scrubFadeController;
  late final AnimationController _scrollFadeController;

  Timer? _scrollFadeTimer;
  double _startProgress = 0.0;
  double _startPointerY = 0.0;
  double _lastScrollOffset = 0.0;
  double _lastMaxScroll = 0.0;
  bool _dateUpdateScheduled = false;

  @override
  void initState() {
    super.initState();
    _shareService.startListening();
    _shareService.onShareReceived = ({
      String? text,
      List<String>? photos,
      List<String>? videos,
      List<String>? audios,
    }) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _handleShare(
            text: text,
            photos: photos,
            videos: videos,
            audios: audios,
          );
        }
      });
    };

    _appBarOffsetNotifier = ValueNotifier<double>(0.0);
    _isScrolledNotifier = ValueNotifier<bool>(false);
    _isScrubbing = ValueNotifier<bool>(false);
    _scrollProgress = ValueNotifier<double>(0.0);
    _canScroll = ValueNotifier<bool>(false);

    final initialEntries = widget.controller.journalEntries;
    _scrubDate = ValueNotifier<DateTime?>(
      initialEntries.isNotEmpty ? initialEntries.first.createdAt : null,
    );

    _scrubFadeController = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    _scrollFadeController = AnimationController(
      duration: const Duration(milliseconds: 120),
      reverseDuration: const Duration(milliseconds: 280),
      vsync: this,
      value: 0.0,
    );

    _scrollController.addListener(_onScroll);
  }

  void _showScrollIndicator() {
    if (_scrollFadeController.status != AnimationStatus.forward &&
        _scrollFadeController.value < 1.0) {
      _scrollFadeController.forward();
    }
    _startFadeTimer();
  }

  /// Computes continuous, monotonic progress in `[0.0, 1.0]` so lazy sliver
  /// `maxScrollExtent` re-estimations during scroll never cause backward jerks.
  double _computeSmoothProgress(double offset, double maxScroll) {
    if (maxScroll <= 0.0 || offset <= 0.0) return 0.0;
    if (offset >= maxScroll) return 1.0;
    if (_lastMaxScroll <= 0.0) {
      return (offset / maxScroll).clamp(0.0, 1.0);
    }

    final double prev = _scrollProgress.value;
    if (offset > _lastScrollOffset) {
      final double denom = maxScroll - _lastScrollOffset;
      if (denom <= 1.0) return 1.0;
      final double delta = offset - _lastScrollOffset;
      return (prev + (delta / denom) * (1.0 - prev)).clamp(prev, 1.0);
    }
    if (offset < _lastScrollOffset) {
      if (_lastScrollOffset <= 1.0) return 0.0;
      final double delta = _lastScrollOffset - offset;
      return (prev - (delta / _lastScrollOffset) * prev).clamp(0.0, prev);
    }
    return prev;
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;

    final double offset = _scrollController.offset;
    final double maxScroll = _scrollController.position.maxScrollExtent;
    final bool hasScrollSpace = maxScroll > 0.5;
    if (_canScroll.value != hasScrollSpace) {
      _canScroll.value = hasScrollSpace;
    }

    final double nextBarOffset = hasScrollSpace ? offset.clamp(0.0, 76.h) : 0.0;
    if (_appBarOffsetNotifier.value != nextBarOffset) {
      _appBarOffsetNotifier.value = nextBarOffset;
    }
    final bool isScrolled = hasScrollSpace && offset > 2.0;
    if (_isScrolledNotifier.value != isScrolled) {
      _isScrolledNotifier.value = isScrolled;
    }

    if (!_isScrubbing.value) {
      _scrollProgress.value =
          hasScrollSpace ? _computeSmoothProgress(offset, maxScroll) : 0.0;
      _lastScrollOffset =
          hasScrollSpace ? offset.clamp(0.0, maxScroll) : 0.0;
      _lastMaxScroll = maxScroll;

      _showScrollIndicator();
      _scheduleDateUpdate();
    }
  }

  void _scheduleDateUpdate() {
    if (_dateUpdateScheduled) return;
    _dateUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _dateUpdateScheduled = false;
      if (mounted) {
        _updateDateFromVisibleTiles();
      }
    });
  }

  ({double trackTop, double trackHeight}) _scrollTrackMetrics(
    BuildContext context,
  ) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final padding = MediaQuery.paddingOf(context);
    final topInset = padding.top;
    final bottomInset = padding.bottom;
    final statsHeight = widget.controller.hideHomeStats.value ? 0.0 : 48.h;
    final trackTop = 124.h + topInset + statsHeight + 28.h;
    final bottomBound = 116.h + bottomInset;
    final trackHeight =
        (screenHeight - trackTop - bottomBound).clamp(80.0, 3000.0);
    return (
      trackTop: trackTop,
      trackHeight: trackHeight,
    );
  }

  void _updateDateFromVisibleTiles() {
    final entries = widget.controller.journalEntries;
    if (entries.isEmpty) return;

    final renderSliver = _listKey.currentContext?.findRenderObject()
        as RenderSliverMultiBoxAdaptor?;
    if (renderSliver == null || renderSliver.firstChild == null) return;

    final (:trackTop, :trackHeight) = _scrollTrackMetrics(context);
    final pillY =
        trackTop + (_scrollProgress.value * (trackHeight - 8.h)) + 4.h;

    RenderBox? child = renderSliver.firstChild;
    RenderBox? matchingChild;

    while (child != null) {
      final offset = child.localToGlobal(Offset.zero);
      final top = offset.dy;
      final bottom = top + child.size.height;

      if (pillY >= top && pillY < bottom) {
        matchingChild = child;
        break;
      }
      if (pillY < top && matchingChild == null) {
        matchingChild = child;
        break;
      }
      matchingChild = child;
      child = renderSliver.childAfter(child);
    }

    if (matchingChild != null) {
      final int idx = renderSliver.indexOf(matchingChild);
      if (idx >= 0 && idx < entries.length) {
        final dt = entries[idx].createdAt;
        if (_scrubDate.value != dt) {
          _scrubDate.value = dt;
        }
      }
    }
  }

  @override
  void dispose() {
    _shareService.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollFadeTimer?.cancel();
    _appBarOffsetNotifier.dispose();
    _isScrolledNotifier.dispose();
    _isScrubbing.dispose();
    _scrollProgress.dispose();
    _canScroll.dispose();
    _scrubDate.dispose();
    _isMenuOpen.dispose();
    _scrubFadeController.dispose();
    _scrollFadeController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleShare({
    String? text,
    List<String>? photos,
    List<String>? videos,
    List<String>? audios,
  }) {
    if (!mounted) return;
    showCupertinoModalBottomSheet(
      context: context,
      expand: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) => SafeArea(
        bottom: false,
        child: WriteJournalBottomSheet(
          initialText: text,
          sharedImagePaths: photos,
          sharedVideoPaths: videos,
          sharedAudioPaths: audios,
        ),
      ),
    );
  }

  Widget _buildPopupMenuRow({
    required String label,
    required IconData icon,
    required AppThemeColors colors,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.grey10,
              fontFamily: AppConstants.font,
              letterSpacing: -0.2,
            ),
          ),
        ),
        SizedBox(width: 8.w),
        Icon(icon, color: colors.grey10),
      ],
    );
  }

  void _showPopupMenu(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);
    final RenderBox renderBox =
        _menuKey.currentContext!.findRenderObject() as RenderBox;
    final position = renderBox.localToGlobal(Offset.zero);

    final double menuTop = position.dy + renderBox.size.height + 12.h;

    _isMenuOpen.value = true;

    showMenu<String>(
      context: context,
      color: appThemeColors.grey5,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16.r),
      ),
      position: RelativeRect.fromRect(
        Rect.fromLTWH(
          position.dx,
          menuTop,
          renderBox.size.width,
          renderBox.size.height,
        ),
        Offset.zero & MediaQuery.of(context).size,
      ),
      items: [
        TappablePopupMenuEntry(
          onTap: (itemContext) => _showSortSubmenu(context, itemContext, menuTop),
          child: Obx(
            () => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Directionality.of(context) == TextDirection.rtl
                            ? Icons.keyboard_arrow_right_rounded
                            : Icons.keyboard_arrow_left_rounded,
                        color: appThemeColors.grey10,
                      ),
                      SizedBox(width: 8.w),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              AppConstants.sortBy.tr,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: appThemeColors.grey10,
                                fontFamily: AppConstants.font,
                                letterSpacing: -0.2,
                              ),
                            ),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: 110.w),
                              child: Text(
                                widget.controller.currentSortTypeDisplayName,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  color: appThemeColors.grey2,
                                  fontFamily: AppConstants.font,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                Icon(Icons.sort, color: appThemeColors.grey10),
              ],
            ),
          ),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'bookmarks',
          child: _buildPopupMenuRow(
            label: AppConstants.bookmark.tr,
            icon: Icons.bookmark_outline_rounded,
            colors: appThemeColors,
          ),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'drafts',
          child: _buildPopupMenuRow(
            label: AppConstants.drafts.tr,
            icon: Icons.edit_document,
            colors: appThemeColors,
          ),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'insights',
          child: _buildPopupMenuRow(
            label: AppConstants.insights.tr,
            icon: Icons.insights_outlined,
            colors: appThemeColors,
          ),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'reflections',
          child: _buildPopupMenuRow(
            label: AppConstants.reflections.tr,
            icon: Icons.self_improvement_rounded,
            colors: appThemeColors,
          ),
        ),
        if (widget.controller.openReflectEnabled.value) ...[
          PopupMenuDivider(height: 1, color: appThemeColors.grey6),
          PopupMenuItem(
            value: 'open_reflect',
            child: _buildPopupMenuRow(
              label: ReflectStrings.openReflect,
              icon: Icons.assistant_outlined,
              colors: appThemeColors,
            ),
          ),
        ],
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'settings',
          child: _buildPopupMenuRow(
            label: AppConstants.settings.tr,
            icon: Icons.settings_outlined,
            colors: appThemeColors,
          ),
        ),
      ],
    ).then((value) {
      if (value == 'bookmarks') {
        Get.to(() => const BookmarksView());
      } else if (value == 'drafts') {
        Get.to(() => const DraftsView());
      } else if (value == 'insights') {
        _handleInsights();
      } else if (value == 'reflections') {
        _handleReflections();
      } else if (value == 'open_reflect') {
        if (mounted) showOpenReflectSheet(this.context);
      } else if (value == 'settings') {
        _handleSettings();
      }
    }).whenComplete(() {
      if (mounted) {
        _isMenuOpen.value = false;
      }
    });
  }

  void _showSortSubmenu(
    BuildContext context,
    BuildContext itemContext,
    double menuTop,
  ) {
    final appThemeColors = AppTheme.colorsOf(context);
    final screenSize = MediaQuery.of(context).size;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final itemBox = itemContext.findRenderObject() as RenderBox?;
    if (itemBox == null) return;
    final itemTopLeft = itemBox.localToGlobal(Offset.zero);
    final double mainMenuLeft = itemTopLeft.dx;
    final double mainMenuRight = itemTopLeft.dx + itemBox.size.width;
    final double sortTop = menuTop;

    final double gap = 3.w;
    final double maxSubmenuWidth;
    final RelativeRect subMenuPosition;

    if (isRtl) {
      // RTL: open to the right of the already-open dropdown.
      final double targetLeft =
          (mainMenuRight + gap).clamp(16.w, screenSize.width - 90.w);
      maxSubmenuWidth =
          (screenSize.width - targetLeft - 20.w).clamp(96.w, 175.w);
      subMenuPosition = RelativeRect.fromLTRB(
        targetLeft,
        sortTop,
        targetLeft + 100.0, // left < right forces grow-right from targetLeft
        screenSize.height - sortTop,
      );
    } else {
      // Normal LTR: open to the left of the already-open dropdown.
      final double targetRight =
          (mainMenuLeft - gap).clamp(90.w, screenSize.width - 16.w);
      maxSubmenuWidth = (targetRight - 20.w).clamp(96.w, 175.w);
      final double distFromRight = screenSize.width - targetRight;
      subMenuPosition = RelativeRect.fromLTRB(
        distFromRight + 100.0, // left > right forces grow-left from targetRight
        sortTop,
        distFromRight,
        screenSize.height - sortTop,
      );
    }

    Widget sortLabel(String text) => ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxSubmenuWidth),
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: appThemeColors.grey10,
              fontFamily: AppConstants.font,
              letterSpacing: -0.2,
            ),
          ),
        );

    showMenu<String>(
      context: context,
      color: appThemeColors.grey5,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16.r),
      ),
      position: subMenuPosition,
      items: [
        PopupMenuItem(
          value: 'time',
          child: sortLabel(AppConstants.entryTime.tr),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'bookmark',
          child: sortLabel(AppConstants.bookmarkFirst.tr),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'reflection',
          child: sortLabel(AppConstants.reflectionFirst.tr),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'media',
          child: sortLabel(AppConstants.withMediaFirst.tr),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'text',
          child: sortLabel(AppConstants.textOnlyFirst.tr),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'location',
          child: sortLabel(AppConstants.withLocationFirst.tr),
        ),
        PopupMenuDivider(height: 1, color: appThemeColors.grey6),
        PopupMenuItem(
          value: 'mood',
          child: sortLabel(AppConstants.withMoodFirst.tr),
        ),
      ],
    ).then((sortValue) {
      if (sortValue != null) {
        Navigator.of(context).pop();
        widget.controller.sortEntries(sortValue);
      }
    });
  }

  void _handleInsights() {
    showCupertinoModalBottomSheet(
      context: context,
      expand: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) => const SafeArea(
        bottom: false,
        child: InsightsBottomSheet(),
      ),
    );
  }

  void _handleReflections() {
    showCupertinoModalBottomSheet(
      context: context,
      expand: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) => const SafeArea(
        bottom: false,
        child: ReflectionBottomSheet(),
      ),
    );
  }

  void _handleSettings() {
    showCupertinoModalBottomSheet(
      context: context,
      expand: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) => const SafeArea(
        bottom: false,
        child: SettingsBottomSheet(),
      ),
    );
  }

  void _startFadeTimer() {
    _scrollFadeTimer?.cancel();
    _scrollFadeTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && !_isScrubbing.value) {
        _scrollFadeController.reverse();
      }
    });
  }

  void _onScrubStart(double globalY) {
    final bool hasScrollSpace = _scrollController.hasClients &&
        _scrollController.position.maxScrollExtent > 0.5;
    _canScroll.value = hasScrollSpace;

    if (!hasScrollSpace) {
      // No scrollable overflow: do not scrub or move the pill, just show date.
      _scrollProgress.value = 0.0;
      _updateDateFromVisibleTiles();
      _showScrollIndicator();
      return;
    }

    _startProgress = _scrollProgress.value;
    _startPointerY = globalY;

    _isScrubbing.value = true;
    _scrubFadeController.forward();
    _scrollFadeTimer?.cancel();
    _scrollFadeController.value = 1.0;
    HapticFeedback.selectionClick();
  }

  void _onScrubUpdate(double globalY, double trackHeight) {
    if (!_isScrubbing.value || !_canScroll.value) return;

    final double circleSize = 42.w;
    final double effectiveTrackHeight =
        (trackHeight - circleSize).clamp(1.0, 3000.0);

    final double deltaY = globalY - _startPointerY;
    final double progress =
        (_startProgress + (deltaY / effectiveTrackHeight)).clamp(0.0, 1.0);
    _scrollProgress.value = progress;

    _applyScrollProgress(progress);
  }

  void _onScrubEnd() {
    _isScrubbing.value = false;
    _scrubFadeController.reverse();
    _startFadeTimer();
    _scheduleDateUpdate();
  }

  void _applyScrollProgress(double progress) {
    if (!_scrollController.hasClients) return;
    final double maxScroll = _scrollController.position.maxScrollExtent;
    if (maxScroll <= 0) return;

    final double clampedProgress = progress.clamp(0.0, 1.0);
    final double targetOffset = clampedProgress * maxScroll;
    _lastScrollOffset = targetOffset;
    _lastMaxScroll = maxScroll;
    _scrollController.jumpTo(targetOffset);

    final entries = widget.controller.journalEntries;
    if (entries.isNotEmpty) {
      final int targetIndex = (clampedProgress * (entries.length - 1))
          .round()
          .clamp(0, entries.length - 1);
      final dt = entries[targetIndex].createdAt;
      if (_scrubDate.value != dt) {
        _scrubDate.value = dt;
        HapticFeedback.selectionClick();
      }
    }
  }

  Widget _buildStatItem(String label, String value, IconData icon) {
    final appThemeColors = AppTheme.colorsOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: appThemeColors.grey2,
              size: 24.sp,
            ),
            SizedBox(width: 8.w),
            Text(
              value,
              style: TextStyle(
                fontFamily: AppConstants.font,
                fontWeight: FontWeight.bold,
                fontSize: 20.sp,
                color: appThemeColors.grey10,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
        SizedBox(height: 4.h),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppConstants.font,
            fontWeight: FontWeight.w500,
            fontSize: 12.sp,
            color: appThemeColors.grey2,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);
    final padding = MediaQuery.paddingOf(context);
    final double topInset = padding.top;
    final double bottomInset = padding.bottom;
    final double topBlurHeight = 96.h + topInset;
    final double bottomBlurHeight = 112.h + bottomInset;

    return Stack(
      children: [
        RepaintBoundary(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (!_isScrubbing.value) {
                if (notification is ScrollStartNotification ||
                    notification is UserScrollNotification) {
                  _showScrollIndicator();
                }
              }
              return false;
            },
            child: CustomScrollView(
              controller: _scrollController,
              cacheExtent: 600.0,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
              SliverAppBar(
                systemOverlayStyle: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarBrightness:
                      Theme.of(context).brightness == Brightness.dark
                          ? Brightness.dark
                          : Brightness.light,
                  statusBarIconBrightness:
                      Theme.of(context).brightness == Brightness.dark
                          ? Brightness.light
                          : Brightness.dark,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarIconBrightness:
                      Theme.of(context).brightness == Brightness.dark
                          ? Brightness.light
                          : Brightness.dark,
                  systemNavigationBarDividerColor: Colors.transparent,
                  systemStatusBarContrastEnforced: false,
                  systemNavigationBarContrastEnforced: false,
                ),
                forceMaterialTransparency: true,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                // SliverAppBar (primary: true) already adds topInset internally.
                expandedHeight: 124.h,
                toolbarHeight: 48.h,
                floating: false,
                pinned: true,
              ),
              Obx(() {
                if (widget.controller.hideHomeStats.value) {
                  return const SliverToBoxAdapter(child: SizedBox.shrink());
                }
                return SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: _buildStatItem(
                            AppConstants.entriesThisYear.tr,
                            widget.controller.totalEntriesThisYear.toString(),
                            Icons.web_stories,
                          ),
                        ),
                        Container(
                          width: 1.w,
                          height: 44.h,
                          color: appThemeColors.grey5,
                        ),
                        Expanded(
                          child: _buildStatItem(
                            AppConstants.wordsWritten.tr,
                            widget.controller.totalWordsWritten.toString(),
                            Icons.format_quote_rounded,
                          ),
                        ),
                        Container(
                          width: 1.w,
                          height: 44.h,
                          color: appThemeColors.grey5,
                        ),
                        Expanded(
                          child: _buildStatItem(
                            AppConstants.daysJournaled.tr,
                            widget.controller.daysJournaled.toString(),
                            Icons.calendar_today_rounded,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              Obx(() {
                final entries = widget.controller.journalEntries;
                if (entries.isEmpty) {
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          16.w,
                          0,
                          16.w,
                          112.h + bottomInset,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            SvgPicture.asset(
                              'assets/app_icon.svg',
                              height: 48.sp,
                            ),
                            SizedBox(height: 24.h),
                            Text(
                              AppConstants.jotYourThoughts.tr,
                              style: TextStyle(
                                fontFamily: AppConstants.font,
                                fontWeight: FontWeight.w600,
                                fontSize: 20.sp,
                                height: 1.2.sp,
                                color: appThemeColors.grey1,
                                letterSpacing: -0.2,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            Text(
                              AppConstants.tapToCreateJournal.tr,
                              style: TextStyle(
                                fontFamily: AppConstants.font,
                                fontWeight: FontWeight.w500,
                                fontSize: 14.sp,
                                height: 1.2.sp,
                                color: appThemeColors.grey2,
                                letterSpacing: -0.2,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                return SliverPadding(
                  padding: EdgeInsets.only(
                    left: 16.w,
                    right: 16.w,
                    top: 20.h,
                    bottom: 140.h + bottomInset,
                  ),
                  sliver: SliverList(
                    key: _listKey,
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final entry = entries[index];
                        final prevEntry =
                            index > 0 ? entries[index - 1] : null;

                        bool showYearDivider = prevEntry == null ||
                            entry.createdAt.year != prevEntry.createdAt.year;
                        bool showMonthDivider = prevEntry == null ||
                            entry.createdAt.month !=
                                prevEntry.createdAt.month ||
                            entry.createdAt.year != prevEntry.createdAt.year;

                        return Padding(
                          padding: EdgeInsets.only(bottom: 32.h),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (showYearDivider) ...[
                                Padding(
                                  padding: EdgeInsets.only(
                                    bottom: 12.h,
                                    top: index == 0 ? 0 : 8.h,
                                  ),
                                  child: Text(
                                    entry.createdAt.year.toString(),
                                    style: TextStyle(
                                      fontFamily: AppConstants.font,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 28.sp,
                                      color: appThemeColors.grey10,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                ),
                              ],
                              if (showMonthDivider) ...[
                                Padding(
                                  padding: EdgeInsets.only(
                                    bottom: 16.h,
                                    top: showYearDivider
                                        ? 0
                                        : (index == 0 ? 0 : 8.h),
                                  ),
                                  child: Text(
                                    AppConstants.months[entry.createdAt.month - 1].tr,
                                    style: TextStyle(
                                      fontFamily: AppConstants.font,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 18.sp,
                                      color: appThemeColors.grey2,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                              ],
                              JournalTile(
                                key: ValueKey(entry.id),
                                entry: entry,
                                onTap: () {
                                  showCupertinoModalBottomSheet(
                                    context: context,
                                    expand: true,
                                    backgroundColor: Colors.transparent,
                                    builder: (modalContext) {
                                      return SafeArea(
                                        bottom: false,
                                        child: ReadJournalBottomSheet(
                                            entry: entry),
                                      );
                                    },
                                  );
                                },
                              ),
                            ],
                          ),
                        );
                      },
                      childCount: entries.length,
                      addAutomaticKeepAlives: false,
                      addRepaintBoundaries: true,
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
        ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: topBlurHeight,
            child: IgnorePointer(
              child: Obx(() {
                final hasEntries = widget.controller.journalEntries.isNotEmpty;
                return ValueListenableBuilder<bool>(
                  valueListenable: _isScrolledNotifier,
                  builder: (context, isScrolled, _) {
                    final active = isScrolled && hasEntries;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        ProgressiveEdgeBlur(
                          edge: ProgressiveBlurEdge.top,
                          sigma: 12,
                          curve: Curves.easeIn,
                          enabled: active,
                          watchPosition: false,
                        ),
                        if (active)
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            height: topBlurHeight * _topTintFraction,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    appThemeColors.grey7,
                                    appThemeColors.grey7
                                        .withValues(alpha: 0.85),
                                    appThemeColors.grey7
                                        .withValues(alpha: 0.55),
                                    appThemeColors.grey7
                                        .withValues(alpha: 0.28),
                                    appThemeColors.grey7
                                        .withValues(alpha: 0.10),
                                    appThemeColors.grey7
                                        .withValues(alpha: 0.02),
                                    appThemeColors.grey7.withValues(alpha: 0.0),
                                  ],
                                  stops: _topTintStops,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              }),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: ValueListenableBuilder<double>(
              valueListenable: _appBarOffsetNotifier,
              builder: (context, offset, _) {
                final double maxExtent = 124.h;
                final double minExtent = 48.h;
                final double delta = maxExtent - minExtent;
                final double t = (offset / delta).clamp(0.0, 1.0);
                final double currentHeight = maxExtent - (delta * t);
                final double topPadding = 57.h * (1.0 - t);
                final double bottomPadding = 21.h - (15.h * t);
                final double titleScale = 1.0 - (4.0 / 28.0) * t;
                final double buttonSize = 44.w - (4.w * t);
                final double iconSize = 23.sp - (2.sp * t);
                final outerRadius = Radius.circular(buttonSize / 2);
                final innerRadius = Radius.circular(8.r);

                return Container(
                  height: currentHeight + topInset,
                  padding: EdgeInsets.only(
                    left: 16.w,
                    right: 16.w,
                    top: topInset + topPadding,
                    bottom: bottomPadding,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Transform.scale(
                          scale: titleScale,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            AppConstants.appTitle,
                            style: TextStyle(
                              fontFamily: AppConstants.font,
                              fontWeight: FontWeight.bold,
                              fontSize: 28.sp,
                              color: appThemeColors.grey10,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                      ),
                      _buildHeaderActionButton(
                        context: context,
                        icon: Icons.search_rounded,
                        iconSize: iconSize,
                        size: buttonSize,
                        borderRadius: BorderRadiusDirectional.only(
                          topStart: outerRadius,
                          bottomStart: outerRadius,
                          topEnd: innerRadius,
                          bottomEnd: innerRadius,
                        ).resolve(Directionality.of(context)),
                        onTap: () => Get.to(() => const SearchView()),
                      ),
                      SizedBox(width: 3.w),
                      ValueListenableBuilder<bool>(
                        valueListenable: _isMenuOpen,
                        builder: (context, isMenuOpen, _) {
                          return _buildHeaderActionButton(
                            context: context,
                            buttonKey: _menuKey,
                            icon: isMenuOpen
                                ? Icons.close_rounded
                                : Icons.more_horiz_rounded,
                            iconSize: iconSize,
                            size: buttonSize,
                            borderRadius: isMenuOpen
                                ? BorderRadius.circular(buttonSize / 2)
                                : BorderRadiusDirectional.only(
                                    topStart: innerRadius,
                                    bottomStart: innerRadius,
                                    topEnd: outerRadius,
                                    bottomEnd: outerRadius,
                                  ).resolve(Directionality.of(context)),
                            onTap: () => _showPopupMenu(context),
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: bottomBlurHeight,
            child: IgnorePointer(
              child: Obx(() {
                final hasEntries = widget.controller.journalEntries.isNotEmpty;
                return ProgressiveEdgeBlur(
                  edge: ProgressiveBlurEdge.bottom,
                  sigma: 12,
                  curve: Curves.easeIn,
                  tint: appThemeColors.grey7.withValues(alpha: 0.28),
                  enabled: hasEntries,
                  watchPosition: false,
                );
              }),
            ),
          ),
          Positioned(
            bottom: 40.h + bottomInset,
            left: 0,
            right: 0,
            child: Center(
              child: RepaintBoundary(
                child: Builder(
                  builder: (BuildContext innerContext) {
                    final addButton = CustomIconButton(
                    iconSize: 40,
                    iconPadding: EdgeInsets.all(14.w),
                    icon: Icons.add,
                    color: appThemeColors.primary,
                    iconColor: appThemeColors.onPrimary,
                    onPressed: () {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        showCupertinoModalBottomSheet(
                          context: innerContext,
                          expand: true,
                          backgroundColor: Colors.transparent,
                          bounce: true,
                          animationCurve: Curves.easeOutCubic,
                          duration: const Duration(milliseconds: 400),
                          builder: (BuildContext modalContext) {
                            return const SafeArea(
                              bottom: false,
                              child: QuickEntryBottomSheet(),
                            );
                          },
                        );
                      });
                    },
                  );
                    // Same tree either way: with OpenReflect off the ring adds
                    // no gesture or painting, so the button is exactly as
                    // before, and toggling never recreates it.
                    return Obx(
                      () => ReflectHoldRing(
                        enabled: widget.controller.openReflectEnabled.value,
                        ringColor: appThemeColors.primary,
                        onHoldComplete: () =>
                            showOpenReflectSheet(innerContext),
                        child: addButton,
                      ),
                    );
                },
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _scrubFadeController,
                builder: (context, _) {
                  final val = _scrubFadeController.value;
                  if (val == 0.0) return const SizedBox.shrink();
                  return Container(
                    color: Colors.black.withOpacity(0.55 * val),
                  );
                },
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _scrubFadeController,
                builder: (context, _) {
                  final val = _scrubFadeController.value;
                  if (val == 0.0) return const SizedBox.shrink();
                  return Center(
                    child: ValueListenableBuilder<DateTime?>(
                      valueListenable: _scrubDate,
                      builder: (context, date, _) {
                        if (date == null) return const SizedBox.shrink();
                        final monthStr = AppConstants.months[date.month - 1].tr;
                        final yearStr = '${date.year}';

                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              monthStr,
                              style: TextStyle(
                                fontFamily: AppConstants.font,
                                fontWeight: FontWeight.bold,
                                fontSize: 44.sp,
                                color: Colors.white.withValues(alpha: val),
                                letterSpacing: -0.5,
                              ),
                            ),
                            SizedBox(height: 4.h),
                            Text(
                              yearStr,
                              style: TextStyle(
                                fontFamily: AppConstants.font,
                                fontWeight: FontWeight.w600,
                                fontSize: 20.sp,
                                color:
                                    Colors.white.withValues(alpha: 0.85 * val),
                                letterSpacing: -0.2,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
          Obx(() {
            if (widget.controller.journalEntries.isEmpty) {
              return const SizedBox.shrink();
            }

            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_scrollController.hasClients) return;
              final hasScroll =
                  _scrollController.position.maxScrollExtent > 0.5;
              if (_canScroll.value != hasScroll) {
                _canScroll.value = hasScroll;
              }
              if (!hasScroll) {
                _scrollProgress.value = 0.0;
                _updateDateFromVisibleTiles();
              }
            });

            final (:trackTop, :trackHeight) = _scrollTrackMetrics(context);

            return Positioned.directional(
              textDirection: Directionality.of(context),
              end: 0,
              top: trackTop,
              width: 48.w,
              height: trackHeight,
              child: ValueListenableBuilder<bool>(
                valueListenable: _canScroll,
                builder: (context, canScroll, _) {
                  return AnimatedBuilder(
                    animation: _scrollFadeController,
                    builder: (context, _) {
                      final fadeVal = _scrollFadeController.value;
                      return ValueListenableBuilder<bool>(
                        valueListenable: _isScrubbing,
                        builder: (context, isScrubbing, _) {
                          final bool effectiveScrubbing =
                              canScroll && isScrubbing;
                          final double opacity =
                              effectiveScrubbing ? 1.0 : fadeVal;
                          if (opacity == 0.0) return const SizedBox.shrink();

                          return ValueListenableBuilder<double>(
                            valueListenable: _scrollProgress,
                            builder: (context, progress, _) {
                              final double clampedProgress =
                                  canScroll ? progress : 0.0;
                              final double normalHeight = 8.h;
                              final double circleSize = 42.w;
                              final double effectiveTrackHeight =
                                  (trackHeight - circleSize).clamp(1.0, 3000.0);
                              final double thumbCenterY = (circleSize / 2) +
                                  (clampedProgress * effectiveTrackHeight);
                              final double currentThumbHeight =
                                  effectiveScrubbing
                                      ? circleSize
                                      : normalHeight;
                              final double thumbTop =
                                  thumbCenterY - (currentThumbHeight / 2);
                              const double touchPaddingY = 16.0;
                              final double badgeHeight = 20.h;
                              final double badgeTop =
                                  thumbTop - badgeHeight - 4.h;

                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  if (!effectiveScrubbing)
                                    ValueListenableBuilder<DateTime?>(
                                      valueListenable: _scrubDate,
                                      builder: (context, date, _) {
                                        if (date == null) {
                                          return const SizedBox.shrink();
                                        }
                                        final String formattedDate =
                                            AppTranslations.formatDate(
                                                date, 'dd,MMM');

                                        return Positioned.directional(
                                          textDirection:
                                              Directionality.of(context),
                                          end: 3.w,
                                          width: 36.w,
                                          height: badgeHeight,
                                          top: badgeTop,
                                          child: IgnorePointer(
                                            child: Container(
                                              width: 36.w,
                                              height: badgeHeight,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: appThemeColors.primary
                                                    .withValues(alpha: opacity),
                                                borderRadius:
                                                    BorderRadius.circular(6.r),
                                              ),
                                              child: Text(
                                                formattedDate,
                                                maxLines: 1,
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontFamily:
                                                      AppConstants.font,
                                                  fontSize: 8.5.sp,
                                                  fontWeight: FontWeight.bold,
                                                  color: appThemeColors
                                                      .onPrimary
                                                      .withValues(
                                                          alpha: opacity),
                                                  letterSpacing: -0.3,
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  Positioned.directional(
                                    textDirection: Directionality.of(context),
                                    end: 0,
                                    top: thumbCenterY -
                                        (circleSize / 2) -
                                        touchPaddingY.h,
                                    width: 48.w,
                                    height: circleSize + (touchPaddingY.h * 2),
                                    child: Listener(
                                      behavior: HitTestBehavior.opaque,
                                      onPointerDown: (event) {
                                        _onScrubStart(event.position.dy);
                                      },
                                      onPointerMove: (event) {
                                        if (_isScrubbing.value && canScroll) {
                                          _onScrubUpdate(
                                            event.position.dy,
                                            trackHeight,
                                          );
                                        }
                                      },
                                      onPointerUp: (event) {
                                        if (_isScrubbing.value) {
                                          _onScrubEnd();
                                        }
                                      },
                                      onPointerCancel: (event) {
                                        if (_isScrubbing.value) {
                                          _onScrubEnd();
                                        }
                                      },
                                      child: Align(
                                        alignment:
                                            AlignmentDirectional.centerEnd,
                                        child: Padding(
                                          padding: EdgeInsetsDirectional.only(
                                              end: 3.w),
                                          child: Container(
                                            width: effectiveScrubbing
                                                ? circleSize
                                                : 36.w,
                                            height: currentThumbHeight,
                                            decoration: BoxDecoration(
                                              color: appThemeColors.primary
                                                  .withValues(alpha: opacity),
                                              shape: BoxShape.rectangle,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                effectiveScrubbing
                                                    ? (circleSize / 2)
                                                    : 100.r,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      );
                    },
                  );
                },
              ),
            );
          }),
        ],
      );
  }

  Widget _buildHeaderActionButton({
    required BuildContext context,
    Key? buttonKey,
    required IconData icon,
    required double iconSize,
    required double size,
    required BorderRadius borderRadius,
    required VoidCallback onTap,
  }) {
    final appThemeColors = AppTheme.colorsOf(context);

    return GestureDetector(
      key: buttonKey,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: appThemeColors.grey6,
          borderRadius: borderRadius,
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, animation) => ScaleTransition(
            scale: animation,
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: Icon(
            icon,
            key: ValueKey<IconData>(icon),
            size: iconSize,
            color: appThemeColors.grey10.withValues(alpha: 0.9),
          ),
        ),
      ),
    );
  }
}




class TappablePopupMenuEntry extends PopupMenuEntry<Never> {
  const TappablePopupMenuEntry({
    super.key,
    required this.onTap,
    required this.child,
  });

  @override
  final double height = kMinInteractiveDimension;

  final void Function(BuildContext itemContext) onTap;
  final Widget child;

  @override
  bool represents(void value) => false;

  @override
  State<TappablePopupMenuEntry> createState() => _TappablePopupMenuEntryState();
}

class _TappablePopupMenuEntryState extends State<TappablePopupMenuEntry> {
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => widget.onTap(context),
      child: Container(
        height: widget.height,
        padding: const EdgeInsets.symmetric(horizontal: 16.0),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: widget.child,
        ),
      ),
    );
  }
}


