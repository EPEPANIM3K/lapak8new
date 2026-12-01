# Notifikasi Keterlambatan Berjam + Suspend Otomatis LAPAK8 — Design

> Status: menunggu persetujuan human partner
> Tanggal: 2026-12-01
> Pendekatan terpilih: `pg_cron` di Supabase (pilihan human partner)

## Intent

Saat peminjam tidak mengembalikan barang sampai batas `estimasi_kembali_pada`, sistem harus mengingatkan setiap 1 jam selama 3 hari berturut-turut. Tepat setelah 72 jam, akun peminjam otomatis dinonaktifkan, sesi aktif di aplikasi di-logout, dan pada percobaan login berikutnya muncul pesan: **`Akun Anda diblokir karena pelanggaran. Datangi <nama lokasi sesuai item> dan temui petugas!`**

Tujuannya adalah mendorong pengembalian tepat waktu dan memberikan konsekuensi otomatis tanpa admin harus menekan tombol.

## Goals

- Pengingat dibuat oleh database tiap jam, bukan oleh aplikasi yang sedang dibuka.
- Maksimal satu notifikasi per jam per transaksi; tidak ada duplikat saat job dijalankan ulang.
- Pengingat memakai tabel `public.notifications` yang sudah ada, sehingga badge navbar dan jalur FCM push yang sudah ada ikut bekerja.
- Setelah genap 72 jam sejak deadline, `pengguna.aktif` menjadi `false` untuk peminjam (bukan admin/staf).
- Aplikasi melakukan logout otomatis ketika mendeteksi `aktif = false`.
- Pesan blokir menampilkan nama lokasi fasilitas pada transaksi yang memicu suspensi.
- Admin dapat mengaktifkan kembali akun lewat UI user form yang sudah ada; pesan blokir ikut dibersihkan.
- Setiap suspend otomatis dan unsuspend oleh admin tercatat di riwayat yang sama, bisa dilihat admin dan pemilik akun, tanpa halaman baru.

## Non-goals

- Tidak menambah halaman notifikasi, popup, tombol "tandai dibaca", atau perubahan layout.
- Tidak menambah halaman riwayat baru, filter baru di luar konteks akun, atau mengubah UI yang tidak berkaitan.
- Tidak mengubah alur peminjaman, pengembalian, QR, denda manual, atau autentikasi selain pesan error dan logout otomatis.
- Tidak menghapus data notifikasi, transaksi, atau riwayat kejadian.
- Tidak mengubah konfigurasi Firebase/FCM; perbaikan FCM adalah task terpisah yang masih menunggu bukti runtime.
- Tidak menghitung denda otomatis dan tidak mengubah status transaksi menjadi `terlambat` otomatis.

## Anti-goals

- Pengingat yang berhenti ketika aplikasi ditutup.
- Notifikasi dobel karena job dijalankan dua kali.
- Badge yang terus bertambah tetapi tidak pernah berkurang setelah halaman Pinjaman dibuka.
- Admin/staf ikut tersuspend karena keterlambatan peminjaman.
- Pesan blokir yang berubah setelah data fasilitas/lokasi diedit.
- Suspend ulang atau notifikasi lanjutan dari transaksi lama setelah admin melakukan unsuspend.
- Riwayat suspend/unsuspend ikut terhapus saat akun direaktivasi.

## Constraints

