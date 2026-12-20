import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/utils/env_config.dart';
import '../data/models/classroom_model.dart';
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

String _errorText(Object e) {
  if (e is DioException) {
    final data = e.response?.data;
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
  Timer? _timer;
  StreamSubscription<String>? _pushSub;
  bool _inFlight = false;

  static const pollEvery = Duration(seconds: 15);

  ClassroomListNotifier(this._api, Stream<String> pushes)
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
          classrooms: state.classrooms, isLoading: true, loaded: state.loaded);
    }
    try {
      final list = await _api.listClassrooms();
      if (!mounted) return;
      state = ClassroomListState(classrooms: list, loaded: true);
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
final classroomListProvider = StateNotifierProvider.autoDispose<
    ClassroomListNotifier, ClassroomListState>((ref) {
  return ClassroomListNotifier(
    ref.watch(classroomApiProvider),
    ref.watch(classroomPushProvider),
  );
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

  const ChatState({
    this.detail,
    this.messages = const [],
    this.isLoading = true,
    this.error,
    this.sending = false,
    this.loadingOlder = false,
    this.reachedStart = false,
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
  }) =>
      ChatState(
        detail: detail ?? this.detail,
        messages: messages ?? this.messages,
        isLoading: isLoading ?? this.isLoading,
        error: clearError ? null : (error ?? this.error),
        sending: sending ?? this.sending,
        loadingOlder: loadingOlder ?? this.loadingOlder,
        reachedStart: reachedStart ?? this.reachedStart,
      );
}

class ChatNotifier extends StateNotifier<ChatState> {
  final ClassroomApi _api;
  final String classroomId;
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

  ChatNotifier(this._api, this.classroomId, Stream<String> pushes)
      : super(const ChatState()) {
    _load();
    _pushSub = pushes.where((id) => id == classroomId).listen((_) => poll(resync: true));
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        _api.getClassroom(classroomId),
        _api.getMessages(classroomId, limit: pageSize),
      ]);
      if (!mounted) return;
      final messages = results[1] as List<ChatMessage>;
      state = state.copyWith(
        detail: results[0] as ClassroomDetail,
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
      final full = resync || _ticks % _resyncEveryTicks == 0 || state.messages.isEmpty;
      final fresh = await _api.getMessages(
        classroomId,
        after: full ? null : state.messages.last.createdAtRaw,
        limit: pageSize,
      );
      if (!mounted) return;
      final before = state.messages.length;
      final merged = _merge(state.messages, fresh);
      if (!identical(merged, state.messages)) {
        state = state.copyWith(messages: merged);
      }
      final gotNewFromOthers = merged.length > before &&
          merged.skip(before).any((m) => !m.isMine);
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
      final older = await _api.getMessages(
        classroomId,
        before: state.messages.first.createdAtRaw,
        limit: pageSize,
      );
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

  /// Returns null on success, or the error to show.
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
          messages: _merge(state.messages, [msg]), sending: false);
      return null;
    } catch (e) {
      if (mounted) state = state.copyWith(sending: false);
      if (e is DioException && e.response?.statusCode == 403) {
        return 'You can no longer post in this classroom';
      }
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
    _api.markRead(classroomId).catchError((_) {});
  }

  /// Upserts by id (a re-read message may now be removed) and keeps time order.
  static List<ChatMessage> _merge(List<ChatMessage> current, List<ChatMessage> incoming) {
    if (incoming.isEmpty) return current;
    final byId = {for (final m in current) m.id: m};
    var changed = false;
    for (final m in incoming) {
      final old = byId[m.id];
      if (old == null || old.removed != m.removed || old.body != m.body) {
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
  );
});
