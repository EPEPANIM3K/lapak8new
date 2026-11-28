import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FCM push contract', () {
    late String sql;

    setUpAll(() {
      sql = File('database/migrasi_fcm_push_android.sql').readAsStringSync();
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
  });
}
