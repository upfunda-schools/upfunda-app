import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'core/utils/emulator_firebase.dart';
import 'core/utils/env_config.dart';
import 'core/utils/profile_storage.dart';
import 'data/services/push_service.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  await ProfileStorage.init();
  if (EnvConfig.useAuthEmulator) {
    await EmulatorFirebase.initialize();
  } else {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    if (EnvConfig.useFirebaseEmulator) {
      await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
    }
  }
  // Never awaited: push must not delay startup, and failing to set it up
  // (no FCM config in emulator mode) only means no notifications.
  PushService.instance.start();
  runApp(const ProviderScope(child: UpfundaApp()));
}
