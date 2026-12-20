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
  String? _modelFamily;
  Future<void>? _loading;
  Future<void>? _unloading;
  Completer<void>? _nativeIdle;

  /// Generations run one at a time (the reply and the mood/title background
  /// tasks must never overlap on the native side).
  Future<void> _queue = Future<void>.value();
  int _fgEpoch = 0;
  int _activeFgCount = 0;
  bool _activeIsBackground = false;
  void Function()? _cancelActiveBackground;

  int _beginForegroundEpoch() {
    _fgEpoch++;
    if (_activeIsBackground) {
      _cancelActiveBackground?.call();
    }
    return _fgEpoch;
  }

  @override
  bool get isLoaded => _controller != null && _modelPath != null;

  @override
  String? get loadedModelPath => _modelPath;

  @override
  String? get loadedModelFamily => _modelFamily;

  static String? inferModelFamily(String modelPath, String? chatTemplate) {
    final lower = modelPath.toLowerCase();
    if (lower.contains('lfm2') || chatTemplate == 'chatml_plain') {
      return 'LFM2.5';
    }
    if (lower.contains('qwen3.5') ||
        lower.contains('qwen3_5') ||
        chatTemplate == 'chatml_kv') {
      return 'Qwen3.5';
    }
    if (lower.contains('qwen3') || chatTemplate == 'chatml') {
      return 'Qwen3';
    }
    if (lower.contains('llama-3') ||
        lower.contains('llama3') ||
        chatTemplate == 'llama3') {
      return 'Llama 3.2';
    }
    return null;
  }

  @override
  Future<void> load(
    String modelPath, {
    int contextSize = defaultContextSize,
    String? chatTemplate,
    String? modelFamily,
  }) async {
    final resolvedFamily = modelFamily ?? inferModelFamily(modelPath, chatTemplate);
    if (_modelPath == modelPath && _controller != null) {
      _template = chatTemplate;
      _modelFamily = resolvedFamily;
      return;
    }
    final inFlight = _loading;
    if (inFlight != null) {
      try {
        await inFlight;
      } catch (_) {}
      if (_modelPath == modelPath && _controller != null) return;
    }
    final task = _load(modelPath, contextSize, chatTemplate, resolvedFamily);
    _loading = task;
    try {
      await task;
    } finally {
      if (identical(_loading, task)) _loading = null;
    }
  }

  Future<void> _load(
    String modelPath,
    int contextSize,
    String? chatTemplate,
    String? modelFamily,
  ) async {
    await unload();
    final threads = threadsFor(Platform.numberOfProcessors);
    var controller = LlamaController();
    int gpuLayers = 0;
    try {
      final gpu = await controller.detectGpu().timeout(const Duration(seconds: 2));
      if (gpu.vulkanSupported && gpu.recommendedGpuLayers > 0) {
        gpuLayers = gpu.recommendedGpuLayers;
      }
    } catch (_) {}

    if (gpuLayers > 0) {
      try {
        await controller
            .loadModel(
              modelPath: modelPath,
              threads: threads,
              contextSize: contextSize,
              gpuLayers: gpuLayers,
            )
            .timeout(loadTimeout);
        _controller = controller;
        _modelPath = modelPath;
        _template = chatTemplate;
        _modelFamily = modelFamily;
        return;
      } catch (_) {
        try {
          await controller.dispose();
        } catch (_) {}
        controller = LlamaController();
      }
    }

    try {
      await controller
          .loadModel(
            modelPath: modelPath,
            threads: threads,
            contextSize: contextSize,
            gpuLayers: 0,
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
    _modelFamily = modelFamily;
  }

  @override
  Stream<String> generate(
    List<ReflectPromptMessage> messages,
    ReflectGenerationConfig config,
  ) {
    final epochAtCall = config.isBackground ? _fgEpoch : _beginForegroundEpoch();
    return _generateQueued(messages, config, epochAtCall);
  }

  Stream<String> _generateQueued(
    List<ReflectPromptMessage> messages,
    ReflectGenerationConfig config,
    int epochAtCall,
  ) async* {
    final controller = _controller;
    if (controller == null) {
      throw const ReflectInferenceException(
          ReflectFailure.loadFailed, 'Model is not loaded');
    }
    final isBackground = config.isBackground;
    bool bgPreempted() =>
        isBackground && (_activeFgCount > 0 || _fgEpoch != epochAtCall);
    if (bgPreempted()) return;

    if (!isBackground) _activeFgCount++;
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    var bgCanceled = false;
    try {
      await previous;
      if (bgPreempted() || bgCanceled) return;
      await _awaitNativeIdle(controller);
      if (bgPreempted() || bgCanceled) return;
      if (!identical(_controller, controller)) {
        throw const ReflectInferenceException(
            ReflectFailure.loadFailed, 'Model is not loaded');
      }
      if (bgPreempted() || bgCanceled) return;

      final prompt = ReflectChatFormat.build(
        applyNoThink(messages, _template),
        _template,
      );
      final nativeCompleter = Completer<void>();
      _nativeIdle = nativeCompleter;
      if (isBackground) {
        _activeIsBackground = true;
        _cancelActiveBackground = () {
          bgCanceled = true;
          unawaited(controller.stop().catchError((Object _) {}));
        };
      }
      final Stream<String> raw;
      try {
        raw = controller.generate(
          prompt: prompt,
          maxTokens: config.maxTokens,
          temperature: config.temperature,
          topP: config.topP,
          topK: config.topK,
          minP: config.minP,
          repeatPenalty: config.repeatPenalty,
          frequencyPenalty: config.frequencyPenalty,
          presencePenalty: config.presencePenalty,
          repeatLastN: config.repeatLastN,
          reusePrefix: !isBackground,
          preserveCache: isBackground,
          grammar: config.grammar,
        );
      } catch (e) {
        if (identical(_nativeIdle, nativeCompleter)) _nativeIdle = null;
        nativeCompleter.complete();
        throw ReflectInferenceException(ReflectFailure.generationFailed, e);
      }
      // LlamaController.generate uses a broadcast StreamController that closes
      // only when Kotlin delivers onDone/onError after nativeGenerate returns.
      // Tracking it here ensures we never start another nativeGenerate or call
      // dispose() while llama_decode is still active on the native thread.
      raw.listen(
        (_) {},
        onError: (_) {
          if (!nativeCompleter.isCompleted) nativeCompleter.complete();
          if (identical(_nativeIdle, nativeCompleter)) _nativeIdle = null;
        },
        onDone: () {
          if (!nativeCompleter.isCompleted) nativeCompleter.complete();
          if (identical(_nativeIdle, nativeCompleter)) _nativeIdle = null;
        },
        cancelOnError: true,
      );
      final guarded = guard.apply(raw, stopNative: controller.stop);
      final outStream =
          (_template == 'chatml' || _template == 'chatml_kv')
              ? stripThinking(guarded)
              : guarded;
      await for (final chunk in outStream) {
        if (bgPreempted() || bgCanceled) break;
        yield chunk;
      }
    } finally {
      if (!isBackground) {
        _activeFgCount--;
      } else {
        _activeIsBackground = false;
        _cancelActiveBackground = null;
      }
      done.complete();
    }
  }

  /// Waits for any in-flight native generation to exit `nativeGenerate` on the
  /// platform thread before issuing `clearContext`, another `generate`, or
  /// `dispose`. `LlamaController.stop()` resets `isGenerating` eagerly before
  /// the native thread returns, so relying on `isGenerating` alone is unsafe.
  Future<void> _awaitNativeIdle(LlamaController controller) async {
    final pending = _nativeIdle;
    if (pending != null && !pending.isCompleted) {
      await pending.future;
    }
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
  Future<void> warmUp(List<ReflectPromptMessage> prefixMessages) async {
    final controller = _controller;
    if (controller == null || prefixMessages.isEmpty || _activeFgCount > 0) {
      return;
    }
    final epochAtCall = _fgEpoch;
    bool preempted() => _activeFgCount > 0 || _fgEpoch != epochAtCall;

    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    var canceled = false;
    try {
      await previous;
      if (preempted() || canceled || !identical(_controller, controller)) return;
      await _awaitNativeIdle(controller);
      if (preempted() || canceled || !identical(_controller, controller)) return;

      final prompt = ReflectChatFormat.prefixOnly(
        applyNoThink(prefixMessages, _template),
        _template,
      );
      final nativeCompleter = Completer<void>();
      _nativeIdle = nativeCompleter;
      _activeIsBackground = true;
      _cancelActiveBackground = () {
        canceled = true;
        unawaited(controller.stop().catchError((Object _) {}));
      };
      try {
        await controller.warmUp(prompt);
      } catch (_) {
      } finally {
        if (!nativeCompleter.isCompleted) nativeCompleter.complete();
        if (identical(_nativeIdle, nativeCompleter)) _nativeIdle = null;
      }
    } finally {
      _activeIsBackground = false;
      _cancelActiveBackground = null;
      done.complete();
    }
  }

  @override
  Future<void> stop() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.stop();
    } catch (_) {}
  }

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
    _modelFamily = null;
    if (controller == null) return;
    try {
      await controller.stop();
    } catch (_) {}
    // Wait until nativeGenerate() returns from llama_decode before calling
    // dispose(), otherwise the plugin's 10s dispose timeout frees g_ctx/g_model
    // while ggml is still reading them on DefaultDispatch (SIGSEGV).
    final pending = _nativeIdle;
    if (pending != null && !pending.isCompleted) {
      try {
        await pending.future;
      } catch (_) {}
    }
    try {
      await controller.dispose();
    } catch (_) {}
  }
}