- `public.notifications` sudah punya `id`, `user_id`, `judul`, `isi`, `jenis`, `related_entity`, `related_id`, `sudah_dibaca`, `created_at` (`databasefix.sql:255-265`).
- `migrasi_notifikasi_badge_highlight.sql:33-34` sudah punya unique `(user_id, event_key)`; ini dipakai untuk dedupe.
- `send-notification-push/index.ts:14-18` hanya mengizinkan tiga `related_entity`; entity baru harus ditambahkan ke daftar itu.
- `notification_route.dart:5-16` memetakan entity ke rute; entity baru harus masuk `/borrowings`, bukan fallback `/notifications`.
- `notification_selection.dart:3-8` memakai set `userBorrowingNotificationEntities`; auto-read user memakai set tersebut di `my_borrowings_screen.dart:93-163`.
- `fcm_notification_controller.dart` (working tree saat ini) sudah menampilkan notifikasi foreground dan menangani tap/initial message; background handler dan status runtime FCM tetap belum terverifikasi.
- `auth_provider.dart:196-198` menolak login jika `aktif = false`; `login_screen.dart:57` menampilkan `authProvider.error` sebagai SnackBar.
- `auth_provider.dart:101-114` menyediakan `signOut()` dan memanggil `onBeforeSignOut` (unbind token FCM).
- `databasefix.sql:44` menghubungkan `fasilitas.lokasi_id → lokasi.id`, dan `lokasi.nama` ada di `:32`.
- RLS `pengguna`: SELECT milik sendiri dan manage admin saja (`databasefix.sql:975-983`); client tidak bisa mengubah `aktif` sendiri.
- `riwayat_kejadian` sudah ada (`databasefix.sql:170-177`) berisi `peminjaman_id`, `aktor_id`, `jenis` (CHECK `status_change/penugasan/keterlambatan/lainnya`), `deskripsi`, `created_at`. RLS SELECT untuk admin/staf **atau** pemilik peminjaman, INSERT untuk admin/staf (`databasefix.sql:1065-1075`), dan tabel ini sudah masuk publication `supabase_realtime` (`:1275`). Satu baris bisa dibaca kedua belah pihak, jadi tidak perlu duplikat "riwayat admin" dan "riwayat user".
- Belum ada model/service Dart untuk `riwayat_kejadian`. `HistoryScreen` (`history_screen.dart:191-248`) dan `AdminHistoryScreen` (`admin_history_screen.dart:182-312`) saat ini hanya menampilkan riwayat peminjaman; kedua layar ini yang dipakai, bukan halaman baru.
- Working tree berisi perubahan notifikasi yang belum ter-commit dan satu stash. Desain ini ditumpuk di atas working tree tersebut, bukan dieksekusi dari HEAD bersih.

## Approaches

### 1. `pg_cron` + RPC di database — dipilih human partner

Job `cron.schedule(... '0 * * * *')` memanggil `public.proses_keterlambatan_berjam()`. Semua keputusan (jam ke berapa, dedupe, suspend, pesan) ada di database dan jalan walau aplikasi mati. Butuh extension `pg_cron` aktif di project Supabase.

### 2. Edge Function + penjadwal eksternal — tidak dipilih

Tidak bergantung `pg_cron`, tetapi menambah layanan luar (GitHub Actions/cron-job.org), secret baru, dan satu titik gagal ekstra di luar repo.

### 3. Timer di Flutter — ditolak

Tidak berjalan saat aplikasi tertutup, sehingga tidak bisa menjamin 72 jam berturut-turut dan suspend otomatis.

## Design

### A. Migrasi database (file baru `database/migrasi_keterlambatan_suspend.sql`)

Semua objek idempoten dan aman dijalankan ulang.

1. `ALTER TABLE public.pengguna ADD COLUMN IF NOT EXISTS blokir_keterangan TEXT;`
2. `ALTER TABLE public.peminjaman ADD COLUMN IF NOT EXISTS keterlambatan_suspend_pada TIMESTAMPTZ;` — penanda bahwa transaksi ini sudah memicu suspend, agar tidak mengirim pengingat atau menyuspend ulang setelah admin mengaktifkan akun.
3. `ALTER TABLE public.riwayat_kejadian`:
   - tambah kolom nullable `nama_barang TEXT`, `lokasi TEXT`, `alasan TEXT`;
   - ubah CHECK `jenis` menjadi `('status_change','penugasan','keterlambatan','lainnya','suspend','unsuspend')` dengan DROP/ADD constraint secara idempoten. `created_at` tetap dipakai sebagai waktu kejadian.
