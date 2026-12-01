# Notifikasi Keterlambatan Berjam + Suspend Otomatis Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Menjalankan pengingat keterlambatan tiap jam selama 72 jam dari Supabase, lalu menyuspend akun otomatis dengan logout realtime, pesan blokir berisi lokasi, dan riwayat suspend/unsuspend yang bisa dilihat admin dan user tanpa halaman baru.

**Architecture:** Satu migrasi SQL idempoten membuat kolom penanda, RPC `public.proses_keterlambatan_berjam()`, dan job `pg_cron` yang menulis ke `notifications` dan `riwayat_kejadian`. Flutter hanya mengonsumsi data: badge/auto-read memakai entity baru, `AccountStatusController` mendengar Realtime `pengguna` untuk logout, dan dua layar riwayat yang sudah ada menampilkan section riwayat akun. FCM tidak dikonfigurasi ulang; entity baru hanya ditambahkan ke daftar push yang sudah ada.

**Tech Stack:** Flutter/Dart, Supabase Postgres + `pg_cron` + Realtime + PostgREST, Supabase Edge Function (Deno), `flutter_test`, GoRouter.

**Spec:** `docs/superpowers/specs/2026-12-01-notifikasi-keterlambatan-suspend-otomatis-design.md`

## Global Constraints

- Pendekatan wajib: `pg_cron` di Supabase; job bernama `lapak8-keterlambatan-berjam`, jadwal `'0 * * * *'`, memanggil `CALL public.proses_keterlambatan_berjam()`.
- Rentang pengingat: jam 1..72 sejak `estimasi_kembali_pada`; satu notifikasi per jam per transaksi; dedupe `ON CONFLICT (user_id, event_key) DO NOTHING`.
- `event_key` persis: `'keterlambatan_peminjaman:' || peminjaman.id || ':' || to_char(date_trunc('hour', now()) AT TIME ZONE 'UTC', 'YYYYMMDDHH24')`.
- `related_entity` persis: `keterlambatan_peminjaman`; `judul` persis `'Pengingat Pengembalian'`; `jenis` notifikasi `warning`.
- Pesan blokir persis: `Akun Anda diblokir karena pelanggaran. Datangi <nama lokasi> dan temui petugas!` — disimpan di `pengguna.blokir_keterangan`.
- Riwayat: `jenis` hanya `suspend` / `unsuspend`; `aktor_id = NULL` untuk sistem, `auth.uid()` untuk admin; alasan persis `'Keterlambatan pengembalian 72 jam'` dan `'Akun diaktifkan kembali oleh admin'`.
- Penanda penutup kasus: `peminjaman.keterlambatan_suspend_pada`; dipertahankan setelah unsuspend, bukan pembatasan akun.
- Dilarang: halaman/popup baru, tombol "tandai dibaca", tombol suspend baru, perubahan Firebase config, perubahan alur QR/denda, penghapusan riwayat.
- Push FCM **belum terverifikasi secara runtime**; jangan klaim push berfungsi dan jangan ubah konfigurasi Firebase.
- Repo sedang `detached HEAD`, dengan perubahan yang belum ter-commit dan satu stash. **Stage hanya file yang tercantum di task yang sedang dijalankan**; jangan checkout/reset/stash pop.

## Review Focus

1. Job dijalankan ulang pada jam yang sama → harus tetap satu notifikasi. Test: Task 1, `keterlambatan_contract_test.dart` menuntut `ON CONFLICT (user_id, event_key) DO NOTHING` dan `event_key` UTC per jam.
2. Admin mengaktifkan kembali akun → transaksi lama tidak boleh menyuspend ulang atau mengirim notifikasi lanjutan. Test: Task 1, kontrak menuntut filter `keterlambatan_suspend_pada IS NULL` dan update penanda saat suspend.
3. User mematikan `notifikasi_aktif` → tetap disuspend di jam ke-72; preferensi hanya mematikan notifikasi. Test: Task 1, kontrak memeriksa bahwa `notifikasi_aktif` tidak muncul di header loop dan `v_notifikasi_aktif = true` hanya mengguard insert.
4. Tap push pengingat setelah halaman `/notifications` dihapus → harus membuka `/borrowings`. Test: Task 2 `notification_route_test.dart`, dan Task 3 kontrak router.
5. Login setelah blokir → harus menampilkan pesan lokasi yang tersimpan, dengan fallback aman bila kosong. Test: Task 4 `blokir_pesan_test.dart`.

---

### Task 1: Migrasi SQL pengingat, suspend, dan riwayat kejadian

**Files:**
- Create: `database/migrasi_keterlambatan_suspend.sql`
- Test: `test/features/notifications/utils/keterlambatan_contract_test.dart`

