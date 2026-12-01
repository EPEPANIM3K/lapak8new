import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/dashboard/widgets/qr_ticket_modal.dart';

void main() {
  testWidgets('QR ticket modal closes when the ticket is scanned', (
    tester,
  ) async {
    final ticketUsed = StreamController<bool>();

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                showDialog<void>(
                  context: context,
                  builder: (_) => QrTicketModal(
                    ticketUsedStream: ticketUsed.stream,
                    bookingCode: '#LPK-TEST-001',
                    facilityName: 'Proyektor',
                    activity: 'Presentasi',
                    schedule: '2 Des 2026 • 08:00 - 10:00 WIB',
                    qrPayload: 'LAPAK8:test:pengambilan:1234',
                    borrowerName: 'Pengguna Tes',
                    expiresAt: DateTime(2026, 12, 2),
                  ),
                );
              },
              child: const Text('Tampilkan QR'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Tampilkan QR'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('E-Tiket Akses Peminjaman'), findsOneWidget);

    ticketUsed.add(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('E-Tiket Akses Peminjaman'), findsNothing);
    unawaited(ticketUsed.close());
  });
}