4. `CREATE EXTENSION IF NOT EXISTS pg_cron;` — bila extension belum diaktifkan, migration berhenti dengan pesan yang jelas; aktifkan lewat Dashboard Supabase lalu jalankan ulang.
5. Function `public.proses_keterlambatan_berjam()` dengan `SECURITY DEFINER`, `SET search_path = pg_catalog, public, pg_temp`:
   - Loop peminjaman dengan `status IN ('dipinjam','menunggu_pengembalian','terlambat')`, `estimasi_kembali_pada < now()`, `keterlambatan_suspend_pada IS NULL`, peminjam `aktif = true`, dan `peran NOT IN ('admin','staf')`. `notifikasi_aktif` **tidak** menjadi filter loop.
   - `v_jam := floor(extract(epoch from (date_trunc('hour', now()) - date_trunc('hour', estimasi_kembali_pada))) / 3600)::int`. Jam 1 adalah jam pertama setelah deadline.
   - Jika `v_jam` di rentang 1..72 **dan** `notifikasi_aktif = true`, insert ke `notifications` dengan:
     - `judul = 'Pengingat Pengembalian'`
     - `isi = 'Peminjaman ' || nama_barang || ' sudah terlambat. Segera kembalikan ke ' || nama_lokasi || '.'`
     - `jenis = 'warning'`, `related_entity = 'keterlambatan_peminjaman'`, `related_id = peminjaman.id`, `sudah_dibaca = false`
     - `event_key = 'keterlambatan_peminjaman:' || peminjaman.id || ':' || to_char(date_trunc('hour', now()) AT TIME ZONE 'UTC', 'YYYYMMDDHH24')`
     - `ON CONFLICT (user_id, event_key) DO NOTHING`
   - Nama barang dari `item_peminjaman.nama_fasilitas_snapshot` pertama, fallback `peminjaman.nama_kegiatan`.
   - Nama lokasi dari `fasilitas.lokasi_id → lokasi.nama` pada item pertama, fallback `'petugas LAPAK8'`.
   - Jika `v_jam >= 72` dan akun masih aktif:
     - susun `v_pesan = 'Akun Anda diblokir karena pelanggaran. Datangi ' || nama_lokasi || ' dan temui petugas!'`
     - `UPDATE public.pengguna SET aktif = false, blokir_keterangan = v_pesan, updated_at = now() WHERE id = peminjam_id AND aktif = true`
     - `UPDATE public.peminjaman SET keterlambatan_suspend_pada = now() WHERE id = peminjaman.id`
     - `INSERT INTO public.riwayat_kejadian (peminjaman_id, aktor_id, jenis, deskripsi, alasan, nama_barang, lokasi) VALUES (peminjaman.id, NULL, 'suspend', 'Akun disuspend oleh sistem karena keterlambatan pengembalian 72 jam. ' || v_pesan, 'Keterlambatan pengembalian 72 jam', nama_barang, nama_lokasi)` — `aktor_id = NULL` menandakan aktor sistem, bukan user/admin.
   - Job berhenti untuk transaksi itu sendiri karena status, `aktif`, dan penanda `keterlambatan_suspend_pada`; tidak ada penghapusan data.
