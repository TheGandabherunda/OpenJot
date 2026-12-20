import 'package:hive/hive.dart';

/// Who wrote a chat message. `support` is the offline Support Card shown when
/// the crisis check fires; it is never produced by the language model.
enum ReflectRole { user, assistant, support }

class ReflectChatMessage {
  final String id;
  final ReflectRole role;
  final String text;
  final DateTime createdAt;

  /// `CrisisTrack.index` for support cards, otherwise null.
  final int? crisisTrack;

  const ReflectChatMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.createdAt,
    this.crisisTrack,
  });

  ReflectChatMessage copyWith({String? text}) => ReflectChatMessage(
        id: id,
        role: role,
        text: text ?? this.text,
        createdAt: createdAt,
        crisisTrack: crisisTrack,
      );
}

class ReflectChatSession {
  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Mood/type label set by the optional mood classifier.
  final String? moodTag;
  final List<ReflectChatMessage> messages;

  /// True once the crisis check has fired; the model stays off until the user
  /// confirms they are safe.
  final bool crisisLocked;

  /// Number of user turns when the mood was last classified.
  final int moodClassifiedAtUserTurns;

  /// Number of user turns when the chat title was last summarized.
  final int titleSummarizedAtUserTurns;

  const ReflectChatSession({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.moodTag,
    this.messages = const <ReflectChatMessage>[],
    this.crisisLocked = false,
    this.moodClassifiedAtUserTurns = 0,
    this.titleSummarizedAtUserTurns = 0,
  });

  int get userTurns =>
      messages.where((m) => m.role == ReflectRole.user).length;

  ReflectChatSession copyWith({
    String? title,
    DateTime? updatedAt,
    String? moodTag,
    bool clearMoodTag = false,
    List<ReflectChatMessage>? messages,
    bool? crisisLocked,
    int? moodClassifiedAtUserTurns,
    int? titleSummarizedAtUserTurns,
  }) {
    return ReflectChatSession(
      id: id,
      title: title ?? this.title,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      moodTag: clearMoodTag ? null : (moodTag ?? this.moodTag),
      messages: messages ?? List<ReflectChatMessage>.of(this.messages),
      crisisLocked: crisisLocked ?? this.crisisLocked,
      moodClassifiedAtUserTurns:
          moodClassifiedAtUserTurns ?? this.moodClassifiedAtUserTurns,
      titleSummarizedAtUserTurns:
          titleSummarizedAtUserTurns ?? this.titleSummarizedAtUserTurns,
    );
  }
}

/// Download metadata for an on-demand model or voice pack. The files
/// themselves live outside backups, in the app support directory.
class ReflectModelInfo {
  final String id;

  /// `llm` or `voice`.
  final String kind;
  final String fileName;
  final int sizeBytes;
  final String sha256;

  /// Download state name (notDownloaded, downloading, paused, downloaded, failed).
  final String state;
  final DateTime? downloadedAt;
  final String? taskId;

  const ReflectModelInfo({
    required this.id,
    required this.kind,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
    required this.state,
    this.downloadedAt,
    this.taskId,
  });

  ReflectModelInfo copyWith({
    String? state,
    DateTime? downloadedAt,
    String? taskId,
    bool clearTaskId = false,
  }) {
    return ReflectModelInfo(
      id: id,
      kind: kind,
      fileName: fileName,
      sizeBytes: sizeBytes,
      sha256: sha256,
      state: state ?? this.state,
      downloadedAt: downloadedAt ?? this.downloadedAt,
      taskId: clearTaskId ? null : (taskId ?? this.taskId),
    );
  }
}

/// Field-indexed adapters (same wire format as hive_generator) so fields can be
/// added later without breaking stored chats: unknown indices are skipped and
/// missing ones fall back to defaults.
Map<int, dynamic> _readFields(BinaryReader reader) {
  final count = reader.readByte();
  return <int, dynamic>{
    for (var i = 0; i < count; i++) reader.readByte(): reader.read(),
  };
}

class ReflectChatMessageAdapter extends TypeAdapter<ReflectChatMessage> {
  @override
  final int typeId = 10;

  @override
  ReflectChatMessage read(BinaryReader reader) {
    final f = _readFields(reader);
    final roleIndex = (f[1] as int?) ?? 0;
    return ReflectChatMessage(
      id: f[0] as String,
      role: roleIndex >= 0 && roleIndex < ReflectRole.values.length
          ? ReflectRole.values[roleIndex]
          : ReflectRole.assistant,
      text: (f[2] as String?) ?? '',
      createdAt: f[3] as DateTime,
      crisisTrack: f[4] as int?,
    );
  }

  @override
  void write(BinaryWriter writer, ReflectChatMessage obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.role.index)
      ..writeByte(2)
      ..write(obj.text)
      ..writeByte(3)
      ..write(obj.createdAt)
      ..writeByte(4)
      ..write(obj.crisisTrack);
  }
}

class ReflectChatSessionAdapter extends TypeAdapter<ReflectChatSession> {
  @override
  final int typeId = 9;

  @override
  ReflectChatSession read(BinaryReader reader) {
    final f = _readFields(reader);
    return ReflectChatSession(
      id: f[0] as String,
      title: (f[1] as String?) ?? '',
      createdAt: f[2] as DateTime,
      updatedAt: (f[3] as DateTime?) ?? (f[2] as DateTime),
      moodTag: f[4] as String?,
      messages: ((f[5] as List?) ?? const <dynamic>[])
          .cast<ReflectChatMessage>()
          .toList(),
      crisisLocked: (f[6] as bool?) ?? false,
      moodClassifiedAtUserTurns: (f[7] as int?) ?? 0,
      titleSummarizedAtUserTurns: (f[8] as int?) ?? 0,
    );
  }

  @override
  void write(BinaryWriter writer, ReflectChatSession obj) {
    writer
      ..writeByte(9)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.title)
      ..writeByte(2)
      ..write(obj.createdAt)
      ..writeByte(3)
      ..write(obj.updatedAt)
      ..writeByte(4)
      ..write(obj.moodTag)
      ..writeByte(5)
      ..write(obj.messages)
      ..writeByte(6)
      ..write(obj.crisisLocked)
      ..writeByte(7)
      ..write(obj.moodClassifiedAtUserTurns)
      ..writeByte(8)
      ..write(obj.titleSummarizedAtUserTurns);
  }
}

class ReflectModelInfoAdapter extends TypeAdapter<ReflectModelInfo> {
  @override
  final int typeId = 11;

  @override
  ReflectModelInfo read(BinaryReader reader) {
    final f = _readFields(reader);
    return ReflectModelInfo(
      id: f[0] as String,
      kind: (f[1] as String?) ?? 'llm',
      fileName: f[2] as String,
      sizeBytes: (f[3] as int?) ?? 0,
      sha256: (f[4] as String?) ?? '',
      state: (f[5] as String?) ?? 'notDownloaded',
      downloadedAt: f[6] as DateTime?,
      taskId: f[7] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, ReflectModelInfo obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.kind)
      ..writeByte(2)
      ..write(obj.fileName)
      ..writeByte(3)
      ..write(obj.sizeBytes)
      ..writeByte(4)
      ..write(obj.sha256)
      ..writeByte(5)
      ..write(obj.state)
      ..writeByte(6)
      ..write(obj.downloadedAt)
      ..writeByte(7)
      ..write(obj.taskId);
  }
}
