import 'dart:async';

import 'prompt_builder.dart';

/// Why a reply could not be produced. Mapped to a short message in the UI.
enum ReflectFailure { loadFailed, timedOut, generationFailed }

class ReflectInferenceException implements Exception {
  final ReflectFailure kind;
  final Object? cause;

  const ReflectInferenceException(this.kind, [this.cause]);

  @override
  String toString() =>
      'ReflectInferenceException(${kind.name}${cause == null ? '' : ': $cause'})';
}

/// Exact prompt text for the model families in the catalog. The prompt is
/// built here (not by the plugin's template guesser) so the format, the
/// thinking switch and the stop tokens are under our control.
class ReflectChatFormat {
  ReflectChatFormat._();

  static const String imStart = '<|im_start|>';
  static const String imEnd = '<|im_end|>';

  /// What Qwen3's own chat template emits for `enable_thinking=false`: an
  /// empty, already-closed think block. With it in the prompt the model
  /// starts the visible reply at once instead of reasoning in hidden tokens.
  static const String qwenNoThinkPrefill = '<think>\n\n</think>\n\n';

  /// Generation stops at any of these (the native loop also stops on the
  /// model's end-of-generation token; this is the second line of defence).
  static const List<String> stopSequences = <String>[
    '<|im_end|>',
    '<|endoftext|>',
    '<|im_start|>',
    '<|eot_id|>',
    '<|start_header_id|>',
  ];

  /// Control tokens typed by a user must never reach the tokenizer as real
  /// control tokens (the native side parses special tokens in the prompt).
  static String _safe(String text) => text.replaceAll('<|', '< |').trim();

  /// Qwen3 / ChatML:
  /// `<|im_start|>role\ncontent<|im_end|>\n` … `<|im_start|>assistant\n`
  /// followed by the empty think block.
  static String chatml(List<ReflectPromptMessage> messages) =>
      '${_chatmlPrefix(messages)}${imStart}assistant\n$qwenNoThinkPrefill';

  /// Qwen3.5 (hybrid Gated DeltaNet): keeps `<think>\n\n</think>\n\n` on every
  /// assistant turn so multi-turn prompts stay a strict prefix of the cached
  /// KV + recurrent state without forcing full state resets.
  static String chatmlKv(List<ReflectPromptMessage> messages) =>
      '${_chatmlKvPrefix(messages)}${imStart}assistant\n$qwenNoThinkPrefill';

  /// Standard non-thinking ChatML (LFM2.5 / Qwen2.5): no `<think>` blocks.
  static String chatmlPlain(List<ReflectPromptMessage> messages) =>
      '${_chatmlPrefix(messages)}${imStart}assistant\n';

  /// Llama 3. The tokenizer adds `<|begin_of_text|>` itself.
  static String llama3(List<ReflectPromptMessage> messages) =>
      '${_llama3Prefix(messages)}<|start_header_id|>assistant<|end_header_id|>\n\n';

  static String _chatmlPrefix(List<ReflectPromptMessage> messages) {
    final b = StringBuffer();
    for (final m in messages) {
      b
        ..write(imStart)
        ..write(m.role)
        ..write('\n')
        ..write(_safe(m.content))
        ..write(imEnd)
        ..write('\n');
    }
    return b.toString();
  }

  static String _chatmlKvPrefix(List<ReflectPromptMessage> messages) {
    final b = StringBuffer();
    for (final m in messages) {
      b
        ..write(imStart)
        ..write(m.role)
        ..write('\n');
      if (m.role == 'assistant') {
        b.write(qwenNoThinkPrefill);
      }
      b
        ..write(_safe(m.content))
        ..write(imEnd)
        ..write('\n');
    }
    return b.toString();
  }

  static String _llama3Prefix(List<ReflectPromptMessage> messages) {
    final b = StringBuffer();
    for (final m in messages) {
      b.write('<|start_header_id|>${m.role}<|end_header_id|>\n\n'
          '${_safe(m.content)}<|eot_id|>');
    }
    return b.toString();
  }

  /// Serializes only complete [messages] without appending an assistant
  /// generation header, for KV-cache system-prompt warm-up.
  static String prefixOnly(List<ReflectPromptMessage> messages, String? template) =>
      switch (template) {
        'llama3' => _llama3Prefix(messages),
        'chatml_kv' => _chatmlKvPrefix(messages),
        _ => _chatmlPrefix(messages),
      };