6. `REVOKE ALL ON FUNCTION public.proses_keterlambatan_berjam() FROM PUBLIC, anon, authenticated;` — fungsi hanya dipanggil oleh owner/cron.
7. `SELECT cron.unschedule('lapak8-keterlambatan-berjam')` bila ada, lalu `SELECT cron.schedule('lapak8-keterlambatan-berjam', '0 * * * *', $$CALL public.proses_keterlambatan_berjam()$$);`
8. Tambah `public.pengguna` ke publication `supabase_realtime` secara idempoten (untuk logout realtime di Flutter).
9. Ubah `public.admin_perbarui_pengguna(...)` (`databasefix.sql:868-872`) agar saat transisi `aktif false → true`:
   - men-set `blokir_keterangan = NULL` sehingga pesan lama hilang;
   - tetap mempertahankan `peminjaman.keterlambatan_suspend_pada` (kasus lama ditutup, bukan dihapus);
   - insert satu baris `riwayat_kejadian` dengan `peminjaman_id` diambil dari event `suspend` terakhir untuk akun itu, `aktor_id = auth.uid()` (admin yang melakukan unsuspend), `jenis = 'unsuspend'`, `alasan = 'Akun diaktifkan kembali oleh admin'`, `nama_barang`/`lokasi` disalin dari event `suspend` tersebut, `deskripsi = 'Akun diaktifkan kembali oleh admin.'`.
   - Guard dengan `IF v_aktif_lama = false AND coalesce(p_aktif, true) = true` agar tidak menulis riwayat saat admin menyimpan perubahan profil biasa. Tidak ada penulisan ke `riwayat_kejadian` untuk transisi lain.

### B. FCM / badge

- Tambah `'keterlambatan_peminjaman'` ke `PUSHABLE_ENTITIES` di `supabase/functions/send-notification-push/index.ts:14-18`. Format payload tidak diubah; judul/isi diambil dari baris `notifications`.
- Tambah `'keterlambatan_peminjaman'` ke `userBorrowingNotificationEntities` di `lib/features/notifications/utils/notification_selection.dart:3-8`.
- Tambah case `'keterlambatan_peminjaman'` ke `/borrowings` di `lib/features/notifications/utils/notification_route.dart:5-16`, supaya tap push tidak jatuh ke fallback.
- Hapus halaman daftar notifikasi sesuai permintaan sebelumnya: hapus `lib/features/notifications/screens/notifications_screen.dart`, import-nya di `app_router.dart:12`, dan route `/notifications` di `app_router.dart:99-102`. Tombol "Tandai dibaca" ikut hilang bersama halaman itu; RPC `tandai_notifikasi_dibaca` tidak dihapus karena dipakai auto-read.
- Karena route `/notifications` dihapus, ubah fallback `default:` di `notification_route.dart` dari `/notifications` ke `/` agar entity tak dikenal tidak mengarah ke rute mati. Sesuaikan test rute jika ada.
- Tidak ada UI baru. Card transaksi yang sudah tampil mendapat highlight 4 detik yang sama seperti notifikasi persetujuan; badge berkurang setelah auto-read.

### C. Logout otomatis & pesan login

- File baru `lib/features/notifications/controllers/account_status_controller.dart`:
  - `bind(String? userId)` membersihkan subscription lama, reset state, lalu subscribe ke `Supabase.instance.client.from('pengguna').stream(primaryKey: ['id']).eq('id', userId)`.
  - Callback: jika `aktif == false` dan user saat ini masih sama, panggil `authProvider.signOut()` tepat satu kali. Jika `aktif == true`, reset flag.
  - `dispose()` membatalkan subscription.
- Di `lib/main.dart`, ikatkan controller ini di `syncNotificationBinding()` bersama `notificationBadgeController.bind(...)` dan `fcmTokenController`, serta di listener `authProvider`.
- `auth_provider.dart`: `_muatProfil` menambahkan `blokir_keterangan` ke select. Jika `aktif == false`, pakai `blokir_keterangan` bila tidak kosong, else pesan lama `'Akun ini dinonaktifkan. Hubungi petugas.'`. Tidak mengubah method `signIn()`/`signOut()`.
- Router sudah memiliki redirect berbasis `authProvider.user`; setelah `signOut()` aplikasi kembali ke login dan pesan muncul saat user mencoba login.

### D. Keamanan & akurasi

