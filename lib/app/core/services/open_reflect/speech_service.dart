import 'dart:async';

import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Why listening could not start.
enum SpeechStartResult { started, unavailable, permissionDenied, error }

/// Voice input through the phone's own recogniser. On-device recognition is
/// requested first; if the phone has no offline model for the language, it
/// falls back to the phone's normal recogniser (the user is told this once,
/// in the privacy notice, before first use).
class SpeechService {
  final SpeechToText _stt = SpeechToText();
  bool _initialised = false;
  bool _available = false;

  /// True if the last session ran fully on-device.
  bool lastWasOnDevice = false;

  void Function(String status)? onStatus;

  bool get isListening => _stt.isListening;

  Future<bool> ensureInitialised() async {
    if (_initialised) return _available;
    _initialised = true;
    try {
      _available = await _stt.initialize(
        onStatus: (s) => onStatus?.call(s),
        onError: _onError,
      );
    } catch (_) {
      _available = false;
    }
    return _available;
  }

  SpeechRecognitionError? lastError;
  void _onError(SpeechRecognitionError e) => lastError = e;

  /// Picks the best recogniser locale for [preferred] (e.g. 'kn-IN'), falling
  /// back to the same language in any region, then the phone default.
  Future<String?> resolveLocale(String? preferred) async {
    if (preferred == null) return null;
    final want = preferred.replaceAll('-', '_').toLowerCase();
    final lang = want.split('_').first;
    try {
      final locales = await _stt.locales();
      String? sameLanguage;
      for (final l in locales) {
        final id = l.localeId.replaceAll('-', '_').toLowerCase();
        if (id == want) return l.localeId;
        if (sameLanguage == null && id.split('_').first == lang) {
          sameLanguage = l.localeId;
        }
      }
      return sameLanguage;
    } catch (_) {
      return null;
    }
  }

  /// Starts listening. [onWords] gets partial and final text; [onFinal] fires
  /// once with the final text when the user stops speaking.
  Future<SpeechStartResult> listen({
    required void Function(String words) onWords,
    required void Function(String words) onFinal,
    String? localeId,
  }) async {
    if (!await ensureInitialised()) return SpeechStartResult.unavailable;
    lastError = null;

    void handle(SpeechRecognitionResult r) {
      onWords(r.recognizedWords);
      if (r.finalResult) onFinal(r.recognizedWords);
    }

    Future<bool> attempt({required bool onDevice}) async {
      try {
        await _stt.listen(
          onResult: handle,
          listenOptions: SpeechListenOptions(
            onDevice: onDevice,
            partialResults: true,
            listenMode: ListenMode.dictation,
            cancelOnError: true,
            localeId: localeId,
            pauseFor: const Duration(seconds: 3),
            listenFor: const Duration(seconds: 60),
          ),
        );
        // Give the recogniser a moment to report an immediate failure (no
        // offline model for this language).
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return lastError == null || _stt.isListening;
      } catch (_) {
        return false;
      }
    }

    if (await attempt(onDevice: true)) {
      lastWasOnDevice = true;
      return SpeechStartResult.started;
    }
    final err = lastError?.errorMsg ?? '';
    if (err.contains('permission')) return SpeechStartResult.permissionDenied;
    lastError = null;
    if (await attempt(onDevice: false)) {
      lastWasOnDevice = false;
      return SpeechStartResult.started;
    }
    return (lastError?.errorMsg ?? '').contains('permission')
        ? SpeechStartResult.permissionDenied
        : SpeechStartResult.error;
  }

  Future<void> stop() => _stt.stop();

  Future<void> cancel() => _stt.cancel();
}
