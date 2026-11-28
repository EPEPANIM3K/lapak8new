# Desain: Push notification FCM untuk Android LAPAK8

Tanggal: 2026-11-28
Status: menunggu persetujuan

## Intent

Notifikasi badge + highlight di aplikasi sudah berjalan, tetapi hanya terlihat saat
aplikasi terbuka. Pengguna ingin notifikasi juga muncul di **device Android** saat
aplikasi tertutup/background, terutama:

- admin/staf menerima pengajuan peminjaman dan pengembalian baru;
- peminjam menerima notifikasi saat pengajuannya disetujui.

Target pengiriman adalah APK Android. iOS dan web tidak termasuk iterasi ini.

## Goals

- Notifikasi sistem (tray) Android muncul saat aplikasi dalam background atau terminated.
- Menggunakan baris `public.notifications` yang sudah dihasilkan trigger existing
  sebagai satu-satunya sumber kejadian. Tidak membuat alur notifikasi kedua.
- Token FCM disimpan per akun dan dikirim hanya ke pemilik notifikasi.
- Satu kejadian notifikasi menghasilkan paling banyak satu push per token per perangkat.
- Tidak mengubah alur peminjaman/pengembalian, autentikasi, badge, atau highlight yang sudah ada.

## Non-goals

- iOS / APNs dan web push.
- Tampil sebagai notification tray saat aplikasi sedang foreground. Saat aplikasi
  terbuka, badge + highlight yang sudah ada tetap menjadi umpan balik utama.
- Suara khusus, action button, grup notifikasi, atau navigasi ke halaman tertentu
  saat notifikasi diketuk. Tap membuka aplikasi seperti biasa.
- Menambah dependency Firebase selain `firebase_core` dan `firebase_messaging`.

## Constraints

- Supabase project: `htwczamdwdhsjogqmpke`.
- Edge Functions sudah ada di `supabase/functions/` (`manage-users`, `alloc8-ai`).
- Flutter Android `applicationId` saat ini masih `com.example.lapak8new`.
- Firebase service account tidak boleh masuk Git; disimpan sebagai Supabase secret.
- Perangkat uji harus Android dengan Google Play Services.
- Pembuatan Firebase project, `google-services.json`, service account, Supabase
  secrets, deploy Function, dan webhook dilakukan manual oleh pengguna. Saya hanya
  menyiapkan kode, migrasi, dan runbook; tidak punya akses ke Firebase Console atau
  dashboard Supabase.

## Approaches

### 1. Supabase Edge Function + Database Webhook — dipilih

Webhook Supabase dipicu saat `INSERT` ke `public.notifications`, lalu memanggil
Edge Function. Function mengambil token FCM aktif milik `user_id`, lalu mengirim
lewat FCM v1 API.

- **Kelebihan:** cocok dengan struktur `supabase/functions` yang sudah ada; tidak
  menambah infra Firebase Functions; trigger DB tidak perlu tahu soal HTTP.
- **Kekurangan:** perlu konfigurasi webhook di dashboard Supabase dan secret service
  account. Webhook bisa retry, sehingga butuh penanda terkirim.

### 2. Edge Function + `pg_net` dari trigger SQL

Trigger Postgres memanggil Edge Function lewat `net.http_post`, dengan service key
disimpan di Supabase Vault.

- **Kelebihan:** semua pengiriman dirumuskan di migrasi SQL.
- **Kekurangan:** butuh extension `pg_net` + Vault, lebih sensitif terhadap error
  jaringan/timeout, dan lebih sulit di-debug daripada webhook dashboard.

### 3. Firebase Cloud Functions

- **Kelebihan:** integrasi FCM native.
- **Kekurangan:** database utama ada di Supabase, jadi tetap butuh jembatan. Menambah
  project/deploy kedua tanpa manfaat yang jelas untuk kasus ini.

## Keputusan desain (call-implementasi)

- **Package name Android diganti** menjadi `com.lapak8new.app` sebelum mendaftar
  Firebase. `namespace` dan `applicationId` ikut diganti. APK lama perlu di-uninstall.
- **Tidak menambah `flutter_local_notifications`** pada iterasi ini.
- **`minSdk` Android dinaikkan ke 23** untuk kompatibilitas `firebase_messaging`.
- **Channel notifikasi Android** memakai id `lapak8_notifications`. Karena tidak
  menambah plugin notifikasi lokal, channel dibuat otomatis oleh FCM saat notifikasi
  pertama diterima; Flutter hanya mengaktifkan presentation options.
- **Tabel `public.fcm_tokens`**: `(user_id, token, platform, dibuat_pada, diperbarui_pada)`,
  unik per `(user_id, token)`, RLS owner-only untuk SELECT/INSERT/UPDATE/DELETE.
  Policy UPDATE diperlukan supaya upsert saat token refresh benar-benar memperbarui
  baris yang sudah ada.
