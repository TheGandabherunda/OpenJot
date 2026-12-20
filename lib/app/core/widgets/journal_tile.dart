import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:get_thumbnail_video/video_thumbnail.dart';
import 'package:intl/intl.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:open_jot/app/core/widgets/app_alert_dialog.dart';
import 'package:open_jot/app/modules/home/home_controller.dart';
import 'package:open_jot/app/modules/write_journal/write_journal_bottom_sheet.dart';
import 'package:open_jot/app/utils/custom_toast.dart';
import 'package:open_jot/app/utils/pdf_generator.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../services/hive_service.dart';
import '../constants.dart';
import '../translations/app_translations.dart';
import '../models/journal_entry.dart';
import '../theme.dart';
import 'journal_card_grid.dart';

class JournalTile extends StatefulWidget {
  final JournalEntry entry;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? dividerColor;
  final Color? popupDividerColor;
  final Color? footerTextColor;
  final Color? reflectionBackground;
  final Color? bookmarkColor;
  final bool showMenuIcon;

  const JournalTile({
    super.key,
    required this.entry,
    this.onTap,
    this.backgroundColor,
    this.bookmarkColor,
    this.reflectionBackground,
    this.footerTextColor,
    this.dividerColor,
    this.popupDividerColor,
    this.showMenuIcon = true,
  });

  @override
  State<JournalTile> createState() => _JournalTileState();
}

class _JournalTileState extends State<JournalTile> {
  static const _platform = MethodChannel('app.channel.shared.data');

  final GlobalKey _menuKey = GlobalKey();
  final HomeController _homeController = Get.find<HomeController>();

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  void _onEditPressed() {
    showCupertinoModalBottomSheet(
      context: context,
      expand: true,
      backgroundColor: Colors.transparent,
      builder: (context) => SafeArea(
        bottom: false,
        child: WriteJournalBottomSheet(entry: widget.entry),
      ),
    );
  }

  void _onSharePressed() async {
    final plainText = widget.entry.content.toPlainText().trim();
    final allFilePaths = <String>[];

    // Get paths from gallery images
    final galleryImageFiles = await Future.wait(
      widget.entry.galleryImages.map((asset) => asset.file),
    );
    for (final file in galleryImageFiles) {
      if (file != null) {
        allFilePaths.add(file.path);
      }
    }

    // Get paths from camera photos
    for (final photo in widget.entry.cameraPhotos) {
      allFilePaths.add(photo.file.path);
    }

    // Get paths from gallery audios
    final galleryAudioFiles = await Future.wait(
      widget.entry.galleryAudios.map((asset) => asset.file),
    );
    for (final file in galleryAudioFiles) {
      if (file != null) {
        allFilePaths.add(file.path);
      }
    }

    // For recordings, which might be in a private app directory, we copy them
    // to a temporary (shareable) cache location before sharing.
    final tempDir = await getTemporaryDirectory();
    for (final recording in widget.entry.recordings) {
      try {
        final originalFile = File(recording.path);
        if (await originalFile.exists()) {
          final fileName = p.basename(recording.path);
          final newPath = p.join(tempDir.path, fileName);
          final newFile = await originalFile.copy(newPath);
          allFilePaths.add(newFile.path);
        }
      } catch (e) {
        debugPrint("Could not copy recording for sharing: $e");
      }
    }

    try {
      await _platform.invokeMethod('shareContent', {
        'text': plainText.isNotEmpty ? plainText : null,
        'files': allFilePaths.isNotEmpty ? allFilePaths : null,
      });
    } on PlatformException catch (e) {
      debugPrint("Failed to share content: '${e.message}'.");
    }
  }

