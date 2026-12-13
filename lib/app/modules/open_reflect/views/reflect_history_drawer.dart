import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../core/constants.dart';
import '../../../core/models/reflect_chat.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/app_alert_dialog.dart';
import '../controllers/chat_history_controller.dart';
import '../widgets/reflect_palette.dart';

/// In-sheet history: search, grouping (mood or recency) and delete.
class ReflectHistoryDrawer extends StatelessWidget {
  final ChatHistoryController history;
  final String? activeChatId;
  final ValueChanged<String> onOpen;
  final VoidCallback onSettings;

  const ReflectHistoryDrawer({
    super.key,
    required this.history,
    required this.onOpen,
    required this.onSettings,
    this.activeChatId,
  });

  Future<void> _confirmDelete(BuildContext context, ReflectChatSession chat) async {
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
    if (ok == true) await history.deleteChat(chat.id);
  }

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final textStyle = TextStyle(fontFamily: AppConstants.font, color: c.textPrimary);
    return Material(
      color: c.background,
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 8.h),
              child: TextField(
                onChanged: history.setQuery,
                style: textStyle.copyWith(fontSize: 15.sp),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search_rounded, color: c.textSecondary),
                  hintText: ReflectStrings.searchChats.tr,
                  hintStyle: textStyle.copyWith(fontSize: 15.sp, color: c.textSecondary),
                  filled: true,
                  fillColor: c.raised,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14.r),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Obx(() {
                history.chats.length; // rebuild on list changes
                final groups = history.groups();
                if (groups.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: EdgeInsets.all(24.w),
                      child: Text(
                        (history.query.value.isEmpty
                                ? ReflectStrings.noChatsYet
                                : ReflectStrings.noChatsMatch)
                            .tr,
                        textAlign: TextAlign.center,
                        style: textStyle.copyWith(fontSize: 14.sp, color: c.textSecondary),
                      ),
                    ),
                  );
                }
                return ListView(
                  padding: EdgeInsets.only(bottom: 12.h),
                  children: [
                    for (final g in groups) ...[
                      Padding(
                        padding: EdgeInsets.fromLTRB(20.w, 14.h, 20.w, 6.h),
                        child: Text(
                          g.titleKey.tr.toUpperCase(),
                          style: textStyle.copyWith(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      for (final chat in g.chats)
                        ListTile(
                          selected: chat.id == activeChatId,
                          selectedTileColor: c.raised,
                          contentPadding: EdgeInsetsDirectional.only(start: 20.w, end: 4.w),
                          title: Text(
                            chat.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textStyle.copyWith(fontSize: 15.sp),
                          ),
                          subtitle: chat.moodTag == null
                              ? null
                              : Text(
                                  chat.moodTag!.tr,
                                  style: textStyle.copyWith(fontSize: 12.5.sp, color: c.textSecondary),
                                ),
                          onTap: () => onOpen(chat.id),
                          trailing: IconButton(
                            tooltip: AppConstants.delete.tr,
                            constraints: BoxConstraints(minWidth: 44.w, minHeight: 44.w),
                            icon: Icon(Icons.delete_outline_rounded, color: c.textSecondary),
                            onPressed: () => _confirmDelete(context, chat),
                          ),
                        ),
                    ],
                  ],
                );
              }),
            ),
            Divider(height: 1, color: c.control),
            ListTile(
              leading: Icon(Icons.tune_rounded, color: c.textSecondary),
              title: Text(
                ReflectStrings.reflectSettings.tr,
                style: textStyle.copyWith(fontSize: 15.sp),
              ),
              onTap: onSettings,
            ),
          ],
        ),
      ),
    );
  }
}
