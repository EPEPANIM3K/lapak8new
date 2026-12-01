import 'dart:async';

import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/constants/app_colors.dart';
import 'core/router/app_router.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/notifications/controllers/fcm_notification_controller.dart';
import 'features/notifications/controllers/fcm_token_controller.dart';
import 'features/notifications/controllers/notification_badge_controller.dart';
import 'features/notifications/controllers/account_status_controller.dart';
import 'shared/widgets/motion_blur.dart';

final fcmTokenController = FcmTokenController();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var fcmReady = false;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await Firebase.initializeApp();
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      await FirebaseMessaging.instance.setAutoInitEnabled(true);
      await fcmNotificationController.initialize();
      fcmReady = true;
    } catch (error) {
      debugPrint('FCM init failed: $error');
    }
  }

  await Supabase.initialize(
    url: SupabaseConfig.url,
    anonKey: SupabaseConfig.anonKey, // ignore: deprecated_member_use
  );
  authProvider.onBeforeSignOut = fcmTokenController.unbind;
  await authProvider.init(); // pulihkan sesi login yang tersimpan

  String? boundNotificationUserId;
  Future<void> syncFcmBinding(String? userId) async {
    await fcmTokenController.unbind();
    if (!fcmReady) return;
    await fcmTokenController.bind(userId);
  }

  void syncNotificationBinding() {
    final userId = authProvider.user?.id;
    if (userId == boundNotificationUserId) return;
    boundNotificationUserId = userId;
    notificationBadgeController.bind(userId);
    accountStatusController.bind(userId);
    unawaited(syncFcmBinding(userId));
  }

  authProvider.addListener(syncNotificationBinding);
  syncNotificationBinding();

  runApp(const Lapak8App());
  if (fcmReady) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(fcmNotificationController.openInitialMessage());
    });
  }
}

class Lapak8App extends StatelessWidget {
  const Lapak8App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'LAPAK8',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Outfit',
        scaffoldBackgroundColor: AppColors.surface,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: MotionBlurPageTransitionsBuilder(),
            TargetPlatform.iOS: MotionBlurPageTransitionsBuilder(),
            TargetPlatform.linux: MotionBlurPageTransitionsBuilder(),
            TargetPlatform.macOS: MotionBlurPageTransitionsBuilder(),
            TargetPlatform.windows: MotionBlurPageTransitionsBuilder(),
            TargetPlatform.fuchsia: MotionBlurPageTransitionsBuilder(),
          },
        ),
      ),
      builder: (context, child) =>
          MotionBlurScrollHost(child: AdaptiveToolbarHost(child: child!)),
      routerConfig: appRouter,
    );
  }
}