- Hanya function `SECURITY DEFINER` yang menulis `aktif`, `blokir_keterangan`, dan `notifications` untuk event ini.
- RLS `pengguna` tetap SELECT-own + manage-admin; user tidak bisa mengaktifkan diri sendiri.
- Admin/staf tidak pernah disuspend oleh job ini.
- Unique `(user_id, event_key)` mencegah duplikat walau job dijalankan ulang di jam yang sama.
- `event_key` memakai jam UTC; perubahan timezone perangkat tidak memengaruhi dedupe.
- Satu transaksi yang sudah selesai tidak kembali mengirim pengingat karena statusnya keluar dari filter.
- Jika beberapa transaksi lewat deadline, masing-masing dihitung; yang pertama mencapai 72 jam menyuspend akun dan pesan memakai lokasi transaksi itu.

### E. Riwayat Suspend & Unsuspend (tambahan human partner)

Satu baris `riwayat_kejadian` melayani dua tampilan: admin (semua akun) dan user (akunnya sendiri). RLS `riwayat_baca_milik_atau_admin` sudah memberi hak baca ke keduanya lewat `peminjaman_id → peminjam_id`, jadi **tidak boleh** ada tabel atau baris duplikat "riwayat admin" dan "riwayat user".

1. **Suspend otomatis** (ditulis oleh job di §A.5):
   - `jenis = 'suspend'`, `aktor_id = NULL` (aktor sistem, bukan user/admin), `created_at` = waktu kejadian.
   - `alasan = 'Keterlambatan pengembalian 72 jam'`, `nama_barang`, `lokasi` diisi dari transaksi pemicu.
   - `deskripsi`: `Akun disuspend oleh sistem karena keterlambatan pengembalian 72 jam. <pesan blokir>`.
2. **Unsuspend oleh admin** (ditulis oleh RPC di §A.9):
   - `jenis = 'unsuspend'`, `aktor_id = auth.uid()` (admin yang bertindak), `created_at` = waktu unsuspend.
   - `alasan = 'Akun diaktifkan kembali oleh admin'`, `nama_barang`/`lokasi` disalin dari event `suspend` terakhir pada transaksi yang sama.
   - `deskripsi`: `Akun diaktifkan kembali oleh admin.`
3. **Sesudah unsuspend**: `aktif = true`, `blokir_keterangan = NULL`, user bisa login dan memakai seluruh fitur seperti biasa. Tidak ada flag pembatas lain. `peminjaman.keterlambatan_suspend_pada` tetap ada hanya sebagai penanda kasus lama agar job tidak mengirim pengingat lanjutan atau menyuspend ulang; bukan pembatasan akun. Riwayat suspend dan unsuspend tidak pernah di-UPDATE atau di-DELETE.
4. **Akses data**: tambah method kecil di `peminjaman_service.dart` — `ambilRiwayatStatusAkun()` (user) dan `ambilSemuaRiwayatStatusAkun()` (admin)—yang membaca `riwayat_kejadian` dengan filter `jenis IN ('suspend','unsuspend')`, urut `created_at DESC`. Model ringan baru `RiwayatStatusAkun` berisi `id`, `jenis`, `deskripsi`, `alasan`, `namaBarang`, `lokasi`, `createdAt`. Untuk admin, join `peminjaman → pengguna` hanya untuk menampilkan nama pemilik akun; RLS tetap membatasi user pada transaksinya sendiri.
5. **Tampilan** — memakai layer/layar riwayat yang sudah ada, bukan halaman baru:
   - `HistoryScreen` (`history_screen.dart`): section ringkas "Riwayat Status Akun" di dalam `SingleChildScrollView` yang sama, di atas daftar kartu peminjaman, dengan gaya `Card`/`Text` yang sudah dipakai layar itu.
   - `AdminHistoryScreen` (`admin_history_screen.dart`): section ringkas "Riwayat Suspend Akun" di dalam `ListView` yang sama, sebelum daftar riwayat peminjaman, menampilkan nama user, waktu, alasan, nama barang, dan lokasi.
   - Filter pencarian, chip "Tepat Waktu/Terlambat", dan ekspor PDF yang sudah ada **tidak diubah**; section ini bersifat baca-saja dan mengikuti `RefreshIndicator` yang sudah ada.

