import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String activities;
  late String history;
  late String service;

  setUpAll(() {
    activities = File(
      'lib/features/admin/screens/admin_borrowings_screen.dart',
    ).readAsStringSync();
    history = File(
      'lib/features/admin/screens/admin_history_screen.dart',
    ).readAsStringSync();
    service = File(
      'lib/features/borrowings/services/peminjaman_service.dart',
    ).readAsStringSync();
  });

  test('rejected and cancelled loans are excluded from staff activity', () {
    expect(activities, contains('p.status != StatusPeminjaman.ditolak'));
    expect(activities, contains('p.status != StatusPeminjaman.dibatalkan'));
    expect(activities, contains("('Menunggu', _LoanStatus.waiting)"));
    expect(activities, contains("('Terlambat', _LoanStatus.late)"));
  });

  test('rejected and cancelled loans are included in staff history', () {
    final historyQuery = service.substring(
      service.indexOf('Future<List<Peminjaman>> ambilSemuaRiwayat'),
    );
    expect(historyQuery, contains("'ditolak'"));
    expect(historyQuery, contains("'dibatalkan'"));
    expect(history, contains('_HistoryFilter.rejected'));
    expect(history, contains("'Pengajuan ditolak'"));
  });
}
