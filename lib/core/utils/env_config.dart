import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class EnvConfig {
  EnvConfig._();

  // Firebase
  static String get firebaseApiKey => dotenv.env['FIREBASE_API_KEY'] ?? '';
  static String get firebaseAuthDomain => dotenv.env['FIREBASE_AUTH_DOMAIN'] ?? '';
  static String get firebaseProjectId => dotenv.env['FIREBASE_PROJECT_ID'] ?? '';
  static String get firebaseStorageBucket => dotenv.env['FIREBASE_STORAGE_BUCKET'] ?? '';
  static String get firebaseMessagingSenderId => dotenv.env['FIREBASE_MESSAGING_SENDER_ID'] ?? '';
  static String get firebaseAppId => dotenv.env['FIREBASE_APP_ID'] ?? '';
  static String get firebaseMeasurementId => dotenv.env['FIREBASE_MEASUREMENT_ID'] ?? '';

  // API
  static String get apiBaseUrl => useAuthEmulator
      ? 'http://$emulatorHost:8080'
      : (dotenv.env['API_BASE_URL'] ?? '');

  // Razorpay
  static String get razorpayKeyId => dotenv.env['RAZORPAY_KEY_ID'] ?? '';

  // Emulator
  static bool get useFirebaseEmulator =>
      dotenv.env['USE_FIREBASE_EMULATOR'] == 'true';

  // Local stack: `--dart-define=USE_AUTH_EMULATOR=true` points Firebase Auth at
  // the emulator (project demo-upfunda) and the API at the host's :8080. It is a
  // compile-time constant so a release build can never fall into it by config.
  static const bool useAuthEmulator =
      bool.fromEnvironment('USE_AUTH_EMULATOR');

  /// The host machine as seen from the app: the Android emulator reaches it
  /// at 10.0.2.2, everything else (iOS simulator, web, desktop) at localhost.
  static String get emulatorHost =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? '10.0.2.2'
          : 'localhost';
}
