# FCM Push Android Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Kirim push notification FCM ke perangkat Android saat baris `public.notifications` baru dibuat, melengkapi badge/highlight in-app yang sudah ada.

**Architecture:** Supabase Database Webhook memanggil Edge Function saat `INSERT` ke `notifications`. Function memfilter tiga `related_entity`, mengambil token dari `fcm_tokens`, mencatat `fcm_push_log` untuk dedupe, lalu mengirim via FCM v1 API memakai service account. Flutter mendaftarkan token FCM setelah login dan memperbaruinya saat token refresh.

**Tech Stack:** Flutter/Dart, `firebase_core`, `firebase_messaging`, Supabase Flutter, Supabase Edge Function (Deno), Supabase Postgres + RLS, Supabase Database Webhook.

**Spec:** `docs/superpowers/specs/2026-11-28-fcm-push-android-design.md`

## Global Constraints

- Android-only; iOS dan web tidak didukung pada iterasi ini.
- Package name Android: `com.lapak8new.app` (namespace dan applicationId).
- `minSdk` Android: 23.
- Hanya `related_entity` berikut yang memicu push: `pengajuan_peminjaman`, `pengajuan_pengembalian`, `persetujuan_peminjaman`.
- Tidak menambah `flutter_local_notifications`; tidak ada tray notification saat aplikasi foreground.
- Channel notifikasi Android: `lapak8_notifications`.
- Service account JSON tidak pernah di-commit; hanya sebagai Supabase secret.
- Secret names: `FCM_SERVICE_ACCOUNT_JSON`, `FCM_PROJECT_ID`, `PUSH_WEBHOOK_SECRET`.
- Webhook header: `x-lapak8-webhook-secret`.
- Edge Function: `send-notification-push`, `verify_jwt = false`, validasi header sendiri.
- Webhook tidak diaktifkan otomatis oleh implementer; operator yang mengaktifkan setelah deploy.
- `flutter analyze` tidak boleh menambah issue baru; `flutter test` tetap hijau.

## Review Focus

- **Webhook retry bisa mengirim push dua kali.** Task 4 menguji keberadaan `fcm_push_log` di SQL dan pemanggilan insert log di Edge Function sebelum `messages:send`.
- **Token refresh harus memperbarui baris yang sudah ada, bukan gagal.** Task 1/2 menguji policy `UPDATE` owner-only dan `upsert(..., onConflict: 'user_id,token')`.
- **Insert `notifications` di luar tiga event tidak boleh mengirim push.** Task 4 menguji daftar `PUSHABLE_ENTITIES` berisi tepat tiga entity yang ditentukan.
- **Platform selain Android tidak boleh menginisialisasi Firebase.** Task 3 menguji `main.dart` memiliki guard `kIsWeb` dan `defaultTargetPlatform.android`.
- **Secret service account belum diisi harus gagal dengan jelas, bukan crash.** Task 4 menguji Function memvalidasi env lebih awal dan mengembalikan status 500.

---

### Task 1: Tabel token dan log push di Supabase

**Files:**
- Create: `database/migrasi_fcm_push_android.sql`
- Test: `test/features/notifications/utils/fcm_contract_test.dart`

**Interfaces:**
- Consumes: tidak ada.
- Produces: tabel `public.fcm_tokens` dengan kolom `user_id uuid`, `token text`, `platform text`, `dibuat_pada timestamptz`, `diperbarui_pada timestamptz`, unik `(user_id, token)`; tabel `public.fcm_push_log` dengan kolom `notification_id uuid`, `token text`, `dikirim_pada timestamptz`, primary key `(notification_id, token)`. Kedua tabel memakai RLS owner-only `SELECT`, `INSERT`, `UPDATE`, `DELETE` untuk `authenticated`; `fcm_push_log` juga bisa ditulis oleh service role.

- [ ] **Step 1: Tulis test yang gagal untuk kontrak migrasi**

