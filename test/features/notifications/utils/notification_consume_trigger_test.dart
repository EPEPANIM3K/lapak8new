import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/notifications/utils/notification_consume_trigger.dart';

void main() {
  testWidgets(
    'menjadwalkan konsumsi sekali per frame saat notifier berubah',
    (tester) async {
      final notifier = ChangeNotifier();
      var calls = 0;
      final trigger = NotificationConsumeTrigger(
        listenable: notifier,
        onTrigger: () => calls++,
      );
      addTearDown(trigger.dispose);
      addTearDown(notifier.dispose);

      await tester.pumpWidget(const SizedBox.shrink());

      notifier.notifyListeners();
      notifier.notifyListeners();
      await tester.pump();

      expect(calls, 1);

      notifier.notifyListeners();
      await tester.pump();

      expect(calls, 2);

      trigger.dispose();
      notifier.notifyListeners();
      await tester.pump();

      expect(calls, 2);
    },
  );
}