  void _onDeletePressed() {
    showAppAlertDialog<void>(
      context: context,
      title: AppConstants.pleaseConfirm.tr,
      message: AppConstants.confirmDeleteJournalEntry.tr,
      actionsBuilder: (dialogContext) => [
        AppAlertAction(
          label: AppConstants.cancel.tr,
          onPressed: () => Navigator.pop(dialogContext),
        ),
        AppAlertAction(
          label: AppConstants.delete.tr,
          isDefault: true,
          isDestructive: true,
          onPressed: () {
            Get.find<HomeController>().deleteJournalEntry(widget.entry.id);
            Navigator.pop(dialogContext);
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return _JournalTileContent(
      menuKey: _menuKey,
      entry: widget.entry,
      onTap: widget.onTap,
      backgroundColor: widget.backgroundColor,
      dividerColor: widget.dividerColor,
      footerTextColor: widget.footerTextColor,
      reflectionBackground: widget.reflectionBackground,
      showMenuIcon: widget.showMenuIcon,
      plainText: _homeController.plainTextCache[widget.entry.id] ?? '',
      homeController: _homeController,
      onMenuPressed: () {
        final RenderBox renderBox =
        _menuKey.currentContext!.findRenderObject() as RenderBox;
        final position = renderBox.localToGlobal(Offset.zero);
        _showMenu(context, position, renderBox);
      },
    );
  }

  void _showMenu(BuildContext context, Offset position, RenderBox renderBox) {
    final appThemeColors = AppTheme.colorsOf(context);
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
          position.dy + renderBox.size.height,
          renderBox.size.width,
          renderBox.size.height,
        ),
        Offset.zero & MediaQuery.of(context).size,
      ),
      items: [
        PopupMenuItem(
          value: 'edit',
          child: Row(
            children: [
              Icon(Icons.edit, color: appThemeColors.grey10),
              SizedBox(width: 8.w),
              Text(AppConstants.edit.tr,
                  style: TextStyle(
                      color: appThemeColors.grey10,
                      fontFamily: AppConstants.font,
                      letterSpacing: -0.2)),
            ],
          ),
        ),
        PopupMenuDivider(
            height: 1,
            color: widget.popupDividerColor ??
                appThemeColors.grey6),
        PopupMenuItem(
          value: 'bookmark',
          child: Row(
            children: [
              Icon(
                widget.entry.isBookmarked
                    ? Icons.bookmark_remove_rounded
                    : Icons.bookmark_add_outlined,
                color: appThemeColors.grey10,
              ),
              SizedBox(width: 8.w),
              Text(
                widget.entry.isBookmarked
                    ? AppConstants.removeBookmark.tr
                    : AppConstants.bookmark.tr,
                style: TextStyle(
                    color: appThemeColors.grey10,
                    fontFamily: AppConstants.font,
                    letterSpacing: -0.2),
              ),
            ],
          ),
        ),
        PopupMenuDivider(
            height: 1,
            color: widget.popupDividerColor ??
                appThemeColors.grey6),
        PopupMenuItem(
          value: 'share',
          child: Row(
            children: [
              Icon(Icons.share_outlined,
                  color: appThemeColors.grey10),
              SizedBox(width: 8.w),
              Text(AppConstants.share.tr,
                  style: TextStyle(

                      color: appThemeColors.grey10,
                      fontFamily: AppConstants.font,
                      letterSpacing: -0.2)),
            ],
          ),
        ),
        PopupMenuDivider(
            height: 1,
            color: widget.popupDividerColor ??
                appThemeColors.grey6),
        PopupMenuItem(
          value: 'pdf',
          child: Row(
            children: [
              Icon(Icons.save_outlined,
                  color: appThemeColors.grey10),
              SizedBox(width: 8.w),
              Text(AppConstants.saveAsPdf.tr,
                  style: TextStyle(
                      color: appThemeColors.grey10,
                      fontFamily: AppConstants.font,
                      letterSpacing: -0.2)),
            ],
          ),
        ),
        PopupMenuDivider(
            height: 1,
            color: widget.popupDividerColor ??
                appThemeColors.grey6),
        PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete_outline_outlined,
                  color: appThemeColors.error),
              SizedBox(width: 8.w),
              Text(AppConstants.delete.tr,
                  style: TextStyle(
                      color: appThemeColors.error,
                      fontFamily: AppConstants.font,
                      letterSpacing: -0.2)),
            ],
          ),
        ),
      ],
    ).then((value) async {
      if (value == 'edit') {
        _onEditPressed();
      } else if (value == 'bookmark') {
        Get.find<HomeController>()
            .toggleBookmarkStatus(widget.entry.id);
      } else if (value == 'share') {
        _onSharePressed();
      } else if (value == 'pdf') {
        final loadingToast = CustomToast.showLoadingToast(AppConstants.generatingPdf.tr);
        try {
          await PdfGenerator.generateAndSharePdf(widget.entry);
        } catch (e, stack) {
          debugPrint('PDF GENERATION FAILED: $e');
          debugPrint('STACK TRACE: $stack');
        } finally {
          loadingToast.close();
        }
      }
else if (value == 'delete') {
        _onDeletePressed();
      }
    });
  }
}

