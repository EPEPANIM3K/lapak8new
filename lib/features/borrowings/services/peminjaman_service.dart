// lib/features/borrowings/services/peminjaman_service.dart
// Semua operasi peminjaman langsung ke Supabase (skema baru).

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:lapak8new/features/facilities/services/facility_stock_service.dart';
import 'package:lapak8new/features/history/models/riwayat_status_akun.dart';
import '../models/peminjaman.dart';

class PeminjamanException implements Exception {
  const PeminjamanException(this.pesan);
  final String pesan;
  @override
  String toString() => pesan;
}

class AktivitasPeminjamanMingguan {
  const AktivitasPeminjamanMingguan({
    required this.pengajuan,
    required this.pengembalian,
  });

  final List<DateTime> pengajuan;
  final List<DateTime> pengembalian;
}

class StatistikPeminjamanPengguna {
  const StatistikPeminjamanPengguna({
    required this.selesai,
    required this.terlambat,
  });

  final int selesai;
  final int terlambat;
}

class PeminjamanService {
  SupabaseClient get _db => Supabase.instance.client;

  Future<int> hitungMenungguPersetujuan() async {
    try {
      final response = await _db
          .from('peminjaman')
          .select('id')
          .eq('status', 'menunggu_persetujuan')
          .count(CountOption.exact);
      return response.count;
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal menghitung peminjaman yang menunggu persetujuan: ${e.message}',
      );
    }
  }

  Future<int> hitungPeminjamanAktif() async {
    try {
      final response = await _db
          .from('peminjaman')
          .select('id')
          .inFilter('status', [
            'dipinjam',
            'terlambat',
            'menunggu_pengembalian',
            'pelanggaran',
          ])
          .count(CountOption.exact);
      return response.count;
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal menghitung peminjaman aktif: ${e.message}',
      );
    }
  }

  Future<StatistikPeminjamanPengguna> ambilStatistikPeminjamanSaya() async {
    final userId = _db.auth.currentUser?.id;
    if (userId == null) throw const PeminjamanException('Belum login.');

    try {
      final rows = await _db
          .from('peminjaman')
          .select('status, estimasi_kembali_pada, dikembalikan_pada')
          .eq('peminjam_id', userId)
          .inFilter('status', ['dikembalikan', 'terlambat']);

      var lateCount = 0;
      for (final row in rows) {
        final status = row['status'] as String;
        final returnedAt = row['dikembalikan_pada'] as String?;
        final dueAt = row['estimasi_kembali_pada'] as String;
        if (status == 'terlambat' ||
            (returnedAt != null &&
                DateTime.parse(returnedAt).isAfter(DateTime.parse(dueAt)))) {
          lateCount++;
        }
      }

      return StatistikPeminjamanPengguna(
        selesai: rows.length,
        terlambat: lateCount,
      );
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal memuat statistik peminjaman: ${e.message}',
      );
    }
  }

  Future<AktivitasPeminjamanMingguan> ambilAktivitasMingguan() async {
    final now = DateTime.now();
    final mulai = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 6)).toUtc().toIso8601String();
    final akhir = now.toUtc().toIso8601String();

    try {
      final rows = await Future.wait([
        _db
            .from('peminjaman')
            .select('diajukan_pada')
            .gte('diajukan_pada', mulai)
            .lte('diajukan_pada', akhir),
        _db
            .from('peminjaman')
            .select('dikembalikan_pada')
            .gte('dikembalikan_pada', mulai)
            .lte('dikembalikan_pada', akhir),
      ]);

      return AktivitasPeminjamanMingguan(
        pengajuan: rows[0]
            .map<DateTime>(
              (row) => DateTime.parse(row['diajukan_pada'] as String),
            )
            .toList(),
        pengembalian: rows[1]
            .map<DateTime>(
              (row) => DateTime.parse(row['dikembalikan_pada'] as String),
            )
            .toList(),
      );
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal memuat aktivitas mingguan: ${e.message}',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Ambil daftar fasilitas yang tersedia (untuk dropdown form)
  // -------------------------------------------------------------------------
  Future<List<FasilitasRingkas>> ambilFasilitas() async {
    try {
      final rows = await _db
          .from('fasilitas')
          .select(
            'id, nama, kategori, total_unit, status, foto_url, lokasi(nama)',
          )
          .eq('aktif', true)
          .eq('status', 'tersedia')
          .gt('total_unit', 0)
          .order('nama');
      final rowsWithStock = await facilityStockService.addStockToRows(rows);
      return rowsWithStock
          .map<FasilitasRingkas>(FasilitasRingkas.fromMap)
          .toList();
    } on PostgrestException {
      throw const PeminjamanException(
        'Gagal memuat fasilitas. Periksa koneksi lalu coba lagi.',
      );
    } on FacilityStockException catch (e) {
      throw PeminjamanException(e.message);
    }
  }

  // -------------------------------------------------------------------------
  // Ambil satu fasilitas untuk memeriksa ketersediaan stok.
  // Mengembalikan null jika barang tidak ada atau tidak aktif.
  // -------------------------------------------------------------------------
  Future<FasilitasRingkas?> ambilFasilitasById(String id) async {
    try {
      final row = await _db
          .from('fasilitas')
          .select(
            'id, nama, kategori, total_unit, status, foto_url, lokasi(nama)',
          )
          .eq('id', id)
          .eq('aktif', true)
          .maybeSingle();
      if (row == null) return null;
      final rowsWithStock = await facilityStockService.addStockToRows([row]);
      return FasilitasRingkas.fromMap(rowsWithStock.single);
    } on PostgrestException {
      throw const PeminjamanException(
        'Gagal memuat fasilitas. Periksa koneksi lalu coba lagi.',
      );
    } on FacilityStockException catch (e) {
      throw PeminjamanException(e.message);
    }
  }

  // -------------------------------------------------------------------------
  // Ambil daftar peminjaman milik user yang sedang login
  // -------------------------------------------------------------------------
  Future<List<Peminjaman>> ambilPeminjamanSaya() async {
    try {
      final rows = await _db
          .from('peminjaman')
          .select('''
            id, kode_booking, peminjam_id, kategori, nama_kegiatan,
            catatan_tujuan, mulai_pada, estimasi_kembali_pada, status,
            alasan_penolakan, diajukan_pada, disetujui_pada,
            diambil_pada, dikembalikan_pada, return_requested_at,
            kondisi_barang,
            catatan_pengembalian, dibuat_pada:created_at,
            pengguna!peminjam_id(nama_lengkap, foto_url, nomor_induk, kelas_atau_unit),
            item_peminjaman(id, fasilitas_id, nama_fasilitas_snapshot, jumlah, fasilitas(foto_url)),
            return_inspections(
              id, status, dibuat_pada, updated_at, kondisi_barang,
              jenis_pelanggaran, denda,
              keterangan_pelanggaran, status_pembayaran, diperiksa_pada,
              dibayar_pada, pembayaran_dikonfirmasi_oleh,
              return_documentation(
                file_id, jenis, file_name, file_path, mime_type, ukuran_byte
              )
            )
          ''')
          .eq('peminjam_id', _db.auth.currentUser!.id)
          .order('created_at', ascending: false);
      return rows.map<Peminjaman>(Peminjaman.fromMap).toList();
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal memuat peminjaman: ${e.message}');
    }
  }

  Future<List<Peminjaman>> ambilDataDashboardSaya() async {
    final userId = _db.auth.currentUser?.id;
    if (userId == null) {
      throw const PeminjamanException('Belum login.');
    }

    try {
      final rows = await _db
          .from('peminjaman')
          .select('''
            id, kode_booking, peminjam_id, kategori, nama_kegiatan,
            mulai_pada, estimasi_kembali_pada, status, diajukan_pada,
            disetujui_pada, dibuat_pada:created_at,
            item_peminjaman(id, fasilitas_id, nama_fasilitas_snapshot, jumlah)
          ''')
          .eq('peminjam_id', userId)
          .inFilter('status', [
            'menunggu_persetujuan',
            'disetujui',
            'dipinjam',
            'terlambat',
            'menunggu_pengembalian',
            'pelanggaran',
          ])
          .order('mulai_pada');
      return rows.map<Peminjaman>(Peminjaman.fromMap).toList();
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal memuat ringkasan peminjaman: ${e.message}',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Ambil SEMUA peminjaman (admin/staf)
  // -------------------------------------------------------------------------
  Future<List<Peminjaman>> ambilSemuaPeminjaman({
    String? statusFilter,
    int halaman = 0,
    int perHalaman = 20,
  }) async {
    try {
      var query = _db.from('peminjaman').select('''
            id, kode_booking, peminjam_id, kategori, nama_kegiatan,
            mulai_pada, estimasi_kembali_pada, status, diajukan_pada,
            alasan_penolakan, dikembalikan_pada, return_requested_at,
            kondisi_barang,
            catatan_pengembalian, dibuat_pada:created_at,
            pengguna!peminjam_id(nama_lengkap, foto_url, nomor_induk, kelas_atau_unit),
            item_peminjaman(
              id, fasilitas_id, nama_fasilitas_snapshot, jumlah,
              fasilitas(foto_url)
            ),
            return_inspections(
              id, status, dibuat_pada, updated_at, kondisi_barang,
              jenis_pelanggaran, denda,
              keterangan_pelanggaran, status_pembayaran, diperiksa_pada,
              dibayar_pada, pembayaran_dikonfirmasi_oleh,
              return_documentation(
                file_id, jenis, file_name, file_path, mime_type, ukuran_byte
              )
            )
          ''');

      if (statusFilter != null) {
        query = query.eq('status', statusFilter);
      }

      final rows = await query
          .order('created_at', ascending: false)
          .order('id')
          .range(halaman * perHalaman, (halaman + 1) * perHalaman - 1);

      return rows.map<Peminjaman>(Peminjaman.fromMap).toList();
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal memuat data: ${e.message}');
    }
  }

  // -------------------------------------------------------------------------
  // Buat peminjaman baru
  // -------------------------------------------------------------------------
  // -------------------------------------------------------------------------
  // Ambil riwayat peminjaman milik user (dikembalikan, terlambat, ditolak, dibatalkan)
  // -------------------------------------------------------------------------
  Future<List<Peminjaman>> ambilRiwayatSaya() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) throw const PeminjamanException('Belum login.');
    try {
      final rows = await _db
          .from('peminjaman')
          .select('''
            id, kode_booking, peminjam_id, kategori, nama_kegiatan,
            catatan_tujuan, mulai_pada, estimasi_kembali_pada, status,
            diajukan_pada, disetujui_pada, diambil_pada, dikembalikan_pada,
            alasan_penolakan,
            dibuat_pada:created_at,
            item_peminjaman(
              id, fasilitas_id, nama_fasilitas_snapshot, jumlah,
              fasilitas(foto_url)
            ),
            persetujuan_peminjaman(alasan_penolakan),
            return_inspections(
              id, status, dibuat_pada, updated_at, kondisi_barang,
              jenis_pelanggaran, denda, keterangan_pelanggaran,
              status_pembayaran, diperiksa_pada, dibayar_pada,
              pembayaran_dikonfirmasi_oleh,
              return_documentation(
                file_id, jenis, file_name, file_path, mime_type, ukuran_byte
              )
            )
          ''')
          .eq('peminjam_id', uid)
          .inFilter('status', [
            'dikembalikan',
            'terlambat',
            'ditolak',
            'dibatalkan',
          ])
          .order('created_at', ascending: false);
      return rows
          .map<Peminjaman>(
            (row) => Peminjaman.fromMap(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal memuat riwayat: ${e.message}');
    }
  }

  // -------------------------------------------------------------------------
  // Ambil riwayat peminjaman admin, termasuk ditolak dan dibatalkan
  // -------------------------------------------------------------------------
  Future<List<Peminjaman>> ambilSemuaRiwayat({
    int halaman = 0,
    int perHalaman = 50,
  }) async {
    try {
      final rows = await _db
          .from('peminjaman')
          .select('''
            id, kode_booking, peminjam_id, kategori, nama_kegiatan,
            mulai_pada, estimasi_kembali_pada, status, diajukan_pada,
            dikembalikan_pada, alasan_penolakan, dibuat_pada:created_at,
            pengguna!peminjam_id(nama_lengkap, foto_url, nomor_induk, kelas_atau_unit),
            item_peminjaman(
              id, fasilitas_id, nama_fasilitas_snapshot, jumlah,
              fasilitas(foto_url)
            ),
            return_inspections(
              id, status, dibuat_pada, updated_at, kondisi_barang,
              jenis_pelanggaran, denda, keterangan_pelanggaran,
              status_pembayaran, diperiksa_pada, dibayar_pada,
              pembayaran_dikonfirmasi_oleh,
              return_documentation(
                file_id, jenis, file_name, file_path, mime_type, ukuran_byte
              )
            )
          ''')
          .inFilter('status', [
            'dikembalikan',
            'terlambat',
            'ditolak',
            'dibatalkan',
          ])
          .order('created_at', ascending: false)
          .range(halaman * perHalaman, (halaman + 1) * perHalaman - 1);

      return rows
          .map<Peminjaman>(
            (row) => Peminjaman.fromMap(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal memuat riwayat: ${e.message}');
    }
  }

  Future<Peminjaman> buat({
    required List<ItemPeminjamanInput> items,
    required String kategori,
    required String namaKegiatan,
    required DateTime mulaiPada,
    required DateTime estimasiKembaliPada,
    String? catatanTujuan,
  }) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) throw const PeminjamanException('Belum login.');
    if (items.isEmpty) {
      throw const PeminjamanException(
        'Pilih barang atau ruangan terlebih dahulu.',
      );
    }
    if (items.any((item) => item.jumlah < 1)) {
      throw const PeminjamanException('Jumlah barang harus minimal 1 unit.');
    }

    try {
      final response = await _db.rpc(
        'ajukan_peminjaman',
        params: {
          'p_kategori': kategori,
          'p_nama_kegiatan': namaKegiatan.trim(),
          'p_mulai_pada': mulaiPada.toUtc().toIso8601String(),
          'p_estimasi_kembali_pada': estimasiKembaliPada
              .toUtc()
              .toIso8601String(),
          'p_items': items
              .map(
                (item) => {
                  'fasilitas_id': item.fasilitasId,
                  'jumlah': item.jumlah,
                },
              )
              .toList(),
          'p_catatan_tujuan': catatanTujuan?.trim(),
        },
      );
      if (response is! String || response.isEmpty) {
        throw const PeminjamanException(
          'Server tidak mengembalikan ID peminjaman.',
        );
      }

      return await ambilDetailPeminjaman(response);
    } on PostgrestException catch (e) {
      final message = e.message.toLowerCase();
      if (message.contains('data peminjaman') ||
          message.contains('rentang waktunya')) {
        throw const PeminjamanException(
          'Jadwal peminjaman tidak valid atau jam mulai sudah lewat. Pilih jadwal mendatang.',
        );
      }
      if (message.contains('stok') ||
          message.contains('stock') ||
          message.contains('fasilitas tidak tersedia')) {
        throw const PeminjamanException(
          'Stok berubah atau barang tidak tersedia. Muat ulang form, lalu coba lagi.',
        );
      }
      throw const PeminjamanException(
        'Gagal mengirim pengajuan. Periksa koneksi dan coba lagi.',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Ambil detail satu peminjaman
  // -------------------------------------------------------------------------
  Future<Peminjaman> ambilDetailPeminjaman(String id) async {
    try {
      final row = await _db
          .from('peminjaman')
          .select('''
            id, kode_booking, peminjam_id, kategori, nama_kegiatan,
            catatan_tujuan, mulai_pada, estimasi_kembali_pada, status,
            alasan_penolakan, diajukan_pada, disetujui_pada,
            diambil_pada, dikembalikan_pada, dibuat_pada:created_at,
            pengguna!peminjam_id(nama_lengkap, foto_url, nomor_induk, kelas_atau_unit),
            item_peminjaman(id, fasilitas_id, nama_fasilitas_snapshot, jumlah, fasilitas(foto_url))
          ''')
          .eq('id', id)
          .single();
      return Peminjaman.fromMap(row);
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal memuat detail: ${e.message}');
    }
  }

  // -------------------------------------------------------------------------
  // Peminjam dapat membatalkan pengajuan pending atau reservasi yang disetujui.
  // -------------------------------------------------------------------------
  Future<void> batalkan(String id) async {
    try {
      await _db.rpc('batalkan_peminjaman', params: {'p_peminjaman_id': id});
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal membatalkan: ${e.message}');
    }
  }

  // -------------------------------------------------------------------------
  // Admin/staf: ubah status peminjaman
  // -------------------------------------------------------------------------
  Future<void> ubahStatus(
    String id, {
    required String status,
    String? alasanPenolakan,
  }) async {
    if (status == 'dipinjam') {
      throw const PeminjamanException(
        'Status dipinjam hanya dapat dikonfirmasi melalui scan QR peminjaman.',
      );
    }

    try {
      await _db.rpc(
        'proses_peminjaman_admin',
        params: {
          'p_peminjaman_id': id,
          'p_status': status,
          'p_alasan_penolakan': alasanPenolakan,
        },
      );
    } on PostgrestException catch (e) {
      final message = e.message.toLowerCase();
      if (status == 'disetujui' &&
          (message.contains('stok') ||
              message.contains('tidak tersedia') ||
              message.contains('fasilitas sedang'))) {
        throw const PeminjamanException(
          'Stok fasilitas tidak mencukupi untuk jadwal ini. Muat ulang data, '
          'lalu coba lagi.',
        );
      }
      throw const PeminjamanException(
        'Gagal mengubah status peminjaman. Periksa data dan koneksi, lalu coba lagi.',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Admin: setujui / tolak
  // -------------------------------------------------------------------------
  Future<void> setujui(String id) => ubahStatus(id, status: 'disetujui');

  Future<void> tolak(String id, {required String alasan}) =>
      ubahStatus(id, status: 'ditolak', alasanPenolakan: alasan);

  // -------------------------------------------------------------------------
  // QR: Buat tiket QR untuk pengambilan/pengembalian
  // -------------------------------------------------------------------------
  Future<Map<String, dynamic>> buatTiketQr({
    required String peminjamanId,
    required String tipe, // 'pengambilan' | 'pengembalian'
  }) async {
    try {
      final result = await _db.rpc(
        'buat_tiket_qr',
        params: {'p_peminjaman_id': peminjamanId, 'p_tipe': tipe},
      );
      if (result is! Map) {
        throw const PeminjamanException(
          'Data tiket QR dari server tidak valid.',
        );
      }
      return Map<String, dynamic>.from(result);
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal membuat tiket QR: ${e.message}');
    }
  }

  Stream<bool> streamStatusTiketQr(String tiketId) => _db
      .from('tiket_qr')
      .stream(primaryKey: ['id'])
      .eq('id', tiketId)
      .map(
        (tickets) => tickets.any((ticket) => ticket['sudah_dipakai'] == true),
      );

  // -------------------------------------------------------------------------
  // QR: Admin proses kode QR yang di-scan
  // -------------------------------------------------------------------------
  Future<Map<String, dynamic>> prosesQrAdmin(String kodeQr) async {
    try {
      final result = await _db.rpc(
        'proses_qr_admin',
        params: {'p_kode_qr': kodeQr},
      );
      if (result is! Map) {
        throw const PeminjamanException(
          'Data hasil pemindaian QR dari server tidak valid.',
        );
      }
      return Map<String, dynamic>.from(result);
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal memproses QR: ${e.message}');
    }
  }

  Future<Map<String, dynamic>> prosesQrPeminjamanAdmin({
    required String kodeQr,
    required String peminjamanId,
  }) async {
    try {
      final result = await _db.rpc(
        'proses_qr_peminjaman_admin',
        params: {'p_kode_qr': kodeQr, 'p_peminjaman_id': peminjamanId},
      );
      if (result is! Map) {
        throw const PeminjamanException(
          'Data hasil scan QR peminjaman dari server tidak valid.',
        );
      }
      return Map<String, dynamic>.from(result);
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal memproses QR peminjaman: ${e.message}');
    }
  }

  Future<Map<String, dynamic>> validasiQrPeminjamanAdmin({
    required String kodeQr,
    required String peminjamanId,
  }) async {
    try {
      final result = await _db.rpc(
        'validasi_qr_peminjaman_admin',
        params: {'p_kode_qr': kodeQr, 'p_peminjaman_id': peminjamanId},
      );
      if (result is! Map) {
        throw const PeminjamanException(
          'Data validasi QR peminjaman dari server tidak valid.',
        );
      }
      return Map<String, dynamic>.from(result);
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal memvalidasi QR peminjaman: ${e.message}',
      );
    }
  }

  Future<void> ajukanPengembalian(String peminjamanId) async {
    try {
      await _db.rpc(
        'ajukan_pengembalian',
        params: {'p_peminjaman_id': peminjamanId},
      );
    } on PostgrestException catch (e) {
      throw PeminjamanException('Gagal mengajukan pengembalian: ${e.message}');
    }
  }

  Future<Map<String, dynamic>> prosesQrPengembalianAdmin({
    required String kodeQr,
    required String peminjamanId,
  }) async {
    try {
      final result = await _db.rpc(
        'proses_qr_pengembalian_admin',
        params: {'p_kode_qr': kodeQr, 'p_peminjaman_id': peminjamanId},
      );
      if (result is! Map) {
        throw const PeminjamanException(
          'Data hasil scan QR pengembalian dari server tidak valid.',
        );
      }
      return Map<String, dynamic>.from(result);
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal memproses QR pengembalian: ${e.message}',
      );
    }
  }

  Future<void> selesaikanPemeriksaanPengembalian({
    required String peminjamanId,
    required String pemeriksaanId,
    required String kondisiBarang,
    required int denda,
    required String keterangan,
    required List<Map<String, dynamic>> bukti,
  }) async {
    try {
      await _db.rpc(
        'selesaikan_pemeriksaan_pengembalian',
        params: {
          'p_peminjaman_id': peminjamanId,
          'p_return_inspection_id': pemeriksaanId,
          'p_kondisi_barang': kondisiBarang,
          'p_denda': denda,
          'p_keterangan': keterangan.trim(),
          'p_bukti': bukti,
        },
      );
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal menyimpan pemeriksaan pengembalian: ${e.message}',
      );
    }
  }

  Future<void> konfirmasiPembayaranDenda(String peminjamanId) async {
    try {
      await _db.rpc(
        'konfirmasi_pembayaran_denda',
        params: {'p_peminjaman_id': peminjamanId},
      );
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal mengonfirmasi pembayaran denda: ${e.message}',
      );
    }
  }

  Future<void> konfirmasiPembayaranDendaAdmin(String peminjamanId) async {
    try {
      await _db.rpc(
        'konfirmasi_pembayaran_denda_admin',
        params: {'p_peminjaman_id': peminjamanId},
      );
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal mengonfirmasi penyelesaian pembayaran: ${e.message}',
      );
    }
  }

  Future<List<RiwayatStatusAkun>> ambilRiwayatStatusAkun() {
    return _ambilRiwayatStatusAkun();
  }

  Future<List<RiwayatStatusAkun>> ambilSemuaRiwayatStatusAkun() {
    return _ambilRiwayatStatusAkun();
  }

  Future<List<RiwayatStatusAkun>> _ambilRiwayatStatusAkun() async {
    try {
      final rows = await _db
          .from('riwayat_kejadian')
          .select(
            'id, aktor_id, jenis, deskripsi, alasan, nama_barang, lokasi, '
            'created_at, peminjaman(peminjam_id, pengguna(nama_lengkap))',
          )
          .inFilter('jenis', ['suspend', 'unsuspend'])
          .order('created_at', ascending: false);
      return rows
          .map(
            (row) => RiwayatStatusAkun.fromMap(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList();
    } on PostgrestException catch (e) {
      throw PeminjamanException(
        'Gagal memuat riwayat status akun: ${e.message}',
      );
    }
  }
}

final peminjamanService = PeminjamanService();
