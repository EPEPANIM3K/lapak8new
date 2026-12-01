-- Izinkan peminjam membatalkan reservasi yang sudah disetujui,
-- selama barang belum diambil (status belum berubah dari disetujui).
-- Jalankan setelah migrasi_kedaluwarsa_pengajuan.sql.

CREATE OR REPLACE FUNCTION public.batalkan_peminjaman(p_peminjaman_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
AS $$
DECLARE
  v_peminjam_id UUID := auth.uid();
  v_peminjaman_peminjam_id UUID;
  v_status TEXT;
  v_diajukan_pada TIMESTAMPTZ;
  v_created_at TIMESTAMPTZ;
BEGIN
  IF v_peminjam_id IS NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Silakan masuk terlebih dahulu.';
  END IF;

  SELECT peminjaman.peminjam_id, peminjaman.status,
         peminjaman.diajukan_pada, peminjaman.created_at
    INTO v_peminjaman_peminjam_id, v_status, v_diajukan_pada, v_created_at
  FROM public.peminjaman AS peminjaman
  WHERE peminjaman.id = p_peminjaman_id
  FOR UPDATE;

  IF NOT FOUND
     OR v_peminjaman_peminjam_id IS DISTINCT FROM v_peminjam_id
     OR v_status NOT IN ('menunggu_persetujuan', 'disetujui') THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Peminjaman tidak dapat dibatalkan.';
  END IF;

  IF v_status = 'menunggu_persetujuan'
     AND coalesce(v_diajukan_pada, v_created_at)
       <= statement_timestamp() - INTERVAL '1 hour' THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Batas pembatalan telah lewat; pengajuan akan dibatalkan otomatis.';
  END IF;

  UPDATE public.peminjaman
  SET status = 'dibatalkan', updated_at = statement_timestamp()
  WHERE id = p_peminjaman_id;

  DELETE FROM public.persetujuan_peminjaman
  WHERE peminjaman_id = p_peminjaman_id
    AND status = 'menunggu';

  INSERT INTO public.riwayat_kejadian (
    peminjaman_id, aktor_id, jenis, deskripsi
  )
  VALUES (
    p_peminjaman_id,
    v_peminjam_id,
    'status_change',
    CASE
      WHEN v_status = 'disetujui'
        THEN 'Peminjaman yang telah disetujui dibatalkan oleh peminjam.'
      ELSE 'Pengajuan dibatalkan oleh peminjam.'
    END
  );
END;
$$;

REVOKE ALL ON FUNCTION public.batalkan_peminjaman(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.batalkan_peminjaman(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.notif_pengajuan_dibatalkan()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_nama_user TEXT;
  v_nama_barang TEXT;
  v_otomatis BOOLEAN;
BEGIN
  IF OLD.status NOT IN ('menunggu_persetujuan', 'disetujui')
     OR NEW.status IS DISTINCT FROM 'dibatalkan' THEN
    RETURN NEW;
  END IF;

  v_otomatis := OLD.status = 'menunggu_persetujuan'
    AND coalesce(OLD.diajukan_pada, OLD.created_at)
      <= statement_timestamp() - INTERVAL '1 hour';

  SELECT nama_lengkap
    INTO v_nama_user
  FROM public.pengguna
  WHERE id = NEW.peminjam_id;

  SELECT item.nama_fasilitas_snapshot
    INTO v_nama_barang
  FROM public.item_peminjaman AS item
  WHERE item.peminjaman_id = NEW.id
  ORDER BY item.created_at, item.id
  LIMIT 1;

  v_nama_barang := coalesce(
    nullif(trim(v_nama_barang), ''),
    NEW.nama_kegiatan,
    'barang'
  );

  INSERT INTO public.notifications (
    user_id, judul, isi, jenis, related_entity, related_id, event_key,
    sudah_dibaca
  )
  SELECT
    pengguna.id,
    'Pengajuan Dibatalkan',
    CASE
      WHEN v_otomatis THEN coalesce(v_nama_user, 'Pengguna LAPAK8') ||
        ' melewati batas persetujuan satu jam untuk ' || v_nama_barang ||
        '. Pengajuan dibatalkan otomatis.'
      ELSE coalesce(v_nama_user, 'Pengguna LAPAK8') ||
        ' membatalkan pengajuan ' || v_nama_barang || '.'
    END,
    'warning',
    'pembatalan_pengajuan_admin',
    NEW.id,
    'pembatalan_pengajuan_admin:' || NEW.id::text || ':' || pengguna.id::text,
    false
  FROM public.pengguna AS pengguna
  WHERE pengguna.peran IN ('admin', 'staf')
    AND pengguna.aktif = true
    AND pengguna.notifikasi_aktif = true
  ON CONFLICT (user_id, event_key) DO NOTHING;

  INSERT INTO public.notifications (
    user_id, judul, isi, jenis, related_entity, related_id, event_key,
    sudah_dibaca
  )
  VALUES (
    NEW.peminjam_id,
    'Pengajuan Dibatalkan',
    CASE
      WHEN v_otomatis THEN 'Pengajuan ' || v_nama_barang ||
        ' dibatalkan otomatis karena belum disetujui dalam satu jam.'
      ELSE 'Pengajuan ' || v_nama_barang ||
        ' dibatalkan dan tersimpan di riwayat.'
    END,
    'info',
    'pembatalan_pengajuan_user',
    NEW.id,
    'pembatalan_pengajuan_user:' || NEW.id::text || ':' ||
      NEW.peminjam_id::text,
    false
  )
  ON CONFLICT (user_id, event_key) DO NOTHING;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.notif_pengajuan_dibatalkan()
  FROM PUBLIC, anon, authenticated;
