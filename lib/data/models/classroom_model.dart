/// Classroom chat — shapes from upfunda-be docs/CLASSROOM_CHAT.md.
///
/// Member-facing responses carry no phone, email or ids beyond the opaque
/// member/message ids, so neither do these models.
library;

DateTime _time(dynamic v) =>
    DateTime.tryParse(v as String? ?? '')?.toLocal() ??
    DateTime.fromMillisecondsSinceEpoch(0);

class LastMessage {
  final String body;
  final String senderName;
  final String kind;
  final DateTime createdAt;

  const LastMessage({
    required this.body,
    required this.senderName,
    required this.kind,
    required this.createdAt,
  });

  factory LastMessage.fromJson(Map<String, dynamic> json) => LastMessage(
        body: json['body'] as String? ?? '',
        senderName: json['sender_name'] as String? ?? '',
        kind: json['kind'] as String? ?? 'text',
        createdAt: _time(json['created_at']),
      );
}

class ClassroomSummary {
  final String id;
  final String name;
  final String description;
  final String myRole;
  final bool canPost;
  final bool muted;
  final int unreadCount;
  final LastMessage? lastMessage;

  const ClassroomSummary({
    required this.id,
    required this.name,
    this.description = '',
    this.myRole = 'family',
    this.canPost = false,
    this.muted = false,
    this.unreadCount = 0,
    this.lastMessage,
  });

  factory ClassroomSummary.fromJson(Map<String, dynamic> json) =>
      ClassroomSummary(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
        myRole: json['my_role'] as String? ?? 'family',
        canPost: json['can_post'] as bool? ?? false,
        muted: json['muted'] as bool? ?? false,
        unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
        lastMessage: json['last_message'] is Map<String, dynamic>
            ? LastMessage.fromJson(json['last_message'])
            : null,
      );
}

class ClassroomMember {
  final String id;
  final String displayName;
  final String role;

  const ClassroomMember({
    required this.id,
    required this.displayName,
    required this.role,
  });

  factory ClassroomMember.fromJson(Map<String, dynamic> json) =>
      ClassroomMember(
        id: json['id'] as String? ?? '',
        displayName: json['display_name'] as String? ?? '',
        role: json['role'] as String? ?? 'family',
      );
}

class ClassroomDetail {
  final String id;
  final String name;
  final String description;
  final String myRole;
  final bool canPost;
  final List<String> postRoles;
  final bool muted;
  final List<ClassroomMember> members;

  const ClassroomDetail({
    required this.id,
    required this.name,
    this.description = '',
    this.myRole = 'family',
    this.canPost = false,
    this.postRoles = const [],
    this.muted = false,
    this.members = const [],
  });

  ClassroomDetail copyWith({bool? muted}) => ClassroomDetail(
        id: id,
        name: name,
        description: description,
        myRole: myRole,
        canPost: canPost,
        postRoles: postRoles,
        muted: muted ?? this.muted,
        members: members,
      );

  factory ClassroomDetail.fromJson(Map<String, dynamic> json) =>
      ClassroomDetail(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
        myRole: json['my_role'] as String? ?? 'family',
        canPost: json['can_post'] as bool? ?? false,
        postRoles: ((json['post_roles'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        muted: json['muted'] as bool? ?? false,
        members: ((json['members'] as List?) ?? const [])
            .map((e) => ClassroomMember.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class ChatMessage {
  final String id;
  final String kind; // text | announcement
  final String body;
  final String senderName;
  final String senderRole; // admin | teacher | family
  final bool isMine;
  final bool removed;
  final DateTime createdAt;

  /// The server's own timestamp string. `?after=` / `?before=` echo it back
  /// verbatim: re-formatting a parsed DateTime can drop sub-microsecond digits
  /// and re-fetch the last message on every poll.
  final String createdAtRaw;

  const ChatMessage({
    required this.id,
    required this.kind,
    required this.body,
    required this.senderName,
    required this.senderRole,
    required this.isMine,
    required this.removed,
    required this.createdAt,
    required this.createdAtRaw,
  });

  bool get isAnnouncement => kind == 'announcement';

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String,
        kind: json['kind'] as String? ?? 'text',
        body: json['body'] as String? ?? '',
        senderName: json['sender_name'] as String? ?? '',
        senderRole: json['sender_role'] as String? ?? 'family',
        isMine: json['is_mine'] as bool? ?? false,
        removed: json['removed'] as bool? ?? false,
        createdAt: _time(json['created_at']),
        createdAtRaw: json['created_at'] as String? ?? '',
      );
}

String roleLabel(String role) {
  switch (role) {
    case 'admin':
      return 'Admin';
    case 'teacher':
      return 'Teacher';
    default:
      return 'Family';
  }
}