### F. Test & verifikasi

- Test kontrak SQL (`test/features/notifications/utils/keterlambatan_contract_test.dart`) membaca file migrasi dan memastikan marker: `pg_cron`, `cron.schedule`, `keterlambatan_peminjaman`, batas `72`, `ON CONFLICT`, `blokir_keterangan`, `keterlambatan_suspend_pada`, `REVOKE`, `supabase_realtime`, `suspend`, `unsuspend`, `nama_barang`, `lokasi`, `alasan`, dan guard transisi `false → true`.
- Test unit untuk `userBorrowingNotificationEntities` memuat entity baru, sehingga auto-read/highlight tidak perlu UI baru.
- Test unit untuk `RiwayatStatusAkun` (mapping `created_at`, `jenis`, `alasan`, `nama_barang`, `lokasi`) dan untuk filter `jenis IN ('suspend','unsuspend')` pada service.
- `flutter analyze && flutter test`.
- Verifikasi manual di Supabase (butuh akses Dashboard): extension `pg_cron` aktif, job terjadwal, RPC dijalankan ulang tidak menambah baris, simulasi deadline 72 jam menghasilkan suspend + pesan + satu baris riwayat `suspend`, login menampilkan pesan lokasi, admin mengaktifkan kembali menghapus pesan dan menulis satu baris `unsuspend`, job berikutnya tidak menyuspend ulang atau mengirim notifikasi lanjutan, dan kedua baris riwayat tetap tampil di layar riwayat admin dan user.
- Verifikasi FCM tetap bergantung pada perbaikan jalur push yang sedang diaudit terpisah.

## Builder calls

- Jam ke-72 dihitung dari `date_trunc('hour', now()) - date_trunc('hour', estimasi_kembali_pada)`, bukan dari jumlah notifikasi yang berhasil dikirim. Ini membuat suspend tetap tepat walau satu jam job terlewat.
- Push pengingat hanya dikirim bila `notifikasi_aktif = true`, tetapi hitungan 72 jam dan suspend tetap berjalan.
- Lokasi diambil dari item pertama transaksi; bila beberapa item berbeda lokasi, tidak dibuat daftar—pesan memakai lokasi pertama agar tetap ringkas.
- Pesan final disimpan di `blokir_keterangan` agar tidak berubah bila data fasilitas diedit kemudian.
- Auto-logout memakai Realtime `pengguna`, bukan polling.
- Riwayat suspend/unsuspend memakai satu tabel `riwayat_kejadian` yang sudah ada; admin dan user membaca baris yang sama lewat RLS, bukan dua baris terpisah.
- `aktor_id = NULL` berarti sistem; `aktor_id = auth.uid()` berarti admin yang melakukan unsuspend. Keduanya tetap punya `peminjaman_id` agar user bisa melihat riwayatnya.
- Riwayat ditulis tepat sekali saat suspend dan tepat sekali saat unsuspend; tidak pernah dihapus atau ditimpa saat akun direaktivasi.
- Setelah unsuspend, `keterlambatan_suspend_pada` sengaja dipertahankan pada transaksi lama hanya untuk menghentikan job, bukan sebagai pembatasan akun; tidak ada flag lain yang menghalangi user memakai fitur.

## Left to the human partner

- Mengaktifkan extension `pg_cron` di Dashboard Supabase bila belum aktif, lalu menjalankan migrasi.
- Menyediakan bukti runtime FCM yang masih tertunda dari audit sebelumnya agar push pengingat benar-benar tampil.
- Menyetujui dokumen ini sebelum rencana implementasi dibuat.
