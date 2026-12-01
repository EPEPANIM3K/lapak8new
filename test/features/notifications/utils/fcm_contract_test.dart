import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FCM push contract', () {
    late String sql;
    late String eventSql;
    late String mainDart;
    late String gradle;
    late String config;
    late String functionCode;
    late String mainActivity;
    late String manifest;
    late String gitignore;
    late String authProvider;
    late String notificationController;
    late String readme;

    setUpAll(() {
      sql = File('database/migrasi_fcm_push_android.sql').readAsStringSync();
      eventSql = File(
        'database/migrasi_notifikasi_fcm_event.sql',
      ).readAsStringSync();
      mainDart = File('lib/main.dart').readAsStringSync();
      gradle = File('android/app/build.gradle.kts').readAsStringSync();
      config = File('supabase/config.toml').readAsStringSync();
      functionCode = File(
        'supabase/functions/send-notification-push/index.ts',
      ).readAsStringSync();
      mainActivity = File(
        'android/app/src/main/kotlin/com/lapak8new/app/MainActivity.kt',
      ).readAsStringSync();
      manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      gitignore = File('.gitignore').readAsStringSync();
      authProvider = File(
        'lib/features/auth/providers/auth_provider.dart',
      ).readAsStringSync();
      notificationController = File(
        'lib/features/notifications/controllers/fcm_notification_controller.dart',
      ).readAsStringSync();
      readme = File('database/README.md').readAsStringSync();
    });

    test('migration creates FCM token and push log tables', () {
      expect(sql, contains('CREATE TABLE IF NOT EXISTS public.fcm_tokens'));
      expect(sql, contains('CREATE TABLE IF NOT EXISTS public.fcm_push_log'));
      expect(sql, contains('fcm_tokens_user_token_key'));
      expect(sql, contains('fcm_push_log_pkey'));
    });

    test('migration grants owner-only token writes including UPDATE', () {
      expect(sql, contains('CREATE POLICY fcm_tokens_select_owner'));
      expect(sql, contains('CREATE POLICY fcm_tokens_insert_owner'));
      expect(sql, contains('CREATE POLICY fcm_tokens_update_owner'));
      expect(sql, contains('CREATE POLICY fcm_tokens_delete_owner'));
    });

    test('Android app initializes FCM and binds tokens per user', () {
      expect(mainDart, contains('Firebase.initializeApp()'));
      expect(mainDart, contains('kIsWeb'));
      expect(mainDart, contains('TargetPlatform.android'));
      expect(
        mainDart,
        contains('FirebaseMessaging.instance.requestPermission'),
      );
      expect(mainDart, contains('fcmTokenController.bind'));
      expect(mainDart, contains('fcmTokenController.unbind'));
      expect(mainDart, contains('fcmNotificationController.initialize()'));
      expect(mainDart, contains('openInitialMessage()'));
    });

    test('Android package and min SDK are set for Firebase', () {
      expect(gradle, contains('com.lapak8new.app'));
      expect(gradle, contains('minSdk = 23'));
    });

    test('push function config disables JWT and validates webhook secret', () {
      expect(config, contains('[functions.send-notification-push]'));
      expect(config, contains('verify_jwt = false'));
    });

    test('push function filters events, dedupes, and calls FCM v1', () {
      expect(functionCode, contains('x-lapak8-webhook-secret'));
      expect(functionCode, contains('pengajuan_peminjaman'));
      expect(functionCode, contains('pengajuan_pengembalian'));
      expect(functionCode, contains('persetujuan_peminjaman'));
      expect(functionCode, contains('penolakan_peminjaman'));
      expect(functionCode, contains('pengambilan_peminjaman'));
      expect(functionCode, contains('pengembalian_selesai'));
      expect(functionCode, contains('fcm_push_log'));
      expect(functionCode, contains('messages:send'));
      expect(functionCode, contains('lapak8_notifications'));
      expect(functionCode, contains('FCM_SERVICE_ACCOUNT_JSON'));
      expect(functionCode, contains('fcm.googleapis.com/v1'));
    });

    test('Android MainActivity is migrated and creates the push channel', () {
      expect(mainActivity, contains('package com.lapak8new.app'));
      expect(mainActivity, contains('NotificationChannel'));
      expect(mainActivity, contains('lapak8_notifications'));
      expect(
        manifest,
        contains(
          'com.google.firebase.messaging.default_notification_channel_id',
        ),
      );
      expect(manifest, contains('POST_NOTIFICATIONS'));
    });

    test(
      'push setup is fault isolated and token cleanup runs before signout',
      () {
        expect(mainDart, contains("debugPrint('FCM init failed"));
        expect(authProvider, contains('onBeforeSignOut'));
        expect(mainDart, contains('authProvider.onBeforeSignOut'));
        expect(gitignore, contains('android/app/google-services.json'));
      },
    );

    test(
      'push function uses documented fields and skips OAuth with no tokens',
      () {
        expect(functionCode, contains('channel_id'));
        expect(functionCode, contains("schema !== 'public'"));
        expect(functionCode, contains('length === 0'));
        expect(
          functionCode,
          contains('Notification push skipped: entity is not pushable'),
        );
        expect(
          functionCode,
          contains('Notification push skipped: no Android tokens'),
        );
        expect(functionCode, contains('Notification push processing complete'));
        expect(
          functionCode.indexOf("from('fcm_push_log').insert"),
          lessThan(functionCode.indexOf('await sendFcm(')),
        );
        expect(functionCode, contains('Failed to clear unsuccessful push log'));
        expect(functionCode, contains('failed > 0 ? 503 : 200'));

        final match = RegExp(
          r'PUSHABLE_ENTITIES = \[(.*?)\]',
          dotAll: true,
        ).firstMatch(functionCode);
        expect(match, isNotNull);
        final entities = match!
            .group(1)!
            .split(',')
            .map((entity) => entity.trim().replaceAll("'", ''))
            .where((entity) => entity.isNotEmpty)
            .toList();
        expect(entities, hasLength(9));
        expect(entities, contains('keterlambatan_peminjaman'));
        expect(entities, contains('pembatalan_pengajuan_admin'));
        expect(entities, contains('pembatalan_pengajuan_user'));
      },
    );

    test('FCM event migration covers every requested borrower status', () {
      expect(eventSql, contains("'ditolak'"));
      expect(eventSql, contains("'dipinjam'"));
      expect(eventSql, contains("'dikembalikan'"));
      expect(eventSql, contains('ON CONFLICT (user_id, event_key) DO NOTHING'));
      expect(eventSql.toUpperCase(), isNot(contains('DROP TABLE')));
    });

    test(
      'foreground and terminated notification taps route through go_router',
      () {
        expect(notificationController, contains('FirebaseMessaging.onMessage'));
        expect(notificationController, contains('getInitialMessage()'));
        expect(notificationController, contains('onMessageOpenedApp'));
        expect(notificationController, contains('appRouter.go(route)'));
        expect(notificationController, contains('_localNotifications.show('));
      },
    );

    test('database README documents secrets, SQL review, and USB testing', () {
      expect(readme, contains('FCM_SERVICE_ACCOUNT_JSON'));
      expect(readme, contains('google-services.json'));
      expect(readme, contains('migrasi_notifikasi_fcm_event.sql'));
      expect(readme, contains('flutter run -d <DEVICE_ID>'));
    });
  });
}
