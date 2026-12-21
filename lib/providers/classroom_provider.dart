import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/utils/env_config.dart';
import '../data/models/classroom_model.dart';
import '../data/services/app_badge.dart';
import '../data/services/classroom_api.dart';
import '../data/services/push_service.dart';
import 'auth_provider.dart';

final classroomApiProvider = Provider<ClassroomApi>((ref) {
  return DioClassroomApi(
    baseUrl: EnvConfig.apiBaseUrl,
    authService: ref.watch(firebaseAuthServiceProvider),
  );
});

/// FCM "classroom_message" pings; overridable so tests need no Firebase.
final classroomPushProvider = Provider<Stream<String>>((ref) {
  return PushService.instance.classroomMessages;
});

/// Sets the launcher badge; overridable so tests touch no platform channel.
final appBadgeProvider = Provider<void Function(int)>((ref) => AppBadge.set);

/// Attachments over this are refused by the server; check before uploading.
const maxAttachmentBytes = 10 * 1024 * 1024;

const postingBlockedText = 'An admin has paused your messages in this group';

/// The server's `error` code on a 4xx, e.g. `posting_blocked`.
String? _errorCode(Object e) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map && data['error'] is String) return data['error'] as String;
  }
  return null;
}

String _errorText(Object e) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map && data['message'] is String) {
      return data['message'] as String;
    }
    if (data is Map && data['error'] is String) return data['error'] as String;
    if (e.response?.statusCode == 404) return 'This classroom is not available';
    return 'Could not reach the server';
  }
  return 'Something went wrong';
}

// ---------------------------------------------------------------------------
// Message center list
// ---------------------------------------------------------------------------

class ClassroomListState {
  final List<ClassroomSummary> classrooms;
  final bool isLoading;
  final bool loaded;
  final String? error;

  const ClassroomListState({
    this.classrooms = const [],
    this.isLoading = false,
    this.loaded = false,
    this.error,
  });

  int get totalUnread => classrooms.fold(0, (n, c) => n + c.unreadCount);
}

class ClassroomListNotifier extends StateNotifier<ClassroomListState> {
  final ClassroomApi _api;
  final void Function(int) _setBadge;
  Timer? _timer;
  StreamSubscription<String>? _pushSub;
  bool _inFlight = false;

  static const pollEvery = Duration(seconds: 15);

  ClassroomListNotifier(this._api, Stream<String> pushes, this._setBadge)
    : super(const ClassroomListState()) {
    refresh();
    _timer = Timer.periodic(pollEvery, (_) => refresh());
    _pushSub = pushes.listen((_) => refresh());
  }

  Future<void> refresh() async {
    if (_inFlight) return;
    _inFlight = true;
    if (!state.loaded) {
      state = ClassroomListState(
        classrooms: state.classrooms,
        isLoading: true,
        loaded: state.loaded,
      );
    }
    try {
      final list = await _api.listClassrooms();
      if (!mounted) return;
      state = ClassroomListState(classrooms: list, loaded: true);
      _api.unreadTotal().then(_setBadge, onError: (_) {});
    } catch (e) {
      if (!mounted) return;
      state = ClassroomListState(
        classrooms: state.classrooms,
        loaded: state.loaded,
        error: _errorText(e),
      );
    } finally {
      _inFlight = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pushSub?.cancel();
    super.dispose();
  }
}

/// Lives while the home screen or the message center is on the stack, which
/// is exactly when its 15 s poll is wanted.
final classroomListProvider =
    StateNotifierProvider.autoDispose<
      ClassroomListNotifier,
      ClassroomListState
    >((ref) {
      return ClassroomListNotifier(
        ref.watch(classroomApiProvider),
        ref.watch(classroomPushProvider),
        ref.watch(appBadgeProvider),
      );
    });

// ---------------------------------------------------------------------------
// Transparency consent (CH-11)
// ---------------------------------------------------------------------------

/// null = not known yet. The server refuses sends until it is accepted
/// (403 `consent_required`), so the composer waits for `true`.
class ChatConsentNotifier extends StateNotifier<bool?> {
  final ClassroomApi _api;
  ChatConsentNotifier(this._api) : super(null) {
    load();
  }

