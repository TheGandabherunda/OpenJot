import 'dart:async';

import 'package:get/get.dart';

import '../../../core/models/reflect_chat.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/services/open_reflect/crisis_pre_check.dart';
import '../../../core/services/open_reflect/output_guard.dart';
import '../../../core/services/open_reflect/prompt_builder.dart';
import '../../../core/services/open_reflect/speech_service.dart';
import '../../../core/services/open_reflect/tts_service.dart';
import '../../../core/services/open_reflect/voice_sanitizer.dart';
import 'open_reflect_controller.dart';

enum VoicePhase { idle, listening, thinking, speaking }

/// Speech-to-speech loop: listen → send (crisis check first, as for typed
/// text) → speak the reply sentence by sentence while it streams → listen
/// again. A crisis stops the loop and speaks the calm support script.
class VoiceModeController extends GetxController {
  final OpenReflectController chat;
  final SpeechService speech;
  final TtsService tts;
  final String? Function() speechLocale;
  final String Function() latinVoiceLanguage;

  VoiceModeController({
    required this.chat,
    required this.speech,
    required this.tts,
    required this.speechLocale,
    required this.latinVoiceLanguage,
  });

  final Rx<VoicePhase> phase = VoicePhase.idle.obs;
  final RxString heard = ''.obs;
  final RxBool active = false.obs;
  final RxnString problemKey = RxnString();

  Worker? _streamWorker;

  /// Leading part of the reply already queued for speech (left-trimmed).
  String _spokenUpTo = '';

  /// Set when a streamed sentence fails the output guard.
  bool _streamHalted = false;
  Future<void> _speechQueue = Future<void>.value();

  Future<void> start() async {
    if (active.value) return;
    active.value = true;
    problemKey.value = null;
    await _listen();
  }

  Future<void> stop() async {
    active.value = false;
    _streamWorker?.dispose();
    _streamWorker = null;
    await speech.cancel();
    await tts.stop();
    await chat.stopGenerating();
    phase.value = VoicePhase.idle;
  }

  Future<void> _listen() async {
    if (!active.value) return;
    heard.value = '';
    phase.value = VoicePhase.listening;
    final locale = await speech.resolveLocale(speechLocale());
    final result = await speech.listen(
      localeId: locale,
      onWords: (w) => heard.value = w,
      onFinal: (w) => unawaited(_onFinal(w)),
    );
    switch (result) {
      case SpeechStartResult.started:
        break;
      case SpeechStartResult.permissionDenied:
        problemKey.value = ReflectStrings.micPermissionNeeded;
        await stop();
      case SpeechStartResult.unavailable || SpeechStartResult.error:
        problemKey.value = ReflectStrings.speechUnavailable;
        await stop();
    }
  }

  Future<void> _onFinal(String words) async {
    if (!active.value) return;
    final text = words.trim();
    if (text.isEmpty) {
      await _listen();
      return;
    }
    phase.value = VoicePhase.thinking;
    _spokenUpTo = '';
    _streamHalted = false;
    _speechQueue = Future<void>.value();
    _streamWorker?.dispose();
    _streamWorker = ever<String>(chat.streamingText, _speakNewSentences);

    await chat.send(text, mode: ReflectMode.voice);
    _streamWorker?.dispose();
    _streamWorker = null;
    if (!active.value) return;

    final last = chat.session.value?.messages.lastOrNull;
    if (last?.role == ReflectRole.support) {
      // Crisis: stop the loop and speak the calm script once.
      final track = chat.lastCrisisTrack.value;
      final script = switch (track) {
        CrisisTrack.medicalEmergency => ReflectStrings.supportMedicalSpoken,
        CrisisTrack.harmToOthers => ReflectStrings.supportOthersSpoken,
        _ => ReflectStrings.supportSelfSpoken,
      };
      phase.value = VoicePhase.speaking;
      await tts.speak(script.tr, latinLanguage: latinVoiceLanguage());
      active.value = false;
      phase.value = VoicePhase.idle;
      return;
    }

    // Speak whatever the stream had not finished, using the guarded final
    // reply. If the guard replaced the reply, what was already spoken came
    // from passing sentences only; the replacement is spoken after it.
    if (last?.role == ReflectRole.assistant) {
      final finalText = last!.text.trim();
      final continues = finalText.startsWith(_spokenUpTo);
      _enqueue(continues ? finalText.substring(_spokenUpTo.length) : finalText);
    }
    await _speechQueue;
    if (active.value) await _listen();
  }

  void _speakNewSentences(String streamed) {
    if (!active.value || _streamHalted) return;
    final text = streamed.trimLeft();
    if (text.length <= _spokenUpTo.length || !text.startsWith(_spokenUpTo)) return;
    final pending = text.substring(_spokenUpTo.length);
    final split = VoiceSanitizer.takeSentences(pending);
    if (split.sentences.isEmpty) return;
    final batch = split.sentences.join(' ');
    // The output guard runs on each sentence BEFORE it is spoken. The first
    // flagged sentence halts streamed speech for this reply; only the final
    // guarded reply (fallback or Support Card) is spoken after that.
    if (OpenReflectOutputGuard.check(batch) != OutputGuardVerdict.pass) {
      _streamHalted = true;
      return;
    }
    final consumed = pending.length - split.remainder.length;
    _spokenUpTo = text.substring(0, _spokenUpTo.length + consumed);
    _enqueue(batch);
  }

  void _enqueue(String text) {
    if (text.trim().isEmpty) return;
    phase.value = VoicePhase.speaking;
    _speechQueue = _speechQueue.then((_) async {
      if (!active.value) return;
      await tts.speak(text, latinLanguage: latinVoiceLanguage());
    });
  }

  @override
  void onClose() {
    unawaited(stop());
    super.onClose();
  }
}
