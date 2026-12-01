import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/auth/utils/blokir_pesan.dart';

void main() {
  test('memakai pesan lokasi yang tersimpan', () {
    const pesan =
        'Akun Anda diblokir karena pelanggaran. Datangi Aula dan temui petugas!';
    expect(pesanAkunDiblokir(pesan), pesan);
  });

  test('fallback aman untuk keterangan kosong', () {
    expect(pesanAkunDiblokir(null), 'Akun ini dinonaktifkan. Hubungi petugas.');
    expect(pesanAkunDiblokir('   '), 'Akun ini dinonaktifkan. Hubungi petugas.');
  });
}