- **Tabel `public.fcm_push_log`**: `(notification_id, token, dikirim_pada)`, primary
  key `(notification_id, token)`. Edge Function menulis log ini sebelum mengirim;
  kalau sudah ada, kiriman dilewati. Ini mencegah duplikat akibat webhook retry.
- **Webhook memakai header shared secret** `x-lapak8-webhook-secret`. Function
  di-deploy dengan `verify_jwt = false` dan memvalidasi header sendiri.
- Nama secret Supabase: `FCM_SERVICE_ACCOUNT_JSON`, `FCM_PROJECT_ID`,
  `PUSH_WEBHOOK_SECRET`.
- **Filter push:** hanya tiga `related_entity` yang sudah dipakai badge
  (`pengajuan_peminjaman`, `pengajuan_pengembalian`, `persetujuan_peminjaman`)
  yang dikirim ke FCM. Baris `notifications` lain tidak memicu push.
- **Webhook tidak saya aktifkan otomatis.** Kamu yang mengaktifkan setelah Function
  terdeploy, supaya test push tidak terkirim ke akun lain tanpa sengaja.
- Token dihapus dari server saat logout/local logout gagal? Token tetap disimpan
  sampai user login lagi dan token berubah; penghapusan saat logout dilakukan
  best-effort, bukan penghalang alur logout.

## Bagian-bagian implementasi

### A. Flutter / Android

1. Tambah `firebase_core` dan `firebase_messaging` ke `pubspec.yaml`.
2. `Firebase.initializeApp()` dipanggil sebelum `Supabase.initialize()` dan
   `authProvider.init()`.
3. Minta permission `POST_NOTIFICATIONS` untuk Android 13+.
4. Buat Android notification channel `lapak8_notifications`.
5. Setelah login, ambil `getToken()`, upsert ke `public.fcm_tokens` dengan
   `platform = 'android'`. Dengarkan `onTokenRefresh` untuk upsert ulang.
6. Saat user berubah/logout, bind ulang controller token. FCM token lama dibersihkan
   best-effort.

### B. Supabase SQL

1. Buat `fcm_tokens` dan `fcm_push_log` + RLS + index.
2. Tidak mengubah trigger `notifications` yang sudah ada.
3. Migration baru bersifat idempoten dan terpisah dari migrasi badge.

### C. Edge Function `send-notification-push`

1. Terima payload webhook JSON: `{ type, table, record }`. Pastikan `table =
   'notifications'` dan `type = 'INSERT'`.
2. Validasi header shared secret.
3. Ambil token aktif: `fcm_tokens` where `user_id = record.user_id`.
4. Untuk tiap token, coba insert `fcm_push_log`; kalau conflict, skip.
5. Buat OAuth2 access token dari service account JSON (JWT RS256 → Google token
   endpoint), lalu kirim `messages:send` ke FCM v1 dengan:
   - `notification.title` = `record.judul`
   - `notification.body` = `record.isi`
   - `data` = `notification_id`, `related_entity`, `related_id`
   - `android.notification.channel_id` = `lapak8_notifications`
6. Log hasil ke console Function untuk debugging; jangan menggagalkan respons hanya
   karena satu token gagal (misal token expired).

### D. Konfigurasi & deploy

1. `supabase/config.toml`: tambah `[functions.send-notification-push]` dengan
   `verify_jwt = false`.
2. `supabase secrets set FCM_SERVICE_ACCOUNT_JSON=... FCM_PROJECT_ID=...
   PUSH_WEBHOOK_SECRET=...`
3. `supabase functions deploy send-notification-push`.
4. Di Dashboard Supabase → Database → Webhooks: table `notifications`, event
   `INSERT`, target Edge Function, header `x-lapak8-webhook-secret`.

## Yang diserahkan ke builder

- Detail implementasi OAuth2/JWT di Deno, penanganan token expired, dan format
  payload webhook menurut versi Supabase yang terpasang.
- Perubahan Gradle/plugin Google Services mengikuti versi Flutter/Firebase yang
  kompatibel dengan project.
- Penulisan test untuk helper yang bisa diuji tanpa perangkat (misal filtering
  payload webhook), tanpa menambah dependency testing baru.

## Definisi selesai

- `flutter analyze` tidak menambah issue baru.
- `flutter test` tetap lolos.
- Kode Flutter, migrasi SQL, Edge Function, dan runbook deploy siap. Deploy secrets,
  Function, serta aktivasi webhook dilakukan manual oleh kamu.
- Uji device Android: user ajukan pinjam → notifikasi tray admin; admin buka
  Aktivitas → badge/highlight tetap benar; admin setujui → notifikasi tray user;
  restart aplikasi tidak mengulang notifikasi lama.
