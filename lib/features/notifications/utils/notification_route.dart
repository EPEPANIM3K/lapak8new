String notificationRoute({
  required String? relatedEntity,
  required bool isAdmin,
}) {
  switch (relatedEntity) {
    case 'pengajuan_peminjaman':
    case 'pengajuan_pengembalian':
      return isAdmin ? '/admin/borrowings' : '/';
    case 'persetujuan_peminjaman':
    case 'penolakan_peminjaman':
    case 'pengambilan_peminjaman':
    case 'pengembalian_selesai':
    case 'keterlambatan_peminjaman':
      return '/borrowings';
    default:
      return '/';
  }
}
