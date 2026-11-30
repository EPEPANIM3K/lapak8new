/// Pesan yang ditampilkan saat login karena akun dinonaktifkan sistem.
String pesanAkunDiblokir(String? keterangan) {
  final teks = keterangan?.trim() ?? '';
  return teks.isNotEmpty ? teks : 'Akun ini dinonaktifkan. Hubungi petugas.';
}