Buat `test/features/notifications/utils/fcm_contract_test.dart`. Gunakan `File('database/migrasi_fcm_push_android.sql').readAsStringSync()` dan `expect(sql, contains(...))` untuk marker: `CREATE TABLE IF NOT EXISTS public.fcm_tokens`, `CREATE TABLE IF NOT EXISTS public.fcm_push_log`, `fcm_tokens_user_token_key`, `fcm_push_log_pkey`, minimal empat `CREATE POLICY` dengan nama `fcm_tokens_select_owner`, `fcm_tokens_insert_owner`, `fcm_tokens_update_owner`, `fcm_tokens_delete_owner`.

- [ ] **Step 2: Jalankan test sampai gagal**

Run: `cmd.exe /c flutter test test/features/notifications/utils/fcm_contract_test.dart`
Expected: FAIL karena file SQL belum ada.

- [ ] **Step 3: Buat migrasi SQL**

Buat file dengan `ALTER`/`CREATE TABLE IF NOT EXISTS`, constraint nama sesuai Interfaces, `created_at`/`updated_at` memakai `now()`, index `(user_id)` pada `fcm_tokens`, dan policy owner-only untuk keempat operasi. Tambahkan `GRANT` ke `authenticated` untuk dua tabel. Tambahkan komentar bahwa migrasi aman diulang dan tidak mengubah tabel `notifications`.

- [ ] **Step 4: Jalankan test sampai lolos**

Run: `cmd.exe /c flutter test test/features/notifications/utils/fcm_contract_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add database/migrasi_fcm_push_android.sql test/features/notifications/utils/fcm_contract_test.dart
git commit -m "feat: add FCM token and push log migration"
```

---

### Task 2: Payload token dan controller FCM

**Files:**
- Create: `lib/features/notifications/utils/fcm_token_payload.dart`
- Create: `lib/features/notifications/controllers/fcm_token_controller.dart`
- Test: `test/features/notifications/utils/fcm_token_payload_test.dart`

**Interfaces:**
- Consumes: tabel `public.fcm_tokens` dari Task 1.
- Produces: `Map<String, dynamic> fcmTokenPayload(String userId, String token, {String platform = 'android', DateTime? now})`; `class FcmTokenController { Future<void> bind(String? userId); Future<void> unbind(); void dispose(); }`. `bind` mengambil token dari `FirebaseMessaging.instance.getToken()` dan upsert; `unbind` menghapus token milik user tersebut; keduanya no-op di luar Android.

- [ ] **Step 1: Tulis test payload yang gagal**

Buat test dengan assertions:
- `fcmTokenPayload('user-1', 'tok-1', now: DateTime.utc(2026, 11, 28, 10))` menghasilkan `{'user_id': 'user-1', 'token': 'tok-1', 'platform': 'android', 'diperbarui_pada': '2026-11-28T10:00:00.000Z'}`.
- `platform: 'ios'` menghasilkan `'ios'` walaupun target utama Android.

- [ ] **Step 2: Jalankan test sampai gagal**

Run: `cmd.exe /c flutter test test/features/notifications/utils/fcm_token_payload_test.dart`
Expected: FAIL karena helper belum ada.

- [ ] **Step 3: Implementasi helper**

Buat `fcmTokenPayload` dengan signature di atas. `now` default `DateTime.now().toUtc()`. Kunci map persis sesuai test.

- [ ] **Step 4: Jalankan test sampai lolos**

Run: `cmd.exe /c flutter test test/features/notifications/utils/fcm_token_payload_test.dart`
Expected: PASS.

- [ ] **Step 5: Implementasi `FcmTokenController`**

Buat controller dengan field `String? _userId`, `String? _token`, `StreamSubscription<String>? _refreshSub`. Pakai guard `!kIsWeb && defaultTargetPlatform == TargetPlatform.android` di dalam controller. `bind(userId)` menyimpan userId, berhenti dari subscription lama, lalu untuk Android memanggil `getToken()`, menyimpan payload via `Supabase.instance.client.from('fcm_tokens').upsert(payload, onConflict: 'user_id,token')`, dan mendengarkan `FirebaseMessaging.instance.onTokenRefresh` untuk upsert token baru. `unbind()` menghapus baris `(user_id, token)` bila keduanya ada, membatalkan subscription, lalu mengosongkan state. Semua operasi Supabase dibungkus `try/catch` dan tidak melempar ke pemanggil.

