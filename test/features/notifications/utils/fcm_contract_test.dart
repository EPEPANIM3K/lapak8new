import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FCM push contract', () {
    late String sql;
    late String mainDart;
    late String gradle;

    setUpAll(() {
      sql = File('database/migrasi_fcm_push_android.sql').readAsStringSync();
      mainDart = File('lib/main.dart').readAsStringSync();
      gradle = File('android/app/build.gradle.kts').readAsStringSync();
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
      expect(mainDart, contains('Permission.notification.request()'));
      expect(mainDart, contains('fcmTokenController.bind'));
      expect(mainDart, contains('fcmTokenController.unbind'));
    });

    test('Android package and min SDK are set for Firebase', () {
      expect(gradle, contains('com.lapak8new.app'));
      expect(gradle, contains('minSdk = 23'));
    });
  });
}
