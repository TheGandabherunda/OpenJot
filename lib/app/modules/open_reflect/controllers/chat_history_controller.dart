import 'dart:async';

import 'package:get/get.dart';

import '../../../core/models/reflect_chat.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/services/open_reflect/reflect_chat_repository.dart';

/// One group of chats in the drawer.
class ReflectChatGroup {
  /// Translation key of the heading.
  final String titleKey;
  final List<ReflectChatSession> chats;
  const ReflectChatGroup(this.titleKey, this.chats);
}

/// The in-sheet history drawer: list, live search, mood grouping, delete,
/// and auto-delete of old chats.
class ChatHistoryController extends GetxController {
  final ReflectChatRepository repository;
  final bool Function() moodOrganizationEnabled;
  final int Function() autoDeleteDays;
  final DateTime? Function() lastAutoDelete;
  final Future<void> Function(DateTime) setLastAutoDelete;

  ChatHistoryController({
    required this.repository,
    required this.moodOrganizationEnabled,
    required this.autoDeleteDays,
    required this.lastAutoDelete,
    required this.setLastAutoDelete,
  });

  final RxString query = ''.obs;
  final RxList<ReflectChatSession> chats = <ReflectChatSession>[].obs;

  void refreshList() {
    chats.assignAll(repository.search(query.value));
  }

  void setQuery(String q) {
    query.value = q;
    refreshList();
  }

  /// Groups for the drawer. With mood organization on, chats are grouped by
  /// mood tag (untagged last); otherwise by recency.
  List<ReflectChatGroup> groups({DateTime? now}) {
    final list = chats.toList();
    if (list.isEmpty) return const <ReflectChatGroup>[];
    if (moodOrganizationEnabled()) {
      final byMood = <String, List<ReflectChatSession>>{};
      final untagged = <ReflectChatSession>[];
      for (final c in list) {
        final tag = c.moodTag;
        if (tag == null) {
          untagged.add(c);
        } else {
          byMood.putIfAbsent(tag, () => <ReflectChatSession>[]).add(c);
        }
      }
      final keys = byMood.keys.toList()..sort();
      return <ReflectChatGroup>[
        for (final k in keys) ReflectChatGroup(k, byMood[k]!),
        if (untagged.isNotEmpty)
          ReflectChatGroup(
            byMood.isEmpty ? ReflectStrings.allChats : ReflectStrings.otherChats,
            untagged,
          ),
      ];
    }
    final weekAgo = (now ?? DateTime.now()).subtract(const Duration(days: 7));
    final recent = list.where((c) => c.updatedAt.isAfter(weekAgo)).toList();
    final older = list.where((c) => !c.updatedAt.isAfter(weekAgo)).toList();
    return <ReflectChatGroup>[
      if (recent.isNotEmpty) ReflectChatGroup(ReflectStrings.thisWeek, recent),
      if (older.isNotEmpty) ReflectChatGroup(ReflectStrings.olderChats, older),
    ];
  }

  Future<void> deleteChat(String id) async {
    await repository.delete(id);
    refreshList();
  }

  Future<int> deleteAll() async {
    final n = await repository.deleteAll();
    refreshList();
    return n;
  }

  /// Runs at most once a day. Returns how many chats were removed.
  Future<int> runAutoDelete({DateTime? now}) async {
    final days = autoDeleteDays();
    if (days <= 0 || !repository.isAvailable) return 0;
    final t = now ?? DateTime.now();
    final last = lastAutoDelete();
    if (last != null && t.difference(last) < const Duration(days: 1)) return 0;
    final removed = await repository.deleteOlderThan(days, now: t);
    await setLastAutoDelete(t);
    refreshList();
    return removed;
  }

  @override
  void onInit() {
    super.onInit();
    refreshList();
    unawaited(runAutoDelete());
  }
}
