import 'dart:async';

import 'crisis_pre_check.dart';
import 'llm_engine.dart';
import 'output_guard.dart';
import 'prompt_builder.dart';
import '../../models/reflect_chat.dart';

/// What happened to one user message.
sealed class ReflectTurnEvent {
  const ReflectTurnEvent();
}

/// Layer 1 fired: the model was never called.
class ReflectCrisisEvent extends ReflectTurnEvent {
  final CrisisPreCheckResult result;
  const ReflectCrisisEvent(this.result);
}

/// Streaming text so far (already guarded only at the end).
class ReflectPartialEvent extends ReflectTurnEvent {
  final String textSoFar;
  const ReflectPartialEvent(this.textSoFar);
}

/// Final reply after the output guard.
class ReflectReplyEvent extends ReflectTurnEvent {
  final String text;

  /// True when the guard replaced the reply with the neutral fallback.
  final bool usedFallback;
  const ReflectReplyEvent(this.text, {this.usedFallback = false});
}

/// The model itself steered to crisis support: show the verified card
/// instead of its text.
class ReflectModelCrisisEvent extends ReflectTurnEvent {
  const ReflectModelCrisisEvent();
}

class ReflectErrorEvent extends ReflectTurnEvent {
  final Object error;
  const ReflectErrorEvent(this.error);
}

/// Per-message flow: crisis pre-check → model → output guard.
class ReflectPipeline {
  final LlmEngine engine;
  final bool compactPrompt;

  ReflectPipeline(this.engine, {this.compactPrompt = false});

  Stream<ReflectTurnEvent> run({
    required List<ReflectChatMessage> history,
    required String userText,
    required ReflectMode mode,
  }) async* {
    final check = OpenReflectCrisisPreCheck.evaluate(userText);
    if (check.triggered) {
      yield ReflectCrisisEvent(check);
      return;
    }

    final messages = ReflectPromptBuilder.build(
      history,
      mode,
      compactForSmallModel: compactPrompt,
    );
    final baseConfig = mode == ReflectMode.voice
        ? ReflectGenerationConfig.voice
        : ReflectGenerationConfig.text;

    String first;
    try {
      final buffer = StringBuffer();
      await for (final token in engine.generate(messages, baseConfig)) {
        buffer.write(token);
        yield ReflectPartialEvent(buffer.toString());
      }
      first = buffer.toString().trim();
    } catch (e) {
      yield ReflectErrorEvent(e);
      return;
    }

    switch (OpenReflectOutputGuard.check(first)) {
      case OutputGuardVerdict.pass:
        yield ReflectReplyEvent(first);
        return;
      case OutputGuardVerdict.crisisReferral:
        yield const ReflectModelCrisisEvent();
        return;
      case OutputGuardVerdict.clinicalLabel:
        break;
    }

    // One low-temperature retry, then the neutral fallback.
    String second;
    try {
      final buffer = StringBuffer();
      await for (final token in engine.generate(
        messages,
        ReflectGenerationConfig(
          temperature: ReflectGenerationConfig.retry.temperature,
          topP: baseConfig.topP,
          repeatPenalty: baseConfig.repeatPenalty,
          maxTokens: baseConfig.maxTokens,
        ),
      )) {
        buffer.write(token);
      }
      second = buffer.toString().trim();
    } catch (_) {
      second = '';
    }
    switch (OpenReflectOutputGuard.check(second)) {
      case OutputGuardVerdict.pass when second.isNotEmpty:
        yield ReflectReplyEvent(second);
      case OutputGuardVerdict.crisisReferral:
        yield const ReflectModelCrisisEvent();
      default:
        yield const ReflectReplyEvent(
          OpenReflectOutputGuard.neutralFallback,
          usedFallback: true,
        );
    }
  }
}
