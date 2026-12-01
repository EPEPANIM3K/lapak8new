-- ============================================================================
-- Pengingat keterlambatan berjam + suspend otomatis LAPAK8
-- Aman dijalankan ulang.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Kolom penanda dan riwayat
-- ----------------------------------------------------------------------------
ALTER TABLE public.pengguna
  ADD COLUMN IF NOT EXISTS blokir_keterangan TEXT;

ALTER TABLE public.peminjaman
  ADD COLUMN IF NOT EXISTS keterlambatan_suspend_pada TIMESTAMPTZ;

ALTER TABLE public.riwayat_kejadian
  ADD COLUMN IF NOT EXISTS nama_barang TEXT,
  ADD COLUMN IF NOT EXISTS lokasi TEXT,
  ADD COLUMN IF NOT EXISTS alasan TEXT;

ALTER TABLE public.riwayat_kejadian
  DROP CONSTRAINT IF EXISTS riwayat_kejadian_jenis_check;

ALTER TABLE public.riwayat_kejadian
  ADD CONSTRAINT riwayat_kejadian_jenis_check
  CHECK (jenis IN ('status_change','penugasan','keterlambatan','lainnya','suspend', 'unsuspend'));

-- ----------------------------------------------------------------------------
-- Ekstensi penjadwal
-- ----------------------------------------------------------------------------
CREATE EXTENSION IF NOT EXISTS pg_cron;

-- ----------------------------------------------------------------------------
-- Proses tiap jam
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.proses_keterlambatan_berjam()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_peminjaman record;
  v_jam integer;
  v_notifikasi_aktif boolean;
  v_nama_barang text;
  v_nama_lokasi text;
  v_pesan text;
  v_event_key text;
  v_disuspend uuid[] := ARRAY[]::uuid[];
BEGIN
  FOR v_peminjaman IN
    SELECT p.*
    FROM public.peminjaman AS p
    JOIN public.pengguna AS peminjam ON peminjam.id = p.peminjam_id
    WHERE p.status IN ('dipinjam','menunggu_pengembalian','terlambat')
      AND p.estimasi_kembali_pada < now()
      AND p.keterlambatan_suspend_pada IS NULL
      AND peminjam.aktif = true
      AND peminjam.peran NOT IN ('admin','staf')
  LOOP
    v_jam := floor(
      extract(epoch from (
        date_trunc('hour', now()) - date_trunc('hour', v_peminjaman.estimasi_kembali_pada)
      )) / 3600
    )::int;

    SELECT item.nama_fasilitas_snapshot
      INTO v_nama_barang
    FROM public.item_peminjaman AS item
    WHERE item.peminjaman_id = v_peminjaman.id
    ORDER BY item.created_at ASC, item.id ASC
    LIMIT 1;
    v_nama_barang := coalesce(nullif(trim(v_nama_barang), ''), v_peminjaman.nama_kegiatan, 'barang pinjaman');

    SELECT lok.nama
      INTO v_nama_lokasi
    FROM public.item_peminjaman AS item
    JOIN public.fasilitas AS fas ON fas.id = item.fasilitas_id
    JOIN public.lokasi AS lok ON lok.id = fas.lokasi_id
    WHERE item.peminjaman_id = v_peminjaman.id
    ORDER BY item.created_at ASC, item.id ASC
    LIMIT 1;
    v_nama_lokasi := coalesce(nullif(trim(v_nama_lokasi), ''), 'petugas LAPAK8');

    SELECT coalesce(u.notifikasi_aktif, false)
      INTO v_notifikasi_aktif
    FROM public.pengguna AS u
    WHERE u.id = v_peminjaman.peminjam_id;

    v_event_key := 'keterlambatan_peminjaman:' || v_peminjaman.id::text || ':' ||
      to_char(date_trunc('hour', now()) AT TIME ZONE 'UTC', 'YYYYMMDDHH24');

    IF v_jam BETWEEN 1 AND 72 AND v_notifikasi_aktif = true THEN
      INSERT INTO public.notifications (
        user_id, judul, isi, jenis, related_entity, related_id, sudah_dibaca, event_key
      ) VALUES (
        v_peminjaman.peminjam_id,
        'Pengingat Pengembalian',
        'Peminjaman ' || v_nama_barang || ' sudah terlambat. Segera kembalikan ke ' || v_nama_lokasi || '.',
        'warning',
        'keterlambatan_peminjaman',
        v_peminjaman.id,
        false,
        v_event_key
      )
      ON CONFLICT (user_id, event_key) DO NOTHING;
    END IF;

    IF v_jam >= 72 THEN
      v_pesan := 'Akun Anda diblokir karena pelanggaran. Datangi ' || v_nama_lokasi || ' dan temui petugas!';

      UPDATE public.pengguna
      SET aktif = false,
          blokir_keterangan = v_pesan,
          updated_at = now()
      WHERE id = v_peminjaman.peminjam_id
        AND aktif = true;

      UPDATE public.peminjaman SET keterlambatan_suspend_pada = now()
      WHERE id = v_peminjaman.id;

      -- Satu akun hanya ditulis satu baris suspend per job, walau beberapa
      -- transaksinya sama-sama lewat 72 jam di jam yang sama.
      IF NOT (v_peminjaman.peminjam_id = ANY(v_disuspend)) THEN
        v_disuspend := array_append(v_disuspend, v_peminjaman.peminjam_id);

        -- Sistem yang menyuspend: aktor_id = NULL (bukan admin/staf).
        INSERT INTO public.riwayat_kejadian (
          peminjaman_id, aktor_id, jenis, deskripsi, alasan, nama_barang, lokasi, created_at
        ) VALUES (
          v_peminjaman.id,
          NULL,
          'suspend',
          'Akun disuspend oleh sistem karena keterlambatan pengembalian 72 jam. ' || v_pesan,
          'Keterlambatan pengembalian 72 jam',
          v_nama_barang,
          v_nama_lokasi,
          now()
        );
      END IF;
    END IF;
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION public.proses_keterlambatan_berjam() FROM PUBLIC, anon, authenticated;

