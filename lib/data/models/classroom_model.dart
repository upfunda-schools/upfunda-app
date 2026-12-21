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
  final String kind; // group | direct

  const ClassroomSummary({
    required this.id,
    required this.name,
    this.description = '',
    this.myRole = 'family',
    this.canPost = false,
    this.muted = false,
    this.unreadCount = 0,
    this.lastMessage,
    this.kind = 'group',
  });

  bool get isDirect => kind == 'direct';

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
        kind: json['kind'] as String? ?? 'group',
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
  final String kind; // group | direct
  final bool postingBlocked;

  const ClassroomDetail({
    required this.id,
    required this.name,
    this.description = '',
    this.myRole = 'family',
    this.canPost = false,
    this.postRoles = const [],
    this.muted = false,
    this.members = const [],
    this.kind = 'group',
    this.postingBlocked = false,
  });

  bool get isDirect => kind == 'direct';

  /// The other person of a direct chat. The server names a direct chat after
  /// them for each viewer, so the member with that name is not me.
  ClassroomMember? get otherMember {
    if (!isDirect) return null;
    for (final m in members) {
      if (m.displayName == name) return m;
    }
    return members.isEmpty ? null : members.first;
  }

  ClassroomDetail copyWith({
    bool? muted,
    bool? canPost,
    bool? postingBlocked,
    List<String>? postRoles,
  }) =>
      ClassroomDetail(
        id: id,
        name: name,
        description: description,
        myRole: myRole,
        canPost: canPost ?? this.canPost,
        postRoles: postRoles ?? this.postRoles,
        muted: muted ?? this.muted,
        members: members,
        kind: kind,
        postingBlocked: postingBlocked ?? this.postingBlocked,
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
        kind: json['kind'] as String? ?? 'group',
        postingBlocked: json['posting_blocked'] as bool? ?? false,
      );
}

class ChatAttachment {
  /// Short-lived signed GET URL (30 min); a resync brings a fresh one.
  final String url;
  final String name;
  final String mime;
  final int size;
  final int? durationMs;

  const ChatAttachment({
    required this.url,
    required this.name,
    required this.mime,
    required this.size,
    this.durationMs,
  });

  /// The signed URL minus its query: stable across re-signing, so image
  /// caches and players don't refetch every time the signature rotates.
  String get cacheKey => url.split('?').first;

  factory ChatAttachment.fromJson(Map<String, dynamic> json) => ChatAttachment(
        url: json['url'] as String? ?? '',
        name: json['name'] as String? ?? '',
        mime: json['mime'] as String? ?? '',
        size: (json['size'] as num?)?.toInt() ?? 0,
        durationMs: (json['duration_ms'] as num?)?.toInt(),
      );
}

class ReadBy {
  final int count;
  final int total;
  const ReadBy(this.count, this.total);

  @override
  bool operator ==(Object other) =>
      other is ReadBy && other.count == count && other.total == total;

  @override
  int get hashCode => Object.hash(count, total);
}

class ChatMessage {
  final String id;
  final String kind; // text | announcement | image | pdf | voice
  final String body; // a caption for attachments; may be empty
  final String senderName;
  final String senderRole; // admin | teacher | family
  final bool isMine;
  final bool removed;
  final DateTime createdAt;

  /// The server's own timestamp string. `?after=` / `?before=` echo it back
  /// verbatim: re-formatting a parsed DateTime can drop sub-microsecond digits
  /// and re-fetch the last message on every poll.
  final String createdAtRaw;

  final ChatAttachment? attachment;

  /// sent | delivered | read — only on my own messages.
  final String? status;

  /// Groups only, my own messages only.
  final ReadBy? readBy;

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
    this.attachment,
    this.status,
    this.readBy,
  });

  bool get isAnnouncement => kind == 'announcement';

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final rb = json['read_by'];
    return ChatMessage(
      id: json['id'] as String,
      kind: json['kind'] as String? ?? 'text',
      body: json['body'] as String? ?? '',
      senderName: json['sender_name'] as String? ?? '',
      senderRole: json['sender_role'] as String? ?? 'family',
      isMine: json['is_mine'] as bool? ?? false,
      removed: json['removed'] as bool? ?? false,
      createdAt: _time(json['created_at']),
      createdAtRaw: json['created_at'] as String? ?? '',
      attachment: json['attachment'] is Map<String, dynamic>
          ? ChatAttachment.fromJson(json['attachment'])
          : null,
      status: json['status'] as String?,
      readBy: rb is Map
          ? ReadBy((rb['count'] as num?)?.toInt() ?? 0,
              (rb['total'] as num?)?.toInt() ?? 0)
          : null,
    );
  }
}

/// One `GET /classrooms/:id/messages` page. The permission fields ride along
/// so an open chat notices an admin pausing it on its next poll.
class MessagesPage {
  final List<ChatMessage> messages;
  final bool? canPost;
  final bool? postingBlocked;
  final List<String>? postRoles;

  const MessagesPage(this.messages,
      {this.canPost, this.postingBlocked, this.postRoles});

  factory MessagesPage.fromJson(Map<String, dynamic> json) => MessagesPage(
        ((json['messages'] as List?) ?? const [])
            .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
            .toList(),
        canPost: json['can_post'] as bool?,
        postingBlocked: json['posting_blocked'] as bool?,
        postRoles: (json['post_roles'] as List?)?.map((e) => e.toString()).toList(),
      );
}

/// Someone this login may start a 1-to-1 with. The token is opaque and bound
/// to the caller; it is not a user id.
class ChatContact {
  final String token;
  final String displayName;
  final String role;

  const ChatContact({
    required this.token,
    required this.displayName,
    required this.role,
  });

  factory ChatContact.fromJson(Map<String, dynamic> json) => ChatContact(
        token: json['user_id_token'] as String? ?? '',
        displayName: json['display_name'] as String? ?? '',
        role: json['role'] as String? ?? 'family',
      );
}

class Receipt {
  final String displayName;
  final String role;
  final DateTime at;

  const Receipt({required this.displayName, required this.role, required this.at});

  factory Receipt.fromJson(Map<String, dynamic> json) => Receipt(
        displayName: json['display_name'] as String? ?? '',
        role: json['role'] as String? ?? 'family',
        at: _time(json['at']),
      );
}

class Receipts {
  final List<Receipt> read;

  /// Received but not yet read.
  final List<Receipt> delivered;

  const Receipts({this.read = const [], this.delivered = const []});

  factory Receipts.fromJson(Map<String, dynamic> json) {
    List<Receipt> list(dynamic v) => ((v as List?) ?? const [])
        .map((e) => Receipt.fromJson(e as Map<String, dynamic>))
        .toList();
    return Receipts(read: list(json['read']), delivered: list(json['delivered']));
  }
}

/// `POST .../attachments` → where to PUT the bytes, and the key to send.
class UploadSlot {
  final String uploadUrl;
  final String key;
  final String method;
  final Map<String, String> headers;

  const UploadSlot({
    required this.uploadUrl,
    required this.key,
    this.method = 'PUT',
    this.headers = const {},
  });

  factory UploadSlot.fromJson(Map<String, dynamic> json) => UploadSlot(
        uploadUrl: json['upload_url'] as String? ?? '',
        key: json['key'] as String? ?? '',
        method: json['method'] as String? ?? 'PUT',
        headers: ((json['headers'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), v.toString())),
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