class _JournalTileContent extends StatelessWidget {
  final GlobalKey menuKey;
  final JournalEntry entry;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? dividerColor;
  final Color? footerTextColor;
  final Color? reflectionBackground;
  final bool showMenuIcon;
  final String plainText;
  final HomeController homeController;
  final VoidCallback onMenuPressed;

  const _JournalTileContent({
    required this.menuKey,
    required this.entry,
    required this.onTap,
    this.backgroundColor,
    this.dividerColor,
    this.footerTextColor,
    this.reflectionBackground,
    required this.showMenuIcon,
    required this.plainText,
    required this.homeController,
    required this.onMenuPressed,
  });

  @override
  Widget build(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);
    final hasMedia = entry.galleryImages.isNotEmpty ||
        entry.cameraPhotos.isNotEmpty;
    final hasAudio = entry.galleryAudios.isNotEmpty ||
        entry.recordings.isNotEmpty;
    final hasTopCard =
        hasMedia || entry.moodIndex != null || entry.location != null || hasAudio;
    final tileColor = backgroundColor ?? appThemeColors.grey6;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: tileColor,
          borderRadius: BorderRadius.circular(16.r),
        ),
        child:
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.all(2.w),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasTopCard)
                Padding(
                  padding: EdgeInsets.fromLTRB(0.w, 0.h, 0.w,
                      plainText.isNotEmpty ? 8.h : 0.h),
                  child: _buildMediaPreview(context, entry),
                ),
              if (plainText.isNotEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(10.w,
                      hasTopCard ? 2.h : 12.h, 10.w, 8.h),
                  child: Directionality(
                    textDirection: entry.useRtl
                        ? ui.TextDirection.rtl
                        : ui.TextDirection.ltr,
                    child: SizedBox(
                      width: double.infinity,
                      child: Text(
                        plainText,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        textAlign: entry.useRtl
                            ? TextAlign.right
                            : TextAlign.left,
                        style: TextStyle(
                          fontFamily: AppConstants.font,
                          fontWeight: FontWeight.w500,
                          fontSize: 16.sp,
                          color: appThemeColors.grey10,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                  ),
                ),
              if (entry.tags.isNotEmpty)
                Builder(builder: (context) {
                  final brightness = Theme.of(context).brightness;
                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                      10.w,
                      plainText.isNotEmpty ? 0 : (hasTopCard ? 10.h : 12.h),
                      10.w,
                      8.h,
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: entry.tags.map((tag) {
                          final baseColor =
                              AppTheme.getTagBaseColor(tag, brightness);
                          final lightColor =
                              AppTheme.getTagLightColor(tag, brightness);
                          return Padding(
                            padding: EdgeInsetsDirectional.only(end: 6.w),
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                  horizontal: 8.w, vertical: 2.h),
                              decoration: BoxDecoration(
                                color: baseColor,
                                borderRadius: BorderRadius.circular(12.r),
                              ),
                              child: Text(
                                tag,
                                style: TextStyle(
                                  color: lightColor,
                                  fontSize: 11.sp,
                                  fontWeight: FontWeight.w600,
                                  fontFamily: AppConstants.font,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
          SizedBox(height: 8.h),
          Container(
            padding: EdgeInsetsGeometry.fromLTRB(2.w, 4.h, 2.w, 0.h),
            decoration: BoxDecoration(
              color: tileColor,
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(16.r),
                bottomRight: Radius.circular(16.r),
              ),
              border: Border(
                top: BorderSide(
                  color: dividerColor ?? appThemeColors.grey5,
                  width: 1,
                ),
              ),
            ),
            child: _buildFooter(appThemeColors, context),
          ),
        ]),
      ),
    );
  }

  Widget _buildMediaPreview(BuildContext context, JournalEntry entry) {
    final allMedia = [
      ...entry.galleryImages,
      ...entry.cameraPhotos,
    ];
    return JournalCardGrid(
      mediaItems: allMedia,
      location: entry.location,
      moodIndex: entry.moodIndex,
      galleryAudios: entry.galleryAudios,
      recordings: entry.recordings,
    );
  }

  Widget _buildFooter(AppThemeColors appThemeColors, BuildContext context) {
    final hasFooterBadges =
        entry.isReflection || entry.isDraft || entry.isBookmarked;
    return Padding(
        padding: EdgeInsets.fromLTRB(10.w, 4.h, 10.w, 8.h),
        // [FIXED] Removed highly expensive `IntrinsicHeight` which causes heavy speculative layout thrashing per tile.
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      '${AppTranslations.formatDate(entry.createdAt, 'MMM d')}  •  ${AppTranslations.formatJm(entry.createdAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppConstants.font,
                        fontWeight: FontWeight.w500,
                        fontSize: 14.sp,
                        color: footerTextColor ?? appThemeColors.grey3,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  // [FIXED] Replaced `VerticalDivider` (which requires IntrinsicHeight) with a fixed Container.
                  if (hasFooterBadges) ...[
                    Container(
                      width: 1.w,
                      height: 16.h,
                      color: dividerColor ?? appThemeColors.grey5,
                      margin: EdgeInsets.symmetric(horizontal: 8.w),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (entry.isReflection)
                          Container(
                            margin: EdgeInsetsDirectional.only(
                              end: entry.isDraft ? 8.w : 0,
                            ),
                            padding: EdgeInsets.symmetric(
                                horizontal: 8.w, vertical: 2.h),
                            decoration: BoxDecoration(
                              color: reflectionBackground ??
                                  appThemeColors.grey5,
                              borderRadius: BorderRadius.circular(24.r),
                            ),
                            child: Text(
                              AppConstants.reflection.tr,
                              style: TextStyle(
                                color: appThemeColors.grey10,
                                fontSize: 12.sp,
                                fontFamily: AppConstants.font,
                                fontWeight: FontWeight.w500,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        if (entry.isDraft)
                          Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: 8.w, vertical: 2.h),
                            decoration: BoxDecoration(
                              color: reflectionBackground ??
                                  appThemeColors.grey5,
                              borderRadius: BorderRadius.circular(24.r),
                            ),
                            child: Text(
                              AppConstants.draft.tr,
                              style: TextStyle(
                                color: appThemeColors.grey10,
                                fontSize: 12.sp,
                                fontFamily: AppConstants.font,
                                fontWeight: FontWeight.w500,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        if (entry.isBookmarked)
                          Padding(
                            padding: EdgeInsetsDirectional.only(
                              start: entry.isReflection || entry.isDraft
                                  ? 8.w
                                  : 0,
                            ),
                            child: Icon(
                              Icons.bookmark_rounded,
                              color: appThemeColors.grey2,
                              size: 22.w,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (showMenuIcon)
              GestureDetector(
                key: menuKey,
                onTap: onMenuPressed,
                child: Icon(
                  Icons.more_horiz_rounded,
                  color: appThemeColors.grey1,
                  size: 28.w,
                ),
              ),
          ],
        ));
  }
}

// [FIXED] Vastly Optimized Media Thumbnail:
// 1. Completely bypassed async platform calls and `setState` blockages for Gallery Assets using native `AssetEntityImageProvider`.
// 2. Used highly performant native rendering (`cacheWidth: 300`) to avoid jitter during CustomScrollView rendering.
class MediaThumbnail extends StatefulWidget {
  final dynamic media; // Can be AssetEntity or CapturedPhoto
  final int maxDecodeSize;

  const MediaThumbnail({
    super.key,
    required this.media,
    this.maxDecodeSize = 350,
  });

  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  static final Map<String, String> _resolvedVideoThumbCache =
      <String, String>{};
  static const int _maxCachedVideoThumbs = 64;

  bool _isVideo = false;
  String? _imagePath;
  bool _isAssetEntity = false;

  @override
  void initState() {
    super.initState();
    _initMedia();
  }

  @override
  void didUpdateWidget(covariant MediaThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.media != widget.media) {
      _imagePath = null;
      _initMedia();
    }
  }

  Future<String> _getThumbnailPath(String originalPath) async {
    final tempDir = await getTemporaryDirectory();
    final fileName = p.basenameWithoutExtension(originalPath);
    return p.join(tempDir.path, '$fileName.thumb.jpg');
  }

  void _rememberVideoThumb(String videoPath, String thumbPath) {
    if (_resolvedVideoThumbCache.length >= _maxCachedVideoThumbs) {
      _resolvedVideoThumbCache.remove(_resolvedVideoThumbCache.keys.first);
    }
    _resolvedVideoThumbCache[videoPath] = thumbPath;
  }

  void _initMedia() {
    _isAssetEntity = widget.media is AssetEntity;

    if (_isAssetEntity) {
      final asset = widget.media as AssetEntity;
      _isVideo = asset.type == AssetType.video;
      // AssetEntityImageProvider handles native memory-efficient thumbnail loading automatically! Zero setState needed!
    } else if (widget.media is CapturedPhoto) {
      final photo = widget.media as CapturedPhoto;
      final path = photo.file.path;
      _isVideo = _isVideoFile(path);

      if (_isVideo) {
        final cached = _resolvedVideoThumbCache[path];
        if (cached != null) {
          _imagePath = cached;
        } else {
          _loadVideoThumbnail(path);
        }
      } else {
        // Skips async block entirely for local images captured from within the app
        _imagePath = path;
      }
    }
  }

  Future<void> _loadVideoThumbnail(String path) async {
    if (!mounted) return;

    final thumbPath = await _getThumbnailPath(path);
    final thumbFile = File(thumbPath);

    if (await thumbFile.exists()) {
      _rememberVideoThumb(path, thumbPath);
      if (mounted) {
        setState(() {
          _imagePath = thumbPath;
        });
      }
    } else {
      try {
        final data = await VideoThumbnail.thumbnailData(
          video: path,
          maxWidth: 400,
          quality: 75,
        );
        if (data != null) {
          await thumbFile.writeAsBytes(data);
          _rememberVideoThumb(path, thumbPath);
          if (mounted) {
            setState(() {
              _imagePath = thumbPath;
            });
          }
        }
      } catch (e) {
        debugPrint("Failed to generate video thumbnail: $e");
      }
    }
  }

  bool _isVideoFile(String path) {
    final lowercasedPath = path.toLowerCase();
    return lowercasedPath.endsWith('.mp4') ||
        lowercasedPath.endsWith('.mov') ||
        lowercasedPath.endsWith('.avi') ||
        lowercasedPath.endsWith('.wmv') ||
        lowercasedPath.endsWith('.mkv') ||
        lowercasedPath.endsWith('.m4v') ||
        lowercasedPath.endsWith('.webm');
  }

  @override
  Widget build(BuildContext context) {
    Widget? imageContent;
    final int decodeSize = widget.maxDecodeSize;

    if (_isAssetEntity) {
      imageContent = Image(
        image: AssetEntityImageProvider(
          widget.media as AssetEntity,
          isOriginal: false,
          thumbnailSize: ThumbnailSize.square(decodeSize),
          thumbnailFormat: ThumbnailFormat.jpeg,
        ),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            ColoredBox(color: AppTheme.colorsOf(context).grey4),
      );
    } else if (_imagePath != null) {
      imageContent = Image(
        image: ResizeImage(
          FileImage(File(_imagePath!)),
          width: decodeSize,
          height: decodeSize,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            ColoredBox(color: AppTheme.colorsOf(context).grey4),
      );
    }

    if (imageContent != null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          imageContent,
          if (_isVideo)
            Center(
              child: Icon(
                Icons.play_circle_fill_rounded,
                color: Colors.white.withOpacity(0.8),
                size: 48.sp,
              ),
            ),
        ],
      );
    }

    return Container(color: AppTheme.colorsOf(context).grey4);
  }
}