- [ ] **Step 6: Verifikasi statis**

Run: `cmd.exe /c flutter analyze --no-fatal-warnings --no-fatal-infos`
Expected: No issues found.

- [ ] **Step 7: Commit**

```bash
git add lib/features/notifications/utils/fcm_token_payload.dart lib/features/notifications/controllers/fcm_token_controller.dart test/features/notifications/utils/fcm_token_payload_test.dart
git commit -m "feat: add FCM token controller"
```

---

### Task 3: Inisialisasi Firebase dan wiring Android

**Files:**
- Modify: `pubspec.yaml`
- Modify: `android/settings.gradle.kts`
- Modify: `android/app/build.gradle.kts`
- Modify: `lib/main.dart`
- Test: `test/features/notifications/utils/fcm_contract_test.dart`

**Interfaces:**
- Consumes: `FcmTokenController.bind/unbind` dari Task 2.
- Produces: aplikasi Android terinisialisasi Firebase sebelum Supabase; token terdaftar saat login dan dihapus saat logout.

- [ ] **Step 1: Tambah assertions kontrak wiring ke test**

Tambah di `fcm_contract_test.dart`: baca `lib/main.dart`, `expect(mainDart, contains('Firebase.initializeApp()'))`, `expect(mainDart, contains('kIsWeb'))`, `expect(mainDart, contains('TargetPlatform.android'))`, `expect(mainDart, contains('fcmTokenController.bind'))`, `expect(mainDart, contains('fcmTokenController.unbind'))`. Baca `android/app/build.gradle.kts`, `expect(gradle, contains('com.lapak8new.app'))` dan `contains('minSdk = 23')`.

- [ ] **Step 2: Jalankan test sampai gagal**

Run: `cmd.exe /c flutter test test/features/notifications/utils/fcm_contract_test.dart`
Expected: FAIL pada marker wiring.

- [ ] **Step 3: Tambah dependency**

Run: `cmd.exe /c flutter pub add firebase_core firebase_messaging`
Expected: `pubspec.yaml` dan `pubspec.lock` berubah; tidak ada error resolusi.

- [ ] **Step 4: Ubah konfigurasi Android**

Di `android/settings.gradle.kts`, daftarkan plugin `com.google.gms.google-services` versi `4.4.4` dengan `apply false` di blok `plugins`. Di `android/app/build.gradle.kts`, terapkan plugin tersebut, ganti `namespace` dan `applicationId` menjadi `com.lapak8new.app`, dan set `minSdk = 23`.

- [ ] **Step 5: Wire `main.dart`**

Import `firebase_core`, `firebase_messaging`, `package:flutter/foundation.dart`, `fcm_token_controller.dart`. Sebelum `Supabase.initialize()`, jika `!kIsWeb && defaultTargetPlatform == TargetPlatform.android`, panggil `await Firebase.initializeApp()`, `await FirebaseMessaging.instance.setAutoInitEnabled(true)`, dan `await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true)`. Perluas `syncNotificationBinding`: saat userId berubah, panggil `fcmTokenController.unbind()` untuk user lama lalu `fcmTokenController.bind(userId)` untuk user baru (termasuk null). Listener `authProvider` tetap dipakai seperti sekarang.

- [ ] **Step 6: Jalankan test kontrak sampai lolos**

Run: `cmd.exe /c flutter test test/features/notifications/utils/fcm_contract_test.dart`
Expected: PASS.

- [ ] **Step 7: Verifikasi penuh**

Run: `cmd.exe /c flutter analyze --no-fatal-warnings --no-fatal-infos` lalu `cmd.exe /c flutter test`
Expected: analyze No issues found; semua test lolos.

- [ ] **Step 8: Commit**

```bash
git add pubspec.yaml pubspec.lock android/settings.gradle.kts android/app/build.gradle.kts lib/main.dart test/features/notifications/utils/fcm_contract_test.dart
git commit -m "feat: initialize FCM on Android"
```

---

### Task 4: Edge Function pengirim push dan runbook deploy

