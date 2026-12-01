-- Menonaktifkan item yang tidak sedang dipakai tanpa menghapus riwayatnya.
CREATE OR REPLACE FUNCTION public.hapus_fasilitas_jika_tidak_dipakai(
  p_fasilitas_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.adalah_admin_atau_staf() THEN
    RAISE EXCEPTION USING ERRCODE = '42501',
      MESSAGE = 'Hanya admin atau staf aktif yang dapat menghapus item.';
  END IF;

  PERFORM 1
  FROM public.fasilitas
  WHERE id = p_fasilitas_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '22023',
      MESSAGE = 'Item tidak ditemukan.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.item_peminjaman AS item
    JOIN public.peminjaman AS peminjaman
      ON peminjaman.id = item.peminjaman_id
    WHERE item.fasilitas_id = p_fasilitas_id
      AND peminjaman.status IN (
        'menunggu_persetujuan',
        'disetujui',
        'dipinjam',
        'terlambat',
        'menunggu_pengembalian',
        'pelanggaran'
      )
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001',
      MESSAGE = 'Item sedang digunakan. Mohon tunggu hingga peminjam mengembalikan barang.';
  END IF;

  UPDATE public.fasilitas
  SET aktif = FALSE,
      status = 'tidak_aktif'
  WHERE id = p_fasilitas_id;
END;
$$;

REVOKE ALL ON FUNCTION public.hapus_fasilitas_jika_tidak_dipakai(UUID)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.hapus_fasilitas_jika_tidak_dipakai(UUID)
  TO authenticated;