**Interfaces:**
- Consumes: unique index `uq_notifications_user_event_key` pada `(user_id, event_key)` dari `database/migrasi_notifikasi_badge_highlight.sql:33-34`; tabel `riwayat_kejadian` dari `databasefix.sql:170-177`; RPC `admin_perbarui_pengguna(uuid,text,text,text,text,text,boolean)` dari `databasefix.sql:845-881`.
- Produces: kolom `pengguna.blokir_keterangan`, `peminjaman.keterlambatan_suspend_pada`, `riwayat_kejadian.nama_barang/lokasi/alasan`, nilai `jenis` `suspend`/`unsuspend`, fungsi `public.proses_keterlambatan_berjam()`, job `lapak8-keterlambatan-berjam`, `public.pengguna` di publication `supabase_realtime`.

- [x] **Step 1: Tulis test kontrak yang gagal**

Buat `test/features/notifications/utils/keterlambatan_contract_test.dart`:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String sql;
  setUpAll(() {
    sql = File('database/migrasi_keterlambatan_suspend.sql').readAsStringSync();
  });

  test('migration menambah penanda suspend dan kolom riwayat', () {
    expect(sql, contains('blokir_keterangan TEXT'));
    expect(sql, contains('keterlambatan_suspend_pada TIMESTAMPTZ'));
    expect(sql, contains('nama_barang TEXT'));
    expect(sql, contains('lokasi TEXT'));
    expect(sql, contains('alasan TEXT'));
    expect(sql, contains("'suspend', 'unsuspend'"));
  });

  test('job tiap jam membuat maksimal satu pengingat per jam selama 72 jam', () {
    expect(
      sql,
      contains("cron.schedule('lapak8-keterlambatan-berjam', '0 * * * *'"),
    );
    expect(sql, contains('keterlambatan_suspend_pada IS NULL'));
    expect(sql, contains('BETWEEN 1 AND 72'));
    expect(sql, contains('ON CONFLICT (user_id, event_key) DO NOTHING'));
    expect(sql, contains("'keterlambatan_peminjaman:'"));
    expect(sql, contains("date_trunc('hour', now()) AT TIME ZONE 'UTC'"));
  });

  test('preferensi notifikasi tidak mematikan sanksi 72 jam', () {
    final loopHead = sql.substring(
      sql.indexOf('FOR v_peminjaman IN'),
      sql.indexOf('LOOP'),
    );
    expect(loopHead, isNot(contains('notifikasi_aktif')));
    expect(sql, contains('v_notifikasi_aktif = true'));
  });

  test('suspend jam ke-72 menulis riwayat sistem dan menutup kasus', () {
    expect(sql, contains('aktif = false'));
    expect(sql, contains('Keterlambatan pengembalian 72 jam'));
    expect(sql, contains('aktor_id = NULL'));
    expect(sql, contains('UPDATE public.peminjaman SET keterlambatan_suspend_pada = now()'));
    expect(sql, contains("jenis = 'suspend'"));
    expect(sql, contains('ALTER PUBLICATION supabase_realtime'));
  });

  test('unsuspend admin membersihkan pesan dan menulis riwayat admin', () {
    expect(sql, contains('v_aktif_lama'));
    expect(sql, contains('coalesce(p_aktif, v_aktif_lama)'));
    expect(sql, contains('THEN NULL ELSE blokir_keterangan'));
    expect(sql, contains('auth.uid()'));
    expect(sql, contains('Akun diaktifkan kembali oleh admin'));
    expect(sql, contains("jenis = 'unsuspend'"));
  });

  test('akses RPC dibatasi untuk owner/cron', () {
    expect(
      sql,
      contains('REVOKE ALL ON FUNCTION public.proses_keterlambatan_berjam()'),
    );
  });
}
```

- [x] **Step 2: Jalankan test sampai gagal**

Run: `flutter test test/features/notifications/utils/keterlambatan_contract_test.dart`
Expected: FAIL karena file migrasi belum ada.

- [x] **Step 3: Buat migrasi SQL**

Buat `database/migrasi_keterlambatan_suspend.sql`, idempoten, berisi:

1. `ALTER TABLE public.pengguna ADD COLUMN IF NOT EXISTS blokir_keterangan TEXT;`
2. `ALTER TABLE public.peminjaman ADD COLUMN IF NOT EXISTS keterlambatan_suspend_pada TIMESTAMPTZ;`
3. `ALTER TABLE public.riwayat_kejadian ADD COLUMN IF NOT EXISTS nama_barang TEXT;`, `lokasi TEXT`, `alasan TEXT`; DROP/ADD constraint `riwayat_kejadian_jenis_check` dengan nilai `('status_change','penugasan','keterlambatan','lainnya','suspend','unsuspend')` (pastikan urutan literal memenuhi `contains("'suspend', 'unsuspend'")`).
4. `CREATE EXTENSION IF NOT EXISTS pg_cron;` — bila gagal, aktifkan extension di Dashboard Supabase lalu jalankan ulang migrasi.
5. `CREATE OR REPLACE FUNCTION public.proses_keterlambatan_berjam() RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp`:
   - Loop `FOR v_peminjaman IN SELECT p.* FROM public.peminjaman AS p JOIN public.pengguna AS peminjam ON peminjam.id = p.peminjam_id WHERE p.status IN ('dipinjam','menunggu_pengembalian','terlambat') AND p.estimasi_kembali_pada < now() AND p.keterlambatan_suspend_pada IS NULL AND peminjam.aktif = true AND peminjam.peran NOT IN ('admin','staf')`.
   - `v_jam := floor(extract(epoch from (date_trunc('hour', now()) - date_trunc('hour', v_peminjaman.estimasi_kembali_pada))) / 3600)::int;`
   - Ambil `nama_barang` dari `item_peminjaman.nama_fasilitas_snapshot` pertama (fallback `peminjaman.nama_kegiatan`) dan `nama_lokasi` dari `fasilitas.lokasi_id → lokasi.nama` (fallback `'petugas LAPAK8'`).
   - Di dalam loop (bukan di `WHERE` loop), baca preferensi: `SELECT coalesce(u.notifikasi_aktif, false) INTO v_notifikasi_aktif FROM public.pengguna u WHERE u.id = v_peminjaman.peminjam_id;`.
   - `IF v_jam BETWEEN 1 AND 72 AND v_notifikasi_aktif = true THEN` insert ke `notifications` dengan `judul='Pengingat Pengembalian'`, `isi='Peminjaman ' || nama_barang || ' sudah terlambat. Segera kembalikan ke ' || nama_lokasi || '.'`, `jenis='warning'`, `related_entity='keterlambatan_peminjaman'`, `related_id`, `sudah_dibaca=false`, `event_key` sesuai Global Constraints, `ON CONFLICT (user_id, event_key) DO NOTHING`.
   - `ELSIF v_jam >= 72 THEN` susun `v_pesan` persis sesuai Global Constraints, lalu `UPDATE pengguna SET aktif=false, blokir_keterangan=v_pesan, updated_at=now() WHERE id=peminjam_id AND aktif=true`, `UPDATE public.peminjaman SET keterlambatan_suspend_pada = now() WHERE id = ...`, dan insert `riwayat_kejadian` dengan `jenis = 'suspend'`, `aktor_id = NULL`, `alasan='Keterlambatan pengembalian 72 jam'`, `nama_barang`, `lokasi`, `deskripsi='Akun disuspend oleh sistem karena keterlambatan pengembalian 72 jam. ' || v_pesan`.
   - Gunakan `IF ... ELSIF` supaya hanya salah satu aksi yang terjadi pada jam ke-72, dan preferensi tidak pernah masuk filter loop.
6. `REVOKE ALL ON FUNCTION public.proses_keterlambatan_berjam() FROM PUBLIC, anon, authenticated;`
7. `SELECT cron.unschedule('lapak8-keterlambatan-berjam')` bila ada, lalu `SELECT cron.schedule('lapak8-keterlambatan-berjam', '0 * * * *', $$CALL public.proses_keterlambatan_berjam()$$);`
8. DO block idempoten: `ALTER PUBLICATION supabase_realtime ADD TABLE public.pengguna;` bila belum terdaftar di `pg_publication_tables`.
9. Modifikasi `public.admin_perbarui_pengguna(...)`: sebelum `UPDATE`, `SELECT aktif INTO v_aktif_lama ... WHERE id = p_pengguna_id AND peran <> 'admin'`; pada `UPDATE pengguna`, set `blokir_keterangan = CASE WHEN coalesce(p_aktif, v_aktif_lama) = true THEN NULL ELSE blokir_keterangan END`; setelahnya, bila `v_aktif_lama = false AND coalesce(p_aktif, v_aktif_lama) = true`, insert satu baris `riwayat_kejadian` dengan `peminjaman_id` dari event `suspend` terakhir pemilik akun itu, `aktor_id = auth.uid()`, `jenis = 'unsuspend'`, `alasan='Akun diaktifkan kembali oleh admin'`, `nama_barang`/`lokasi` disalin dari event tersebut, `deskripsi='Akun diaktifkan kembali oleh admin.'`. Jangan menulis riwayat untuk transisi lain. Penggunaan `coalesce(p_aktif, v_aktif_lama)` mencegah akun yang masih nonaktif ikut dibersihkan pesannya bila admin mengirim `p_aktif = null`.

- [x] **Step 4: Jalankan test sampai lulus**

Run: `flutter test test/features/notifications/utils/keterlambatan_contract_test.dart`
Expected: PASS (6 test).

- [x] **Step 5: Commit**

```bash
git add database/migrasi_keterlambatan_suspend.sql test/features/notifications/utils/keterlambatan_contract_test.dart
git commit -m "feat: add hourly overdue reminders with auto suspend and history"
```

---

### Task 2: Hubungkan entity pengingat ke push, badge, dan rute

**Files:**
- Modify: `supabase/functions/send-notification-push/index.ts:14-21`
- Modify: `lib/features/notifications/utils/notification_selection.dart:3-8`
- Modify: `lib/features/notifications/utils/notification_route.dart:5-16`
- Test: `test/features/notifications/utils/fcm_contract_test.dart:136-148`
- Test: `test/features/notifications/utils/notification_route_test.dart`
- Test: `test/features/notifications/utils/notification_badge_test.dart`

**Interfaces:**
- Consumes: `keterlambatan_peminjaman` dari Task 1; `notificationRoute({required String? relatedEntity, required bool isAdmin})`; `userBorrowingNotificationEntities`; `countUnreadNotifications`, `hasNotificationForEntities` dari `notification_selection.dart`.
- Produces: entity `keterlambatan_peminjaman` masuk push, auto-read/highlight, dan rute `/borrowings`.

- [x] **Step 1: Tulis test yang gagal**

Pada `test/features/notifications/utils/fcm_contract_test.dart`, ubah baris 147 menjadi `expect(entities, hasLength(7));` dan tambahkan `expect(entities, contains('keterlambatan_peminjaman'));`.

Pada `test/features/notifications/utils/notification_route_test.dart`, tambahkan `'keterlambatan_peminjaman'` ke daftar entity pada test `'borrower status notifications open My Borrowings'`, dan ubah test terakhir menjadi:

```dart
test('unknown notifications go home because the list page is gone', () {
  expect(
    notificationRoute(relatedEntity: 'unknown', isAdmin: false),
    '/',
  );
  expect(
    notificationRoute(relatedEntity: 'keterlambatan_peminjaman', isAdmin: false),
    '/borrowings',
  );
});
```

Tambahkan ke `test/features/notifications/utils/notification_badge_test.dart`:

```dart
test('overdue reminders join the borrower auto-read set', () {
  expect(
    userBorrowingNotificationEntities,
    contains('keterlambatan_peminjaman'),
  );
  final records = [
    _record(id: 'n1', relatedEntity: 'keterlambatan_peminjaman', relatedId: 'p1'),
  ];
  expect(countUnreadNotifications(records), 1);
  expect(hasNotificationForEntities(records, userBorrowingNotificationEntities), isTrue);
  expect(
    selectNotificationIdsForEntities(
      records: records,
      entities: userBorrowingNotificationEntities,
      transactionIds: ['p1'],
    ),
    ['n1'],
  );
});
```

- [x] **Step 2: Jalankan test sampai gagal**

Run: `flutter test test/features/notifications/utils/fcm_contract_test.dart test/features/notifications/utils/notification_route_test.dart test/features/notifications/utils/notification_badge_test.dart`
Expected: FAIL (entity belum ada, `hasLength(7)` vs 6, fallback masih `/notifications`).

- [x] **Step 3: Implementasi**

- Tambah `'keterlambatan_peminjaman'` sebagai elemen terakhir `PUSHABLE_ENTITIES` di `supabase/functions/send-notification-push/index.ts`.
- Tambah `'keterlambatan_peminjaman'` ke `userBorrowingNotificationEntities` di `notification_selection.dart`.
- Tambah `case 'keterlambatan_peminjaman':` di atas `return '/borrowings';` pada `notification_route.dart`, dan ubah `default:` menjadi `return '/';`. Jangan mengubah format payload FCM atau entity lain.

- [x] **Step 4: Jalankan test sampai lulus**

Run: sama seperti Step 2.
Expected: PASS.

- [x] **Step 5: Commit**

```bash
git add supabase/functions/send-notification-push/index.ts lib/features/notifications/utils/notification_selection.dart lib/features/notifications/utils/notification_route.dart test/features/notifications/utils/fcm_contract_test.dart test/features/notifications/utils/notification_route_test.dart test/features/notifications/utils/notification_badge_test.dart
git commit -m "feat: route overdue reminders through badge and push"
```

---

### Task 3: Hapus halaman daftar notifikasi

**Files:**
- Delete: `lib/features/notifications/screens/notifications_screen.dart`
- Modify: `lib/core/router/app_router.dart:12` dan `:99-102`
- Test: `test/core/router/notifications_route_contract_test.dart`

**Interfaces:**
- Consumes: fallback `/` dari Task 2, sehingga tidak ada rute yang mengarah ke halaman yang dihapus.
- Produces: tidak ada rute `/notifications` dan tidak ada tombol "Tandai dibaca" di UI.

- [x] **Step 1: Tulis test kontrak yang gagal**

Buat `test/core/router/notifications_route_contract_test.dart`:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('router tidak lagi memuat halaman daftar notifikasi', () {
    final router = File('lib/core/router/app_router.dart').readAsStringSync();
    expect(router, isNot(contains('notifications_screen.dart')));
    expect(router, isNot(contains("path: '/notifications'")));
    expect(router, isNot(contains('NotificationsScreen')));
  });
}
```

