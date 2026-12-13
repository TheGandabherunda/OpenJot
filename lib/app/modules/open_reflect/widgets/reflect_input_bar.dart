import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../core/constants.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/theme.dart';
import 'reflect_palette.dart';

/// Text field with mic (speech-to-text), send/stop, and the voice-mode button.
class ReflectInputBar extends StatefulWidget {
  final bool generating;
  final bool listening;
  final bool enabled;
  final ValueChanged<String> onSend;
  final VoidCallback onStop;
  final VoidCallback onMic;
  final VoidCallback onVoiceMode;

  /// Live dictation text to show in the field while listening.
  final String? dictation;

  const ReflectInputBar({
    super.key,
    required this.generating,
    required this.listening,
    required this.onSend,
    required this.onStop,
    required this.onMic,
    required this.onVoiceMode,
    this.enabled = true,
    this.dictation,
  });

  @override
  State<ReflectInputBar> createState() => _ReflectInputBarState();
}

class _ReflectInputBarState extends State<ReflectInputBar> {
  final TextEditingController _text = TextEditingController();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      final has = _text.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
  }

  @override
  void didUpdateWidget(covariant ReflectInputBar old) {
    super.didUpdateWidget(old);
    final d = widget.dictation;
    if (d != null && d != old.dictation) {
      _text.value = TextEditingValue(
        text: d,
        selection: TextSelection.collapsed(offset: d.length),
      );
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    widget.onSend(t);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final iconBox = BoxConstraints(minWidth: 44.w, minHeight: 44.w);
    return Container(
      padding: EdgeInsets.fromLTRB(8.w, 6.h, 8.w, 6.h),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(24.r),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            tooltip: ReflectStrings.voiceMode.tr,
            onPressed: widget.enabled && !widget.generating ? widget.onVoiceMode : null,
            constraints: iconBox,
            icon: Icon(Icons.graphic_eq_rounded, color: c.textSecondary),
          ),
          Expanded(
            child: TextField(
              controller: _text,
              enabled: widget.enabled,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              keyboardType: TextInputType.multiline,
              style: TextStyle(fontFamily: AppConstants.font, fontSize: 15.sp, color: c.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: (widget.listening ? ReflectStrings.listening : ReflectStrings.messageHint).tr,
                hintStyle: TextStyle(fontFamily: AppConstants.font, fontSize: 15.sp, color: c.textSecondary),
                contentPadding: EdgeInsets.symmetric(vertical: 12.h),
              ),
            ),
          ),
          if (!_hasText && !widget.generating)
            IconButton(
              tooltip: (widget.listening ? ReflectStrings.stopVoiceInput : ReflectStrings.startVoiceInput).tr,
              onPressed: widget.enabled ? widget.onMic : null,
              constraints: iconBox,
              icon: Icon(
                widget.listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                color: widget.listening ? c.accent : c.textSecondary,
              ),
            ),
          if (widget.generating)
            IconButton(
              tooltip: ReflectStrings.stop.tr,
              onPressed: widget.onStop,
              constraints: iconBox,
              icon: Icon(Icons.stop_circle_rounded, color: c.accent),
            )
          else if (_hasText)
            IconButton(
              tooltip: ReflectStrings.send.tr,
              onPressed: widget.enabled ? _send : null,
              constraints: iconBox,
              icon: Icon(Icons.arrow_upward_rounded, color: c.onAccent),
              style: IconButton.styleFrom(backgroundColor: c.accent),
            ),
        ],
      ),
    );
  }
}
