# Database LAPAK8

Sumber skema database yang aktif untuk project ini adalah:

- `databasefix.sql` — skema PostgreSQL/Supabase terpadu (DDL, constraint, index, RLS, trigger/function, dan data dummy). Jalankan file ini di Supabase SQL Editor pada project baru.

## Catatan

- `databasefix.sql` merekonsiliasi skema lama (Indonesia/Inggris/MySQL REST) ke skema kanonik Supabase.
- Tabel kanonik utama memakai penamaan Indonesia (`pengguna`, `fasilitas`, `peminjaman`, dll.) dengan view/kompatibilitas yang dibutuhkan aplikasi.
- `public.pengguna.id` terhubung ke `auth.users(id)`. Jangan memasukkan UUID auth sembarang pada seed/data manual.
- Bukti pemeriksaan pengembalian disimpan di bucket privat Supabase Storage; database menyimpan metadata dan path objek.

Untuk menghapus item inventaris tanpa merusak riwayat peminjaman, jalankan
`migrasi_hapus_fasilitas_aman.sql` setelah `databasefix.sql` dan
`migrasi_pengembalian_workflow.sql`. Item yang masih memiliki peminjaman aktif
atau proses pengembalian tidak dapat dihapus.

Untuk menghapus akun tanpa menghapus riwayat peminjaman yang sudah selesai,
jalankan `migrasi_hapus_pengguna_anonim.sql` setelah `databasefix.sql`.
Peminjaman dan penugasan tetap tersimpan, tetapi tautan identitas peminjam
menjadi anonim. Akun yang masih memiliki proses peminjaman/pengembalian aktif
tetap tidak dapat dihapus. Setelah migrasi database, deploy ulang Edge Function
`manage-users`.

## Langkah awal project baru

1. Buat project Supabase baru.
2. Jalankan `databasefix.sql` di SQL Editor.
3. Isi kredensial Supabase baru di aplikasi (`SUPABASE_URL`, `SUPABASE_ANON_KEY`) atau `lib/core/config/supabase_config.dart` untuk lokal.
4. Verifikasi RLS, trigger, dan alur peminjaman di staging sebelum produksi.

## Fitur QR pengambilan dan pengembalian

Migrasi fitur berada di `migrasi_pengembalian.sql`. Tinjau isi migrasi terlebih
dahulu, lalu jalankan di Supabase SQL Editor setelah `databasefix.sql`. Migrasi
menambah kolom dan RPC pada tabel yang sudah ada; migrasi ini tidak menghapus
tabel atau data.

Untuk database yang sudah menerapkan migrasi tersebut, tinjau dan jalankan
`migrasi_pengembalian_keamanan_qr.sql` sebagai patch lanjutan. Patch ini
memastikan hanya akun aktif yang dapat membuat tiket dan memperkuat token QR;
tidak mengubah tabel atau data.

Setelah itu, jalankan `migrasi_qr_peminjaman.sql`. Migrasi ini mewajibkan
konfirmasi penyerahan lewat QR, membatasi pemindaian ke transaksi terpilih,
dan menutup hak tulis langsung pada tabel `peminjaman`.

Untuk mendukung popup konfirmasi setelah QR peminjaman tervalidasi, jalankan
`migrasi_konfirmasi_qr_peminjaman.sql` setelahnya. Migrasi ini menambahkan RPC
validasi yang tidak mengubah status atau menggunakan tiket; status hanya
diperbarui oleh RPC pemrosesan QR yang sudah ada setelah admin menekan
**Ya, Konfirmasi**.

Setelah itu, jalankan `migrasi_pengembalian_workflow.sql`. Migrasi ini
menambahkan status pengajuan pengembalian, pemeriksaan, pelanggaran,
dokumentasi, dan konfirmasi pembayaran dummy. Jalankan pada basis data staging
terlebih dahulu; migrasi tidak menghapus riwayat transaksi.

Setelah workflow pengembalian diterapkan, jalankan
`migrasi_supabase_storage_bukti.sql`. Migrasi ini membuat bucket bukti privat,
membatasi unggah ke admin/staf, dan memberi akses baca hanya kepada admin/staf
serta pemilik transaksi. Setelah migrasi berhasil, unggah dan baca bukti baru
tidak lagi memerlukan `tooling/lapak8_storage_server`.

