import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../../core/router/app_router.dart';
import '../../auth/providers/auth_provider.dart';
import '../utils/notification_route.dart';

class FcmNotificationController {
  static const _channelId = 'lapak8_notifications';
  static const _channelName = 'Notifikasi LAPAK8';
  static const _channelDescription =
      'Pemberitahuan peminjaman dan persetujuan LAPAK8';
  static const _channel = AndroidNotificationChannel(
    _channelId,
    _channelName,
    description: _channelDescription,
    importance: Importance.max,
  );

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _tapSubscription;

  Future<void> initialize() async {
    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        _openPayload(payload);
      },
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);

    await _foregroundSubscription?.cancel();
    _foregroundSubscription = FirebaseMessaging.onMessage.listen(
      _showForegroundNotification,
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('FCM foreground listener failed: $error');
      },
    );

    await _tapSubscription?.cancel();
    _tapSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      (message) => _open(message.data),
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('FCM notification tap listener failed: $error');
      },
    );
  }

  Future<void> openInitialMessage() async {
    try {
      final localLaunch = await _localNotifications
          .getNotificationAppLaunchDetails();
      final localPayload = localLaunch?.notificationResponse?.payload;
      if (localLaunch?.didNotificationLaunchApp == true &&
          localPayload != null &&
          localPayload.isNotEmpty) {
        _openPayload(localPayload);
        return;
      }

      final message = await FirebaseMessaging.instance.getInitialMessage();
      if (message != null) _open(message.data);
    } catch (error) {
      debugPrint('Failed to open initial FCM notification: $error');
    }
  }

  void _openPayload(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) _open(Map<String, dynamic>.from(decoded));
    } on FormatException catch (error) {
      debugPrint('Invalid FCM notification payload: $error');
    }
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final title = message.notification?.title ?? 'Notifikasi LAPAK8';
    final body = message.notification?.body ?? '';
    if (body.isEmpty) return;

    final notificationId = message.data['notification_id'];
    final id = notificationId is String
        ? notificationId.hashCode & 0x7fffffff
        : DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
    try {
      await _localNotifications.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            importance: Importance.max,
            priority: Priority.high,
          ),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (error) {
      debugPrint('Failed to display foreground notification: $error');
    }
  }

  void _open(Map<String, dynamic> data) {
    final entity = data['related_entity'];
    final route = notificationRoute(
      relatedEntity: entity is String ? entity : null,
      isAdmin: authProvider.isAdminAtauStaf,
    );
    appRouter.go(route);
  }

  void dispose() {
    unawaited(_foregroundSubscription?.cancel());
    unawaited(_tapSubscription?.cancel());
  }
}

final fcmNotificationController = FcmNotificationController();
