import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/admin/screens/facility_form_screen.dart';

void main() {
  testWidgets('location field accepts a custom location name', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FacilityFormScreen())),
    );

    final locationField = find.byKey(const Key('facility-location-field'));
    await tester.ensureVisible(locationField);
    await tester.enterText(locationField, 'Ruang Penyimpanan Baru');

    expect(
      tester.widget<TextFormField>(locationField).controller!.text,
      'Ruang Penyimpanan Baru',
    );
    expect(find.text('Tambah lokasi'), findsNothing);
  });
}
