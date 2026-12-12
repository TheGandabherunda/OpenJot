import 'dart:async';

import 'prompt_builder.dart';

class ReflectGenerationConfig {
  final double temperature;
  final double topP;
  final double repeatPenalty;
  final int maxTokens;

  const ReflectGenerationConfig({
    this.temperature = 0.65,
    this.topP = 0.90,
    this.repeatPenalty = 1.12,
    this.maxTokens = 180,
  });

  static const ReflectGenerationConfig text = ReflectGenerationConfig();
  static const ReflectGenerationConfig voice = ReflectGenerationConfig(maxTokens: 140);

  /// Used for the one retry after the output guard rejects a reply.
  static const ReflectGenerationConfig retry =
      ReflectGenerationConfig(temperature: 0.35);

  /// Short, near-deterministic output for the mood classifier.
  static const ReflectGenerationConfig classify =
      ReflectGenerationConfig(temperature: 0.1, maxTokens: 8);
}

/// The on-device model, behind an interface so the binding can be swapped
/// and tests can use a fake.
abstract class LlmEngine {
  bool get isLoaded;
  String? get loadedModelPath;

  /// [chatTemplate] is the prompt format of the model family ('llama3',
  /// 'chatml' for Qwen). Passed explicitly instead of guessed from the file
  /// name.
  Future<void> load(
    String modelPath, {
    int contextSize = 2048,
    String? chatTemplate,
  });

  /// Streams reply tokens. Cancel with [stop].
  Stream<String> generate(
    List<ReflectPromptMessage> messages,
    ReflectGenerationConfig config,
  );

  Future<void> stop();

  Future<void> unload();
}