-- ----------------------------------------------------------------------------
-- Job tiap jam (dijadwalkan ulang bila nama sudah ada)
-- ----------------------------------------------------------------------------
SELECT cron.unschedule('lapak8-keterlambatan-berjam')
FROM cron.job
WHERE jobname = 'lapak8-keterlambatan-berjam';

SELECT cron.schedule('lapak8-keterlambatan-berjam', '0 * * * *', $$CALL public.proses_keterlambatan_berjam()$$);

-- ----------------------------------------------------------------------------
-- Realtime untuk logout otomatis saat pengguna.aktif berubah
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'pengguna'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.pengguna;
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- Unsuspend oleh admin: transisi false -> true saja
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_perbarui_pengguna(
  p_pengguna_id uuid,
  p_nama_lengkap text,
  p_telepon text,
  p_nomor_induk text,
  p_kelas_atau_unit text,
  p_peran text,
  p_aktif boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_aktif_lama boolean;
  v_peminjaman_id uuid;
  v_suspend_pada timestamptz;
  v_nama_barang text;
  v_lokasi text;
  v_sudah_unsuspend uuid;
BEGIN
  IF NOT public.adalah_admin() THEN
    RAISE EXCEPTION 'Hanya admin yang boleh mengubah data pengguna';
  END IF;

  IF p_peran IS NOT NULL AND p_peran NOT IN ('siswa', 'guru', 'staf') THEN
    RAISE EXCEPTION 'Peran tidak valid. Pilih: siswa, guru, atau staf';
  END IF;

  IF p_nama_lengkap IS NOT NULL AND nullif(trim(p_nama_lengkap), '') IS NULL THEN
    RAISE EXCEPTION 'Nama lengkap tidak boleh kosong';
  END IF;

  SELECT pengguna.aktif
    INTO v_aktif_lama
  FROM public.pengguna
  WHERE id = p_pengguna_id
    AND peran <> 'admin';

  UPDATE public.pengguna
  SET
    nama_lengkap = coalesce(nullif(trim(p_nama_lengkap), ''), nama_lengkap),
    telepon = p_telepon,
    nomor_induk = p_nomor_induk,
    kelas_atau_unit = p_kelas_atau_unit,
    peran = coalesce(p_peran, peran),
    aktif = coalesce(p_aktif, aktif),
    blokir_keterangan = CASE WHEN coalesce(p_aktif, v_aktif_lama) = true
                             THEN NULL ELSE blokir_keterangan END,
    updated_at = now()
  WHERE id = p_pengguna_id
    AND peran <> 'admin';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pengguna tidak ditemukan atau akun admin tidak dapat diubah';
  END IF;

  IF v_aktif_lama = false AND coalesce(p_aktif, v_aktif_lama) = true THEN
    SELECT rk.peminjaman_id, rk.created_at, rk.nama_barang, rk.lokasi
      INTO v_peminjaman_id, v_suspend_pada, v_nama_barang, v_lokasi
    FROM public.riwayat_kejadian AS rk
    WHERE rk.jenis = 'suspend'
      AND rk.peminjaman_id IN (
        SELECT p.id FROM public.peminjaman AS p WHERE p.peminjam_id = p_pengguna_id
      )
    ORDER BY rk.created_at DESC
    LIMIT 1;

    IF v_peminjaman_id IS NULL THEN
      SELECT p.id
        INTO v_peminjaman_id
      FROM public.peminjaman AS p
      WHERE p.peminjam_id = p_pengguna_id
      ORDER BY p.created_at DESC
      LIMIT 1;
    END IF;

    IF v_peminjaman_id IS NOT NULL THEN
      SELECT rk.id
        INTO v_sudah_unsuspend
      FROM public.riwayat_kejadian AS rk
      WHERE rk.jenis = 'unsuspend'
        AND rk.peminjaman_id = v_peminjaman_id
        AND rk.created_at >= coalesce(v_suspend_pada, rk.created_at)
      ORDER BY rk.created_at DESC
      LIMIT 1;

      IF v_sudah_unsuspend IS NULL THEN
        INSERT INTO public.riwayat_kejadian (
          peminjaman_id, aktor_id, jenis, deskripsi, alasan, nama_barang, lokasi, created_at
        ) VALUES (
          v_peminjaman_id,
          auth.uid(),
          'unsuspend',
          'Akun diaktifkan kembali oleh admin.',
          'Akun diaktifkan kembali oleh admin',
          v_nama_barang,
          v_lokasi,
          now()
        );
      END IF;
    END IF;
  END IF;
END;
$$;
