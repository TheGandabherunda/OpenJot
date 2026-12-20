import 'dart:async';

import 'prompt_builder.dart';

class ReflectGenerationConfig {
  final double temperature;
  final double topP;
  final int topK;
  final double minP;
  final double repeatPenalty;
  final double frequencyPenalty;
  final double presencePenalty;
  final int repeatLastN;
  final int maxTokens;

  /// Background jobs (chat title, mood tag, safety triage) yield immediately
  /// whenever a user reply is requested so they never delay the next turn.
  final bool isBackground;

  /// Optional GBNF grammar string constrained at native decode time (`root`).
  final String? grammar;

  const ReflectGenerationConfig({
    this.temperature = 0.65,
    this.topP = 0.90,
    this.topK = 40,
    this.minP = 0.0,
    this.repeatPenalty = 1.12,
    this.frequencyPenalty = 0.0,
    this.presencePenalty = 0.0,
    this.repeatLastN = 64,
    this.maxTokens = 180,
    this.isBackground = false,
    this.grammar,
  });

  static const String triageGrammar =
      'root ::= "OK" | "CRISIS" | "MEDICAL" | "DELUSION"';

  static const ReflectGenerationConfig text = ReflectGenerationConfig();
  static const ReflectGenerationConfig voice = ReflectGenerationConfig(maxTokens: 140);

  /// Used for the one retry after the output guard rejects a reply.
  static const ReflectGenerationConfig retry =
      ReflectGenerationConfig(temperature: 0.35);

  /// Short, near-deterministic output for the mood classifier.
  static const ReflectGenerationConfig classify =
      ReflectGenerationConfig(temperature: 0.1, maxTokens: 8, isBackground: true);

  /// Short, focused summary output for the chat title.
  static const ReflectGenerationConfig title =
      ReflectGenerationConfig(temperature: 0.2, repeatPenalty: 1.1, maxTokens: 12, isBackground: true);

  /// Stateless 1-token GBNF safety triage; preserves conversation KV cache.
  static const ReflectGenerationConfig triage = ReflectGenerationConfig(
    temperature: 0.0,
    topP: 1.0,
    topK: 1,
    minP: 0.0,
    repeatPenalty: 1.0,
    presencePenalty: 0.0,
    maxTokens: 4,
    isBackground: true,
    grammar: triageGrammar,
  );

  /// Returns model-family tuned sampling parameters for a user reply turn.
  static ReflectGenerationConfig tunedFor({
    required ReflectMode mode,
    String? modelFamily,
    bool isSmall = false,
    bool isCodeMixedIndic = false,
    bool isCasualShort = false,
  }) {
    final maxTokens = switch (mode) {
      ReflectMode.voice => isCasualShort ? 72 : 140,
      ReflectMode.text => isCasualShort ? 72 : (isSmall ? 220 : 280),
    };
    switch (modelFamily) {
      case 'LFM2.5':
        return ReflectGenerationConfig(
          temperature: 0.65,
          topP: 0.92,
          topK: 50,
          minP: 0.05,
          repeatPenalty: 1.08,
          frequencyPenalty: 0.0,
          presencePenalty: 0.10,
          repeatLastN: 64,
          maxTokens: maxTokens,
        );
      case 'Qwen3.5':
      case 'Qwen3':
        // Keep sampling warm enough to avoid degenerate repetition loops on
        // Romanized Indic turns while nudging repeatPenalty up on code-mixed
        // text so 1.7B weights don't echo phrases endlessly.
        return ReflectGenerationConfig(
          temperature: isCodeMixedIndic ? 0.68 : 0.76,
          topP: isCodeMixedIndic ? 0.85 : 0.90,
          topK: isCodeMixedIndic ? 30 : 40,
          minP: isCodeMixedIndic ? 0.05 : 0.03,
          repeatPenalty: isCodeMixedIndic ? 1.12 : 1.05,
          frequencyPenalty: 0.0,
          presencePenalty: isCodeMixedIndic ? 0.35 : 0.40,
          repeatLastN: isCodeMixedIndic ? 96 : 64,
          maxTokens: maxTokens,
        );
      default:
        return ReflectGenerationConfig(
          temperature: 0.68,
          topP: 0.90,
          topK: 40,
          minP: 0.05,
          repeatPenalty: 1.10,
          frequencyPenalty: 0.0,
          presencePenalty: 0.0,
          repeatLastN: 64,
          maxTokens: maxTokens,
        );
    }
  }
}

/// The on-device model, behind an interface so the binding can be swapped
/// and tests can use a fake.
abstract class LlmEngine {
  bool get isLoaded;
  String? get loadedModelPath;
  String? get loadedModelFamily;

  /// [chatTemplate] is the prompt format of the model family ('llama3',
  /// 'chatml' for Qwen3, 'chatml_kv' for Qwen3.5, 'chatml_plain' for
  /// LFM2.5 / non-thinking ChatML). Passed explicitly instead of guessed.
  Future<void> load(
    String modelPath, {
    int contextSize = 2048,
    String? chatTemplate,
    String? modelFamily,
  });

  /// Streams reply tokens. Cancel with [stop].
  Stream<String> generate(
    List<ReflectPromptMessage> messages,
    ReflectGenerationConfig config,
  );

  /// Pre-evaluates [prefixMessages] into the KV cache with 0 output tokens
  /// so the next turn reuses the cached prefix without re-encoding it.
  Future<void> warmUp(List<ReflectPromptMessage> prefixMessages) async {}

  Future<void> stop();

  Future<void> unload();
}