**Files:**
- Create: `supabase/functions/send-notification-push/index.ts`
- Modify: `supabase/config.toml`
- Create: `docs/runbooks/fcm-push-android.md`
- Test: `test/features/notifications/utils/fcm_contract_test.dart`

**Interfaces:**
- Consumes: `fcm_tokens` dan `fcm_push_log` dari Task 1.
- Produces: Edge Function `send-notification-push` yang menerima payload webhook `{type, table, record}` dan mengirim push FCM v1.

- [ ] **Step 1: Tambah assertions kontrak Function ke test**

Tambah di `fcm_contract_test.dart`: baca `supabase/config.toml`, expect contain `[functions.send-notification-push]` dan `verify_jwt = false`. Baca `supabase/functions/send-notification-push/index.ts`, expect contain `x-lapak8-webhook-secret`,`tiga entity dari Global Constraints`, `fcm_push_log`, `messages:send`, `lapak8_notifications`, `FCM_SERVICE_ACCOUNT_JSON`, dan `fcm.googleapis.com/v1`. Baca `docs/runbooks/fcm-push-android.md`, expect contain `supabase secrets set`, `supabase functions deploy send-notification-push`, dan `google-services.json`.

- [ ] **Step 2: Jalankan test sampai gagal**

Run: `cmd.exe /c flutter test test/features/notifications/utils/fcm_contract_test.dart`
Expected: FAIL karena Function dan runbook belum ada.

- [ ] **Step 3: Tambah konfigurasi Function**

Tambah blok `[functions.send-notification-push]` dengan `verify_jwt = false` di `supabase/config.toml`.

- [ ] **Step 4: Implementasi Edge Function**

Buat `index.ts` dengan `Deno.serve`. Urutan: validasi `OPTIONS`/`POST`; cek header `x-lapak8-webhook-secret` terhadap `Deno.env.get('PUSH_WEBHOOK_SECRET')`; validasi `FCM_SERVICE_ACCOUNT_JSON` dan `FCM_PROJECT_ID` ada (kembalikan 500 bila tidak); parse body dan pastikan `table === 'notifications'` serta `type === 'INSERT'`; kembalikan 200 tanpa push bila `record.related_entity` tidak ada dalam `PUSHABLE_ENTITIES`; query `fcm_tokens` via service role dengan `.eq('user_id', record.user_id)`; untuk tiap token, insert `fcm_push_log` dan lewati bila conflict; minta OAuth2 token Google dengan JWT RS256 dari private key service account; kirim POST ke `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send` dengan `notification.title/body` dari `record.judul/isi`, `data` berisi `notification_id`, `related_entity`, `related_id`, dan `android.notification.channel_id = 'lapak8_notifications'`. Gunakan pola `respond()` dan CORS yang sama dengan `supabase/functions/manage-users/index.ts`.

- [ ] **Step 5: Tulis runbook**

Buat `docs/runbooks/fcm-push-android.md` berisi: daftar prerequisite dari user (Firebase project, package name, file `google-services.json`, service account JSON, Supabase CLI); perintah `supabase link`, `supabase secrets set`, `supabase functions deploy`, dan `supabase db push`/jalankan migrasi SQL; langkah webhook Dashboard (table `notifications`, event `INSERT`, URL Function, header secret); catatan `google-services.json` dan service account jangan di-commit; urutan test dua akun; dan cara matikan webhook untuk rollback.

- [ ] **Step 6: Jalankan test kontrak sampai lolos**

Run: `cmd.exe /c flutter test test/features/notifications/utils/fcm_contract_test.dart`
Expected: PASS.

- [ ] **Step 7: Verifikasi akhir**

Run: `cmd.exe /c flutter analyze --no-fatal-warnings --no-fatal-infos` lalu `cmd.exe /c flutter test`
Expected: analyze No issues found; semua test lolos.

- [ ] **Step 8: Commit**

```bash
git add supabase/functions/send-notification-push/index.ts supabase/config.toml docs/runbooks/fcm-push-android.md test/features/notifications/utils/fcm_contract_test.dart
git commit -m "feat: add FCM push edge function and runbook"
```
