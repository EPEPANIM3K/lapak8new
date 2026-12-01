import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('router tidak lagi memuat halaman daftar notifikasi', () {
    final router = File('lib/core/router/app_router.dart').readAsStringSync();
    expect(router, isNot(contains('notifications_screen.dart')));
    expect(router, isNot(contains("path: '/notifications'")));
    expect(router, isNot(contains('NotificationsScreen')));
  });
}
