import 'dart:async';

import 'package:open_jot/app/core/services/open_reflect/llm_engine.dart';
import 'package:open_jot/app/core/services/open_reflect/prompt_builder.dart';

/// Scripted model for tests. Each generate() call pops the next reply and
/// streams it word by word; every call is recorded.
class FakeLlmEngine implements LlmEngine {
  final List<String> replies;
  final List<List<ReflectPromptMessage>> calls = <List<ReflectPromptMessage>>[];
  final List<List<ReflectPromptMessage>> warmUps =
      <List<ReflectPromptMessage>>[];
  final List<ReflectGenerationConfig> configs = <ReflectGenerationConfig>[];
  bool loaded = true;
  int stops = 0;

  FakeLlmEngine(this.replies);

  int get generateCalls => calls.length;

  @override
  bool get isLoaded => loaded;

  @override
  String? get loadedModelPath => loaded ? '/fake/model.gguf' : null;

  @override
  String? get loadedModelFamily => loaded ? modelFamily : null;

  String? template;
  String? modelFamily;

  @override
  Future<void> load(
    String modelPath, {
    int contextSize = 2048,
    String? chatTemplate,
    String? modelFamily,
  }) async {
    loaded = true;
    template = chatTemplate;
    if (modelFamily != null) this.modelFamily = modelFamily;
  }

  @override
  Stream<String> generate(
    List<ReflectPromptMessage> messages,
    ReflectGenerationConfig config,
  ) async* {
    calls.add(messages);
    configs.add(config);
    final reply = replies.isEmpty ? '' : replies.removeAt(0);
    final words = reply.split(' ');
    for (var i = 0; i < words.length; i++) {
      yield i == 0 ? words[i] : ' ${words[i]}';
    }
  }

  @override
  Future<void> warmUp(List<ReflectPromptMessage> prefixMessages) async =>
      warmUps.add(prefixMessages);

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> unload() async => loaded = false;
}
