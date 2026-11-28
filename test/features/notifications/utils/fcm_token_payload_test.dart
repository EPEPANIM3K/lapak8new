import 'package:flutter_test/flutter_test.dart';

import 'package:lapak8new/features/notifications/utils/fcm_token_payload.dart';

void main() {
  group('fcmTokenPayload', () {
    test('builds an android token payload with a UTC timestamp', () {
      final payload = fcmTokenPayload(
        'user-1',
        'tok-1',
        now: DateTime.utc(2026, 11, 28, 10),
      );

      expect(payload, {
        'user_id': 'user-1',
        'token': 'tok-1',
        'platform': 'android',
        'diperbarui_pada': '2026-11-28T10:00:00.000Z',
      });
    });

    test('keeps an explicit platform value', () {
      final payload = fcmTokenPayload(
        'user-1',
        'tok-1',
        platform: 'ios',
        now: DateTime.utc(2026, 11, 28, 10),
      );

      expect(payload['platform'], 'ios');
    });
  });
}
