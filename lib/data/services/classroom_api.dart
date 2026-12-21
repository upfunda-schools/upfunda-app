import 'package:dio/dio.dart';
import '../models/classroom_model.dart';
import 'firebase_auth_service.dart';

/// Classroom chat endpoints (upfunda-be docs/CLASSROOM_CHAT.md, member side).
abstract class ClassroomApi {
  Future<List<ClassroomSummary>> listClassrooms();
  Future<ClassroomDetail> getClassroom(String id);

  /// Ascending by time. [after] polls for new, [before] pages older.
  Future<MessagesPage> getMessages(
    String id, {
    String? after,
    String? before,
    int limit = 50,
  });

  /// [attachmentKey] (from [requestUpload]) makes it an image/pdf/voice
  /// message, with [body] as its optional caption.
  Future<ChatMessage> postMessage(
    String id, {
    required String body,
    String kind = 'text',
    String? attachmentKey,
    int? durationMs,
  });
  Future<void> markRead(String id);
  Future<void> setMuted(String id, bool muted);
  Future<void> registerDevice(String token, String platform);

  Future<List<ChatContact>> contacts();

  /// Returns the direct chat's classroom id (the existing one if any).
  Future<String> startDirect(String contactToken);

  Future<UploadSlot> requestUpload(
      String id, {required String filename, required String mime, required int size});

  /// PUTs the bytes to a signed URL; no API auth (the signature is the credential).
  Future<void> upload(UploadSlot slot, List<int> bytes);

  Future<Receipts> receipts(String id, String messageId);
  Future<void> report(String id, String messageId, String reason);
  Future<bool> chatConsent();
  Future<void> acceptChatConsent();
  Future<int> unreadTotal();
}

class DioClassroomApi implements ClassroomApi {
  final Dio _dio;

  DioClassroomApi({
    required String baseUrl,
    required FirebaseAuthService authService,
  }) : _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          headers: {'Content-Type': 'application/json'},
        )) {
    // Chat membership is per login, not per child, so no X-Profile-ID here.
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await authService.getIdToken();
        if (token != null) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
    ));
  }

  @override
  Future<List<ClassroomSummary>> listClassrooms() async {
    final res = await _dio.get('/classrooms');
    final list = (res.data['classrooms'] as List?) ?? const [];
    return list
        .map((e) => ClassroomSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<ClassroomDetail> getClassroom(String id) async {
    final res = await _dio.get('/classrooms/$id');
    return ClassroomDetail.fromJson(res.data as Map<String, dynamic>);
  }

  @override
  Future<MessagesPage> getMessages(
    String id, {
    String? after,
    String? before,
    int limit = 50,
  }) async {
    final res = await _dio.get('/classrooms/$id/messages', queryParameters: {
      if (after != null) 'after': after,
      if (before != null) 'before': before,
      'limit': limit,
    });
    return MessagesPage.fromJson(res.data as Map<String, dynamic>);
  }

  @override
  Future<ChatMessage> postMessage(
    String id, {
    required String body,
    String kind = 'text',
    String? attachmentKey,
    int? durationMs,
  }) async {
    final res = await _dio.post('/classrooms/$id/messages', data: {
      'kind': kind,
      'body': body,
      if (attachmentKey != null) 'attachment_key': attachmentKey,
      if (durationMs != null) 'duration_ms': durationMs,
    });
    return ChatMessage.fromJson(res.data as Map<String, dynamic>);
  }

  @override
  Future<void> markRead(String id) => _dio.post('/classrooms/$id/read');

  @override
  Future<void> setMuted(String id, bool muted) =>
      _dio.patch('/classrooms/$id/me', data: {'muted': muted});

  @override
  Future<void> registerDevice(String token, String platform) =>
      _dio.post('/me/devices', data: {'token': token, 'platform': platform});

  @override
  Future<List<ChatContact>> contacts() async {
    final res = await _dio.get('/classrooms/contacts');
    final list = (res.data['contacts'] as List?) ?? const [];
    return list
        .map((e) => ChatContact.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<String> startDirect(String contactToken) async {
    final res =
        await _dio.post('/classrooms/direct', data: {'contact': contactToken});
    return (res.data as Map<String, dynamic>)['id'] as String;
  }

  @override
  Future<UploadSlot> requestUpload(String id,
      {required String filename, required String mime, required int size}) async {
    final res = await _dio.post('/classrooms/$id/attachments',
        data: {'filename': filename, 'mime': mime, 'size': size});
    return UploadSlot.fromJson(res.data as Map<String, dynamic>);
  }

  @override
  Future<void> upload(UploadSlot slot, List<int> bytes) async {
    await Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(minutes: 2),
      receiveTimeout: const Duration(seconds: 30),
    )).request<void>(
      slot.uploadUrl,
      data: Stream.fromIterable([bytes]),
      options: Options(
        method: slot.method,
        headers: {...slot.headers, Headers.contentLengthHeader: bytes.length},
      ),
    );
  }

  @override
  Future<Receipts> receipts(String id, String messageId) async {
    final res = await _dio.get('/classrooms/$id/messages/$messageId/receipts');
    return Receipts.fromJson(res.data as Map<String, dynamic>);
  }

  @override
  Future<void> report(String id, String messageId, String reason) =>
      _dio.post('/classrooms/$id/messages/$messageId/report',
          data: {'reason': reason});

  @override
  Future<bool> chatConsent() async {
    final res = await _dio.get('/me/chat-consent');
    return (res.data as Map<String, dynamic>)['accepted'] as bool? ?? false;
  }

  @override
  Future<void> acceptChatConsent() => _dio.post('/me/chat-consent');

  @override
  Future<int> unreadTotal() async {
    final res = await _dio.get('/classrooms/unread');
    return ((res.data as Map<String, dynamic>)['total'] as num?)?.toInt() ?? 0;
  }
}
