import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'env_config.dart';

/// Firebase for the local stack (`--dart-define=USE_AUTH_EMULATOR=true`).
///
/// The app's real `firebase_options.dart` points at the production project, so
/// emulator mode never reads it: the default app is created with these
/// placeholder options for project `demo-upfunda` (a `demo-` project id has no
/// cloud counterpart, so nothing here can reach real data), and every Auth call
/// goes to the emulator on the host.
class EmulatorFirebase {
  EmulatorFirebase._();

  static const projectId = 'demo-upfunda';
  static const authPort = 9099;

  // Well-formed but fake: the Auth emulator ignores the key, and the Android
  // SDKs reject a key or app id that does not match the real formats.
  static const options = FirebaseOptions(
    apiKey: 'AIzaSyDemoUpfundaLocalEmulatorKey000000',
    appId: '1:000000000000:android:0000000000000000',
    messagingSenderId: '000000000000',
    projectId: projectId,
    storageBucket: '$projectId.appspot.com',
  );

  static Future<void> initialize() async {
    try {
      await Firebase.initializeApp(options: options);
    } on FirebaseException catch (e) {
      // A native google-services.json for another project already created the
      // default app on Android. Auth still goes to the emulator below.
      if (e.code != 'duplicate-app') rethrow;
      debugPrint('[emulator] default Firebase app already exists '
          '(${Firebase.app().options.projectId}); using it with the Auth emulator');
      await Firebase.initializeApp();
    }
    await FirebaseAuth.instance
        .useAuthEmulator(EnvConfig.emulatorHost, authPort);
  }

  /// True when the default app is the demo project, i.e. it is safe to talk to
  /// project-scoped Firebase services (FCM) without touching a real project.
  static bool get isDemoProject =>
      Firebase.apps.isNotEmpty && Firebase.app().options.projectId == projectId;
}
