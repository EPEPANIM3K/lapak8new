import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/notifications/utils/notification_route.dart';

void main() {
  test('new loan requests open the admin activity page', () {
    expect(
      notificationRoute(relatedEntity: 'pengajuan_peminjaman', isAdmin: true),
      '/admin/borrowings',
    );
  });

  test('borrower status notifications open My Borrowings', () {
    for (final entity in [
      'persetujuan_peminjaman',
      'penolakan_peminjaman',
      'pengambilan_peminjaman',
      'pengembalian_selesai',
    ]) {
      expect(
        notificationRoute(relatedEntity: entity, isAdmin: false),
        '/borrowings',
      );
    }
  });

  test('unknown notifications open the notification list', () {
    expect(
      notificationRoute(relatedEntity: 'unknown', isAdmin: false),
      '/notifications',
    );
  });
}
