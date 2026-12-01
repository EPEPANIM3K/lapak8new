import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/dashboard/widgets/popular_items_section.dart';

void main() {
  testWidgets('unavailable popular item is labeled and cannot be borrowed', (
    tester,
  ) async {
    var borrowTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PopularItemsSection(
            items: const [
              PopularItem(
                id: 'facility-1',
                name: 'Proyektor',
                location: 'Gedung A',
                stockLabel: '0 Unit',
                isAvailable: false,
                imageUrl: null,
              ),
            ],
            onBorrowTap: (_) => borrowTapped = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tidak tersedia'), findsNWidgets(2));
    await tester.tap(find.text('Tidak tersedia').last);
    await tester.pump();

    expect(borrowTapped, isFalse);
  });
}
