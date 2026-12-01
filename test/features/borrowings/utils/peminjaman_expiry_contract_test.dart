import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String sql;

  setUpAll(() {
    sql = File('database/migrasi_kedaluwarsa_pengajuan.sql').readAsStringSync();
  });

  test(
    'pengajuan pending dibatalkan setelah satu jam dan disimpan sebagai riwayat',
    () {
      expect(sql, contains("status = 'menunggu_persetujuan'"));
      expect(sql, contains("INTERVAL '1 hour'"));
      expect(sql, contains("SET status = 'dibatalkan'"));
      expect(sql, contains('FOR UPDATE SKIP LOCKED'));
      expect(sql, contains('Pengajuan dibatalkan otomatis'));
      expect(sql, contains("cron.schedule("));
      expect(sql, contains("'* * * * *'"));
    },
  );

  test(
    'petugas tidak dapat menyetujui pengajuan yang sudah melewati batas',
    () {
      expect(sql, contains('trg_cegah_persetujuan_pengajuan_kedaluwarsa'));
      expect(sql, contains("NEW.status = 'disetujui'"));
      expect(
        sql,
        contains('Batas persetujuan pengajuan sudah lewat satu jam.'),
      );
    },
  );

  test(
    'membatalkan pengajuan membuat notifikasi admin dan user yang berbeda',
    () {
      expect(sql, contains('AFTER UPDATE OF status ON public.peminjaman'));
      expect(sql, contains("pengguna.peran IN ('admin', 'staf')"));
      expect(sql, contains('pengguna.aktif = true'));
      expect(sql, contains('pengguna.notifikasi_aktif = true'));
      expect(sql, contains("'pembatalan_pengajuan_admin'"));
      expect(sql, contains("'pembatalan_pengajuan_user'"));
      expect(sql, contains('ON CONFLICT (user_id, event_key) DO NOTHING'));

      final pushFunction = File(
        'supabase/functions/send-notification-push/index.ts',
      ).readAsStringSync();
      expect(pushFunction, contains("'pembatalan_pengajuan_admin'"));
      expect(pushFunction, contains("'pembatalan_pengajuan_user'"));
    },
  );
}