Untuk menutup tampilan QR user secara otomatis setelah admin berhasil memindai
QR pengambilan atau pengembalian, jalankan `migrasi_realtime_tiket_qr.sql`
setelah migrasi QR diterapkan. Migrasi ini mengaktifkan Supabase Realtime pada
tabel `tiket_qr` dan tidak mengubah data.

Pada database yang sudah menerapkan `migrasi_pengembalian_workflow.sql`,
jalankan `migrasi_konfirmasi_pembayaran_admin.sql` setelahnya. Konfirmasi dari
user hanya mengubah status pembayaran menjadi menunggu konfirmasi admin.
Transaksi baru dipindahkan ke riwayat setelah admin/staf aktif mengonfirmasi.

Untuk mengisi bagian **Item Populer** dashboard user dari riwayat pinjaman,
jalankan `migrasi_dashboard_item_populer.sql` setelah `databasefix.sql` dan
`migrasi_pengembalian_workflow.sql`. RPC hanya mengembalikan data agregat
fasilitas dan jumlah unit yang pernah dipinjam, bukan identitas peminjam.

### Stok tersedia

Jalankan `migrasi_stok_tersedia.sql` setelah `databasefix.sql` melalui
**Supabase Dashboard → SQL Editor → New query**. Migrasi menambahkan RPC
`public.stok_fasilitas()` yang mengembalikan kapasitas fisik, unit yang sedang
dipakai, dan unit tersedia tanpa membuka identitas peminjam.

Stok dihitung konservatif: semua peminjaman berstatus `disetujui`, `dipinjam`,
atau `terlambat` dihitung tanpa membandingkan tanggal. Status `menunggu`
tidak mengurangi stok; status `dikembalikan` melepaskan unit. Untuk
memverifikasi hasil agregat:

```sql
SELECT *
FROM public.stok_fasilitas()
ORDER BY fasilitas_id;
```

### Alur pemakaian

1. Setelah peminjaman disetujui, peminjam membuka **Pinjaman Saya** dan memilih
   **Tampilkan QR Peminjaman**. Admin membuka transaksi yang sama di Aktivitas
   lalu memilih **Scan QR Peminjaman**. Setelah QR valid untuk transaksi
   tersebut, admin mengonfirmasi penyerahan barang; status berubah menjadi
   `dipinjam` dan `diambil_pada` dicatat setelah konfirmasi.
2. Saat barang sedang dipinjam atau terlambat, peminjam memilih
   **Kembalikan Sekarang** dan mengonfirmasi. Status berubah menjadi
   `menunggu_pengembalian`; peminjam lalu menampilkan QR pengembalian.
3. Admin membuka tab **Aktivitas Pengembalian**, memilih **Cek Kondisi**,
   memindai QR untuk transaksi tersebut, lalu memilih kondisi Baik, Rusak,
   Hilang, atau Terlambat. Temuan, nominal denda, keterangan, serta metadata
   bukti disimpan bersama pemeriksaan.
4. Kondisi Baik langsung menyelesaikan transaksi. Temuan lain mengubah status
   menjadi `pelanggaran` dan menunggu konfirmasi pembayaran dummy dari pemilik
   transaksi. Setelah user mengirim konfirmasi, status pembayaran menjadi
   `menunggu_konfirmasi_admin`; admin/staf harus mengonfirmasi sebelum status
   peminjaman berubah menjadi `dikembalikan`. QRIS hanya ditampilkan sebagai
   petunjuk pembayaran manual; tidak ada verifikasi QRIS.
5. Status kanonik database setelah selesai adalah `dikembalikan`, sesuai skema
   yang sudah ada; aplikasi menampilkannya sebagai **Selesai**. Jangan mengubah
   constraint status menjadi nilai `selesai`.

Tiket QR berlaku 24 jam dan hanya dapat dipakai sekali. RPC memeriksa akun
admin/staf aktif, masa berlaku, status peminjaman, kecocokan transaksi, serta
penggunaan ulang. QR pengembalian hanya dapat diproses dari transaksi yang
sedang menunggu pengembalian. Peminjaman yang belum diambil tidak dapat
dikembalikan.
Status `dipinjam` tidak dapat diatur melalui RPC persetujuan atau pembaruan
langsung tabel; hanya pemrosesan QR peminjaman yang dapat mengubahnya.

