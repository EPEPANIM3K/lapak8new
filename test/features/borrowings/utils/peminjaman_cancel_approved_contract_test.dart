import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String sql;

  setUpAll(() {
    sql = File(
      'database/migrasi_batalkan_peminjaman_disetujui.sql',
    ).readAsStringSync();
  });

  test(
    'RPC hanya membolehkan pembatalan pending atau approved milik sendiri',
    () {
      expect(
        sql,
        contains("v_status NOT IN ('menunggu_persetujuan', 'disetujui')"),
      );
      expect(
        sql,
        contains('v_peminjaman_peminjam_id IS DISTINCT FROM v_peminjam_id'),
      );
      expect(sql, contains("IF v_status = 'menunggu_persetujuan'"));
      expect(sql, contains("SET status = 'dibatalkan'"));
    },
  );

  test('approved cancellation keeps audit and notification records', () {
    expect(
      sql,
      contains('Peminjaman yang telah disetujui dibatalkan oleh peminjam.'),
    );
    expect(
      sql,
      contains("OLD.status NOT IN ('menunggu_persetujuan', 'disetujui')"),
    );
    expect(sql, contains("'pembatalan_pengajuan_admin'"));
    expect(sql, contains("'pembatalan_pengajuan_user'"));
  });
}