- [x] **Step 2: Jalankan test sampai gagal**

Run: `flutter test test/core/router/notifications_route_contract_test.dart`
Expected: FAIL (import dan route masih ada).

- [x] **Step 3: Hapus halaman dan route**

Hapus file `lib/features/notifications/screens/notifications_screen.dart`. Hapus import baris 12 dan blok `GoRoute(path: '/notifications', ...)` baris 99-102 di `app_router.dart`. Biarkan RPC `tandai_notifikasi_dibaca` apa adanya karena dipakai auto-read.

- [x] **Step 4: Jalankan test dan analyzer**

Run: `flutter test test/core/router/notifications_route_contract_test.dart && flutter analyze`
Expected: PASS, tanpa warning referensi ke `NotificationsScreen`.

- [x] **Step 5: Commit**

```bash
git add -A lib/features/notifications/screens/notifications_screen.dart lib/core/router/app_router.dart test/core/router/notifications_route_contract_test.dart
git commit -m "refactor: remove notification list screen and route"
```

---

### Task 4: Logout otomatis dan pesan blokir saat login

**Files:**
- Create: `lib/features/auth/utils/blokir_pesan.dart`
- Create: `lib/features/notifications/controllers/account_status_controller.dart`
- Modify: `lib/features/auth/providers/auth_provider.dart:184-199`
- Modify: `lib/main.dart:16,54-63`
- Test: `test/features/auth/utils/blokir_pesan_test.dart`
- Test: `test/features/notifications/controllers/account_status_controller_test.dart`