`fasilitas.total_unit` menyimpan kapasitas fisik. Barang baik yang selesai
dikembalikan kembali tersedia karena status peminjaman keluar dari perhitungan
peminjaman aktif—jumlah fisik tidak ditambah lagi agar stok tidak berlipat.
Barang rusak atau hilang mengurangi kapasitas fisik; perubahan atau penambahan
stok selanjutnya dilakukan melalui pengelolaan fasilitas.

### Pengajuan kedaluwarsa setelah satu jam

Setelah `databasefix.sql`, `migrasi_pengembalian_workflow.sql`, dan
`migrasi_notifikasi_badge_highlight.sql` diterapkan, jalankan
`migrasi_kedaluwarsa_pengajuan.sql` melalui **Supabase Dashboard → SQL Editor**
pada project aplikasi. Pengajuan yang belum disetujui akan diubah menjadi
`dibatalkan` oleh job tiap menit setelah batas satu jam; baris peminjaman dan
riwayatnya tetap disimpan. Migrasi juga mencegah persetujuan setelah batas itu.

Trigger pembatalan membuat satu record notifikasi per admin/staf aktif yang
mengaktifkan notifikasi, serta satu record untuk peminjam. Kedua entity
`pembatalan_pengajuan_admin` dan `pembatalan_pengajuan_user` termasuk allowlist
push. Webhook `public.notifications` harus aktif untuk event **INSERT**.

Untuk mengizinkan peminjam membatalkan reservasi yang sudah disetujui sebelum
barang diambil, jalankan `migrasi_batalkan_peminjaman_disetujui.sql` setelah
migrasi ini. Pembatalan tetap ditolak setelah status berubah menjadi
`dipinjam`, dan event pembatalan tercatat di riwayat serta notifikasi.

Setelah perubahan Edge Function, deploy ulang:

```powershell
supabase functions deploy send-notification-push --project-ref <PROJECT_REF>
```

Untuk membandingkan record notifikasi dengan push yang tercatat:

```sql
SELECT
  n.related_entity,
  p.peran,
  count(DISTINCT n.id) AS notification_count,
  count(DISTINCT l.notification_id) AS logged_push_count
FROM public.notifications AS n
JOIN public.pengguna AS p ON p.id = n.user_id
LEFT JOIN public.fcm_push_log AS l ON l.notification_id = n.id
WHERE n.related_entity IN (
  'pembatalan_pengajuan_admin',
  'pembatalan_pengajuan_user'
)
  AND n.created_at >= now() - INTERVAL '24 hours'
GROUP BY n.related_entity, p.peran
ORDER BY n.related_entity, p.peran;
```

Jika record notifikasi ada tetapi `logged_push_count` nol, periksa log
Edge Function untuk alasan skip, token Android penerima, dan konfigurasi FCM.

### Pengingat keterlambatan dan suspend otomatis

Setelah `databasefix.sql`, `migrasi_pengembalian_workflow.sql`, dan
`migrasi_notifikasi_badge_highlight.sql` diterapkan, jalankan
`migrasi_keterlambatan_suspend.sql` melalui **Supabase Dashboard → SQL Editor**
pada project yang digunakan aplikasi. Migrasi ini menambahkan kolom
`pengguna.blokir_keterangan` dan penanda suspend, memperbarui RPC, mengaktifkan
Realtime untuk tabel `pengguna`, serta menjadwalkan proses keterlambatan tiap
jam. Tanpa migrasi ini, login akan gagal dengan error PostgreSQL `42703` karena
kolom `blokir_keterangan` belum tersedia.

Verifikasi kolom setelah migrasi berhasil:

```sql
SELECT column_name
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'pengguna'
  AND column_name = 'blokir_keterangan';
```

Pastikan hasilnya berisi satu baris.

Bukti yang diunggah sebelum migrasi ini masih berada di server penyimpanan
lama dan tidak otomatis dipindahkan. Jika perlu mempertahankan akses ke berkas
lama, salin berkas tersebut ke bucket `return-documentation` dan perbarui
`return_documentation.file_path` sesuai path objek Supabase.

## Push notification Android (FCM)

Push dikirim dari Supabase Edge Function `send-notification-push` menggunakan
baris `public.notifications` yang dibuat trigger database. Secret Firebase
tidak disimpan di aplikasi atau repository.

### Persiapan Firebase dan Supabase

