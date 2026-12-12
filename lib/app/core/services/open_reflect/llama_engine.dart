import 'dart:async';
import 'dart:io';

import 'package:llama_flutter_android/llama_flutter_android.dart';

import 'llm_engine.dart';
import 'prompt_builder.dart';

/// [LlmEngine] backed by llama.cpp through llama_flutter_android. The model
/// runs on the plugin's native thread; tokens arrive as a stream, so the UI
/// thread is never blocked.
class LlamaEngine implements LlmEngine {
  LlamaController? _controller;
  String? _modelPath;
  String? _template;

  @override
  bool get isLoaded => _controller != null && _modelPath != null;

  @override
  String? get loadedModelPath => _modelPath;

  @override
  Future<void> load(
    String modelPath, {
    int contextSize = 2048,
    String? chatTemplate,
  }) async {
    if (_modelPath == modelPath && _controller != null) return;
    await unload();
    final controller = LlamaController();
    // Leave cores for the UI and the OS on low-end phones.
    final threads = (Platform.numberOfProcessors - 2).clamp(2, 6);
    await controller.loadModel(
      modelPath: modelPath,
      threads: threads,
      contextSize: contextSize,
    );
    _controller = controller;
    _modelPath = modelPath;
    _template = chatTemplate;
  }

  @override
  Stream<String> generate(
    List<ReflectPromptMessage> messages,
    ReflectGenerationConfig config,
  ) {
    final controller = _controller;
    if (controller == null) {
      return Stream<String>.error(StateError('Model is not loaded'));
    }
    final isChatMl = _template == 'chatml';
    final raw = controller.generateChat(
      messages: <ChatMessage>[
        for (final m in applyNoThink(messages, _template))
          ChatMessage(role: m.role, content: m.content),
      ],
      template: _template,
      temperature: config.temperature,
      topP: config.topP,
      repeatPenalty: config.repeatPenalty,
      maxTokens: config.maxTokens,
    );
    // Belt and braces: even with thinking off, Qwen3 sometimes emits empty
    // or stray think tags; never show or speak them.
    return isChatMl ? stripThinking(raw) : raw;
  }

  /// Turns Qwen3's thinking mode off so it never spends the phone's token
  /// budget on hidden reasoning. Qwen3 honours the `/no_think` switch in the
  /// most recent user turn (and in the system prompt), so it is added to both.
  /// Only the prompt sent to the model changes; stored chat text is untouched.
  /// Other chat templates are returned unchanged.
  static List<ReflectPromptMessage> applyNoThink(
    List<ReflectPromptMessage> messages,
    String? template,
  ) {
    if (template != 'chatml') return messages;
    final lastUser = messages.lastIndexWhere((m) => m.role == 'user');
    return <ReflectPromptMessage>[
      for (var i = 0; i < messages.length; i++)
        if (messages[i].role == 'system' || i == lastUser)
          ReflectPromptMessage(messages[i].role, '${messages[i].content}\n/no_think')
        else
          messages[i],
    ];
  }

  /// Drops any `<think>…</think>` block (and the blank lines after it) from a
  /// token stream, even when the tags are split across tokens. A stray
  /// closing `</think>` with no opening tag (Qwen3 with thinking disabled
  /// often starts its reply with one) is removed too.
  static Stream<String> stripThinking(Stream<String> tokens) =>
      _stripStrayClose(_stripThinkBlocks(tokens));

  static Stream<String> _stripStrayClose(Stream<String> tokens) async* {
    const tag = '</think>';
    var buffer = '';
    var started = false;
    String lead(String s) => started ? s : s.trimLeft();
    await for (final token in tokens) {
      buffer = (buffer + token).replaceAll(tag, '');
      final hold = _partialTagSuffix(buffer, tag);
      final emit = lead(buffer.substring(0, buffer.length - hold));
      buffer = buffer.substring(buffer.length - hold);
      if (emit.isNotEmpty) {
        started = true;
        yield emit;
      }
    }
    final rest = lead(buffer);
    if (rest.isNotEmpty) yield rest;
  }

  static Stream<String> _stripThinkBlocks(Stream<String> tokens) async* {
    var buffer = '';
    var inThink = false;
    var started = false;
    await for (final token in tokens) {
      buffer += token;
      while (true) {
        if (inThink) {
          final end = buffer.indexOf('</think>');
          if (end < 0) {
            // Keep only a tail long enough to hold a split closing tag.
            if (buffer.length > 8) buffer = buffer.substring(buffer.length - 8);
            break;
          }
          buffer = buffer.substring(end + '</think>'.length);
          inThink = false;
          continue;
        }
        final start = buffer.indexOf('<think>');
        if (start >= 0) {
          final before = buffer.substring(0, start);
          if (before.isNotEmpty) {
            yield started ? before : before.trimLeft();
            started = started || before.trim().isNotEmpty;
          }
          buffer = buffer.substring(start + '<think>'.length);
          inThink = true;
          continue;
        }
        // Hold back a possible partial "<think" at the end.
        final hold = _partialTagSuffix(buffer, '<think>');
        final emit = buffer.substring(0, buffer.length - hold);
        buffer = buffer.substring(buffer.length - hold);
        if (emit.isNotEmpty) {
          final out = started ? emit : emit.trimLeft();
          if (out.isNotEmpty) {
            yield out;
            started = true;
          }
        }
        break;
      }
    }
    if (!inThink && buffer.isNotEmpty) {
      final out = started ? buffer : buffer.trimLeft();
      if (out.isNotEmpty) yield out;
    }
  }

  static int _partialTagSuffix(String text, String tag) {
    for (var n = tag.length - 1; n > 0; n--) {
      if (text.length >= n && text.endsWith(tag.substring(0, n))) return n;
    }
    return 0;
  }

  @override
  Future<void> stop() async {
    await _controller?.stop();
  }

  @override
  Future<void> unload() async {
    final controller = _controller;
    _controller = null;
    _modelPath = null;
    _template = null;
    if (controller != null) {
      try {
        await controller.stop();
      } catch (_) {}
      await controller.dispose();
    }
  }
}