**Interfaces:**
- Consumes: `pengguna.aktif` dan `pengguna.blokir_keterangan` dari Task 1; `authProvider.signOut()` (`auth_provider.dart:101`).
- Produces: `pesanAkunDiblokir(String? keterangan) -> String`; `AccountStatusController.bind(String? userId)`, getter `bool get deactivated`, `dispose()`; singleton `accountStatusController`.

- [x] **Step 1: Tulis test yang gagal**

Buat `test/features/auth/utils/blokir_pesan_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/auth/utils/blokir_pesan.dart';

void main() {
  test('memakai pesan lokasi yang tersimpan', () {
    const pesan = 'Akun Anda diblokir karena pelanggaran. Datangi Aula dan temui petugas!';
    expect(pesanAkunDiblokir(pesan), pesan);
  });

  test('fallback aman untuk keterangan kosong', () {
    expect(pesanAkunDiblokir(null), 'Akun ini dinonaktifkan. Hubungi petugas.');
    expect(pesanAkunDiblokir('   '), 'Akun ini dinonaktifkan. Hubungi petugas.');
  });
}
```

Buat `test/features/notifications/controllers/account_status_controller_test.dart`:

```dart
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/notifications/controllers/account_status_controller.dart';

void main() {
  testWidgets('logout sekali saat akun nonaktif, dan bisa lagi setelah aktif', (tester) async {
    final stream = StreamController<List<Map<String, dynamic>>>.broadcast();
    var logoutCalls = 0;
    final controller = AccountStatusController(
      streamFactory: (_) => stream.stream,
      onDeactivated: () async => logoutCalls++,
    );
    addTearDown(controller.dispose);
    addTearDown(stream.close);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.bind('user-1');
    stream.add([
      {'id': 'user-1', 'aktif': true},
    ]);
    await tester.pumpAndSettle();
    expect(logoutCalls, 0);
    expect(controller.deactivated, isFalse);

    stream.add([
      {'id': 'user-1', 'aktif': false},
    ]);
    stream.add([
      {'id': 'user-1', 'aktif': false},
    ]);
    await tester.pumpAndSettle();
    expect(logoutCalls, 1);
    expect(controller.deactivated, isTrue);

    stream.add([
      {'id': 'user-1', 'aktif': true},
    ]);
    await tester.pumpAndSettle();
    expect(controller.deactivated, isFalse);

    stream.add([
      {'id': 'user-1', 'aktif': false},
    ]);
    await tester.pumpAndSettle();
    expect(logoutCalls, 2);

    controller.bind(null);
    stream.add([
      {'id': 'user-1', 'aktif': false},
    ]);
    await tester.pumpAndSettle();
    expect(logoutCalls, 2);
  });
}
```

