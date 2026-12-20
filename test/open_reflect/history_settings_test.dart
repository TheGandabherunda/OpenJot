import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/models/reflect_chat.dart';
import 'package:open_jot/app/core/open_reflect_strings.dart';
import 'package:open_jot/app/core/services/open_reflect/chat_title_generator.dart';
import 'package:open_jot/app/core/services/open_reflect/mood_classifier.dart';
import 'package:open_jot/app/core/services/open_reflect/reflect_chat_repository.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/chat_history_controller.dart';

import 'fake_llm_engine.dart';
import 'reflect_storage_test.dart' show sessionFixture;

class _Repo extends ReflectChatRepository {
  final Map<String, ReflectChatSession> store = <String, ReflectChatSession>{};
  _Repo() : super(() => null);

  @override
  bool get isAvailable => true;
  @override
  List<ReflectChatSession> all() =>
      store.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  @override
  ReflectChatSession? get(String id) => store[id];
  @override
  Future<void> save(ReflectChatSession s) async => store[s.id] = s;
  @override
  Future<void> delete(String id) async => store.remove(id);
  @override
  Future<int> deleteAll() async {
    final n = store.length;
    store.clear();
    return n;
  }

  @override
  Future<int> deleteOlderThan(int days, {DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(Duration(days: days));
    final stale = store.values.where((s) => s.updatedAt.isBefore(cutoff)).map((s) => s.id).toList();
    stale.forEach(store.remove);
    return stale.length;
  }
}

void main() {
  late _Repo repo;
  var moodOn = true;
  var days = 0;
  DateTime? last;

  ChatHistoryController make() => ChatHistoryController(
        repository: repo,
        moodOrganizationEnabled: () => moodOn,
        autoDeleteDays: () => days,
        lastAutoDelete: () => last,
        setLastAutoDelete: (t) async => last = t,
      );

  final now = DateTime(2026, 12, 12, 9);

  setUp(() async {
    Get.testMode = true;
    repo = _Repo();
    moodOn = true;
    days = 0;
    last = null;
    await repo.save(sessionFixture('a', title: 'Exam', mood: ReflectStrings.moodStressed,
        updatedAt: now.subtract(const Duration(days: 1))));
    await repo.save(sessionFixture('b', title: 'Walk', mood: ReflectStrings.moodGrateful,
        updatedAt: now.subtract(const Duration(days: 2))));
    await repo.save(sessionFixture('c', title: 'Old one', updatedAt: now.subtract(const Duration(days: 120))));
  });

  group('drawer', () {
    test('mood organization groups by mood, untagged last', () {
      final h = make()..refreshList();
      final g = h.groups(now: now);
      expect(g.map((x) => x.titleKey), <String>['Grateful', 'Stressed', ReflectStrings.otherChats]);
      expect(g.last.chats.single.id, 'c');
    });

    test('mood organization off shows a simple chronological list', () {
      moodOn = false;
      final h = make()..refreshList();
      final g = h.groups(now: now);
      expect(g.map((x) => x.titleKey), <String>[ReflectStrings.thisWeek, ReflectStrings.olderChats]);
      expect(g.first.chats.map((c) => c.id), <String>['a', 'b']);
    });

    test('live search by title, message text and mood tag', () {
      final h = make()..refreshList();
      h.setQuery('walk');
      expect(h.chats.single.id, 'b');
      h.setQuery('stressed');
      expect(h.chats.single.id, 'a');
      h.setQuery('hello');
      expect(h.chats.length, 3, reason: 'message text');
      h.setQuery('zzz');
      expect(h.groups(), isEmpty);
    });

    test('delete one and delete all', () async {
      final h = make()..refreshList();
      await h.deleteChat('a');
      expect(h.chats.map((c) => c.id), isNot(contains('a')));
      expect(await h.deleteAll(), 2);
      expect(h.chats, isEmpty);
    });
  });

  group('auto-delete', () {
    test('never deletes when set to Never', () async {
      final h = make();
      expect(await h.runAutoDelete(now: now), 0);
      expect(repo.store.length, 3);
    });

    test('90 days removes only older chats, at most once a day', () async {
      days = 90;
      final h = make();
      expect(await h.runAutoDelete(now: now), 1);
      expect(repo.store.keys, isNot(contains('c')));
      await repo.save(sessionFixture('d', updatedAt: now.subtract(const Duration(days: 200))));
      expect(await h.runAutoDelete(now: now.add(const Duration(hours: 3))), 0, reason: 'same day');
      expect(await h.runAutoDelete(now: now.add(const Duration(days: 1, hours: 1))), 1);
    });
  });

  group('mood classifier', () {
    ReflectChatSession withTurns(int n) => sessionFixture('m',
        userTexts: List<String>.generate(n, (i) => 'exam tomorrow and I keep worrying $i'));

    test('runs only after a few turns', () {
      expect(MoodClassifier.isDue(withTurns(3)), isFalse);
      expect(MoodClassifier.isDue(withTurns(4)), isTrue);
      final done = withTurns(4).copyWith(moodClassifiedAtUserTurns: 4);
      expect(MoodClassifier.isDue(done), isFalse);
      expect(MoodClassifier.isDue(withTurns(8).copyWith(moodClassifiedAtUserTurns: 4)), isTrue);
    });

    test('only labels from the fixed set are accepted', () {
      expect(MoodClassifier.parse('Anxious.'), 'Anxious');
      expect(MoodClassifier.parse('  stressed\n'), 'Stressed');
      expect(MoodClassifier.parse('The mood is: Grateful'), 'Grateful');
      expect(MoodClassifier.parse('ecstatic'), isNull);
    });

    test('tags a chat using the model', () async {
      final engine = FakeLlmEngine(<String>['Anxious']);
      final updated = await MoodClassifier.classify(withTurns(4), engine);
      expect(updated!.moodTag, 'Anxious');
      expect(updated.moodClassifiedAtUserTurns, 4);
    });

    test('never runs on chats that showed a Support Card or contain crisis text', () async {
      final engine = FakeLlmEngine(<String>['Sad', 'Sad']);
      final carded = withTurns(4).copyWith(messages: <ReflectChatMessage>[
        ...withTurns(4).messages,
        ReflectChatMessage(id: 's', role: ReflectRole.support, text: '', createdAt: now, crisisTrack: 1),
      ]);
      expect(MoodClassifier.isDue(carded), isFalse);
      expect(await MoodClassifier.classify(carded, engine), isNull);

      final crisisText = sessionFixture('x', userTexts: <String>[
        'long day', 'tired', 'I want to kill myself', 'whatever',
      ]);
      expect(await MoodClassifier.classify(crisisText, engine), isNull);
      expect(engine.generateCalls, 0);
    });
  });

  group('chat title generator', () {
    ReflectChatSession withTurns(int n) => sessionFixture(
          't',
          userTexts: List<String>.generate(n, (i) => 'Work stress before launch $i'),
        );

    test('runs after first reply and refines after second turn only', () {
      final userOnly = ReflectChatSession(
        id: 'u',
        title: 'Hi',
        createdAt: now,
        updatedAt: now,
        messages: <ReflectChatMessage>[
          ReflectChatMessage(
            id: 'u0',
            role: ReflectRole.user,
            text: 'Hi',
            createdAt: now,
          ),
        ],
      );
      expect(ChatTitleGenerator.isDue(userOnly), isFalse);
      expect(ChatTitleGenerator.isDue(withTurns(1)), isTrue);
      final afterOne = withTurns(1).copyWith(titleSummarizedAtUserTurns: 1);
      expect(ChatTitleGenerator.isDue(afterOne), isFalse);
      expect(ChatTitleGenerator.isDue(withTurns(2).copyWith(titleSummarizedAtUserTurns: 1)), isTrue);
      final afterTwo = withTurns(3).copyWith(titleSummarizedAtUserTurns: 2);
      expect(ChatTitleGenerator.isDue(afterTwo), isFalse);
    });

    test('strips think blocks, quotes, labels and overly long tails', () {
      expect(
        ChatTitleGenerator.parse('<think>ponder</think>\n"Launch week pressure."\nExtra line'),
        'Launch week pressure',
      );
      expect(ChatTitleGenerator.parse('Title: Sleep and work worries'), 'Sleep and work worries');
      expect(
        ChatTitleGenerator.parse('One two three four five six seven eight'),
        'One two three four five six',
      );
      expect(ChatTitleGenerator.parse('Seeing a therapist soon'), isNull);
    });

    test('summarizes title via engine and skips crisis chats', () async {
      final engine = FakeLlmEngine(<String>['Pre-launch work anxiety']);
      final updated = await ChatTitleGenerator.summarize(withTurns(1), engine);
      expect(updated!.title, 'Pre-launch work anxiety');
      expect(updated.titleSummarizedAtUserTurns, 1);

      final crisisEngine = FakeLlmEngine(<String>['Should never be used']);
      final crisisText = sessionFixture('xc', userTexts: <String>['I want to kill myself']);
      expect(await ChatTitleGenerator.summarize(crisisText, crisisEngine), isNull);
      expect(crisisEngine.generateCalls, 0);
    });
  });
}