  Future<void> load() async {
    try {
      final accepted = await _api.chatConsent();
      if (mounted) state = accepted;
    } catch (_) {
      // Unknown stays unknown; a send that needs it gets the 403 and asks.
    }
  }

  /// A send came back `consent_required`.
  void required() => state = false;

  /// Returns null on success, or the error to show.
  Future<String?> accept() async {
    try {
      await _api.acceptChatConsent();
      if (mounted) state = true;
      return null;
    } catch (e) {
      return _errorText(e);
    }
  }
}

final chatConsentProvider = StateNotifierProvider<ChatConsentNotifier, bool?>((
  ref,
) {
  return ChatConsentNotifier(ref.watch(classroomApiProvider));
});

/// Who this login may start a 1-to-1 with.
final chatContactsProvider = FutureProvider.autoDispose<List<ChatContact>>((
  ref,
) {
  return ref.watch(classroomApiProvider).contacts();
});

// ---------------------------------------------------------------------------
// One chat
// ---------------------------------------------------------------------------

class ChatState {
  final ClassroomDetail? detail;
  final List<ChatMessage> messages; // ascending by time
  final bool isLoading;
  final String? error;
  final bool sending;
  final bool loadingOlder;
  final bool reachedStart;

  /// "Sending photo…" while an attachment uploads; null otherwise.
  final String? uploading;

  const ChatState({
    this.detail,
    this.messages = const [],
    this.isLoading = true,
    this.error,
    this.sending = false,
    this.loadingOlder = false,
    this.reachedStart = false,
    this.uploading,
  });

  ChatState copyWith({
    ClassroomDetail? detail,
    List<ChatMessage>? messages,
    bool? isLoading,
    String? error,
    bool clearError = false,
    bool? sending,
    bool? loadingOlder,
    bool? reachedStart,
    String? uploading,
    bool clearUploading = false,
  }) => ChatState(
    detail: detail ?? this.detail,
    messages: messages ?? this.messages,
    isLoading: isLoading ?? this.isLoading,
    error: clearError ? null : (error ?? this.error),
    sending: sending ?? this.sending,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    reachedStart: reachedStart ?? this.reachedStart,
    uploading: clearUploading ? null : (uploading ?? this.uploading),
  );
}

class ChatNotifier extends StateNotifier<ChatState> {
  final ClassroomApi _api;
  final String classroomId;
  final void Function(int) _setBadge;
  Timer? _timer;
  StreamSubscription<String>? _pushSub;
  bool _polling = false;
  int _ticks = 0;

  static const pollEvery = Duration(seconds: 3);
  static const pageSize = 50;

  /// `?after=` only ever returns new rows, so a message an admin removes after
  /// we fetched it would stay visible. Every this-many ticks the latest page
  /// is re-read and merged by id to pick up removals.
  static const _resyncEveryTicks = 10;

  /// A send refused because consent is missing; the screen asks for it.
  static const consentRequired = 'consent_required';

