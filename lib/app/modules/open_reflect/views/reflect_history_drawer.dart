import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:smooth_corner/smooth_corner.dart';

import '../../../core/constants.dart';
import '../../../core/models/reflect_chat.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/widgets/app_alert_dialog.dart';
import '../../../core/widgets/progressive_edge_blur.dart';
import '../controllers/chat_history_controller.dart';
import '../widgets/reflect_palette.dart';

/// In-sheet history drawer: search, recency/mood grouping, and bottom settings
/// circular action button.
class ReflectHistoryDrawer extends StatefulWidget {
  final ChatHistoryController history;
  final String? activeChatId;
  final ValueChanged<String> onOpen;
  final VoidCallback onSettings;
  final bool blurEnabled;

  const ReflectHistoryDrawer({
    super.key,
    required this.history,
    required this.onOpen,
    required this.onSettings,
    this.activeChatId,
    this.blurEnabled = true,
  });

  @override
  State<ReflectHistoryDrawer> createState() => _ReflectHistoryDrawerState();
}

class _ReflectHistoryDrawerState extends State<ReflectHistoryDrawer> {
  late final TextEditingController _searchController =
      TextEditingController(text: widget.history.query.value);

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete(
      BuildContext context, ReflectChatSession chat) async {
    final ok = await showAppAlertDialog<bool>(
      context: context,
      title: ReflectStrings.deleteChatTitle.tr,
      message: ReflectStrings.deleteChatMessage.tr,
      actionsBuilder: (dialogContext) => <AppAlertAction>[
        AppAlertAction(
          label: AppConstants.cancel.tr,
          onPressed: () => Navigator.of(dialogContext).pop(false),
        ),
        AppAlertAction(
          label: AppConstants.delete.tr,
          isDestructive: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
    );
    if (ok == true) await widget.history.deleteChat(chat.id);
  }

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final textStyle =
        TextStyle(fontFamily: AppConstants.font, color: c.textPrimary);
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    final settingsSize = 42.w.clamp(38.0, 48.0);
    final settingsBottom = 14.h + bottomSafe;
    final blurHeight =
        (settingsSize + settingsBottom + 36.h).clamp(1.0, double.infinity);

    return Material(
      color: c.background,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                20.w,
                20.h.clamp(12.0, 24.0),
                16.w,
                14.h.clamp(10.0, 18.0),
              ),
              child: Text(
                ReflectStrings.openReflect,
                style: textStyle.copyWith(
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                14.w,
                0,
                14.w,
                10.h.clamp(6.0, 14.0),
              ),
              child: Obx(() {
                final hasQuery = widget.history.query.value.isNotEmpty;
                return TextField(
                  controller: _searchController,
                  onChanged: widget.history.setQuery,
                  style: textStyle.copyWith(fontSize: 14.5.sp),
                  cursorColor: c.accent,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIconConstraints: BoxConstraints(
                      minWidth: 42.w,
                      minHeight: 40.h.clamp(34.0, 44.0),
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 20.sp,
                      color: c.textSecondary,
                    ),
                    suffixIcon: hasQuery
                        ? IconButton(
                            tooltip: AppConstants.clear.tr,
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18.sp,
                              color: c.textSecondary,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              widget.history.setQuery('');
                            },
                          )
                        : null,
                    hintText: ReflectStrings.searchChats.tr,
                    hintStyle: textStyle.copyWith(
                      fontSize: 14.5.sp,
                      color: c.textSecondary,
                    ),
                    filled: true,
                    fillColor: c.raised,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14.w,
                      vertical: 11.h.clamp(8.0, 13.0),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999.r),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999.r),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999.r),
                      borderSide: BorderSide(color: c.divider),
                    ),
                  ),
                );
              }),
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Obx(() {
                      widget.history.chats.length; // rebuild on list changes
                      final groups = widget.history.groups();
                      return ListView(
                        padding: EdgeInsets.fromLTRB(
                          14.w,
                          4.h,
                          14.w,
                          settingsSize + settingsBottom + 20.h,
                        ),
                        children: [
                          if (groups.isEmpty)
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 14.w,
                                vertical: 28.h,
                              ),
                              child: Text(
                                (widget.history.query.value.isEmpty
                                        ? ReflectStrings.noChatsYet
                                        : ReflectStrings.noChatsMatch)
                                    .tr,
                                textAlign: TextAlign.center,
                                style: textStyle.copyWith(
                                  fontSize: 14.sp,
                                  color: c.textSecondary,
                                ),
                              ),
                            )
                          else
                            for (final g in groups) ...[
                              Padding(
                                padding: EdgeInsets.fromLTRB(12.w, 14.h, 12.w, 6.h),
                                child: Text(
                                  g.titleKey.tr,
                                  style: textStyle.copyWith(
                                    fontSize: 12.5.sp,
                                    fontWeight: FontWeight.w600,
                                    color: c.textSecondary,
                                  ),
                                ),
                              ),
                              Material(
                                color: c.raised,
                                shape: SmoothRectangleBorder(
                                  borderRadius: BorderRadius.circular(16.r),
                                  smoothness: 0.8,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (var i = 0; i < g.chats.length; i++) ...[
                                      if (i > 0)
                                        Padding(
                                          padding: EdgeInsetsDirectional.only(
                                            start: 14.w,
                                          ),
                                          child: Container(
                                            width: double.infinity,
                                            height: 0.6,
                                            color: c.divider,
                                          ),
                                        ),
                                      _DrawerChatRow(
                                        title: g.chats[i].title,
                                        selected:
                                            g.chats[i].id == widget.activeChatId,
                                        palette: c,
                                        onTap: () => widget.onOpen(g.chats[i].id),
                                        onDelete: () =>
                                            _confirmDelete(context, g.chats[i]),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                        ],
                      );
                    }),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: blurHeight,
                    child: IgnorePointer(
                      child: ProgressiveEdgeBlur(
                        edge: ProgressiveBlurEdge.bottom,
                        sigma: 16,
                        curve: Curves.easeInOut,
                        enabled: widget.blurEnabled,
                        fallbackColor: c.background.withValues(alpha: 0.78),
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    start: 16.w,
                    bottom: settingsBottom,
                    child: Tooltip(
                      message: ReflectStrings.reflectSettings.tr,
                      child: Material(
                        color: c.badgeFill,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: widget.onSettings,
                          customBorder: const CircleBorder(),
                          child: SizedBox(
                            width: settingsSize,
                            height: settingsSize,
                            child: Icon(
                              Icons.settings_rounded,
                              size: 21.sp,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrawerChatRow extends StatelessWidget {
  final String title;
  final bool selected;
  final ReflectPalette palette;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _DrawerChatRow({
    required this.title,
    required this.selected,
    required this.palette,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.badgeFill : palette.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onDelete,
        splashColor: palette.highlight,
        highlightColor: palette.highlight,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: 46.h),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(14.w, 8.h, 10.w, 8.h),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppConstants.font,
                      fontSize: 15.sp,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                SizedBox(width: 8.w),
                Tooltip(
                  message: AppConstants.delete.tr,
                  child: Material(
                    color: selected ? palette.raised : palette.badgeFill,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onDelete,
                      customBorder: const CircleBorder(),
                      child: SizedBox(
                        width: 32.w.clamp(28.0, 36.0),
                        height: 32.w.clamp(28.0, 36.0),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          size: 16.5.sp,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
