import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/core/widgets/app_alert_dialog.dart';
import 'package:open_jot/app/modules/home/home_controller.dart';
import 'package:open_jot/app/modules/settings/settings_controller.dart';
import 'package:open_jot/app/utils/bloub_mood.dart';
import 'package:open_jot/app/utils/mood_helper.dart';

/// Color-reactive palette tokens derived from the exact journal mood selector
/// color triplet (`[washAccent, washNormal, washBg]`) so the top spotlight,
/// canvas, hero glow, mood strip, and color swatches blend seamlessly without
/// adding strokes or deviating from the journal mood palette.
class _MoodEditorTheme {
  final Color baseBackground;
  final Color spotlightTop;
  final Color spotlightMid;
  final Color spotlightCore;
  final Color haloGlow;
  final Color containerBackground;
  final Color activePillFill;
  final Color activePillShadow;
  final Color barButtonFill;
  final Color barActionColor;
  final Color textColor;
  final Color moodLabelColor;

  const _MoodEditorTheme({
    required this.baseBackground,
    required this.spotlightTop,
    required this.spotlightMid,
    required this.spotlightCore,
    required this.haloGlow,
    required this.containerBackground,
    required this.activePillFill,
    required this.activePillShadow,
    required this.barButtonFill,
    required this.barActionColor,
    required this.textColor,
    required this.moodLabelColor,
  });

  factory _MoodEditorTheme.fromMoodColors(
    List<Color> moodColors, {
    required AppThemeColors colors,
    required bool isDark,
    required bool isPitchBlack,
    bool usePurpleTint = true,
  }) {
    final washAccent = moodColors[0];
    final washNormal = moodColors[1];
    final washBg = moodColors[2];
    final outerColor = isDark
        ? Color.lerp(washNormal, washBg, 0.4)!
        : Color.lerp(washBg, washNormal, 0.08)!;
    final brightTarget = Color.lerp(washAccent, const Color(0xFFFFFFFF), 0.5)!;
    final centerColor = isDark
        ? Color.lerp(outerColor, brightTarget, 0.65)!
        : Color.lerp(outerColor, const Color(0xFFFFFFFF), 0.9)!;

    if (isDark) {
      // Neutral bottom sheet canvas; mood wash comes strictly from top spotlight.
      final baseBg = isPitchBlack ? Colors.black : colors.grey7;
      final neutralCardBase = usePurpleTint
          ? const Color(0xFF141418)
          : const Color(0xFF141414);
      final neutralPillBase = usePurpleTint
          ? const Color(0xFF232328)
          : const Color(0xFF232323);
      final containerBg = isPitchBlack
          ? Color.lerp(neutralCardBase, washNormal, 0.14)!
          : Color.lerp(colors.grey6, washBg, 0.58)!;
      final activePill = isPitchBlack
          ? Color.lerp(neutralPillBase, washNormal, 0.28)!
          : Color.lerp(containerBg, washNormal, 0.38)!;

      return _MoodEditorTheme(
        baseBackground: baseBg,
        spotlightTop: outerColor,
        spotlightMid: Color.lerp(outerColor, washBg, 0.55)!,
        spotlightCore: centerColor,
        haloGlow: centerColor.withValues(alpha: 0.32),
        containerBackground: containerBg,
        activePillFill: activePill,
        activePillShadow: washNormal,
        barButtonFill: Colors.white.withValues(alpha: 0.14),
        barActionColor: washAccent,
        textColor: colors.grey10,
        moodLabelColor: washAccent,
      );
    }

    // Light Mode — neutral sheet canvas; spotlight blends bright centerColor
    // and deeper washNormal/outerColor from the Write Journal palette.
    final baseBg = isPitchBlack ? Colors.white : colors.grey6;
    final lightCardBase = usePurpleTint
        ? const Color(0xFFF3F1F8)
        : const Color(0xFFF2F2F2);
    final containerBg = isPitchBlack
        ? Color.lerp(lightCardBase, washNormal, 0.10)!
        : Color.lerp(Colors.white, outerColor, 0.72)!;
    final activePill = isPitchBlack
        ? Colors.white
        : Color.lerp(Colors.white, outerColor, 0.18)!;

    return _MoodEditorTheme(
      baseBackground: baseBg,
      spotlightTop: Color.lerp(outerColor, washNormal, 0.45)!,
      spotlightMid: outerColor,
      spotlightCore: Color.lerp(centerColor, washNormal, 0.32)!,
      haloGlow: washNormal.withValues(alpha: 0.24),
      containerBackground: containerBg,
      activePillFill: activePill,
      activePillShadow: washNormal,
      barButtonFill: washAccent.withValues(alpha: 0.08),
      barActionColor: washAccent,
      textColor: colors.grey10,
      moodLabelColor: washAccent,
    );
  }
}

