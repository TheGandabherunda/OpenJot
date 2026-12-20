import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:smooth_corner/smooth_corner.dart';

import '../../../core/constants.dart';
import '../../../core/open_reflect_strings.dart';
import 'reflect_palette.dart';

/// Chat message item:
/// - User prompts sit on the end edge inside a smooth raised chat bubble.
/// - Assistant replies render on the start edge inside a subtle chat reply
///   bubble with a header-matched split-pill copy & read-aloud bar below.
class ReflectMessageBubble extends StatefulWidget {
  final String text;
  final bool fromUser;

  /// Null hides the action row (user messages, or while streaming).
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
  State<ReflectMessageBubble> createState() => _ReflectMessageBubbleState();
}

class _ReflectMessageBubbleState extends State<ReflectMessageBubble> {
  bool _copied = false;
  Timer? _copiedReset;

  @override
  void dispose() {
    _copiedReset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedReset?.cancel();
    _copiedReset = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final dir = Directionality.of(context);

    if (widget.fromUser) {
      return Padding(
        padding: EdgeInsets.only(top: 12.h, bottom: 4.h),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 0.78.sw),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: c.userBubble,
                shape: SmoothRectangleBorder(
                  borderRadius: BorderRadiusDirectional.only(
                    topStart: Radius.circular(20.r),
                    topEnd: Radius.circular(20.r),
                    bottomStart: Radius.circular(20.r),
                    bottomEnd: Radius.circular(7.r),
                  ).resolve(dir),
                  smoothness: 0.8,
                ),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 15.w, vertical: 10.5.h),
                child: SelectableText(
                  widget.text,
                  style: TextStyle(
                    fontFamily: AppConstants.font,
                    fontSize: 15.sp,
                    height: 1.44,
                    color: c.userBubbleText,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final double actionHeight = 32.w.clamp(30.0, 36.0);
    final double actionWidth = 38.w.clamp(34.0, 42.0);
    final outerRadius = Radius.circular(actionHeight / 2);
    final innerRadius = Radius.circular(7.r);

    return Padding(
      padding: EdgeInsets.only(top: 4.h, bottom: widget.onPlay == null ? 6.h : 8.h),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 0.85.sw),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: c.replyBubble,
                  shape: SmoothRectangleBorder(
                    borderRadius: BorderRadiusDirectional.only(
                      topStart: Radius.circular(20.r),
                      topEnd: Radius.circular(20.r),
                      bottomEnd: Radius.circular(20.r),
                      bottomStart: Radius.circular(7.r),
                    ).resolve(dir),
                    smoothness: 0.8,
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 15.w, vertical: 11.h),
                  child: SelectableText(
                    widget.text,
                    style: TextStyle(
                      fontFamily: AppConstants.font,
                      fontSize: 15.sp,
                      height: 1.48,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.onPlay != null) ...[
              SizedBox(height: 6.h),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ReplyActionPillButton(
                    tooltip: MaterialLocalizations.of(context).copyButtonLabel,
                    width: actionWidth,
                    height: actionHeight,
                    color: c.replyBubble,
                    borderRadius: BorderRadiusDirectional.only(
                      topStart: outerRadius,
                      bottomStart: outerRadius,
                      topEnd: innerRadius,
                      bottomEnd: innerRadius,
                    ).resolve(dir),
                    onTap: _copy,
                    child: Icon(
                      _copied ? Icons.check_rounded : Icons.copy_rounded,
                      size: 15.5.sp.clamp(14.0, 18.0),
                      color: _copied ? c.accent : c.textSecondary,
                    ),
                  ),
                  SizedBox(width: 3.w.clamp(2.0, 4.0)),
                  _ReplyActionPillButton(
                    tooltip: (widget.isPlaying
                            ? ReflectStrings.stopPlayback
                            : ReflectStrings.playReply)
                        .tr,
                    width: actionWidth,
                    height: actionHeight,
                    color: c.replyBubble,
                    borderRadius: widget.isPlaying
                        ? BorderRadius.circular(actionHeight / 2)
                        : BorderRadiusDirectional.only(
                            topStart: innerRadius,
                            bottomStart: innerRadius,
                            topEnd: outerRadius,
                            bottomEnd: outerRadius,
                          ).resolve(dir),
                    onTap: widget.onPlay!,
                    child: Icon(
                      widget.isPlaying
                          ? Icons.stop_rounded
                          : Icons.volume_up_outlined,
                      size: 17.sp.clamp(15.0, 19.0),
                      color: widget.isPlaying ? c.accent : c.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReplyActionPillButton extends StatelessWidget {
  final String tooltip;
  final double width;
  final double height;
  final Color color;
  final BorderRadius borderRadius;
  final VoidCallback onTap;
  final Widget child;

  const _ReplyActionPillButton({
    required this.tooltip,
    required this.width,
    required this.height,
    required this.color,
    required this.borderRadius,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<BorderRadius?>(
      tween: BorderRadiusTween(end: borderRadius),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, animatedRadius, content) {
        final resolved = animatedRadius ?? borderRadius;
        return Tooltip(
          message: tooltip,
          child: Material(
            color: color,
            borderRadius: resolved,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              borderRadius: resolved,
              child: content,
            ),
          ),
        );
      },
      child: SizedBox(
        width: width,
        height: height,
        child: Center(child: child),
      ),
    );
  }
}
