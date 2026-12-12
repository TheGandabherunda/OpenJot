import 'dart:async';

import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../core/models/reflect_chat.dart';
import '../../../core/services/open_reflect/crisis_pre_check.dart';
import '../../../core/services/open_reflect/llm_engine.dart';
import '../../../core/services/open_reflect/prompt_builder.dart';
import '../../../core/services/open_reflect/reflect_chat_repository.dart';
import '../../../core/services/open_reflect/reflect_pipeline.dart';

/// Which screen the sheet shows.
enum ReflectPage { chat, settings, models }

/// State of one OpenReflect sheet: the active chat, sending, the temporary
/// chat and the crisis lock.
class OpenReflectController extends GetxController {
  final ReflectChatRepository repository;
  final LlmEngine engine;
  final bool Function() defaultTemporary;
  final bool compactPrompt;

  /// Called after a persistent chat gains a turn (mood classifier hook).
  final void Function(ReflectChatSession session)? onPersistentTurn;

  OpenReflectController({
    required this.repository,
    required this.engine,
    required this.defaultTemporary,
    this.compactPrompt = false,
    this.onPersistentTurn,
  });

  final TempChatStore _temp = TempChatStore();

  final Rxn<ReflectChatSession> session = Rxn<ReflectChatSession>();
  final RxBool isTemporary = false.obs;
  final RxBool isGenerating = false.obs;
  final RxString streamingText = ''.obs;
  final RxBool drawerOpen = false.obs;
  final Rx<ReflectPage> page = ReflectPage.chat.obs;

  /// Track of the most recent crisis, for the Support Card copy.
  final Rx<CrisisTrack> lastCrisisTrack = CrisisTrack.none.obs;
  final RxnString lastError = RxnString();

  /// Bumped to abandon an in-flight turn (new chat, sheet closed).
  int _turnId = 0;
  static const Uuid _uuid = Uuid();

  bool get crisisLocked => session.value?.crisisLocked ?? false;

  /// Shown when the sheet opens.
  void startNewChat({bool? temporary}) {
    _cancelTurn();
    final temp = temporary ?? defaultTemporary();
    isTemporary.value = temp;
    _temp.clear();
    session.value = null;
    streamingText.value = '';
    lastError.value = null;
    lastCrisisTrack.value = CrisisTrack.none;
    page.value = ReflectPage.chat;
    drawerOpen.value = false;
  }

  void toggleTemporary() => startNewChat(temporary: !isTemporary.value);

  void openChat(String id) {
    final s = repository.get(id);
    if (s == null) return;
    _cancelTurn();
    _temp.clear();
    isTemporary.value = false;
    session.value = s;
    streamingText.value = '';
    lastError.value = null;
    lastCrisisTrack.value = _lastTrackIn(s);
    page.value = ReflectPage.chat;
    drawerOpen.value = false;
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

    isGenerating.value = true;
    streamingText.value = '';
    lastError.value = null;
    final pipeline = ReflectPipeline(engine, compactPrompt: compactPrompt);
    final turnId = ++_turnId;
    bool stillCurrent() => turnId == _turnId;

    try {
      // Events are handled strictly in order and each save finishes before
      // the next event, so the turn is fully stored when send() returns.
      await for (final event in pipeline.run(
        history: current.messages,
        userText: trimmed,
        mode: mode,
      )) {
        if (!stillCurrent()) break;
        switch (event) {
          case ReflectCrisisEvent(:final result):
            await _appendSupportCard(session.value!, result.track);
          case ReflectModelCrisisEvent():
            await _appendSupportCard(session.value!, CrisisTrack.selfDirected);
          case ReflectPartialEvent(:final textSoFar):
            streamingText.value = textSoFar;
          case ReflectReplyEvent(:final text):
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
          case ReflectErrorEvent(:final error):
            lastError.value = error.toString();
        }
      }
    } finally {
      if (stillCurrent()) {
        isGenerating.value = false;
        streamingText.value = '';
        final s = session.value;
        if (s != null && !isTemporary.value && !s.crisisLocked) {
          onPersistentTurn?.call(s);
        }
      }
    }
  }

  /// The user tapped "I am safe right now…". The chat resumes; the
  /// Get Support pill stays visible in the header.
  Future<void> confirmSafe() async {
    final s = session.value;
    if (s == null || !s.crisisLocked) return;
    await _commit(s.copyWith(crisisLocked: false));
  }

  /// True when this chat ever showed a Support Card (keeps the header pill).
  bool get hadCrisis =>
      session.value?.messages.any((m) => m.role == ReflectRole.support) ?? false;

  /// "Get support" pill: shows the Support Card again (without calling the
  /// model and without locking the chat).
  Future<void> showSupportAgain() async {
    final s = session.value;
    if (s == null) return;
    final track = lastCrisisTrack.value == CrisisTrack.none
        ? CrisisTrack.selfDirected
        : lastCrisisTrack.value;
    await _commit(s.copyWith(
      updatedAt: DateTime.now(),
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

  Future<void> stopGenerating() async {
    if (!isGenerating.value) return;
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

  CrisisTrack _lastTrackIn(ReflectChatSession s) {
    for (final m in s.messages.reversed) {
      if (m.role == ReflectRole.support && m.crisisTrack != null) {
        final i = m.crisisTrack!;
        if (i >= 0 && i < CrisisTrack.values.length) return CrisisTrack.values[i];
      }
    }
    return CrisisTrack.none;
  }

  static String _titleFrom(String text) {
    final firstLine = text.split('\n').first.trim();
    return firstLine.length <= 48 ? firstLine : '${firstLine.substring(0, 47)}…';
  }

  void _cancelTurn() {
    _turnId++;
    if (isGenerating.value) {
      unawaited(engine.stop());
    }
    isGenerating.value = false;
    streamingText.value = '';
  }

  /// The sheet closed: the temporary chat is wiped from memory.
  void onSheetClosed() {
    _cancelTurn();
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
