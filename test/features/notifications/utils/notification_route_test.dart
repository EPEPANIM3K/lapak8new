import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/notifications/utils/notification_route.dart';

void main() {
  test('new loan requests open the admin activity page', () {
    expect(
      notificationRoute(relatedEntity: 'pengajuan_peminjaman', isAdmin: true),
      '/admin/borrowings',
    );
    expect(
      notificationRoute(
        relatedEntity: 'pembatalan_pengajuan_admin',
        isAdmin: true,
      ),
      '/admin/history',
    );
    expect(
      notificationRoute(
        relatedEntity: 'pembatalan_pengajuan_user',
        isAdmin: false,
      ),
      '/borrowings',
    );
  });

  test('borrower status notifications open My Borrowings', () {
    for (final entity in [
      'persetujuan_peminjaman',
      'penolakan_peminjaman',
      'pengambilan_peminjaman',
      'pengembalian_selesai',
      'keterlambatan_peminjaman',
    ]) {
      expect(
        notificationRoute(relatedEntity: entity, isAdmin: false),
        '/borrowings',
      );
    }
  });

  test('unknown notifications go home because the list page is gone', () {
    expect(notificationRoute(relatedEntity: 'unknown', isAdmin: false), '/');
    expect(
      notificationRoute(relatedEntity: 'pengajuan_peminjaman', isAdmin: false),
      '/',
    );
    expect(
      notificationRoute(
        relatedEntity: 'keterlambatan_peminjaman',
        isAdmin: false,
      ),
      '/borrowings',
    );
  });
}
