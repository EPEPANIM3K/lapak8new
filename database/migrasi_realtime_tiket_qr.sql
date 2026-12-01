-- Aktifkan Supabase Realtime untuk menutup tiket QR user setelah admin
-- berhasil memindainya.
DO $$
BEGIN
  IF to_regclass('public.tiket_qr') IS NULL THEN
    RAISE EXCEPTION
      'Tabel public.tiket_qr tidak ditemukan. Jalankan migrasi QR terlebih dahulu.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'tiket_qr'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.tiket_qr;
  END IF;
END;
$$;