  static String build(List<ReflectPromptMessage> messages, String? template) =>
      switch (template) {
        'llama3' => llama3(messages),
        'chatml_kv' => chatmlKv(messages),
        'chatml_plain' => chatmlPlain(messages),
        _ => chatml(messages),
      };
}

/// Wraps the raw token stream from the native engine:
/// - ends at the first stop sequence (and stops native generation),
/// - fails with [ReflectFailure.timedOut] when no token arrives in time,
///   when tokens stall, or when the whole reply takes too long,
/// - aborts if the model opens a hidden reasoning block anyway and stays in
///   it (it would burn CPU while showing nothing).
/// Every failure also stops native generation, so a stuck reply never keeps
/// the CPU busy.
class ReflectTokenGuard {
  /// Covers loading the prompt on a slow phone (several hundred tokens).
  final Duration firstTokenTimeout;
  final Duration stallTimeout;
  final Duration totalTimeout;
  final List<String> stops;
  final int maxHiddenThinkTokens;

  const ReflectTokenGuard({
    this.firstTokenTimeout = const Duration(seconds: 90),
    this.stallTimeout = const Duration(seconds: 30),
    this.totalTimeout = const Duration(seconds: 180),
    this.stops = ReflectChatFormat.stopSequences,
    this.maxHiddenThinkTokens = 48,
  });

  Stream<String> apply(
    Stream<String> tokens, {
    required Future<void> Function() stopNative,
  }) {
    late final StreamController<String> out;
    StreamSubscription<String>? sub;
    Timer? idle;
    Timer? total;
    var finished = false;
    var gotToken = false;
    var pending = '';
    var raw = '';
    var thinkTokens = 0;

    void stopQuietly() {
      unawaited(Future<void>.sync(stopNative).catchError((Object _) {}));
    }

    void finish({Object? error, bool stopEngine = false}) {
      if (finished) return;
      finished = true;
      idle?.cancel();
      total?.cancel();
      unawaited(sub?.cancel());
      if (stopEngine || error != null) stopQuietly();
      if (error != null) {
        out.addError(error);
      } else if (pending.isNotEmpty) {
        out.add(pending);
      }
      pending = '';
      unawaited(out.close());
    }

    void armIdle() {
      idle?.cancel();
      idle = Timer(
        gotToken ? stallTimeout : firstTokenTimeout,
        () => finish(error: const ReflectInferenceException(ReflectFailure.timedOut)),
      );
    }

    void onToken(String token) {
      if (finished) return;
      gotToken = true;
      armIdle();
      raw += token;

      final opened = raw.lastIndexOf('<think>');
      if (opened >= 0 && opened > raw.lastIndexOf('</think>')) {
        thinkTokens++;
        if (thinkTokens > maxHiddenThinkTokens) {
          finish(
            error: const ReflectInferenceException(
                ReflectFailure.generationFailed, 'hidden reasoning'),
          );
          return;
        }
      }

      pending += token;
      final hit = _firstStop(pending);
      if (hit >= 0) {
        pending = pending.substring(0, hit);
        finish(stopEngine: true);
        return;
      }
      // Hold back a possible half-received stop sequence.
      final hold = _partialStopSuffix(pending);
      final emit = pending.substring(0, pending.length - hold);
      pending = pending.substring(pending.length - hold);
      if (emit.isNotEmpty) out.add(emit);
    }

    out = StreamController<String>(
      onListen: () {
        total = Timer(
          totalTimeout,
          () => finish(error: const ReflectInferenceException(ReflectFailure.timedOut)),
        );
        armIdle();
        sub = tokens.listen(
          onToken,
          onError: (Object e) => finish(
            error: e is ReflectInferenceException
                ? e
                : ReflectInferenceException(ReflectFailure.generationFailed, e),
          ),
          onDone: finish,
        );
      },
      onCancel: () {
        if (finished) return null;
        // The reader went away (Stop, new chat, sheet closed): the native
        // loop must not keep generating for nobody.
        finished = true;
        idle?.cancel();
        total?.cancel();
        stopQuietly();
        return sub?.cancel();
      },
    );
    return out.stream;
  }

  int _firstStop(String text) {
    var best = -1;
    for (final s in stops) {
      final i = text.indexOf(s);
      if (i >= 0 && (best < 0 || i < best)) best = i;
    }
    return best;
  }

  int _partialStopSuffix(String text) {
    var longest = 0;
    for (final s in stops) {
      for (var n = s.length - 1; n > longest; n--) {
        if (text.length >= n && text.endsWith(s.substring(0, n))) {
          longest = n;
          break;
        }
      }
    }
    return longest;
  }
}
