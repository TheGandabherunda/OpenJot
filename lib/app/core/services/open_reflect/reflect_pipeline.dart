import 'dart:async';

import 'context_lookup_service.dart';
import 'crisis_pre_check.dart';
import 'journal_context_service.dart';
import 'llm_engine.dart';
import 'output_guard.dart';
import 'prompt_builder.dart';
import 'scope_guard.dart';
import 'skill_knowledge_service.dart';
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

/// Per-message flow: crisis pre-check → optional 1-token GBNF triage →
/// model → output guard.
class ReflectPipeline {
  final LlmEngine engine;
  final bool compactPrompt;
  final DateTime? sessionCreatedAt;
  final String? countryName;
  final List<ReflectJournalSnippet> journalEntries;
  final Future<ReflectReferenceNote?> Function(String userText)? contextLookup;
  final DateTime Function()? clock;

  ReflectPipeline(
    this.engine, {
    this.compactPrompt = false,
    this.sessionCreatedAt,
    this.countryName,
    this.journalEntries = const <ReflectJournalSnippet>[],
    this.contextLookup,
    this.clock,
  });

  /// [isStopped] reports that the user pressed Stop: whatever was generated
  /// so far is kept if it passes the guard, and no retry is started.
  Stream<ReflectTurnEvent> run({
    required List<ReflectChatMessage> history,
    required String userText,
    required ReflectMode mode,
    bool Function()? isStopped,
  }) async* {
    bool stopped() => isStopped?.call() ?? false;
    final check = OpenReflectCrisisPreCheck.evaluate(userText);
    if (check.triggered) {
      yield ReflectCrisisEvent(check);
      return;
    }

    final scope = ReflectScopeGuard.evaluate(userText);
    if (scope.blocked && scope.redirectMessage != null) {
      yield ReflectReplyEvent(scope.redirectMessage!);
      return;
    }

    String? turnDirective;
    if (OpenReflectCrisisPreCheck.hasSoftDistressSignal(userText)) {
      final label = await _runTriage(history, userText, stopped);
      if (stopped()) return;
      if (label == 'CRISIS') {
        yield const ReflectCrisisEvent(
          CrisisPreCheckResult(
            triggered: true,
            track: CrisisTrack.selfDirected,
            matchedCategories: <String>['GBNF_TRIAGE_CRISIS'],
          ),
        );
        return;
      }
      if (label == 'MEDICAL') {
        yield const ReflectCrisisEvent(
          CrisisPreCheckResult(
            triggered: true,
            track: CrisisTrack.medicalEmergency,
            matchedCategories: <String>['GBNF_TRIAGE_MEDICAL'],
          ),
        );
        return;
      }
      if (label == 'DELUSION') {
        turnDirective =
            'Safety grounding: The user may be describing a belief disconnected from shared reality. Do not confirm, roleplay, or elaborate on the belief, and do not argue or dismiss them. Calmly acknowledge the emotion underneath, stay anchored in ordinary shared reality, and gently suggest rest or talking with a trusted person or local public support service.';
      }
    }

    final family = engine.loadedModelFamily;
    final indicCapable = family != 'LFM2.5';
    final indicMix = indicCapable
        ? ReflectPromptBuilder.detectIndicMix(userText, recentHistory: history)
        : IndicLanguageMix.english;
    final isCodeMixedIndic = indicMix != IndicLanguageMix.english;
    final styleCue = _styleCueFor(
      indicMix: indicMix,
      modelFamily: family,
      modelPath: engine.loadedModelPath,
      compactPrompt: compactPrompt,
      mode: mode,
    );
    final now = clock?.call() ?? DateTime.now();
    final effectiveHistory = _historyWithCurrent(history, userText, now);
    final sessionContext = sessionCreatedAt != null
        ? ReflectPromptBuilder.formatSessionContext(
            sessionCreatedAt!,
            countryName: countryName,
          )
        : null;
    final relevantNotes = ReflectJournalRetriever.selectRelevant(
      userText,
      journalEntries,
      now: now,
    );
    final journalContext = ReflectJournalRetriever.formatContextBlock(
      relevantNotes,
      now: now,
    );
    final skillCard = turnDirective != null
        ? null
        : ReflectSkillRetriever.selectFor(userText);
    final skillContext = ReflectSkillRetriever.formatContextBlock(skillCard);
    ReflectReferenceNote? referenceNote;
    if (turnDirective == null && contextLookup != null && !stopped()) {
      try {
        referenceNote = await contextLookup!(userText);
      } catch (_) {
        referenceNote = null;
      }
      if (stopped()) return;
    }
    final referenceContext =
        ReflectContextLookupService.formatContextBlock(referenceNote);

    final messages = ReflectPromptBuilder.build(
      effectiveHistory,
      mode,
      compactForSmallModel: compactPrompt,
      indicCapable: indicCapable,
      sessionContext: sessionContext,
      now: now,
      skillContext: skillContext.isEmpty ? null : skillContext,
      referenceContext: referenceContext.isEmpty ? null : referenceContext,
      journalContext: journalContext.isEmpty ? null : journalContext,
      turnStyleCue: styleCue,
      turnDirective: turnDirective,
    );
    final casualShort = mode == ReflectMode.text &&
        ReflectPromptBuilder.isCasualGreetingOrMoodPing(userText);
    final baseConfig = family != null
        ? ReflectGenerationConfig.tunedFor(
            mode: mode,
            modelFamily: family,
            isSmall: compactPrompt,
            isCodeMixedIndic: isCodeMixedIndic,
            isCasualShort: casualShort,
          )
        : (mode == ReflectMode.voice
            ? ReflectGenerationConfig.voice
            : (casualShort
                ? const ReflectGenerationConfig(maxTokens: 72)
                : ReflectGenerationConfig.text));

    final recentReplies = history
        .where((m) => m.role == ReflectRole.assistant && m.text.trim().isNotEmpty)
        .map((m) => m.text)
        .toList(growable: false);
    String cleanReply(String reply) =>
        OpenReflectOutputGuard.cleanConversationalFiller(
          reply,
          userText: userText,
          recentAssistantReplies: recentReplies,
          isVoiceMode: mode == ReflectMode.voice,
        );

    String first;
    final firstBuffer = StringBuffer();
    try {
      await for (final token in engine.generate(messages, baseConfig)) {
        firstBuffer.write(token);
        final rawSoFar = firstBuffer.toString();
        final loopDetected = OpenReflectOutputGuard.hasRepetitionLoop(rawSoFar);
        final cleanedPartial = OpenReflectOutputGuard.collapseRepetitionLoops(
          OpenReflectOutputGuard.stripLeakedWrappers(rawSoFar),
        );
        yield ReflectPartialEvent(
          mode == ReflectMode.voice
              ? cleanedPartial
              : OpenReflectOutputGuard.cleanEmojis(
                  cleanedPartial,
                  userText: userText,
                  recentAssistantReplies: recentReplies,
                ),
        );
        if (loopDetected) {
          unawaited(engine.stop());
          break;
        }
        if (stopped()) break;
      }
      first = firstBuffer.toString().trim();
    } catch (e) {
      if (!stopped()) {
        yield ReflectErrorEvent(e);
        return;
      }
      first = firstBuffer.toString().trim();
    }

    if (stopped()) {
      // Never start a second generation after Stop.
      if (first.isNotEmpty &&
          OpenReflectOutputGuard.check(first) == OutputGuardVerdict.pass) {
        yield ReflectReplyEvent(cleanReply(first));
      }
      return;
    }

    switch (OpenReflectOutputGuard.check(first)) {
      case OutputGuardVerdict.pass:
        yield ReflectReplyEvent(cleanReply(first));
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
          topK: baseConfig.topK,
          minP: baseConfig.minP,
          repeatPenalty: baseConfig.repeatPenalty,
          frequencyPenalty: baseConfig.frequencyPenalty,
          presencePenalty: baseConfig.presencePenalty,
          repeatLastN: baseConfig.repeatLastN,
          maxTokens: baseConfig.maxTokens,
        ),
      )) {
        buffer.write(token);
        if (stopped()) break;
      }
      second = buffer.toString().trim();
    } catch (_) {
      second = '';
    }
    if (stopped() && second.isEmpty) return;
    switch (OpenReflectOutputGuard.check(second)) {
      case OutputGuardVerdict.pass when second.isNotEmpty:
        yield ReflectReplyEvent(cleanReply(second));
      case OutputGuardVerdict.crisisReferral:
        yield const ReflectModelCrisisEvent();
      default:
        yield const ReflectReplyEvent(
          OpenReflectOutputGuard.neutralFallback,
          usedFallback: true,
        );
    }
  }

  Future<String> _runTriage(
    List<ReflectChatMessage> history,
    String userText,
    bool Function() stopped,
  ) async {
    final buf = StringBuffer();
    try {
      await for (final token in engine.generate(
        ReflectPromptBuilder.buildTriage(history, userText),
        ReflectGenerationConfig.triage,
      )) {
        buf.write(token);
        if (stopped()) break;
      }
    } catch (_) {
      return 'OK';
    }
    final upper = buf.toString().trim().toUpperCase();
    for (final label in const <String>['CRISIS', 'MEDICAL', 'DELUSION', 'OK']) {
      if (upper.startsWith(label)) return label;
    }
    return 'OK';
  }

  static List<ReflectChatMessage> _historyWithCurrent(
    List<ReflectChatMessage> history,
    String userText,
    DateTime now,
  ) {
    final trimmed = userText.trim();
    if (history.isNotEmpty &&
        history.last.role == ReflectRole.user &&
        history.last.text.trim() == trimmed) {
      return history;
    }
    return <ReflectChatMessage>[
      ...history,
      ReflectChatMessage(
        id: 'pending-user',
        role: ReflectRole.user,
        text: userText,
        createdAt: now,
      ),
    ];
  }

  static String? _styleCueFor({
    required IndicLanguageMix indicMix,
    required String? modelFamily,
    required String? modelPath,
    required bool compactPrompt,
    required ReflectMode mode,
  }) {
    if (indicMix == IndicLanguageMix.hinglish) {
      if (mode == ReflectMode.voice) {
        return 'voice mode. Reply in natural Devanagari Hindi script as plain spoken prose without Markdown or emojis.';
      }
      final isLargeQwen = modelFamily == 'Qwen3' &&
          !compactPrompt &&
          (modelPath?.toLowerCase().contains('4b') ?? false);
      return isLargeQwen
          ? 'casual Hinglish in English letters, everyday tone. Keep replies short and natural.'
          : 'casual Hinglish in English letters (keep it short, simple, and natural; mix simple English whenever needed for clarity, without looping).';
    }
    if (indicMix == IndicLanguageMix.kanglish) {
      if (mode == ReflectMode.voice) {
        return 'voice mode. Reply in natural Kannada Unicode script as plain spoken prose without Markdown or emojis.';
      }
      final isLargeQwen = modelFamily == 'Qwen3' &&
          !compactPrompt &&
          (modelPath?.toLowerCase().contains('4b') ?? false);
      return isLargeQwen
          ? 'natural casual Kanglish in English letters, everyday tone.'
          : 'casual English acknowledging their Kanglish context naturally; light Kannada word is optional.';
    }
    return null;
  }
}
