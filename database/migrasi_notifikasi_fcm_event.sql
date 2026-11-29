-- Event push FCM LAPAK8. Jalankan setelah databasefix.sql.
-- Migrasi ini hanya menambah kolom/index dan mengganti trigger notifikasi;
-- tidak menghapus tabel, notifikasi, atau data transaksi.

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS event_key TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS uq_notifications_user_event_key
  ON public.notifications (user_id, event_key);

DROP TRIGGER IF EXISTS peminjaman_notifikasi_insert ON public.peminjaman;
DROP TRIGGER IF EXISTS peminjaman_notifikasi_status ON public.peminjaman;

CREATE OR REPLACE FUNCTION public.notif_peminjaman_baru()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_nama_user TEXT;
  v_nama_barang TEXT;
  v_admin RECORD;
BEGIN
  IF NEW.status IS DISTINCT FROM 'menunggu_persetujuan' THEN
    RETURN NEW;
  END IF;

  SELECT u.nama_lengkap
  INTO v_nama_user
  FROM public.pengguna AS u
  WHERE u.id = NEW.peminjam_id;

  SELECT ip.nama_fasilitas_snapshot
  INTO v_nama_barang
  FROM public.item_peminjaman AS ip
  WHERE ip.peminjaman_id = NEW.id
  ORDER BY ip.created_at, ip.id
  LIMIT 1;

  v_nama_barang := coalesce(
    nullif(trim(v_nama_barang), ''),
    NEW.nama_kegiatan,
    'barang'
  );

  FOR v_admin IN
    SELECT u.id
    FROM public.pengguna AS u
    WHERE u.peran IN ('admin', 'staf')
      AND u.aktif = true
      AND u.notifikasi_aktif = true
  LOOP
    INSERT INTO public.notifications (
      user_id, judul, isi, jenis, related_entity, related_id, event_key,
      sudah_dibaca
    )
    VALUES (
      v_admin.id,
      'Pengajuan Peminjaman Baru',
      coalesce(v_nama_user, 'Pengguna LAPAK8') ||
        ' mengajukan peminjaman ' || v_nama_barang || '.',
      'warning',
      'pengajuan_peminjaman',
      NEW.id,
      'pengajuan_peminjaman:' || NEW.id::text || ':' || v_admin.id::text,
      false
    )
    ON CONFLICT (user_id, event_key) DO NOTHING;
  END LOOP;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notif_peminjaman_baru ON public.peminjaman;
CREATE TRIGGER trg_notif_peminjaman_baru
  AFTER INSERT ON public.peminjaman
  FOR EACH ROW
  EXECUTE FUNCTION public.notif_peminjaman_baru();

CREATE OR REPLACE FUNCTION public.notif_peminjaman_status_fcm()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_aktif BOOLEAN;
  v_notifikasi_aktif BOOLEAN;
  v_nama_barang TEXT;
  v_judul TEXT;
  v_isi TEXT;
  v_jenis TEXT;
  v_event TEXT;
BEGIN
  IF OLD.status IS NOT DISTINCT FROM NEW.status
     OR NEW.peminjam_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF OLD.status = 'menunggu_persetujuan' AND NEW.status = 'disetujui' THEN
    v_event := 'persetujuan_peminjaman';
    v_judul := 'Peminjaman Disetujui';
    v_isi := 'Peminjaman ';
    v_jenis := 'success';
  ELSIF OLD.status = 'menunggu_persetujuan' AND NEW.status = 'ditolak' THEN
    v_event := 'penolakan_peminjaman';
    v_judul := 'Pengajuan Peminjaman Ditolak';
    v_isi := 'Pengajuan peminjaman ';
    v_jenis := 'error';
  ELSIF OLD.status = 'disetujui' AND NEW.status = 'dipinjam' THEN
    v_event := 'pengambilan_peminjaman';
    v_judul := 'Barang Berhasil Diambil';
    v_isi := 'Barang ';
    v_jenis := 'success';
  ELSIF NEW.status = 'dikembalikan'
        AND OLD.status IN (
          'dipinjam', 'terlambat', 'menunggu_pengembalian', 'pelanggaran'
        ) THEN
    v_event := 'pengembalian_selesai';
    v_judul := 'Pengembalian Selesai';
    v_isi := 'Pengembalian ';
    v_jenis := 'success';
  ELSE
    RETURN NEW;
  END IF;

  SELECT u.aktif, u.notifikasi_aktif
  INTO v_aktif, v_notifikasi_aktif
  FROM public.pengguna AS u
  WHERE u.id = NEW.peminjam_id;

  IF NOT FOUND
     OR coalesce(v_aktif, false) = false
     OR coalesce(v_notifikasi_aktif, false) = false THEN
    RETURN NEW;
  END IF;

  SELECT ip.nama_fasilitas_snapshot
  INTO v_nama_barang
  FROM public.item_peminjaman AS ip
  WHERE ip.peminjaman_id = NEW.id
  ORDER BY ip.created_at, ip.id
  LIMIT 1;

  v_nama_barang := coalesce(
    nullif(trim(v_nama_barang), ''),
    NEW.nama_kegiatan,
    'barang'
  );

  IF v_event = 'penolakan_peminjaman'
     AND nullif(trim(NEW.alasan_penolakan), '') IS NOT NULL THEN
    v_isi := v_isi || v_nama_barang || ' ditolak admin. Alasan: ' ||
      trim(NEW.alasan_penolakan) || '.';
  ELSE
    v_isi := v_isi || v_nama_barang || CASE
      WHEN v_event = 'persetujuan_peminjaman'
        THEN ' kamu telah disetujui admin.'
      WHEN v_event = 'penolakan_peminjaman'
        THEN ' ditolak admin.'
      WHEN v_event = 'pengambilan_peminjaman'
        THEN ' telah diserahkan untuk kamu.'
      ELSE ' telah berhasil dikembalikan.'
    END;
  END IF;

  INSERT INTO public.notifications (
    user_id, judul, isi, jenis, related_entity, related_id, event_key,
    sudah_dibaca
  )
  VALUES (
    NEW.peminjam_id,
    v_judul,
    v_isi,
    v_jenis,
    v_event,
    NEW.id,
    v_event || ':' || NEW.id::text || ':' || NEW.peminjam_id::text,
    false
  )
  ON CONFLICT (user_id, event_key) DO NOTHING;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notif_persetujuan_peminjaman ON public.peminjaman;
DROP TRIGGER IF EXISTS trg_notif_peminjaman_status_fcm ON public.peminjaman;
CREATE TRIGGER trg_notif_peminjaman_status_fcm
  AFTER UPDATE OF status ON public.peminjaman
  FOR EACH ROW
  EXECUTE FUNCTION public.notif_peminjaman_status_fcm();