class MoodColorsBottomSheet extends StatefulWidget {
  final int initialMoodIndex;

  const MoodColorsBottomSheet({
    super.key,
    this.initialMoodIndex = 3,
  });

  @override
  State<MoodColorsBottomSheet> createState() => _MoodColorsBottomSheetState();
}

class _MoodColorsBottomSheetState extends State<MoodColorsBottomSheet> {
  late int _selectedMoodIndex;
  late List<MoodPalette> _initialPalettes;
  late List<MoodPalette> _draftPalettes;
  HomeController? get _homeController =>
      Get.isRegistered<HomeController>() ? Get.find<HomeController>() : null;

  // Cached pre-rasterized images for 100% lag-free rendering in the strip
  final Map<int, ui.Image> _draftImagesSmall = {};

  bool _isSaving = false;

  // Curated Color Spectrum (21 colors in 3 harmonious rows of 7)
  static const List<Color> _row1 = [
    Color(0xFFFF3B30), // Red
    Color(0xFFFF9500), // Orange
    Color(0xFFF59E0B), // Amber
    Color(0xFFFFCC00), // Yellow
    Color(0xFF84CC16), // Lime
    Color(0xFF34C759), // Green
    Color(0xFF10B981), // Emerald
  ];

  static const List<Color> _row2 = [
    Color(0xFF00C7BE), // Mint
    Color(0xFF30B0C7), // Teal
    Color(0xFF32ADE6), // Cyan
    Color(0xFF0EA5E9), // Sky
    Color(0xFF007AFF), // Blue
    Color(0xFF5856D6), // Indigo
    Color(0xFFAF52DE), // Purple
  ];

  static const List<Color> _row3 = [
    Color(0xFF7C3AED), // Violet
    Color(0xFFD946EF), // Fuchsia
    Color(0xFFFF2D55), // Pink
    Color(0xFFE11D48), // Rose
    Color(0xFFFF6B6B), // Coral
    Color(0xFFA2845E), // Brown
    Color(0xFF8E8E93), // Gray
  ];

  @override
  void initState() {
    super.initState();
    _selectedMoodIndex =
        widget.initialMoodIndex.clamp(0, MoodHelper.palettes.length - 1);
    _initialPalettes = List<MoodPalette>.from(MoodHelper.palettes);
    _draftPalettes = List<MoodPalette>.from(MoodHelper.palettes);

    // Seed from HomeController's pre-rasterized caches when available.
    final home = _homeController;
    if (home != null) {
      _draftImagesSmall.addAll(home.moodImages);
    }
  }

  bool get _hasUnsavedChanges {
    if (_isSaving) return false;
    for (int i = 0; i < _initialPalettes.length; i++) {
      if (_draftPalettes[i].accent.toUpperCase() !=
          _initialPalettes[i].accent.toUpperCase()) {
        return true;
      }
    }
    return false;
  }

