import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String sql;
  setUpAll(() {
    sql = File('database/migrasi_keterlambatan_suspend.sql').readAsStringSync();
  });

  test('migration menambah penanda suspend dan kolom riwayat', () {
    expect(sql, contains('blokir_keterangan TEXT'));
    expect(sql, contains('keterlambatan_suspend_pada TIMESTAMPTZ'));
    expect(sql, contains('nama_barang TEXT'));
    expect(sql, contains('lokasi TEXT'));
    expect(sql, contains('alasan TEXT'));
    expect(sql, contains("'suspend', 'unsuspend'"));
  });

  test('job tiap jam membuat maksimal satu pengingat per jam selama 72 jam', () {
    expect(
      sql,
      contains("cron.schedule('lapak8-keterlambatan-berjam', '0 * * * *'"),
    );
    expect(sql, contains('keterlambatan_suspend_pada IS NULL'));
    expect(sql, contains('BETWEEN 1 AND 72'));
    expect(sql, contains('ON CONFLICT (user_id, event_key) DO NOTHING'));
    expect(sql, contains("'keterlambatan_peminjaman:'"));
    expect(sql, contains("date_trunc('hour', now()) AT TIME ZONE 'UTC'"));
  });

  test('preferensi notifikasi tidak mematikan sanksi 72 jam', () {
    final loopHead = sql.substring(
      sql.indexOf('FOR v_peminjaman IN'),
      sql.indexOf('LOOP'),
    );
    expect(loopHead, isNot(contains('notifikasi_aktif')));
    expect(sql, contains('v_notifikasi_aktif = true'));
  });

  test('suspend jam ke-72 menulis riwayat sistem dan menutup kasus', () {
    expect(sql, contains('aktif = false'));
    expect(sql, contains('Keterlambatan pengembalian 72 jam'));
    expect(sql, contains('aktor_id = NULL'));
    expect(
      sql,
      contains('UPDATE public.peminjaman SET keterlambatan_suspend_pada = now()'),
    );
    expect(sql, contains("jenis = 'suspend'"));
    expect(sql, contains('v_disuspend'));
    expect(sql, contains('ALTER PUBLICATION supabase_realtime'));
  });

  test('unsuspend admin membersihkan pesan dan menulis riwayat admin', () {
    expect(sql, contains('v_aktif_lama'));
    expect(sql, contains('coalesce(p_aktif, v_aktif_lama)'));
    expect(sql, contains('THEN NULL ELSE blokir_keterangan'));
    expect(sql, contains('auth.uid()'));
    expect(sql, contains('Akun diaktifkan kembali oleh admin'));
    expect(sql, contains("jenis = 'unsuspend'"));
  });

  test('akses RPC dibatasi untuk owner/cron', () {
    expect(
      sql,
      contains('REVOKE ALL ON FUNCTION public.proses_keterlambatan_berjam()'),
    );
  });
}
