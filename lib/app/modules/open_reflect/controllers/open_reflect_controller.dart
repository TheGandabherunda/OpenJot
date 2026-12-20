import 'dart:async';

import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../core/models/reflect_chat.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/services/open_reflect/chat_title_generator.dart';
import '../../../core/services/open_reflect/context_lookup_service.dart';
import '../../../core/services/open_reflect/crisis_pre_check.dart';
import '../../../core/services/open_reflect/inference_guard.dart';
import '../../../core/services/open_reflect/journal_context_service.dart';
import '../../../core/services/open_reflect/llm_engine.dart';
import '../../../core/services/open_reflect/prompt_builder.dart';
import '../../../core/services/open_reflect/reflect_chat_repository.dart';
import '../../../core/services/open_reflect/reflect_pipeline.dart';
import '../../../core/services/open_reflect/scope_guard.dart';

/// Which screen the sheet shows.
enum ReflectPage { chat, settings, models }

/// State of the OpenReflect sheet: the active chat, sending, the temporary
/// chat and the crisis lock.
class OpenReflectController extends GetxController {
  final ReflectChatRepository repository;
  final LlmEngine engine;
  final bool Function() defaultTemporary;

  /// ~1B models get the compact single-mode prompt. Read at send time so a
  /// model change in the model manager applies to the next message.
  final bool Function() useCompactPrompt;

  /// Loads the selected model before the first reply. Returns false when no
  /// usable model is downloaded; throws [ReflectInferenceException] when
  /// loading fails. Null means the engine is ready (tests).
  final Future<bool> Function()? prepareModel;

  /// Current user country/region name (e.g. 'India'), injected only when
  /// the turn explicitly asks about local date or location.
  final String? Function()? countryName;

  /// Optional snapshot of non-draft journal snippets for relevance-gated retrieval.
  final List<ReflectJournalSnippet> Function()? journalEntries;

  /// Optional opt-in term-only factual context lookup (OFF by default).
  final Future<ReflectReferenceNote?> Function(String userText)? contextLookup;

  /// Called after a persistent chat gains a turn (mood classifier hook).
  final void Function(ReflectChatSession session)? onPersistentTurn;

  /// Called after any non-crisis reply completes (including temporary chats,
  /// which remain in memory only).
  final void Function(ReflectChatSession session, {required bool temporary})?
      onReplyFinished;

  OpenReflectController({
    required this.repository,
    required this.engine,
    required this.defaultTemporary,
    this.useCompactPrompt = _never,
    this.prepareModel,
    this.countryName,
    this.journalEntries,
    this.contextLookup,
    this.onPersistentTurn,
    this.onReplyFinished,
  });

  static bool _never() => false;

  final TempChatStore _temp = TempChatStore();

  final Rxn<ReflectChatSession> session = Rxn<ReflectChatSession>();
  final RxBool isTemporary = false.obs;
  final RxBool isGenerating = false.obs;
  final RxString streamingText = ''.obs;
  final RxBool drawerOpen = false.obs;
  final Rx<ReflectPage> page = ReflectPage.chat.obs;

  /// Track of the most recent crisis, for the Support Card copy.
  final Rx<CrisisTrack> lastCrisisTrack = CrisisTrack.none.obs;

  /// Why the last reply failed (shown inline with "Try again"), or null.
  final Rxn<ReflectFailure> lastFailure = Rxn<ReflectFailure>();

  /// True when a message was sent but no model is downloaded yet.
  final RxBool needsModel = false.obs;

  /// Incremented when switching chats so the sheet resets scroll cleanly to
  /// the start instead of auto-scrolling or auto-speaking existing messages.
  int openChatVersion = 0;

  /// Bumped to abandon an in-flight turn (new chat, sheet closed).
  int _turnId = 0;
  bool _stopRequested = false;
  static const Uuid _uuid = Uuid();

  bool get crisisLocked => session.value?.crisisLocked ?? false;

  /// The newest message is the user's and has no reply yet.
  bool get canRetry {
    final messages = session.value?.messages;
    return !isGenerating.value &&
        messages != null &&
        messages.isNotEmpty &&
        messages.last.role == ReflectRole.user &&
        !crisisLocked;
  }

  void startNewChat({bool? temporary}) {
    _cancelTurn();
    final temp = temporary ?? defaultTemporary();
    isTemporary.value = temp;
    _temp.clear();
    openChatVersion++;
    session.value = null;
    _clearTurnState();
    lastCrisisTrack.value = CrisisTrack.none;
    page.value = ReflectPage.chat;
    drawerOpen.value = false;
  }

  void toggleTemporary() => startNewChat(temporary: !isTemporary.value);

