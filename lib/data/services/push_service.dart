import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import '../../core/utils/emulator_firebase.dart';
import '../../core/utils/env_config.dart';
import 'app_badge.dart';
import 'classroom_api.dart';
import 'firebase_auth_service.dart';

/// A push while the app is in the background or killed. Alert pushes are
/// drawn by the system from their `notification` block; during a school's
/// quiet hours the server sends families data-only pushes instead, which the
/// system never shows, and this is all they do: set the icon badge. Nothing
/// here may post a notification of its own, or quiet hours would ring.
@pragma('vm:entry-point')
Future<void> classroomBackgroundPush(RemoteMessage message) async {
  await AppBadge.setFromPushData(message.data);
}

/// FCM for classroom chat. Polling is the real-time channel; a push only makes
/// the open chat/list refresh now instead of on its next tick, and a tapped
/// notification opens its classroom.
///
/// Every step is best-effort and off the startup path: with no FCM config (the
/// emulator stack's placeholder project) getToken fails, and that must cost
/// nothing but notifications.
class PushService {
  PushService._();
  static final instance = PushService._();

  static const _type = 'classroom_message';

  final _classroomMessages = StreamController<String>.broadcast();

  /// Classroom ids that just received a message (FCM data, app in foreground).
  Stream<String> get classroomMessages => _classroomMessages.stream;

  void Function(String classroomId)? _openClassroom;
  String? _pendingOpen;
  String? _registeredFor;
  bool _started = false;

  bool get _enabled {
    if (kIsWeb) return false; // no service worker / VAPID key configured
    // Emulator mode: only ever talk to FCM as the demo project, never as a
    // real one whose google-services.json happens to be on disk.
    if (EnvConfig.useAuthEmulator && !EmulatorFirebase.isDemoProject) {
      return false;
    }
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> start() async {
    if (_started || !_enabled) return;
    _started = true;
    try {
      FirebaseMessaging.onBackgroundMessage(classroomBackgroundPush);
      // Foreground: FCM never draws a banner for an app in front, alert or
      // data-only alike, so both just refresh the badge and the open screens.
      FirebaseMessaging.onMessage.listen((m) {
        AppBadge.setFromPushData(m.data);
        final id = _classroomId(m);
        if (id != null) _classroomMessages.add(id);
      });
      FirebaseMessaging.onMessageOpenedApp.listen((m) {
        final id = _classroomId(m);
        if (id != null) _open(id);
      });
      FirebaseMessaging.instance.onTokenRefresh.listen(
        (t) => _register(t),
        onError: (Object e) => debugPrint('[push] token refresh: $e'),
      );
      final initial = await FirebaseMessaging.instance
          .getInitialMessage()
          .timeout(const Duration(seconds: 5));
      final id = initial == null ? null : _classroomId(initial);
      if (id != null) _open(id);
    } catch (e) {
      debugPrint('[push] unavailable: $e');
    }
    FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user == null) {
        _registeredFor = null;
      } else if (_registeredFor != user.uid) {
        _registeredFor = user.uid;
        _registerCurrentToken();
      }
    });
  }

  /// Called once the router exists; replays a tap that launched the app.
  void attachNavigator(void Function(String classroomId) open) {
    _openClassroom = open;
    final pending = _pendingOpen;
    _pendingOpen = null;
    if (pending != null) open(pending);
  }

  void _open(String id) {
    final open = _openClassroom;
    if (open == null) {
      _pendingOpen = id;
    } else {
      open(id);
    }
  }

  String? _classroomId(RemoteMessage m) {
    if (m.data['type'] != _type) return null;
    final id = m.data['classroom_id'];
    return id is String && id.isNotEmpty ? id : null;
  }

  Future<void> _registerCurrentToken() async {
    try {
      final settings = await FirebaseMessaging.instance
          .requestPermission()
          .timeout(const Duration(seconds: 60));
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await FirebaseMessaging.instance
          .getToken()
          .timeout(const Duration(seconds: 15));
      if (token != null) await _register(token);
    } catch (e) {
      debugPrint('[push] no FCM token (notifications off): $e');
    }
  }

  Future<void> _register(String token) async {
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final api = DioClassroomApi(
        baseUrl: EnvConfig.apiBaseUrl,
        authService: FirebaseAuthService(),
      );
      await api.registerDevice(
        token,
        defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
      );
    } catch (e) {
      debugPrint('[push] device registration failed: $e');
    }
  }
}
