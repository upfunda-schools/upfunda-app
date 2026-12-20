import 'package:dio/dio.dart';
import '../models/classroom_model.dart';
import 'firebase_auth_service.dart';

/// Classroom chat endpoints (upfunda-be docs/CLASSROOM_CHAT.md, member side).
abstract class ClassroomApi {
  Future<List<ClassroomSummary>> listClassrooms();
  Future<ClassroomDetail> getClassroom(String id);

  /// Ascending by time. [after] polls for new, [before] pages older.
  Future<List<ChatMessage>> getMessages(
    String id, {
    String? after,
    String? before,
    int limit = 50,
  });
  Future<ChatMessage> postMessage(String id, {required String body, String kind = 'text'});
  Future<void> markRead(String id);
  Future<void> setMuted(String id, bool muted);
  Future<void> registerDevice(String token, String platform);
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
  Future<List<ChatMessage>> getMessages(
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
    final list = (res.data['messages'] as List?) ?? const [];
    return list
        .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<ChatMessage> postMessage(String id,
      {required String body, String kind = 'text'}) async {
    final res = await _dio.post('/classrooms/$id/messages',
        data: {'kind': kind, 'body': body});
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
}