  static Future<ui.Image> _renderPictureToImage(
      PictureInfo pictureInfo, double targetSize) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);

    final scale = targetSize / pictureInfo.size.width;
    canvas.scale(scale);
    canvas.drawPicture(pictureInfo.picture);

    final recorded = recorder.endRecording();
    try {
      return await recorded.toImage(
        targetSize.toInt(),
        targetSize.toInt(),
      );
    } finally {
      recorded.dispose();
    }
  }

  Future<void> _reRasterizeDraftMood(int moodIndex, MoodPalette palette) async {
    try {
      final svgString = MoodHelper.getSvgStringForPalette(moodIndex, palette);
      final loader = SvgStringLoader(svgString);
      final pictureInfo = await vg.loadPicture(loader, null);
      final ui.Image small;
      try {
        small = await _renderPictureToImage(pictureInfo, 66.0);
      } finally {
        pictureInfo.picture.dispose();
      }

      if (mounted) {
        setState(() {
          _draftImagesSmall[moodIndex] = small;
        });
      }
    } catch (_) {}
  }

  Future<bool> _showUnsavedChangesDialog() async {
    final result = await showAppAlertDialog<String>(
      context: context,
      title: AppConstants.unsavedChanges.tr,
      message: AppConstants.moodUnsavedChangesMessage.tr,
      actionsBuilder: (dialogContext) => [
        AppAlertAction(
          label: AppConstants.save.tr,
          isDefault: true,
          onPressed: () => Navigator.pop(dialogContext, 'save'),
        ),
        AppAlertAction(
          label: AppConstants.discard.tr,
          isDestructive: true,
          onPressed: () => Navigator.pop(dialogContext, 'discard'),
        ),
        AppAlertAction(
          label: AppConstants.cancel.tr,
          onPressed: () => Navigator.pop(dialogContext, 'cancel'),
        ),
      ],
    );

    if (result == 'save') {
      _isSaving = true;
      HapticFeedback.mediumImpact();
      await MoodHelper.saveAllPalettes(_draftPalettes);
      return true;
    } else if (result == 'discard') {
      return true;
    } else {
      return false;
    }
  }

  void _confirmReset(BuildContext context) {
    showAppAlertDialog<void>(
      context: context,
      title: AppConstants.resetMoodColors.tr,
      message: AppConstants.resetMoodColorsConfirm.tr,
      actionsBuilder: (dialogContext) => [
        AppAlertAction(
          label: AppConstants.cancel.tr,
          onPressed: () => Navigator.pop(dialogContext),
        ),
        AppAlertAction(
          label: AppConstants.reset.tr,
          isDestructive: true,
          onPressed: () {
            Navigator.pop(dialogContext);
            HapticFeedback.mediumImpact();
            setState(() {
              _draftPalettes =
                  List<MoodPalette>.from(MoodHelper.defaultPalettes);
            });
          },
        ),
      ],
    );
  }

  Future<void> _handleClose() async {
    if (!_hasUnsavedChanges) {
      Navigator.pop(context);
      return;
    }
    final shouldPop = await _showUnsavedChangesDialog();
    if (shouldPop && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _saveAndClose() async {
    _isSaving = true;
    HapticFeedback.mediumImpact();
    await MoodHelper.saveAllPalettes(_draftPalettes);
    if (mounted) {
      Navigator.pop(context);
    }
  }

  bool _isColorSelected(Color swatchColor, Color currentAccent, int moodIndex) {
    if (swatchColor.toARGB32() == currentAccent.toARGB32()) return true;
    final defaultAccent = MoodHelper.defaultPalettes[moodIndex].accentColor;
    if (currentAccent.toARGB32() == defaultAccent.toARGB32()) {
      const defaultSwatchMap = {
        0: Color(0xFFAF52DE), // Purple
        1: Color(0xFFE11D48), // Rose
        2: Color(0xFF007AFF), // Blue
        3: Color(0xFF30B0C7), // Teal
        4: Color(0xFF00C7BE), // Mint
        5: Color(0xFF34C759), // Green
        6: Color(0xFFFFCC00), // Yellow
      };
      return defaultSwatchMap[moodIndex]?.toARGB32() == swatchColor.toARGB32();
    }
    return false;
  }

  Widget _buildColorSwatch(
    Color color,
    Color currentAccent,
    _MoodEditorTheme theme,
  ) {
    final isSelected =
        _isColorSelected(color, currentAccent, _selectedMoodIndex);
    final isLight = color.computeLuminance() > 0.55;

    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        final newPalette = MoodHelper.createFromColor(color);
        setState(() {
          _draftPalettes[_selectedMoodIndex] = newPalette;
        });
        _reRasterizeDraftMood(_selectedMoodIndex, newPalette);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        width: 34.w,
        height: 34.w,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.45),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: isSelected
            ? Center(
                child: Icon(
                  Icons.check_rounded,
                  color: isLight ? Colors.black87 : Colors.white,
                  size: 19.sp,
                ),
              )
            : null,
      ),
    );
  }

  Widget _buildHeroStage(
    String moodLabel,
    _MoodEditorTheme theme, {
    required double emoteSize,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                width: emoteSize * 1.65,
                height: emoteSize * 1.15,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 0.55,
                    colors: [
                      theme.haloGlow,
                      theme.haloGlow.withValues(alpha: theme.haloGlow.a * 0.35),
                      theme.haloGlow.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
              ),
            ),
            AnimatedBloubMood(
              moodProgress: _selectedMoodIndex.toDouble(),
              size: emoteSize,
            ),
          ],
        ),
        SizedBox(height: 12.h),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
            child: Text(
              moodLabel,
              key: ValueKey<int>(_selectedMoodIndex),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.moodLabelColor,
                fontSize: 22.sp,
                fontWeight: FontWeight.w700,
                fontFamily: AppConstants.font,
                decoration: TextDecoration.none,
                letterSpacing: -0.4,
              ),
            ),
        ),
      ],
    );
  }

  Widget _buildMoodStrip(
    _MoodEditorTheme theme,
    bool isDark,
  ) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: theme.containerBackground,
        borderRadius: BorderRadius.circular(18.r),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(7, (index) {
          final isSelected = index == _selectedMoodIndex;
          final smallImage = _draftImagesSmall[index];

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                _selectedMoodIndex = index;
              });
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 6.h),
              decoration: BoxDecoration(
                color: isSelected ? theme.activePillFill : Colors.transparent,
                borderRadius: BorderRadius.circular(12.r),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: theme.activePillShadow.withValues(
                            alpha: isDark ? 0.30 : 0.14,
                          ),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: SizedBox(
                width: 28.w,
                height: 28.w,
                child: smallImage != null
                    ? RawImage(
                        image: smallImage,
                        width: 28.w,
                        height: 28.w,
                        filterQuality: FilterQuality.medium,
                      )
                    : MoodHelper.buildMoodSvgForPalette(
                        index,
                        _draftPalettes[index],
                        width: 28.w,
                        height: 28.w,
                      ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildColorsContainer(
    Color currentAccent,
    _MoodEditorTheme theme,
  ) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 16.h),
      decoration: BoxDecoration(
        color: theme.containerBackground,
        borderRadius: BorderRadius.circular(20.r),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: _row1
                .map((c) => _buildColorSwatch(c, currentAccent, theme))
                .toList(),
          ),
          SizedBox(height: 14.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: _row2
                .map((c) => _buildColorSwatch(c, currentAccent, theme))
                .toList(),
          ),
          SizedBox(height: 14.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: _row3
                .map((c) => _buildColorSwatch(c, currentAccent, theme))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildSpotlightBackdrop(
    _MoodEditorTheme theme,
    bool isDark,
    double maxHeight,
  ) {
    final topHalfHeight = maxHeight * 0.52;
    return RepaintBoundary(
      child: Stack(
      children: [
        Positioned.fill(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutCubic,
            color: theme.baseBackground,
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topHalfHeight,
          child: IgnorePointer(
            child: Stack(
              children: [
                // Deeper ambient wash layer across the top edge fading to neutral by midpoint
                Positioned.fill(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 360),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          theme.spotlightTop.withValues(alpha: isDark ? 0.88 : 0.62),
                          theme.spotlightMid.withValues(alpha: isDark ? 0.52 : 0.36),
                          theme.spotlightMid.withValues(alpha: 0.0),
                        ],
                        stops: const [0.0, 0.52, 0.96],
                      ),
                    ),
                  ),
                ),
                // Focused luminous spotlight beam mixing light & deep Write Journal tones
                Positioned.fill(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 360),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.0, -0.82),
                        radius: 1.05,
                        colors: [
                          theme.spotlightCore.withValues(alpha: isDark ? 0.62 : 0.72),
                          theme.spotlightTop.withValues(alpha: isDark ? 0.38 : 0.34),
                          theme.spotlightMid.withValues(alpha: 0.0),
                        ],
                        stops: const [0.0, 0.48, 0.96],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

  @override
  Widget build(BuildContext context) {
    final settingsCtrl = Get.isRegistered<SettingsScreenController>()
        ? Get.find<SettingsScreenController>()
        : null;
    final isPitchBlack = settingsCtrl?.pitchBlack.value ?? false;
    final usePurpleTint = settingsCtrl?.purpleTint.value ?? true;
    final colors = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final currentDraftPalette = _draftPalettes[_selectedMoodIndex];
    final currentAccent = currentDraftPalette.accentColor;
    final resolvedMoodColors = MoodHelper.resolvePaletteThemeColors(
      _selectedMoodIndex,
      currentDraftPalette,
      colors,
      isDark,
    );
    final moodInfo = AppConstants.moods[_selectedMoodIndex];
    final moodLabel = (moodInfo['label'] ?? '').tr;
    final editorTheme = _MoodEditorTheme.fromMoodColors(
      resolvedMoodColors,
      colors: colors,
      isDark: isDark,
      isPitchBlack: isPitchBlack,
      usePurpleTint: usePurpleTint,
    );

    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;

    return WillPopScope(
      onWillPop: () async {
        if (!_hasUnsavedChanges) return true;
        return _showUnsavedChangesDialog();
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        backgroundColor: editorTheme.baseBackground,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          centerTitle: true,
          leading: Padding(
            padding: EdgeInsets.all(8.w),
            child: Container(
              decoration: BoxDecoration(
                color: editorTheme.barButtonFill,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.close_rounded,
                  color: editorTheme.textColor,
                  size: 20.sp,
                ),
                onPressed: _handleClose,
              ),
            ),
          ),
          title: Text(
            AppConstants.moodColors.tr,
            style: TextStyle(
              color: editorTheme.textColor,
              fontSize: 17.sp,
              fontWeight: FontWeight.w600,
              fontFamily: AppConstants.font,
              letterSpacing: -0.2,
            ),
          ),
          actions: [
            IconButton(
              icon: Icon(
                Icons.refresh_rounded,
                color: editorTheme.textColor.withValues(alpha: 0.72),
              ),
              tooltip: AppConstants.reset.tr,
              onPressed: () => _confirmReset(context),
            ),
            TextButton(
              onPressed: _saveAndClose,
              child: Text(
                AppConstants.save.tr,
                style: TextStyle(
                  color: editorTheme.barActionColor,
                  fontFamily: AppConstants.font,
                  fontWeight: FontWeight.bold,
                  fontSize: 16.sp,
                ),
              ),
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final topInset = MediaQuery.viewPaddingOf(context).top + kToolbarHeight;
            final usableHeight = (constraints.maxHeight - topInset).clamp(0.0, double.infinity);
            final useScrollFallback = usableHeight < 460.h;
            final heroEmoteSize = useScrollFallback ? 156.w : 212.w;

            return Stack(
              children: [
                Positioned.fill(
                  child: _buildSpotlightBackdrop(
                    editorTheme,
                    isDark,
                    constraints.maxHeight,
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(top: topInset),
                  child: useScrollFallback
                      ? SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                            16.w,
                            16.h,
                            16.w,
                            bottomSafe + 20.h,
                          ),
                          child: Column(
                            children: [
                              _buildHeroStage(
                                moodLabel,
                                editorTheme,
                                emoteSize: heroEmoteSize,
                              ),
                              SizedBox(height: 24.h),
                              _buildMoodStrip(editorTheme, isDark),
                              SizedBox(height: 14.h),
                              _buildColorsContainer(currentAccent, editorTheme),
                            ],
                          ),
                        )
                      : Column(
                          children: [
                            Expanded(
                              child: Center(
                                child: _buildHeroStage(
                                  moodLabel,
                                  editorTheme,
                                  emoteSize: heroEmoteSize,
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                16.w,
                                8.h,
                                16.w,
                                bottomSafe + 24.h,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildMoodStrip(editorTheme, isDark),
                                  SizedBox(height: 14.h),
                                  _buildColorsContainer(
                                    currentAccent,
                                    editorTheme,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