- [x] **Step 2: Jalankan test sampai gagal**

Run: `flutter test test/features/auth/utils/blokir_pesan_test.dart test/features/notifications/controllers/account_status_controller_test.dart`
Expected: FAIL (file belum ada).

- [x] **Step 3: Implementasi helper pesan**

Buat `lib/features/auth/utils/blokir_pesan.dart` dengan:

```dart
String pesanAkunDiblokir(String? keterangan) {
  final teks = keterangan?.trim() ?? '';
  return teks.isNotEmpty ? teks : 'Akun ini dinonaktifkan. Hubungi petugas.';
}
```

- [x] **Step 4: Implementasi controller**

Buat `lib/features/notifications/controllers/account_status_controller.dart`:

```dart
class AccountStatusController extends ChangeNotifier {
  AccountStatusController({
    Stream<List<Map<String, dynamic>>> Function(String userId)? streamFactory,
    Future<void> Function()? onDeactivated,
  });
  bool get deactivated;
  void bind(String? userId);
  @override void dispose();
}
```

Default `streamFactory`: `(id) => Supabase.instance.client.from('pengguna').stream(primaryKey: ['id']).eq('id', id)`. Default `onDeactivated`: `authProvider.signOut`. Di callback, `deactivated` bernilai true bila ada row dengan `id == userId` dan `aktif == false`; panggil `onDeactivated` hanya pada transisi false→true; reset saat `aktif == true`; `bind(null)` membatalkan subscription dan mereset state. Ekspor singleton `final accountStatusController = AccountStatusController();`.

