import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../core/constants.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/theme.dart';

/// One chat message. User messages sit on the right in the primary colour;
/// replies sit on the left with a play button for read-aloud.
class ReflectMessageBubble extends StatelessWidget {
  final String text;
  final bool fromUser;

  /// Null hides the play button (user messages, or while streaming).
  final VoidCallback? onPlay;
  final bool isPlaying;

  const ReflectMessageBubble({
    super.key,
    required this.text,
    required this.fromUser,
    this.onPlay,
    this.isPlaying = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: 0.78.sw),
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: fromUser ? c.primary : c.grey2,
        borderRadius: BorderRadiusDirectional.only(
          topStart: Radius.circular(18.r),
          topEnd: Radius.circular(18.r),
          bottomStart: Radius.circular(fromUser ? 18.r : 6.r),
          bottomEnd: Radius.circular(fromUser ? 6.r : 18.r),
        ),
      ),
      child: SelectableText(
        text,
        style: TextStyle(
          fontFamily: AppConstants.font,
          fontSize: 15.sp,
          height: 1.45,
          color: fromUser ? c.onPrimary : c.grey10,
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4.h),
      child: Row(
        mainAxisAlignment: fromUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(child: bubble),
          if (!fromUser && onPlay != null)
            IconButton(
              tooltip: (isPlaying ? ReflectStrings.stopPlayback : ReflectStrings.playReply).tr,
              onPressed: onPlay,
              iconSize: 20.sp,
              color: c.grey7,
              constraints: BoxConstraints(minWidth: 44.w, minHeight: 44.w),
              icon: Icon(isPlaying ? Icons.stop_circle_outlined : Icons.volume_up_rounded),
            ),
        ],
      ),
    );
  }
}
