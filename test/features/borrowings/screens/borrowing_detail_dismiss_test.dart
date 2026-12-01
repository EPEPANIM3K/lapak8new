import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/borrowings/models/peminjaman.dart';
import 'package:lapak8new/features/borrowings/screens/borrowing_detail_screen.dart';
import 'package:lapak8new/shared/widgets/blurred_bottom_sheet.dart';

void main() {
  testWidgets('tap outside the borrowing detail sheet dismisses it', (
    tester,
  ) async {
    final peminjaman = Peminjaman(
      id: 'booking-id',
      kodeBooking: 'LPK-TEST-001',
      peminjamId: 'user-id',
      kategori: 'Praktik',
      namaKegiatan: 'Tes',
      mulaiPada: DateTime(2026, 12, 2, 1),
      estimasiKembaliPada: DateTime(2026, 12, 2, 5),
      status: StatusPeminjaman.disetujui,
      diajukanPada: DateTime(2026, 12, 1, 10),
      dibuatPada: DateTime(2026, 12, 1, 10),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                showBlurredBottomSheet<void>(
                  context: context,
                  backgroundColor: Colors.transparent,
                  builder: (_) => BorrowingDetailSheet(
                    peminjaman: peminjaman,
                  ),
                );
              },
              child: const Text('Buka'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    expect(find.text('LPK-TEST-001'), findsOneWidget);

    await tester.tapAt(const Offset(400, 40));
    await tester.pumpAndSettle();

    expect(find.text('LPK-TEST-001'), findsNothing);
  });
}
