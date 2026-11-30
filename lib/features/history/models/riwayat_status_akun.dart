class RiwayatStatusAkun {
  const RiwayatStatusAkun({
    required this.id,
    required this.jenis,
    required this.deskripsi,
    required this.alasan,
    required this.namaBarang,
    required this.lokasi,
    required this.createdAt,
    this.aktorId,
    this.namaPeminjam,
  });

  final String id;
  final String jenis;
  final String deskripsi;
  final String alasan;
  final String namaBarang;
  final String lokasi;
  final DateTime createdAt;
  final String? aktorId;
  final String? namaPeminjam;

  bool get isSuspend => jenis == 'suspend';
  bool get isUnsuspend => jenis == 'unsuspend';

  factory RiwayatStatusAkun.fromMap(Map<String, dynamic> map) {
    final peminjaman = map['peminjaman'];
    Map<String, dynamic>? peminjamanMap;
    if (peminjaman is Map) {
      peminjamanMap = Map<String, dynamic>.from(peminjaman);
    }

    String? namaPeminjam;
    final pengguna = peminjamanMap?['pengguna'];
    if (pengguna is Map) {
      final penggunaMap = Map<String, dynamic>.from(pengguna);
      final nama = penggunaMap['nama_lengkap'];
      if (nama is String && nama.trim().isNotEmpty) {
        namaPeminjam = nama;
      }
    }

    final createdAtRaw = map['created_at'];
    final createdAt = createdAtRaw is DateTime
        ? createdAtRaw
        : DateTime.tryParse(createdAtRaw?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);

    return RiwayatStatusAkun(
      id: map['id']?.toString() ?? '',
      jenis: map['jenis']?.toString() ?? '',
      deskripsi: map['deskripsi']?.toString() ?? '',
      alasan: map['alasan']?.toString() ?? '',
      namaBarang: map['nama_barang']?.toString() ?? '',
      lokasi: map['lokasi']?.toString() ?? '',
      createdAt: createdAt,
      aktorId: map['aktor_id']?.toString(),
      namaPeminjam: namaPeminjam,
    );
  }
}