- [x] **Step 5: Pasang ke auth dan main**

Di `auth_provider.dart`, tambahkan `blokir_keterangan` ke daftar `select` di `_muatProfil`, dan ganti pesan pada cabang `row['aktif'] == false` dengan `pesanAkunDiblokir(row['blokir_keterangan'] as String?)`. Di `main.dart`, import controller dan helper bila perlu, lalu tambahkan `accountStatusController.bind(userId);` di dalam `syncNotificationBinding()` sebelum/bersama `notificationBadgeController.bind(userId)`. Jangan mengubah `signIn()`/`signOut()`.

- [x] **Step 6: Jalankan test sampai lulus**

Run: `flutter test test/features/auth/utils/blokir_pesan_test.dart test/features/notifications/controllers/account_status_controller_test.dart && flutter analyze`
Expected: PASS.

- [x] **Step 7: Commit**

```bash
git add lib/features/auth/utils/blokir_pesan.dart lib/features/notifications/controllers/account_status_controller.dart lib/features/auth/providers/auth_provider.dart lib/main.dart test/features/auth/utils/blokir_pesan_test.dart test/features/notifications/controllers/account_status_controller_test.dart
git commit -m "feat: auto logout suspended accounts and show block reason"
```

---

### Task 5: Model dan service riwayat status akun

**Files:**
- Create: `lib/features/history/models/riwayat_status_akun.dart`
- Modify: `lib/features/borrowings/services/peminjaman_service.dart`
- Test: `test/features/history/riwayat_status_akun_test.dart`

**Interfaces:**
- Consumes: kolom `riwayat_kejadian` dari Task 1; singleton `peminjamanService` (`peminjaman_service.dart:731`).
- Produces: `RiwayatStatusAkun.fromMap(Map<String, dynamic>)`, `PeminjamanService.ambilRiwayatStatusAkun()`, `PeminjamanService.ambilSemuaRiwayatStatusAkun()`.

- [x] **Step 1: Tulis test yang gagal**

Buat `test/features/history/riwayat_status_akun_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/history/models/riwayat_status_akun.dart';

void main() {
  test('memetakan riwayat suspend including lokasi dan nama peminjam', () {
    final r = RiwayatStatusAkun.fromMap({
      'id': 'r1',
      'jenis': 'suspend',
      'deskripsi': 'Akun disuspend oleh sistem karena keterlambatan pengembalian 72 jam.',
      'alasan': 'Keterlambatan pengembalian 72 jam',
      'nama_barang': 'Proyektor',
      'lokasi': 'Aula',
      'created_at': '2026-12-01T10:00:00.000Z',
      'peminjaman': {'peminjam_id': 'u1', 'pengguna': {'nama_lengkap': 'Ani'}},
    });

    expect(r.id, 'r1');
    expect(r.isSuspend, isTrue);
    expect(r.isUnsuspend, isFalse);
    expect(r.alasan, 'Keterlambatan pengembalian 72 jam');
    expect(r.namaBarang, 'Proyektor');
    expect(r.lokasi, 'Aula');
    expect(r.namaPeminjam, 'Ani');
    expect(r.createdAt, DateTime.utc(2026, 12, 1, 10));
  });

  test('kolom opsional aman bila null', () {
    final r = RiwayatStatusAkun.fromMap({
      'id': 'r2',
      'jenis': 'unsuspend',
      'deskripsi': 'Akun diaktifkan kembali oleh admin.',
      'created_at': DateTime.utc(2026, 12, 2, 8),
    });

    expect(r.isUnsuspend, isTrue);
    expect(r.alasan, '');
    expect(r.namaBarang, '');
    expect(r.lokasi, '');
    expect(r.namaPeminjam, isNull);
  });
}
```

- [x] **Step 2: Jalankan test sampai gagal**

Run: `flutter test test/features/history/riwayat_status_akun_test.dart`
Expected: FAIL (model belum ada).

- [x] **Step 3: Implementasi model**

Buat `lib/features/history/models/riwayat_status_akun.dart` dengan `class RiwayatStatusAkun` berisi field final `id`, `jenis`, `deskripsi`, `alasan`, `namaBarang`, `lokasi`, `createdAt`, `aktorId` (String?), `namaPeminjam` (String?), getter `isSuspend => jenis == 'suspend'` dan `isUnsuspend => jenis == 'unsuspend'`. `fromMap` harus menerima `created_at` berupa `String` atau `DateTime`, mengubah null pada `alasan`/`nama_barang`/`lokasi` menjadi `''`, serta membaca `map['peminjaman']['pengguna']['nama_lengkap']` bila tersedia.

- [x] **Step 4: Implementasi service**

Tambah dua method ke `PeminjamanService`:

```dart
Future<List<RiwayatStatusAkun>> ambilRiwayatStatusAkun();
Future<List<RiwayatStatusAkun>> ambilSemuaRiwayatStatusAkun();
```