  void openChat(String id) {
    final s = repository.get(id);
    if (s == null) return;
    final sameChat = session.value?.id == id;
    _cancelTurn();
    _temp.clear();
    isTemporary.value = false;
    openChatVersion++;
    session.value = s;
    if (sameChat) session.refresh();
    _clearTurnState();
    lastCrisisTrack.value = _lastTrackIn(s);
    page.value = ReflectPage.chat;
    drawerOpen.value = false;
  }

  void _clearTurnState() {
    streamingText.value = '';
    lastFailure.value = null;
    needsModel.value = false;
  }

  /// Sends [text]. Returns once the turn has finished.
  Future<void> send(String text, {ReflectMode mode = ReflectMode.text}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || isGenerating.value) return;

    final now = DateTime.now();
    final userMsg = ReflectChatMessage(
      id: _uuid.v4(),
      role: ReflectRole.user,
      text: trimmed,
      createdAt: now,
    );
    var current = session.value ??
        ReflectChatSession(
          id: _uuid.v4(),
          title: _titleFrom(trimmed),
          createdAt: now,
          updatedAt: now,
        );
    current = current.copyWith(
      updatedAt: now,
      messages: <ReflectChatMessage>[...current.messages, userMsg],
    );
    await _commit(current);

    // Locked chats never reach the model, whatever the new message says.
    if (current.crisisLocked) {
      final check = OpenReflectCrisisPreCheck.evaluate(trimmed);
      final track = check.triggered ? check.track : lastCrisisTrack.value;
      await _appendSupportCard(current, track);
      return;
    }

