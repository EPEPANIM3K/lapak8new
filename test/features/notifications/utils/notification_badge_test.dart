import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/notifications/models/notification_record.dart';
import 'package:lapak8new/features/notifications/utils/badge_count.dart';
import 'package:lapak8new/features/notifications/utils/notification_selection.dart';

NotificationRecord _record({
  required String id,
  String? relatedEntity,
  String? relatedId,
  bool sudahDibaca = false,
}) {
  return NotificationRecord.fromMap({
    'id': id,
    'user_id': 'user-1',
    'judul': 'Judul',
    'isi': 'Isi',
    'related_entity': relatedEntity,
    'related_id': relatedId,
    'sudah_dibaca': sudahDibaca ? 1 : 0,
  });
}

void main() {
  group('NotificationRecord.fromMap', () {
    test('mengonversi sudah_dibaca int dan created_at string', () {
      final record = NotificationRecord.fromMap({
        'id': 'n1',
        'judul': 'Pengajuan Peminjaman Baru',
        'isi': 'Isi notifikasi',
        'sudah_dibaca': 1,
        'created_at': '2026-11-28T10:00:00.000Z',
      });

      expect(record.id, 'n1');
      expect(record.sudahDibaca, isTrue);
      expect(record.createdAt, DateTime.utc(2026, 11, 28, 10));
      expect(record.relatedEntity, isNull);
      expect(record.relatedId, isNull);
    });

    test('membaca created_at yang sudah bertipe DateTime', () {
      final createdAt = DateTime.utc(2026, 11, 28, 11);
      final record = NotificationRecord.fromMap({
        'id': 'n2',
        'sudah_dibaca': false,
        'created_at': createdAt,
      });

      expect(record.createdAt, createdAt);
      expect(record.sudahDibaca, isFalse);
    });
  });

  group('formatBadgeCount', () {
    test('menampilkan angka dan membatasi 99+', () {
      expect(formatBadgeCount(0), '0');
      expect(formatBadgeCount(3), '3');
      expect(formatBadgeCount(99), '99');
      expect(formatBadgeCount(100), '99+');
    });
  });

  group('preferredUnreadAdminEntity', () {
    test('pengembalian diprioritaskan dan otomatis dipilih', () {
      final records = [
        _record(id: 'n1', relatedEntity: 'pengajuan_peminjaman'),
        _record(id: 'n2', relatedEntity: 'pengajuan_pengembalian'),
      ];

      expect(preferredUnreadAdminEntity(records), 'pengajuan_pengembalian');
    });

    test('pembatalan pengajuan membuka riwayat admin', () {
      final records = [
        _record(id: 'n1', relatedEntity: 'pembatalan_pengajuan_admin'),
      ];

      expect(preferredUnreadAdminEntity(records), 'pembatalan_pengajuan_admin');
      expect(
        adminActivityNotificationEntities,
        isNot(contains('pembatalan_pengajuan_admin')),
      );
      expect(
        userBorrowingNotificationEntities,
        contains('pembatalan_pengajuan_user'),
      );
    });

    test('mengembalikan null bila semua sudah dibaca', () {
      final records = [
        _record(
          id: 'n1',
          relatedEntity: 'pengajuan_pengembalian',
          sudahDibaca: true,
        ),
      ];

      expect(preferredUnreadAdminEntity(records), isNull);
    });
  });

  group('countUnreadNotifications', () {
    test('memisahkan badge aktivitas admin dari notifikasi riwayat', () {
      final records = [
        _record(id: 'activity-loan', relatedEntity: 'pengajuan_peminjaman'),
        _record(id: 'activity-return', relatedEntity: 'pengajuan_pengembalian'),
        _record(
          id: 'history-cancel',
          relatedEntity: 'pembatalan_pengajuan_admin',
        ),
      ];

      expect(
        countUnreadNotifications(
          records,
          entities: adminActivityNotificationEntities,
        ),
        2,
      );
      expect(
        countUnreadNotifications(
          records,
          entities: const {'pembatalan_pengajuan_admin'},
        ),
        1,
      );
    });

    test('menghitung hanya notifikasi peminjaman user yang belum dibaca', () {
      final records = [
        _record(id: 'n1', relatedEntity: 'persetujuan_peminjaman'),
        _record(id: 'n2', relatedEntity: 'penolakan_peminjaman'),
        _record(id: 'n3', relatedEntity: 'peminjaman_lama'),
        _record(
          id: 'n4',
          relatedEntity: 'pengambilan_peminjaman',
          sudahDibaca: true,
        ),
      ];

      expect(
        countUnreadNotifications(
          records,
          entities: userBorrowingNotificationEntities,
        ),
        2,
      );
    });

    test('menghindari penghitungan ganda untuk ID notifikasi yang sama', () {
      final records = [
        _record(id: 'n1', relatedEntity: 'persetujuan_peminjaman'),
        _record(id: 'n1', relatedEntity: 'persetujuan_peminjaman'),
        _record(id: 'n2', relatedEntity: 'pengembalian_selesai'),
      ];

      expect(
        countUnreadNotifications(
          records,
          entities: userBorrowingNotificationEntities,
        ),
        2,
      );
    });
  });

  group('selectUnreadTransactionIds', () {
    test('hanya ID unik untuk entity sama yang terlihat dan belum dibaca', () {
      final records = [
        _record(
          id: 'n1',
          relatedEntity: 'pengajuan_peminjaman',
          relatedId: 'tx-1',
        ),
        _record(
          id: 'n2',
          relatedEntity: 'pengajuan_peminjaman',
          relatedId: 'tx-1',
        ),
        _record(
          id: 'n3',
          relatedEntity: 'pengajuan_peminjaman',
          relatedId: 'tx-2',
        ),
        _record(
          id: 'n4',
          relatedEntity: 'pengajuan_peminjaman',
          relatedId: 'tx-3',
          sudahDibaca: true,
        ),
        _record(id: 'n5', relatedEntity: 'pengajuan_peminjaman'),
        _record(
          id: 'n6',
          relatedEntity: 'pengajuan_pengembalian',
          relatedId: 'tx-4',
        ),
      ];

      final result = selectUnreadTransactionIds(
        records: records,
        entity: 'pengajuan_peminjaman',
        visibleTransactionIds: ['tx-1', 'tx-2', 'tx-3', 'tx-4', 'tx-5'],
      );

      expect(result, ['tx-1', 'tx-2']);
    });

    test('menghormati filter/pencarian lewat visible ids', () {
      final records = [
        _record(
          id: 'n1',
          relatedEntity: 'pengajuan_peminjaman',
          relatedId: 'tx-1',
        ),
        _record(
          id: 'n2',
          relatedEntity: 'pengajuan_peminjaman',
          relatedId: 'tx-2',
        ),
      ];

      expect(
        selectUnreadTransactionIds(
          records: records,
          entity: 'pengajuan_peminjaman',
          visibleTransactionIds: const ['tx-2'],
        ),
        ['tx-2'],
      );
    });
  });

  group('user borrowing notification selection', () {
    test('selects unread borrowing IDs across approval and return events', () {
      final records = [
        _record(
          id: 'approval-1',
          relatedEntity: 'persetujuan_peminjaman',
          relatedId: 'loan-1',
        ),
        _record(
          id: 'returned-1',
          relatedEntity: 'pengembalian_selesai',
          relatedId: 'loan-1',
        ),
        _record(
          id: 'unrelated',
          relatedEntity: 'pengajuan_pengembalian',
          relatedId: 'loan-2',
        ),
        _record(
          id: 'read',
          relatedEntity: 'pengambilan_peminjaman',
          relatedId: 'loan-3',
          sudahDibaca: true,
        ),
      ];

      final transactionIds = selectUnreadTransactionIdsForEntities(
        records: records,
        entities: userBorrowingNotificationEntities,
        visibleTransactionIds: const ['loan-1', 'loan-3'],
      );
      final notificationIds = selectNotificationIdsForEntities(
        records: records,
        entities: userBorrowingNotificationEntities,
        transactionIds: transactionIds,
      );

      expect(transactionIds, ['loan-1']);
      expect(notificationIds, ['approval-1', 'returned-1']);
    });
  });

  group('unread activity notification selection', () {
    test('includes unread entity notifications even without related IDs', () {
      final records = [
        _record(
          id: 'visible',
          relatedEntity: 'pengajuan_pengembalian',
          relatedId: 'loan-1',
        ),
        _record(id: 'no-related-id', relatedEntity: 'pengajuan_pengembalian'),
        _record(id: 'other-entity', relatedEntity: 'persetujuan_peminjaman'),
        _record(
          id: 'already-read',
          relatedEntity: 'pengajuan_pengembalian',
          sudahDibaca: true,
        ),
      ];

      expect(
        selectUnreadNotificationIdsForEntities(
          records: records,
          entities: adminActivityNotificationEntities,
        ),
        ['visible', 'no-related-id'],
      );
    });
  });

  group('hasNotificationForEntities', () {
    test(
      'hanya benar bila ada notifikasi belum dibaca untuk entity yang diminta',
      () {
        final records = [
          _record(id: 'n1', relatedEntity: 'persetujuan_peminjaman'),
          _record(id: 'n2', relatedEntity: 'pengajuan_pengembalian'),
          _record(id: 'n3', relatedEntity: 'lain'),
          _record(id: 'n4'),
        ];

        expect(
          hasNotificationForEntities(records, const {'persetujuan_peminjaman'}),
          isTrue,
        );
        expect(
          hasNotificationForEntities(records, const {'pengajuan_peminjaman'}),
          isFalse,
        );
        expect(
          hasNotificationForEntities(records, const {
            'persetujuan_peminjaman',
            'pengajuan_pengembalian',
          }),
          isTrue,
        );
        expect(
          hasNotificationForEntities(const [], const {
            'persetujuan_peminjaman',
          }),
          isFalse,
        );
      },
    );
  });

  group('selectNotificationIds', () {
    test('mengembalikan semua notifikasi untuk transaksi yang diberikan', () {
      final records = [
        _record(
          id: 'n1',
          relatedEntity: 'pengajuan_peminjaman',
          relatedId: 'tx-1',
        ),
        _record(
          id: 'n2',
          relatedEntity: 'pengajuan_peminjaman',
          relatedId: 'tx-1',
        ),
        _record(
          id: 'n3',
          relatedEntity: 'pengajuan_peminjaman',
          relatedId: 'tx-2',
        ),
        _record(
          id: 'n4',
          relatedEntity: 'pengajuan_pengembalian',
          relatedId: 'tx-1',
        ),
      ];

      final result = selectNotificationIds(
        records: records,
        entity: 'pengajuan_peminjaman',
        transactionIds: ['tx-1'],
      );

      expect(result, ['n1', 'n2']);
    });
  });

  group('overdue reminder selection', () {
    test('pengingat keterlambatan masuk set auto-read peminjaman user', () {
      expect(
        userBorrowingNotificationEntities,
        contains('keterlambatan_peminjaman'),
      );

      final records = [
        _record(
          id: 'n1',
          relatedEntity: 'keterlambatan_peminjaman',
          relatedId: 'p1',
        ),
      ];

      expect(countUnreadNotifications(records), 1);
      expect(
        hasNotificationForEntities(records, userBorrowingNotificationEntities),
        isTrue,
      );
      expect(
        selectNotificationIdsForEntities(
          records: records,
          entities: userBorrowingNotificationEntities,
          transactionIds: ['p1'],
        ),
        ['n1'],
      );
    });
  });
}