  ChatNotifier(
    this._api,
    this.classroomId,
    Stream<String> pushes,
    this._setBadge,
  ) : super(const ChatState()) {
    _load();
    _pushSub = pushes
        .where((id) => id == classroomId)
        .listen((_) => poll(resync: true));
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        _api.getClassroom(classroomId),
        _api.getMessages(classroomId, limit: pageSize),
      ]);
      if (!mounted) return;
      final page = results[1] as MessagesPage;
      final messages = page.messages;
      state = state.copyWith(
        detail: _withPermissions(results[0] as ClassroomDetail, page),
        messages: messages,
        isLoading: false,
        reachedStart: messages.length < pageSize,
        clearError: true,
      );
      _markRead();
      _timer ??= Timer.periodic(pollEvery, (_) => poll());
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: _errorText(e));
    }
  }

  Future<void> retry() async {
    state = state.copyWith(isLoading: true, clearError: true);
    await _load();
  }

  Future<void> poll({bool resync = false}) async {
    if (_polling || state.detail == null) return;
    _polling = true;
    _ticks++;
    try {
      // `?after=` never re-reads a message, so ticks on my own messages only
      // move on a full re-read: while any is not yet read, do one every 2nd tick.
      final ticksPending = state.messages.any(
        (m) => m.isMine && !m.removed && m.status != null && m.status != 'read',
      );
      final every = ticksPending ? 2 : _resyncEveryTicks;
      final full = resync || _ticks % every == 0 || state.messages.isEmpty;
      final page = await _api.getMessages(
        classroomId,
        after: full ? null : state.messages.last.createdAtRaw,
        limit: pageSize,
      );
      if (!mounted) return;
      final before = state.messages.length;
      final merged = _merge(state.messages, page.messages);
      final detail = state.detail;
      final updated = detail == null ? null : _withPermissions(detail, page);
      if (!identical(merged, state.messages) || !identical(updated, detail)) {
        state = state.copyWith(messages: merged, detail: updated);
      }
      final gotNewFromOthers =
          merged.length > before && merged.skip(before).any((m) => !m.isMine);
      if (gotNewFromOthers) _markRead();
    } catch (_) {
      // A missed poll is retried on the next tick.
    } finally {
      _polling = false;
    }
  }

  Future<void> loadOlder() async {
    if (state.loadingOlder || state.reachedStart || state.messages.isEmpty) {
      return;
    }
    state = state.copyWith(loadingOlder: true);
    try {
      final older = (await _api.getMessages(
        classroomId,
        before: state.messages.first.createdAtRaw,
        limit: pageSize,
      )).messages;
      if (!mounted) return;
      state = state.copyWith(
        messages: _merge(state.messages, older),
        loadingOlder: false,
        reachedStart: older.length < pageSize,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(loadingOlder: false);
    }
  }

  /// Returns null on success, or the error to show
  /// ([consentRequired] when the transparency notice must be accepted first).
  Future<String?> send(String text, {bool announcement = false}) async {
    final body = text.trim();
    if (body.isEmpty || state.sending) return null;
    state = state.copyWith(sending: true);
    try {
      final msg = await _api.postMessage(
        classroomId,
        body: body,
        kind: announcement ? 'announcement' : 'text',
      );
      if (!mounted) return null;
      state = state.copyWith(
        messages: _merge(state.messages, [msg]),
        sending: false,
      );
      return null;
    } catch (e) {
      if (mounted) state = state.copyWith(sending: false);
      return _sendError(e);
    }
  }

  /// Uploads a file through a signed PUT, then posts it as an image, pdf or
  /// voice message. Returns null on success, or the error to show.
  Future<String?> sendFile({
    required String path,
    required String name,
    required String mime,
    required String kind,
    int? durationMs,
    String caption = '',
  }) async {
    if (state.sending) return null;
    final file = File(path);
    final size = await file.length();
    if (size <= 0) return 'That file is empty';
    if (size > maxAttachmentBytes) return 'Files must be 10 MB or smaller';
    state = state.copyWith(sending: true, uploading: _uploadingLabel(kind));
    try {
      final slot = await _api.requestUpload(
        classroomId,
        filename: name,
        mime: mime,
        size: size,
      );
      await _api.upload(slot, await file.readAsBytes());
      final msg = await _api.postMessage(
        classroomId,
        kind: kind,
        body: caption.trim(),
        attachmentKey: slot.key,
        durationMs: durationMs,
      );
      if (!mounted) return null;
      state = state.copyWith(
        messages: _merge(state.messages, [msg]),
        sending: false,
        clearUploading: true,
      );
      return null;
    } catch (e) {
      if (mounted) state = state.copyWith(sending: false, clearUploading: true);
      return _sendError(e);
    }
  }

  static String _uploadingLabel(String kind) => switch (kind) {
    'image' => 'Sending photo…',
    'voice' => 'Sending voice note…',
    _ => 'Sending file…',
  };

  /// A 403 means the composer was stale (paused, roles changed, consent):
  /// re-read the classroom so the screen shows why, then say so.
  String _sendError(Object e) {
    if (e is DioException && e.response?.statusCode == 403) {
      final code = _errorCode(e);
      if (code == consentRequired) return consentRequired;
      _refreshDetail();
      if (code == 'posting_blocked') return postingBlockedText;
      return 'You can no longer post in this classroom';
    }
    return _errorText(e);
  }

  Future<void> _refreshDetail() async {
    try {
      final detail = await _api.getClassroom(classroomId);
      if (mounted) state = state.copyWith(detail: detail);
    } catch (_) {}
  }

  Future<Receipts> receipts(String messageId) =>
      _api.receipts(classroomId, messageId);

  /// Returns null on success, or the error to show.
  Future<String?> report(String messageId, String reason) async {
    try {
      await _api.report(classroomId, messageId, reason);
      return null;
    } catch (e) {
      return _errorText(e);
    }
  }

  Future<String?> setMuted(bool muted) async {
    final detail = state.detail;
    if (detail == null) return null;
    state = state.copyWith(detail: detail.copyWith(muted: muted));
    try {
      await _api.setMuted(classroomId, muted);
      return null;
    } catch (e) {
      if (mounted) state = state.copyWith(detail: detail);
      return _errorText(e);
    }
  }

  void _markRead() {
    _api
        .markRead(classroomId)
        .then((_) => _api.unreadTotal())
        .then(_setBadge)
        .catchError((_) {});
  }

  /// The poll's permission fields win over the detail fetched on open.
  /// Returns [detail] itself when nothing changed.
  static ClassroomDetail _withPermissions(
    ClassroomDetail detail,
    MessagesPage page,
  ) {
    final canPost = page.canPost ?? detail.canPost;
    final blocked = page.postingBlocked ?? detail.postingBlocked;
    final roles = page.postRoles ?? detail.postRoles;
    if (canPost == detail.canPost &&
        blocked == detail.postingBlocked &&
        roles.join(',') == detail.postRoles.join(',')) {
      return detail;
    }
    return detail.copyWith(
      canPost: canPost,
      postingBlocked: blocked,
      postRoles: roles,
    );
  }

  /// Upserts by id (a re-read message may now be removed, have advanced its
  /// ticks, or carry a re-signed attachment URL) and keeps time order.
  static List<ChatMessage> _merge(
    List<ChatMessage> current,
    List<ChatMessage> incoming,
  ) {
    if (incoming.isEmpty) return current;
    final byId = {for (final m in current) m.id: m};
    var changed = false;
    for (final m in incoming) {
      final old = byId[m.id];
      if (old == null ||
          old.removed != m.removed ||
          old.body != m.body ||
          old.status != m.status ||
          old.readBy != m.readBy ||
          old.attachment?.url != m.attachment?.url) {
        byId[m.id] = m;
        changed = true;
      }
    }
    if (!changed) return current;
    final list = byId.values.toList()
      ..sort((a, b) {
        final c = a.createdAt.compareTo(b.createdAt);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    return list;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pushSub?.cancel();
    super.dispose();
  }
}

final chatProvider = StateNotifierProvider.autoDispose
    .family<ChatNotifier, ChatState, String>((ref, classroomId) {
      return ChatNotifier(
        ref.watch(classroomApiProvider),
        classroomId,
        ref.watch(classroomPushProvider),
        ref.watch(appBadgeProvider),
      );
    });
