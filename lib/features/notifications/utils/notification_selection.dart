import '../models/notification_record.dart';

const userBorrowingNotificationEntities = <String>{
  'persetujuan_peminjaman',
  'penolakan_peminjaman',
  'pengambilan_peminjaman',
  'pengembalian_selesai',
  'keterlambatan_peminjaman',
  'pembatalan_pengajuan_user',
};

const adminActivityNotificationEntities = <String>{
  'pengajuan_peminjaman',
  'pengajuan_pengembalian',
};

String? preferredUnreadAdminEntity(Iterable<NotificationRecord> records) {
  final unread = records.where((record) => !record.sudahDibaca).toList();
  if (unread.any(
    (record) => record.relatedEntity == 'pengajuan_pengembalian',
  )) {
    return 'pengajuan_pengembalian';
  }
  if (unread.any(
    (record) => record.relatedEntity == 'pembatalan_pengajuan_admin',
  )) {
    return 'pembatalan_pengajuan_admin';
  }
  if (unread.any((record) => record.relatedEntity == 'pengajuan_peminjaman')) {
    return 'pengajuan_peminjaman';
  }
  return null;
}

int countUnreadNotifications(
  Iterable<NotificationRecord> records, {
  Set<String>? entities,
}) {
  final seen = <String>{};
  var count = 0;

  for (final record in records) {
    if (record.sudahDibaca) continue;
    if (entities != null && !entities.contains(record.relatedEntity)) continue;
    if (seen.add(record.id)) count++;
  }

  return count;
}

List<String> selectUnreadTransactionIds({
  required Iterable<NotificationRecord> records,
  required String entity,
  required Iterable<String> visibleTransactionIds,
}) => selectUnreadTransactionIdsForEntities(
  records: records,
  entities: {entity},
  visibleTransactionIds: visibleTransactionIds,
);

List<String> selectUnreadTransactionIdsForEntities({
  required Iterable<NotificationRecord> records,
  required Set<String> entities,
  required Iterable<String> visibleTransactionIds,
}) {
  final visible = visibleTransactionIds.toSet();
  final seen = <String>{};
  final result = <String>[];

  for (final record in records) {
    if (record.sudahDibaca || !entities.contains(record.relatedEntity)) {
      continue;
    }
    final id = record.relatedId;
    if (id == null || !visible.contains(id) || !seen.add(id)) continue;
    result.add(id);
  }

  return result;
}

bool hasNotificationForEntities(
  Iterable<NotificationRecord> records,
  Set<String> entities,
) {
  return records.any(
    (record) =>
        record.relatedEntity != null && entities.contains(record.relatedEntity),
  );
}

List<String> selectNotificationIds({
  required Iterable<NotificationRecord> records,
  required String entity,
  required Iterable<String> transactionIds,
}) => selectNotificationIdsForEntities(
  records: records,
  entities: {entity},
  transactionIds: transactionIds,
);

List<String> selectNotificationIdsForEntities({
  required Iterable<NotificationRecord> records,
  required Set<String> entities,
  required Iterable<String> transactionIds,
}) {
  final ids = transactionIds.toSet();
  final result = <String>[];

  for (final record in records) {
    if (record.sudahDibaca || !entities.contains(record.relatedEntity)) {
      continue;
    }
    final id = record.relatedId;
    if (id != null && ids.contains(id)) {
      result.add(record.id);
    }
  }
  return result;
}

List<String> selectUnreadNotificationIdsForEntities({
  required Iterable<NotificationRecord> records,
  required Set<String> entities,
}) {
  final seen = <String>{};
  final result = <String>[];

  for (final record in records) {
    if (record.sudahDibaca ||
        !entities.contains(record.relatedEntity) ||
        record.id.isEmpty ||
        !seen.add(record.id)) {
      continue;
    }
    result.add(record.id);
  }

  return result;
}
