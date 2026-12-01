# Runbook: FCM push Android LAPAK8

## Prasyarat dari operator

- Firebase project sudah dibuat.
- App Android sudah didaftarkan dengan package name **`com.lapak8new.app`**.
- File **`google-services.json`** sudah diunduh dan ditempatkan di
  `android/app/google-services.json`. File ini **jangan di-commit**.
- Service account JSON sudah diunduh dari Firebase Console → Project Settings →
  Service accounts → Generate new private key. File ini juga **jangan di-commit**
  dan jangan dikirim ke Flutter.
- Supabase CLI terpasang dan bisa mengakses project
  `htwczamdwdhsjogqmpke`.
- Perangkat Android fisik/emulator dengan Google Play Services dan Flutter Android
  toolchain tersedia.

> Karena package name berubah dari `com.example.lapak8new`, uninstall APK lama
> sebelum memasang APK baru.

## 1. Terapkan migrasi database

Jalankan `database/migrasi_fcm_push_android.sql` di Supabase SQL Editor, atau
dengan CLI:

```bash
supabase link --project-ref htwczamdwdhsjogqmpke
supabase db query -f database/migrasi_fcm_push_android.sql --remote
```

Migrasi ini membuat `public.fcm_tokens` dan `public.fcm_push_log`. Migrasi aman
diulang dan tidak mengubah tabel `notifications`.

## 2. Simpan secret Supabase

```bash
supabase secrets set \
  FCM_SERVICE_ACCOUNT_JSON='<isi seluruh file service account JSON>' \
  FCM_PROJECT_ID='<firebase project id>' \
  PUSH_WEBHOOK_SECRET='<secret acak pilihan Anda>'
```

`SUPABASE_URL` dan `SUPABASE_SERVICE_ROLE_KEY` sudah disuntikkan otomatis oleh
Supabase Edge Functions, jadi tidak perlu diset manual.

Ganti `PUSH_WEBHOOK_SECRET` dengan nilai acak yang sama yang dipakai di header
webhook. Jangan memakai secret yang sama dengan kunci publik/anon Supabase.

## 3. Deploy Edge Function

```bash
supabase functions deploy send-notification-push
```

Function memakai `verify_jwt = false` dari `supabase/config.toml`, lalu
memvalidasi header `x-lapak8-webhook-secret` sendiri.

Cek cepat (tanpa webhook):

```bash
curl -i https://htwczamdwdhsjogqmpke.supabase.co/functions/v1/send-notification-push \
  -H 'Content-Type: application/json' \
  -H 'x-lapak8-webhook-secret: <secret>' \
  -d '{"type":"INSERT","table":"notifications","record":{}}'
```

Respons sukses tanpa push adalah `200` dengan `skipped`.

## 4. Aktifkan Database Webhook

Di Dashboard Supabase project `htwczamdwdhsjogqmpke`:

1. Buka **Database → Webhooks → Create a new webhook**.
2. Name: `notifications-push-android`.
3. Table: `public.notifications`.
4. Events: centang **Insert** saja.
5. Webhook type / HTTP Request.
6. URL:
   `https://htwczamdwdhsjogqmpke.supabase.co/functions/v1/send-notification-push`.
7. HTTP Headers: tambahkan
   `x-lapak8-webhook-secret: <nilai PUSH_WEBHOOK_SECRET>`.
8. Simpan webhook.

Webhook sengaja **tidak diaktifkan otomatis** oleh kode. Aktifkan setelah
Function terdeploy dan secret terisi.

## 5. Build dan install APK

```bash
flutter clean
flutter pub get
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Saat pertama login, aplikasi meminta izin notifikasi Android 13+ dan mendaftarkan
token ke `public.fcm_tokens`. Cek token dengan:

```sql
SELECT user_id, token, platform, diperbarui_pada
FROM public.fcm_tokens
ORDER BY diperbarui_pada DESC;
```

## 6. Urutan uji dua akun/perangkat

Sebelum menguji pembatalan, pastikan
`database/migrasi_kedaluwarsa_pengajuan.sql` sudah diterapkan; migrasi tersebut
membuat record notifikasi saat pengajuan dibatalkan.

1. Login sebagai user peminjam di device A, pastikan ada baris token Android.
2. Login sebagai admin/staf di device B, pastikan ada baris token Android.
3. User mengajukan peminjaman baru → device B menerima notifikasi tray; badge
   **Aktivitas** bertambah.
4. Admin membuka Aktivitas tab Peminjaman → kartu highlight ±4 detik, badge turun.
5. User mengajukan pengembalian → device B menerima push; buka tab Pengembalian
   → highlight dan badge turun.
6. Admin menyetujui pinjaman → device A menerima push; badge **Pinjaman** bertambah.
7. User membatalkan pengajuan yang masih menunggu → admin/staf menerima push
   pembatalan pada device yang tokennya terdaftar.
8. User membuka tab Aktif → highlight ±4 detik, badge hilang.
9. Restart aplikasi → tidak ada notifikasi lama yang muncul ulang.
10. Ajukan dua kali dengan payload webhook retry/disengaja dipanggil ulang →
    tabel `fcm_push_log` memastikan hanya satu push per `notification_id` + token.

## 7. Rollback

Matikan webhook `notifications-push-android` di Dashboard Supabase. Badge dan
highlight in-app tetap berjalan karena tidak bergantung pada webhook/FCM.

Untuk menghentikan pengiriman sementara tanpa mematikan webhook, hapus secret
`FCM_SERVICE_ACCOUNT_JSON`; Function akan mengembalikan `500` dengan pesan
`Push is not configured` dan webhook akan retry sesuai kebijakan Supabase.

## Catatan keamanan

- `google-services.json` dan service account JSON tidak boleh masuk Git.
- `PUSH_WEBHOOK_SECRET` hanya disimpan sebagai Supabase secret dan header webhook.
- Token FCM disimpan per `user_id`; RLS membatasi akses pemiliknya.
- `related_entity` yang diizinkan push:
  `pengajuan_peminjaman`, `pengajuan_pengembalian`,
  `persetujuan_peminjaman`, `penolakan_peminjaman`,
  `pengambilan_peminjaman`, `pengembalian_selesai`,
  `keterlambatan_peminjaman`, `pembatalan_pengajuan_admin`, dan
  `pembatalan_pengajuan_user`.
