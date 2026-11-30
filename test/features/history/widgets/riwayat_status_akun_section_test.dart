import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/history/models/riwayat_status_akun.dart';
import 'package:lapak8new/features/history/widgets/riwayat_status_akun_section.dart';

void main() {
  testWidgets('menampilkan riwayat suspend dengan lokasi dan alasan', (
    tester,
  ) async {
    final records = [
      RiwayatStatusAkun.fromMap({
        'id': 'r1',
        'jenis': 'suspend',
        'deskripsi':
            'Akun disuspend oleh sistem karena keterlambatan pengembalian 72 jam.',
        'alasan': 'Keterlambatan pengembalian 72 jam',
        'nama_barang': 'Proyektor',
        'lokasi': 'Aula',
        'created_at': '2026-12-01T10:00:00.000Z',
        'peminjaman': {'pengguna': {'nama_lengkap': 'Ani'}},
      }),
    ];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RiwayatStatusAkunSection(
          title: 'Riwayat Suspend Akun',
          records: records,
          showNamaPeminjam: true,
        ),
      ),
    ));

    expect(find.text('Riwayat Suspend Akun'), findsOneWidget);
    expect(find.text('Ani'), findsOneWidget);
    expect(
      find.textContaining('Keterlambatan pengembalian 72 jam'),
      findsWidgets,
    );
    expect(find.textContaining('Proyektor'), findsOneWidget);
    expect(find.textContaining('Aula'), findsOneWidget);
  });

  testWidgets('tidak merender apa pun bila kosong', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: RiwayatStatusAkunSection(
          title: 'Riwayat Status Akun',
          records: [],
        ),
      ),
    ));
    expect(find.text('Riwayat Status Akun'), findsNothing);
  });
}
