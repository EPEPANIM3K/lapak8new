import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/notifications/controllers/account_status_controller.dart';

void main() {
  testWidgets('logout sekali saat akun nonaktif, dan bisa lagi setelah aktif', (
    tester,
  ) async {
    final stream = StreamController<List<Map<String, dynamic>>>.broadcast();
    var logoutCalls = 0;
    final controller = AccountStatusController(
      streamFactory: (_) => stream.stream,
      onDeactivated: () async => logoutCalls++,
    );
    addTearDown(controller.dispose);
    addTearDown(stream.close);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.bind('user-1');
    stream.add([
      {'id': 'user-1', 'aktif': true},
    ]);
    await tester.pumpAndSettle();
    expect(logoutCalls, 0);
    expect(controller.deactivated, isFalse);

    stream.add([
      {'id': 'user-1', 'aktif': false},
    ]);
    stream.add([
      {'id': 'user-1', 'aktif': false},
    ]);
    await tester.pumpAndSettle();
    expect(logoutCalls, 1);
    expect(controller.deactivated, isTrue);

    stream.add([
      {'id': 'user-1', 'aktif': true},
    ]);
    await tester.pumpAndSettle();
    expect(controller.deactivated, isFalse);

    stream.add([
      {'id': 'user-1', 'aktif': false},
    ]);
    await tester.pumpAndSettle();
    expect(logoutCalls, 2);

    controller.bind(null);
    stream.add([
      {'id': 'user-1', 'aktif': false},
    ]);
    await tester.pumpAndSettle();
    expect(logoutCalls, 2);
  });
}
