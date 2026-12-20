import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'data/services/push_service.dart';

class UpfundaApp extends ConsumerWidget {
  const UpfundaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    PushService.instance
        .attachNavigator((id) => router.push('/messages/$id'));

    return MaterialApp.router(
      title: 'Upfunda',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      routerConfig: router,
    );
  }
}
