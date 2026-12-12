import 'package:hive/hive.dart';

import '../../models/reflect_chat.dart';

/// Persistent chat history. Reads the box through [_box] every call so it
/// follows lock/unlock: while journals are locked the box is null and the
/// repository behaves as empty and read-only.
class ReflectChatRepository {
  final Box<ReflectChatSession>? Function() _box;

  ReflectChatRepository(this._box);

  bool get isAvailable => _box() != null;

  /// Newest activity first.
  List<ReflectChatSession> all() {
    final box = _box();
    if (box == null) return const <ReflectChatSession>[];
    final list = box.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  ReflectChatSession? get(String id) => _box()?.get(id);

  Future<void> save(ReflectChatSession session) async {
    await _box()?.put(session.id, session);
  }

  Future<void> delete(String id) async {
    await _box()?.delete(id);
  }

  Future<int> deleteAll() async {
    final box = _box();
    if (box == null) return 0;
    return box.clear();
  }

  /// Deletes chats whose last activity is older than [days]. `days <= 0`
  /// means "never" and deletes nothing.
  Future<int> deleteOlderThan(int days, {DateTime? now}) async {
    final box = _box();
    if (box == null || days <= 0) return 0;
    final cutoff = (now ?? DateTime.now()).subtract(Duration(days: days));
    final stale = box.values
        .where((s) => s.updatedAt.isBefore(cutoff))
        .map((s) => s.id)
        .toList();
    await box.deleteAll(stale);
    return stale.length;
  }

  /// Live filter over title, message text and mood tag, case-insensitive.
  /// Support Card text is not searchable content, so it is skipped.
  List<ReflectChatSession> search(String query) {
    final q = query.trim().toLowerCase();
    final sessions = all();
    if (q.isEmpty) return sessions;
    return sessions.where((s) {
      if (s.title.toLowerCase().contains(q)) return true;
      if ((s.moodTag ?? '').toLowerCase().contains(q)) return true;
      return s.messages.any((m) =>
          m.role != ReflectRole.support && m.text.toLowerCase().contains(q));
    }).toList();
  }
}

/// The temporary chat: held only in memory, never handed to the repository,
/// and wiped when the sheet closes.
class TempChatStore {
  ReflectChatSession? _session;

  ReflectChatSession? get session => _session;

  void put(ReflectChatSession session) => _session = session;

  void clear() => _session = null;
}