1. Buat project di Firebase Console, tambahkan aplikasi Android dengan package
   `com.lapak8new.app`, lalu unduh `google-services.json` ke
   `android/app/google-services.json`. File tersebut sudah dikecualikan Git.
   Jangan membuat file konfigurasi dengan nilai contoh.
2. Pastikan Firebase Cloud Messaging HTTP v1 aktif. Di Google Cloud IAM, beri
   service account izin **Firebase Cloud Messaging API Admin**, lalu buat
   private key JSON. Simpan berkas itu secara lokal di tempat aman; jangan
   masukkan ke repository.
3. Di Supabase Dashboard → **Project Settings → Edge Functions → Secrets**,
   isi `FCM_PROJECT_ID`, `FCM_SERVICE_ACCOUNT_JSON` (isi seluruh JSON service
   account), dan `PUSH_WEBHOOK_SECRET` dengan nilai acak panjang. Jangan kirim
   secret ke aplikasi. `SUPABASE_URL` dan `SUPABASE_SERVICE_ROLE_KEY` tersedia
   bagi Edge Function dari environment Supabase.
4. Dari root repository, hubungkan project Supabase dan deploy function:

   ```powershell
   supabase link --project-ref <PROJECT_REF>
   supabase functions deploy send-notification-push --project-ref <PROJECT_REF>
   ```

5. Tinjau SQL berikut sebelum menjalankan. Tidak ada perintah yang dijalankan
   otomatis oleh aplikasi atau langkah ini. Migrasi token membuat tabel token
   dan log beserta policy/index; migrasi event menambah kolom/index dan trigger.
   Keduanya tidak menghapus tabel atau data:
   - `migrasi_fcm_push_android.sql`
   - `migrasi_notifikasi_fcm_event.sql`

   Jalankan masing-masing melalui Supabase Dashboard → **SQL Editor** pada
   project yang benar. `databasefix.sql` harus sudah diterapkan terlebih dahulu.
6. Di Supabase Dashboard → **Database → Webhooks**, buat webhook untuk tabel
   `public.notifications`, event **INSERT**, yang memanggil:

   `https://<PROJECT_REF>.supabase.co/functions/v1/send-notification-push`

   Tambahkan header `x-lapak8-webhook-secret` dengan nilai yang sama persis
   seperti secret `PUSH_WEBHOOK_SECRET`. Aktifkan webhook hanya setelah
   kredensial dan function siap.

### Menjalankan dan menguji di HP Android melalui USB

1. Selesaikan langkah Firebase di atas dan pastikan `google-services.json`
   berada di `android/app/`.
2. Di HP, aktifkan **Opsi developer** dan **USB debugging**, sambungkan kabel
   USB, lalu setujui dialog izin debugging. Pastikan perangkat muncul saat
   menjalankan `flutter devices`.
3. Jalankan dari root repository:

   ```powershell
   flutter run -d <DEVICE_ID>
   ```

4. Izinkan notifikasi saat diminta pada Android 13 atau yang lebih baru. Login
   memakai akun admin/staf dan akun peminjam pada perangkat yang berbeda.
   Pastikan token perangkat tercatat di `public.fcm_tokens`.
5. Dengan aplikasi admin di background atau ditutup, ajukan peminjaman dari
   akun peminjam. Notifikasi admin harus muncul. Ketuk notifikasi untuk membuka
   **Aktivitas**.
6. Setujui atau tolak pengajuan sebagai admin. Notifikasi peminjam harus muncul;
   ketuk untuk membuka **Pinjaman Saya**. Verifikasi juga saat aplikasi terbuka
   dan saat berada di background.
7. Untuk uji pengambilan/pengembalian, setujui pengajuan, proses QR pengambilan,
   lalu selesaikan workflow QR pengembalian sebagai admin. Peminjam menerima
   notifikasi pada kedua perubahan tersebut.
8. Logout dari perangkat dan pastikan token perangkat terkait terhapus dari
   `public.fcm_tokens`. Uji kondisi aplikasi tertutup dengan menutupnya dari
   layar aplikasi terbaru; **Force stop** melalui Settings dapat mencegah
   Android mengirim notifikasi sampai aplikasi dibuka kembali.

Jika push tidak tiba, periksa izin notifikasi Android, kecocokan project Firebase
dan `FCM_PROJECT_ID`, token di `fcm_tokens`, konfigurasi header webhook, serta
log Edge Function di Supabase Dashboard. Matikan webhook jika perlu menghentikan
pengiriman sementara.