    await _respond(trimmed, mode);
  }

  /// Answers the newest user message again (after an error, or after a
  /// model was downloaded).
  Future<void> retry({ReflectMode mode = ReflectMode.text}) async {
    if (!canRetry) return;
    await _respond(session.value!.messages.last.text, mode);
  }

  Future<void> _respond(String userText, ReflectMode mode) async {
    isGenerating.value = true;
    _clearTurnState();
    _stopRequested = false;
    final turnId = ++_turnId;
    bool stillCurrent() => turnId == _turnId;
    bool stopped() => _stopRequested || !stillCurrent();

    try {
      // Neither crisis checks nor deterministic out-of-scope redirects need
      // a loaded model.
      final needsModelCheck =
          !OpenReflectCrisisPreCheck.evaluate(userText).triggered &&
              !ReflectScopeGuard.evaluate(userText).blocked;
      if (needsModelCheck) {
        final prepare = prepareModel;
        if (prepare != null) {
          final ready = await prepare();
          if (stopped()) return;
          if (!ready) {
            needsModel.value = true;
            return;
          }
        }
      }

      final currentSession = session.value!;
      final history = currentSession.messages;
      final pipeline = ReflectPipeline(
        engine,
        compactPrompt: useCompactPrompt(),
        sessionCreatedAt: currentSession.createdAt,
        countryName: countryName?.call(),
        journalEntries: journalEntries?.call() ?? const <ReflectJournalSnippet>[],
        contextLookup: contextLookup,
      );
      await for (final event in pipeline.run(
        history: history,
        userText: userText,
        mode: mode,
        isStopped: stopped,
      )) {
        if (!stillCurrent()) break;
        switch (event) {
          case ReflectCrisisEvent(:final result):
            await _appendSupportCard(session.value!, result.track);
          case ReflectModelCrisisEvent():
            await _appendSupportCard(session.value!, CrisisTrack.selfDirected);
          case ReflectPartialEvent(:final textSoFar):
            streamingText.value = textSoFar.trimLeft();
          case ReflectReplyEvent(:final text):
            await _appendReply(text);
          case ReflectErrorEvent(:final error):
            lastFailure.value = _failureOf(error);
        }
      }
    } on ReflectInferenceException catch (e) {
      if (stillCurrent()) lastFailure.value = e.kind;
    } catch (_) {
      if (stillCurrent()) lastFailure.value = ReflectFailure.generationFailed;
    } finally {
      if (stillCurrent()) {
        isGenerating.value = false;
        streamingText.value = '';
        final s = session.value;
        if (s != null &&
            !s.crisisLocked &&
            lastFailure.value == null &&
            !needsModel.value &&
            s.messages.isNotEmpty &&
            s.messages.last.role == ReflectRole.assistant) {
          if (!isTemporary.value) {
            onPersistentTurn?.call(s);
          }
          onReplyFinished?.call(s, temporary: isTemporary.value);
        }
      }
    }
  }

  static ReflectFailure _failureOf(Object error) =>
      error is ReflectInferenceException ? error.kind : ReflectFailure.generationFailed;

  Future<void> _appendReply(String text) async {
    final s = session.value!;
    await _commit(s.copyWith(
      updatedAt: DateTime.now(),
      messages: <ReflectChatMessage>[
        ...s.messages,
        ReflectChatMessage(
          id: _uuid.v4(),
          role: ReflectRole.assistant,
          text: text,
          createdAt: DateTime.now(),
        ),
      ],
    ));
  }

  /// The user tapped "I am safe right now…". The chat resumes; the
  /// Get support button stays visible in the header.
  Future<void> confirmSafe() async {
    final s = session.value;
    if (s == null || !s.crisisLocked) return;
    await _commit(s.copyWith(crisisLocked: false));
  }

  /// True when this chat ever showed a Support Card (keeps the header pill).
  bool get hadCrisis =>
      session.value?.messages.any((m) => m.role == ReflectRole.support) ?? false;

  /// "Get support": shows the Support Card (without calling the model
  /// and without locking the chat). Also works from an empty screen.
  Future<void> showSupportAgain() async {
    final now = DateTime.now();
    final s = session.value ??
        ReflectChatSession(
          id: _uuid.v4(),
          title: ReflectStrings.getSupport.tr,
          createdAt: now,
          updatedAt: now,
        );
    final track = lastCrisisTrack.value == CrisisTrack.none
        ? CrisisTrack.selfDirected
        : lastCrisisTrack.value;
    await _commit(s.copyWith(
      updatedAt: now,
      messages: <ReflectChatMessage>[
        ...s.messages,
        ReflectChatMessage(
          id: _uuid.v4(),
          role: ReflectRole.support,
          text: '',
          createdAt: now,
          crisisTrack: track.index,
        ),
      ],
    ));
  }

  /// Stop button: ends native generation now. Whatever was already shown is
  /// kept as the reply; no second generation is started.
  Future<void> stopGenerating() async {
    if (!isGenerating.value) return;
    _stopRequested = true;
    await engine.stop();
  }

  Future<void> _appendSupportCard(ReflectChatSession s, CrisisTrack track) async {
    lastCrisisTrack.value = track;
    await _commit(s.copyWith(
      updatedAt: DateTime.now(),
      crisisLocked: true,
      messages: <ReflectChatMessage>[
        ...s.messages,
        ReflectChatMessage(
          id: _uuid.v4(),
          role: ReflectRole.support,
          text: '',
          createdAt: DateTime.now(),
          crisisTrack: track.index,
        ),
      ],
    ));
  }

  Future<void> _commit(ReflectChatSession s) async {
    session.value = s;
    if (isTemporary.value) {
      _temp.put(s);
    } else {
      await repository.save(s);
    }
  }

  /// Applies background-derived metadata (title summary / mood tag) onto the
  /// active session if it still matches [sessionId], preserving any newer turns.
  Future<void> applySessionMetadata({
    required String sessionId,
    String? title,
    int? titleSummarizedAtUserTurns,
    String? moodTag,
    int? moodClassifiedAtUserTurns,
  }) async {
    final active = session.value;
    if (active == null || active.id != sessionId) return;
    await _commit(active.copyWith(
      title: title,
      titleSummarizedAtUserTurns: titleSummarizedAtUserTurns,
      moodTag: moodTag,
      moodClassifiedAtUserTurns: moodClassifiedAtUserTurns,
    ));
  }

  CrisisTrack _lastTrackIn(ReflectChatSession s) {
    for (final m in s.messages.reversed) {
      if (m.role == ReflectRole.support && m.crisisTrack != null) {
        final i = m.crisisTrack!;
        if (i >= 0 && i < CrisisTrack.values.length) return CrisisTrack.values[i];
      }
    }
    return CrisisTrack.none;
  }

  static String _titleFrom(String text) => ChatTitleGenerator.fallbackFrom(text);

  void _cancelTurn() {
    _turnId++;
    if (isGenerating.value) {
      unawaited(engine.stop());
    }
    isGenerating.value = false;
    streamingText.value = '';
  }

  /// The sheet is closing: stop any reply in progress right away (the chat
  /// stays on screen while the sheet slides out).
  void cancelForClose() {
    _cancelTurn();
    drawerOpen.value = false;
  }

  /// The sheet closed: any reply in progress is stopped, and the temporary
  /// chat is wiped from memory.
  void onSheetClosed() {
    _cancelTurn();
    drawerOpen.value = false;
    if (isTemporary.value) {
      _temp.clear();
      session.value = null;
    }
  }

  @override
  void onClose() {
    onSheetClosed();
    super.onClose();
  }
}
