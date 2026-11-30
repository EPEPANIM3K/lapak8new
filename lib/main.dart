import 'dart:async';

import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/constants/app_colors.dart';
import 'core/router/app_router.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/notifications/controllers/fcm_token_controller.dart';
import 'features/notifications/controllers/notification_badge_controller.dart';

final fcmTokenController = FcmTokenController();

final FlutterLocalNotificationsPlugin localNotifications =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationChannel lapak8NotificationChannel =
    AndroidNotificationChannel(
      'lapak8_notifications',
      'Notifikasi LAPAK8',
      description: 'Notifikasi aktivitas peminjaman LAPAK8',
      importance: Importance.max,
    );

Future<void> initializeLocalNotifications() async {
  const initializationSettings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  );

  await localNotifications.initialize(settings: initializationSettings);

  final androidPlugin = localNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  await androidPlugin?.createNotificationChannel(lapak8NotificationChannel);
}

Future<void> showForegroundNotification(RemoteMessage message) async {
  final notification = message.notification;

  final title = notification?.title ?? 'Notifikasi LAPAK8';
  final body = notification?.body ?? '';

  if (body.isEmpty) return;

  await localNotifications.show(
    id: DateTime.now().millisecondsSinceEpoch.remainder(2147483647),
    title: title,
    body: body,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        'lapak8_notifications',
        'Notifikasi LAPAK8',
        channelDescription: 'Notifikasi aktivitas peminjaman LAPAK8',
        importance: Importance.max,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      ),
    ),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await Firebase.initializeApp();
      await Permission.notification.request();
      await FirebaseMessaging.instance.setAutoInitEnabled(true);
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
            alert: true,
            badge: true,
            sound: true,
          );
      await initializeLocalNotifications();
      FirebaseMessaging.onMessage.listen(showForegroundNotification);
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
    await fcmTokenController.bind(userId);
  }

  void syncNotificationBinding() {
    final userId = authProvider.user?.id;
    if (userId == boundNotificationUserId) return;
    boundNotificationUserId = userId;
    notificationBadgeController.bind(userId);
    unawaited(syncFcmBinding(userId));
  }

  authProvider.addListener(syncNotificationBinding);
  syncNotificationBinding();

  runApp(const Lapak8App());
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
      ),
      builder: (context, child) => AdaptiveToolbarHost(child: child!),
      routerConfig: appRouter,
    );
  }
}
