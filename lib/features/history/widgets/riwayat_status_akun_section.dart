import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimens.dart';
import '../../../core/constants/app_text_styles.dart';
import '../models/riwayat_status_akun.dart';

class RiwayatStatusAkunSection extends StatelessWidget {
  const RiwayatStatusAkunSection({
    super.key,
    required this.title,
    required this.records,
    this.showNamaPeminjam = false,
  });

  final String title;
  final List<RiwayatStatusAkun> records;
  final bool showNamaPeminjam;

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  String _formatWaktu(DateTime value) {
    final local = value.toLocal();
    final jam = local.hour.toString().padLeft(2, '0');
    final menit = local.minute.toString().padLeft(2, '0');
    return '${local.day} ${_months[local.month - 1]} ${local.year} • $jam:$menit';
  }

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: AppTextStyles.headlineSm(color: AppColors.onSurface)),
        const SizedBox(height: 8),
        ...records.map(
          (record) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _StatusCard(
              record: record,
              waktu: _formatWaktu(record.createdAt),
              showNamaPeminjam: showNamaPeminjam,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.record,
    required this.waktu,
    required this.showNamaPeminjam,
  });

  final RiwayatStatusAkun record;
  final String waktu;
  final bool showNamaPeminjam;

  @override
  Widget build(BuildContext context) {
    final warna = record.isSuspend ? AppColors.error : AppColors.primary;
    final adaFieldTerstruktur = record.alasan.isNotEmpty ||
        record.namaBarang.isNotEmpty ||
        record.lokasi.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppShadows.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                record.isSuspend ? 'Suspend' : 'Aktif Kembali',
                style: AppTextStyles.labelSm(
                  weight: FontWeight.w700,
                  color: warna,
                ),
              ),
              const Spacer(),
              Text(
                waktu,
                style: AppTextStyles.bodyMd(color: AppColors.slate600),
              ),
            ],
          ),
          if (showNamaPeminjam &&
              record.namaPeminjam != null &&
              record.namaPeminjam!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              record.namaPeminjam!,
              style: AppTextStyles.bodyMd(color: AppColors.onSurface),
            ),
          ],
          if (record.alasan.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              record.alasan,
              style: AppTextStyles.bodyMd(color: AppColors.onSurface),
            ),
          ],
          if (record.namaBarang.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Barang: ${record.namaBarang}',
              style: AppTextStyles.bodyMd(color: AppColors.slate600),
            ),
          ],
          if (record.lokasi.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Lokasi: ${record.lokasi}',
              style: AppTextStyles.bodyMd(color: AppColors.slate600),
            ),
          ],
          if (!adaFieldTerstruktur && record.deskripsi.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              record.deskripsi,
              style: AppTextStyles.bodyMd(color: AppColors.slate600),
            ),
          ],
        ],
      ),
    );
  }
}
