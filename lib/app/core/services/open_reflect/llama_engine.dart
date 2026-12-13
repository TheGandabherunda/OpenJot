import 'dart:async';
import 'dart:io';

import 'package:llama_flutter_android/llama_flutter_android.dart';

import 'inference_guard.dart';
import 'llm_engine.dart';
import 'prompt_builder.dart';

/// [LlmEngine] backed by llama.cpp through llama_flutter_android. The model
/// runs on the plugin's native thread; tokens arrive as a stream, so the UI
/// thread is never blocked.
class LlamaEngine implements LlmEngine {
  /// Never more than 4 threads: using every core (including the big ones)
  /// is what makes phones heat up and the UI stutter.
  static const int maxThreads = 4;
  static const int defaultContextSize = 2048;
  static const Duration loadTimeout = Duration(seconds: 120);

  static int threadsFor(int cores) => cores.clamp(1, maxThreads);

  final ReflectTokenGuard guard;

  LlamaEngine({this.guard = const ReflectTokenGuard()});

  LlamaController? _controller;
  String? _modelPath;
  String? _template;
  Future<void>? _loading;

  /// Generations run one at a time (the reply and the mood classifier must
  /// never overlap on the native side).
  Future<void> _queue = Future<void>.value();

  @override
  bool get isLoaded => _controller != null && _modelPath != null;

  @override
  String? get loadedModelPath => _modelPath;

  @override
  Future<void> load(
    String modelPath, {
    int contextSize = defaultContextSize,
    String? chatTemplate,
  }) async {
    if (_modelPath == modelPath && _controller != null) {
      _template = chatTemplate;
      return;
    }
    final inFlight = _loading;
    if (inFlight != null) {
      try {
        await inFlight;
      } catch (_) {}
      if (_modelPath == modelPath && _controller != null) return;
    }
    final task = _load(modelPath, contextSize, chatTemplate);
    _loading = task;
    try {
      await task;
    } finally {
      if (identical(_loading, task)) _loading = null;
    }
  }

  Future<void> _load(String modelPath, int contextSize, String? chatTemplate) async {
    await unload();
    final controller = LlamaController();
    try {
      await controller
          .loadModel(
            modelPath: modelPath,
            threads: threadsFor(Platform.numberOfProcessors),
            contextSize: contextSize,
          )
          .timeout(loadTimeout);
    } catch (e) {
      try {
        await controller.dispose();
      } catch (_) {}
      throw ReflectInferenceException(ReflectFailure.loadFailed, e);
    }
    _controller = controller;
    _modelPath = modelPath;
    _template = chatTemplate;
  }

  @override
  Stream<String> generate(
    List<ReflectPromptMessage> messages,
    ReflectGenerationConfig config,
  ) async* {
    final controller = _controller;
    if (controller == null) {
      throw const ReflectInferenceException(
          ReflectFailure.loadFailed, 'Model is not loaded');
    }
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    try {
      await previous;
      await _waitUntilIdle(controller);
      // Every turn sends the whole recent conversation, so whatever is left
      // in the model's memory from the last turn must go: otherwise the
      // history is fed twice and the context fills up turn after turn.
      try {
        await controller.clearContext();
      } catch (_) {}

      final prompt = ReflectChatFormat.build(
        applyNoThink(messages, _template),
        _template,
      );
      final Stream<String> raw;
      try {
        raw = controller.generate(
          prompt: prompt,
          maxTokens: config.maxTokens,
          temperature: config.temperature,
          topP: config.topP,
          repeatPenalty: config.repeatPenalty,
        );
      } catch (e) {
        throw ReflectInferenceException(ReflectFailure.generationFailed, e);
      }
      final guarded = guard.apply(raw, stopNative: controller.stop);
      yield* _template == 'chatml' ? stripThinking(guarded) : guarded;
    } finally {
      done.complete();
    }
  }

  /// After a stop, the plugin reports the end of the previous generation a
  /// moment later; starting the next one before that is refused.
  static Future<void> _waitUntilIdle(LlamaController controller) async {
    for (var i = 0; controller.isGenerating && i < 30; i++) {
      if (i == 10) await controller.stop();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Qwen3 also honours `/no_think` in the latest user turn and the system
  /// prompt; added on top of the empty think block in the prompt. Only the
  /// prompt sent to the model changes; stored chat text is untouched. Other
  /// chat templates are returned unchanged.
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

  /// Backstop only: drops any `<think>…</think>` block and stray closing
  /// tags if the model emits one despite the prefilled empty block.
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
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.stop();
    } catch (_) {}
  }

  Future<void>? _unloading;

  /// Safe to call repeatedly: callers share one unload, and a load that
  /// starts meanwhile waits for it (the native side holds one model at a
  /// time, so loading while the old one is still being freed must not
  /// happen).
  @override
  Future<void> unload() {
    final running = _unloading;
    if (running != null) return running;
    final task = _unload();
    _unloading = task;
    return task.whenComplete(() {
      if (identical(_unloading, task)) _unloading = null;
    });
  }

  Future<void> _unload() async {
    // A load still in progress would otherwise finish after this and leave
    // the model in memory with the sheet already closed.
    final inFlight = _loading;
    if (inFlight != null) {
      try {
        await inFlight;
      } catch (_) {}
    }
    final controller = _controller;
    _controller = null;
    _modelPath = null;
    _template = null;
    if (controller == null) return;
    try {
      await controller.stop();
    } catch (_) {}
    try {
      // Waits (bounded) for the native loop to exit before freeing memory.
      await controller.dispose();
    } catch (_) {}
  }
}
