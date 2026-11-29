String notificationRoute({
  required String? relatedEntity,
  required bool isAdmin,
}) {
  switch (relatedEntity) {
    case 'pengajuan_peminjaman':
    case 'pengajuan_pengembalian':
      return isAdmin ? '/admin/borrowings' : '/notifications';
    case 'persetujuan_peminjaman':
    case 'penolakan_peminjaman':
    case 'pengambilan_peminjaman':
    case 'pengembalian_selesai':
      return '/borrowings';
    default:
      return '/notifications';
  }
}
