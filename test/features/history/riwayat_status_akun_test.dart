import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/history/models/riwayat_status_akun.dart';

void main() {
  test('memetakan riwayat suspend termasuk lokasi dan nama peminjam', () {
    final r = RiwayatStatusAkun.fromMap({
      'id': 'r1',
      'jenis': 'suspend',
      'deskripsi':
          'Akun disuspend oleh sistem karena keterlambatan pengembalian 72 jam.',
      'alasan': 'Keterlambatan pengembalian 72 jam',
      'nama_barang': 'Proyektor',
      'lokasi': 'Aula',
      'created_at': '2026-12-01T10:00:00.000Z',
      'peminjaman': {
        'peminjam_id': 'u1',
        'pengguna': {'nama_lengkap': 'Ani'},
      },
    });

    expect(r.id, 'r1');
    expect(r.isSuspend, isTrue);
    expect(r.isUnsuspend, isFalse);
    expect(r.alasan, 'Keterlambatan pengembalian 72 jam');
    expect(r.namaBarang, 'Proyektor');
    expect(r.lokasi, 'Aula');
    expect(r.namaPeminjam, 'Ani');
    expect(r.createdAt, DateTime.utc(2026, 12, 1, 10));
  });

  test('kolom opsional aman bila null', () {
    final r = RiwayatStatusAkun.fromMap({
      'id': 'r2',
      'jenis': 'unsuspend',
      'deskripsi': 'Akun diaktifkan kembali oleh admin.',
      'created_at': DateTime.utc(2026, 12, 2, 8),
    });

    expect(r.isUnsuspend, isTrue);
    expect(r.alasan, '');
    expect(r.namaBarang, '');
    expect(r.lokasi, '');
    expect(r.namaPeminjam, isNull);
  });
}