Keduanya query `.from('riwayat_kejadian').select('id, aktor_id, jenis, deskripsi, alasan, nama_barang, lokasi, created_at, peminjaman(peminjam_id, pengguna(nama_lengkap))').inFilter('jenis', ['suspend','unsuspend']).order('created_at', ascending: false)` dan memetakan hasil dengan `RiwayatStatusAkun.fromMap`. Method user tidak memakai filter `user_id` manual — RLS sudah membatasi lewat `peminjaman.peminjam_id`. Bungkus `PostgrestException` dengan `PeminjamanException('Gagal memuat riwayat status akun: ${e.message}')` sesuai pola method lain di file itu.

- [x] **Step 5: Jalankan test dan analyzer**

Run: `flutter test test/features/history/riwayat_status_akun_test.dart && flutter analyze`
Expected: PASS.

- [x] **Step 6: Commit**

```bash
git add lib/features/history/models/riwayat_status_akun.dart lib/features/borrowings/services/peminjaman_service.dart test/features/history/riwayat_status_akun_test.dart
git commit -m "feat: add suspend history model and queries"
```

---

### Task 6: Tampilkan riwayat suspend di layar riwayat yang sudah ada

**Files:**
- Create: `lib/features/history/widgets/riwayat_status_akun_section.dart`
- Modify: `lib/features/history/screens/history_screen.dart:69-90,191-240`
- Modify: `lib/features/admin/screens/admin_history_screen.dart:69-89,182-299`
- Test: `test/features/history/widgets/riwayat_status_akun_section_test.dart`

**Interfaces:**
- Consumes: `RiwayatStatusAkun` dan `peminjamanService.ambilRiwayatStatusAkun()` / `ambilSemuaRiwayatStatusAkun()` dari Task 5.
- Produces: widget `RiwayatStatusAkunSection({required String title, required List<RiwayatStatusAkun> records, bool showNamaPeminjam = false})` yang dipakai kedua layar.

- [x] **Step 1: Tulis widget test yang gagal**

Buat `test/features/history/widgets/riwayat_status_akun_section_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/history/models/riwayat_status_akun.dart';
import 'package:lapak8new/features/history/widgets/riwayat_status_akun_section.dart';

void main() {
  testWidgets('menampilkan riwayat suspend dengan lokasi dan alasan', (tester) async {
    final records = [
      RiwayatStatusAkun.fromMap({
        'id': 'r1',
        'jenis': 'suspend',
        'deskripsi': 'Akun disuspend oleh sistem karena keterlambatan pengembalian 72 jam.',
        'alasan': 'Keterlambatan pengembalian 72 jam',
        'nama_barang': 'Proyektor',
        'lokasi': 'Aula',
        'created_at': '2026-12-01T10:00:00.000Z',
        'peminjaman': {'pengguna': {'nama_lengkap': 'Ani'}},
      }),
    ];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RiwayatStatusAkunSection(
          title: 'Riwayat Suspend Akun',
          records: records,
          showNamaPeminjam: true,
        ),
      ),
    ));

    expect(find.text('Riwayat Suspend Akun'), findsOneWidget);
    expect(find.text('Ani'), findsOneWidget);
    expect(find.textContaining('Keterlambatan pengembalian 72 jam'), findsWidgets);
    expect(find.textContaining('Proyektor'), findsOneWidget);
    expect(find.textContaining('Aula'), findsOneWidget);
  });

  testWidgets('tidak merender apa pun bila kosong', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: RiwayatStatusAkunSection(title: 'Riwayat Status Akun', records: []),
      ),
    ));
    expect(find.text('Riwayat Status Akun'), findsNothing);
  });
}
```

- [x] **Step 2: Jalankan test sampai gagal**

Run: `flutter test test/features/history/widgets/riwayat_status_akun_section_test.dart`
Expected: FAIL (widget belum ada).

- [x] **Step 3: Buat widget section**

Buat `lib/features/history/widgets/riwayat_status_akun_section.dart`: `StatelessWidget` dengan konstruktor `const RiwayatStatusAkunSection({super.key, required this.title, required this.records, this.showNamaPeminjam = false})`. Bila `records.isEmpty`, kembalikan `const SizedBox.shrink()`. Selain itu tampilkan judul `title` dan satu kartu per record berisi nama peminjam (bila `showNamaPeminjam`), `alasan`, `namaBarang`, `lokasi`, dan `deskripsi`. Pakai `AppColors`/`AppTextStyles` yang sudah dipakai layar riwayat admin; jangan menambah warna atau gaya baru.

- [x] **Step 4: Pasang ke layar user**

Di `HistoryScreen`, tambah field `List<RiwayatStatusAkun> _statusRiwayat = const []`. Di `_load()`, setelah `ambilRiwayatSaya()` berhasil dan `setState` untuk daftar peminjaman, panggil `ambilRiwayatStatusAkun()` dalam `try/catch` terpisah lalu `if (!mounted) return; setState(() => _statusRiwayat = daftar);` (kegagalan tidak boleh menggagalkan daftar peminjaman). Di `build()`, sisipkan widget tepat setelah `_filterTabs()`:

