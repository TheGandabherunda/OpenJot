import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';

import 'voice_sanitizer.dart';

/// Reads replies aloud with the phone's own text-to-speech engine. Text is
/// stripped of Markdown and emoji, and the voice language follows the script
/// of the text (Kannada, Devanagari, or the app language for Latin text).
class TtsService {
  final FlutterTts _tts = FlutterTts();
  bool _ready = false;
  String? _currentLanguage;

  /// Called when a language voice is missing (e.g. no Kannada voice).
  void Function(String language)? onMissingVoice;

  Future<void> _ensureReady() async {
    if (_ready) return;
    _ready = true;
    await _tts.awaitSpeakCompletion(true);
    await _tts.setSpeechRate(0.45);
  }

  Future<bool> _useLanguage(String language) async {
    if (_currentLanguage == language) return true;
    final available = await _tts.isLanguageAvailable(language);
    if (available != true) {
      onMissingVoice?.call(language);
      return false;
    }
    await _tts.setLanguage(language);
    _currentLanguage = language;
    return true;
  }

  /// Speaks [text] and completes when speaking finishes.
  Future<void> speak(String text, {String latinLanguage = 'en-US'}) async {
    final clean = VoiceSanitizer.sanitize(text);
    if (clean.isEmpty) return;
    await _ensureReady();
    final language = VoiceSanitizer.ttsLanguageFor(
      VoiceSanitizer.detectScript(clean),
      latinDefault: latinLanguage,
    );
    if (!await _useLanguage(language)) {
      // Never read Kannada or Hindi text with an English voice; it would be
      // unintelligible. The UI shows the "install a voice" hint instead.
      if (language != latinLanguage) return;
    }
    await _tts.speak(clean);
  }

  Future<void> stop() async {
    if (!_ready) return;
    await _tts.stop();
  }
}
