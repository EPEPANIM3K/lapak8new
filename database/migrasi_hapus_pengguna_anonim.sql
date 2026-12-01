-- Keep completed borrowing history while anonymizing deleted borrowers.
BEGIN;

ALTER TABLE public.peminjaman
  DROP CONSTRAINT IF EXISTS peminjaman_peminjam_id_fkey;
ALTER TABLE public.peminjaman
  ADD CONSTRAINT peminjaman_peminjam_id_fkey
  FOREIGN KEY (peminjam_id)
  REFERENCES public.pengguna(id)
  ON DELETE SET NULL;

ALTER TABLE public.penugasan_aset
  DROP CONSTRAINT IF EXISTS penugasan_aset_peminjam_id_fkey;
ALTER TABLE public.penugasan_aset
  ADD CONSTRAINT penugasan_aset_peminjam_id_fkey
  FOREIGN KEY (peminjam_id)
  REFERENCES public.pengguna(id)
  ON DELETE SET NULL;

COMMIT;