```dart
RiwayatStatusAkunSection(
  title: 'Riwayat Status Akun',
  records: _statusRiwayat,
),
```

- [x] **Step 5: Pasang ke layar admin**

Di `_AdminHistoryScreenState` (`admin_history_screen.dart:22`), tambah field `List<RiwayatStatusAkun> _statusRiwayat = const []`. Di `_performLoad()`, setelah daftar peminjaman berhasil dimuat, ambil data dengan `ambilSemuaRiwayatStatusAkun()` dalam `try/catch` terpisah lalu `if (!mounted) return; setState(() => _statusRiwayat = daftar);`. Di `build()`, sisipkan widget setelah `_buildFilterChips()` dan `SizedBox(height: 16)`:

```dart
RiwayatStatusAkunSection(
  title: 'Riwayat Suspend Akun',
  records: _statusRiwayat,
  showNamaPeminjam: true,
),
const SizedBox(height: 16),
```

Jangan mengubah `_HistoryFilter`, `_SearchField`, `_SummaryBar`, atau `_exportReport`.

- [x] **Step 6: Jalankan test dan analyzer**

Run: `flutter test test/features/history/widgets/riwayat_status_akun_section_test.dart && flutter analyze`
Expected: PASS.

- [x] **Step 7: Commit**

```bash
git add lib/features/history/widgets/riwayat_status_akun_section.dart lib/features/history/screens/history_screen.dart lib/features/admin/screens/admin_history_screen.dart test/features/history/widgets/riwayat_status_akun_section_test.dart
git commit -m "feat: show suspend history in existing history screens"
```

---

### Task 7: Verifikasi penuh dan checklist manual Supabase

**Files:** tidak ada perubahan kode.

**Interfaces:**
- Consumes: semua task di atas.

- [x] **Step 1: Jalankan seluruh test dan analyzer**

Run: `flutter analyze && flutter test`
Expected: PASS, tanpa error analyze. Catat bila ada test lama yang gagal akibat perubahan entity/rute dan perbaiki di task yang bersangkutan, bukan dengan melemahkan assertion.

- [ ] **Step 2: Verifikasi manual di Supabase Dashboard (butuh akses human partner)**

Checklist tanpa mengubah kode:
0. Jalankan `database/migrasi_keterlambatan_suspend.sql` **sebelum** memasang build Flutter baru — `_muatProfil` membaca `blokir_keterangan`, dan bila kolom belum ada semua login gagal.
1. Extension `pg_cron` aktif dan job `lapak8-keterlambatan-berjam` terjadwal tiap jam.
2. Jalankan `CALL public.proses_keterlambatan_berjam()` dua kali berturut-turut; jumlah baris `notifications` dengan `related_entity='keterlambatan_peminjaman'` tidak bertambah pada jam yang sama.
3. Simulasikan deadline 72 jam: muncul pesan blokir dengan nama lokasi, `pengguna.aktif=false`, satu baris `riwayat_kejadian.jenis='suspend'`, dan aplikasi melakukan logout otomatis.
4. Login kembali menampilkan pesan blokir lokasi; admin mengaktifkan akun lewat user form → `blokir_keterangan` NULL, satu baris `jenis='unsuspend'`, dan user bisa login normal.
5. Jalankan cron lagi: transaksi lama tidak menambah notifikasi dan tidak menyuspend ulang.
6. Riwayat suspend/unsuspend tampil di `HistoryScreen` user dan `AdminHistoryScreen` admin.
7. Konfirmasi ke human partner: status push FCM runtime masih perlu dibuktikan terpisah; jangan tandai lulus bila push belum terlihat di perangkat.

- [x] **Step 3: Laporkan hasil**

Ringkas hasil `flutter analyze`, `flutter test`, dan checklist manual ke human partner dengan menyebut item yang masih membutuhkan akses Dashboard/FCM.

## Catatan eksekusi (native, 2026-12-01)

- Commit: `b7cf985`, `2ef7082`, `3a43b26`, `ddd86ab`, `90debf8`, `084769b`.
- `flutter analyze`: No issues found.
- `flutter test`: 65 passed, 1 failed. Gagalnya adalah test lama `fcm_contract_test.dart` ("Android package and min SDK are set for Firebase") yang menuntut `minSdk = 23`, sementara `android/app/build.gradle.kts` memakai `flutter.minSdkVersion`. Tidak diubah karena di luar scope rencana dan menyangkut konfigurasi Firebase.
- Task 1 sengaja memakai dua `IF` terpisah (bukan `ELSIF` seperti teks rencana) agar notifikasi jam ke-72 **dan** suspend jam ke-72 keduanya terjadi, sesuai desain yang disetujui.
- Verifikasi Supabase Dashboard (Task 7 Step 2) belum dilakukan; butuh akses human partner. Status push FCM runtime juga belum terbukti.
- Perubahan uncommitted yang sudah ada sebelumnya pada `admin_borrowings_screen.dart`, `borrowing_form_screen.dart`, `my_borrowings_screen.dart`, `notification_badge_controller.dart`, dan `app_bottom_nav.dart` sengaja dibiarkan.
