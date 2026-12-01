// Deno Edge Function: manage-users
// Skema: tabel "pengguna" (skema baru, nama kolom Indonesia)
// Deploy: supabase functions deploy manage-users --project-ref <PROJECT_REF>

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

type JsonRecord = Record<string, unknown>;

function respond(body: JsonRecord, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

function requiredString(body: JsonRecord, key: string): string | null {
  const value = body[key];
  return typeof value === 'string' && value.trim() ? value.trim() : null;
}

function optionalString(body: JsonRecord, key: string): string | null {
  const value = body[key];
  return typeof value === 'string' && value.trim() ? value.trim() : null;
}

function validEmail(value: string): boolean {
  return /^[^\@\s]+@[^\@\s]+\.[^\@\s]+$/.test(value);
}

function validUuid(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
    .test(value);
}

const activeBorrowingStatuses = [
  'menunggu_persetujuan',
  'disetujui',
  'dipinjam',
  'terlambat',
  'menunggu_pengembalian',
  'pelanggaran',
];

const activeBorrowingMessage =
  'Akun ini masih memiliki proses peminjaman atau pengembalian. Mohon tunggu hingga seluruh proses selesai sebelum menghapus akun.';

function activeBorrowingResponse(): Response {
  return respond(
    {
      code: 'USER_HAS_ACTIVE_BORROWINGS',
      error: 'Akun sedang digunakan.',
      message: activeBorrowingMessage,
    },
    409,
  );
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: corsHeaders });
  }
  if (request.method !== 'POST') {
    return respond({ error: 'Metode permintaan tidak didukung.' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return respond({ error: 'Konfigurasi server Supabase belum lengkap.' }, 500);
  }

  const authorization = request.headers.get('Authorization');
  if (!authorization) {
    return respond({ error: 'Sesi login tidak ditemukan.' }, 401);
  }

  // Verifikasi user yang memanggil function
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: authData, error: authError } = await userClient.auth.getUser();
  if (authError || !authData.user) {
    return respond({ error: 'Sesi login tidak valid atau sudah berakhir.' }, 401);
  }

  // Verifikasi pemanggil adalah pengguna aktif.
  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: operator, error: operatorError } = await adminClient
    .from('pengguna')
    .select('id, peran, aktif')
    .eq('id', authData.user.id)
    .maybeSingle();

  if (operatorError) {
    return respond(
      {
        error: `Gagal memverifikasi akun. ${operatorError.message}`,
      },
      500,
    );
  }
  if (!operator || operator.aktif !== true) {
    return respond({ error: 'Akun tidak aktif atau tidak terdaftar.' }, 403);
  }

  let body: JsonRecord;
  try {
    const parsed: unknown = await request.json();
    if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
      return respond({ error: 'Isi permintaan tidak valid.' }, 400);
    }
    body = parsed as JsonRecord;
  } catch {
    return respond({ error: 'Format permintaan tidak valid.' }, 400);
  }

  const action = body.action;
  const selfServiceActions = [
    'get_notification_preference',
    'set_notification_preference',
    'set_phone',
  ];
  if (
    operator.peran !== 'admin' &&
    (typeof action !== 'string' || !selfServiceActions.includes(action))
  ) {
    return respond({ error: 'Hanya admin aktif yang boleh mengelola akun.' }, 403);
  }

  if (action === 'get_notification_preference') {
    const { data, error } = await adminClient
      .from('pengguna')
      .select('notifikasi_aktif')
      .eq('id', authData.user.id)
      .single();
    if (error) {
      return respond({ error: `Gagal memuat preferensi notifikasi. ${error.message}` }, 500);
    }
    return respond({ enabled: data.notifikasi_aktif });
  }

  if (action === 'set_notification_preference') {
    if (typeof body.enabled !== 'boolean') {
      return respond({ error: 'Status notifikasi tidak valid.' }, 400);
    }
    const { error } = await adminClient
      .from('pengguna')
      .update({ notifikasi_aktif: body.enabled })
      .eq('id', authData.user.id);
    if (error) {
      return respond({ error: `Gagal menyimpan preferensi notifikasi. ${error.message}` }, 500);
    }
    return respond({ ok: true });
  }

  if (action === 'set_phone') {
    const id = requiredString(body, 'id');
    const phone = optionalString(body, 'phone');
    if (!id || id !== authData.user.id || !validUuid(id)) {
      return respond({ error: 'Akun tujuan tidak valid.' }, 403);
    }
    if (!phone || phone.length < 8 || phone.length > 20) {
      return respond({ error: 'Nomor telepon harus berisi 8 sampai 20 karakter.' }, 400);
    }

    const { error } = await adminClient
      .from('pengguna')
      .update({ telepon: phone })
      .eq('id', authData.user.id);
    if (error) {
      return respond({ error: `Gagal menyimpan nomor telepon. ${error.message}` }, 500);
    }
    return respond({ ok: true });
  }

  // ---------------------------------------------------------------------------
  // ACTION: create — buat akun auth + insert ke tabel pengguna
  // ---------------------------------------------------------------------------
  if (action === 'create') {
    const nama     = requiredString(body, 'nama');
    const rawEmail = requiredString(body, 'email');
    const password = body.password;
    const nomorInduk = optionalString(body, 'nomor_induk');
    const peran    = body.peran;
    const aktif    = body.aktif === undefined ? true : body.aktif;

    if (!nama || !rawEmail || typeof password !== 'string') {
      return respond({ error: 'Nama, email, dan password wajib diisi.' }, 400);
    }
    if (typeof aktif !== 'boolean') {
      return respond({ error: 'Status akun tidak valid.' }, 400);
    }
    const email = rawEmail.toLowerCase();
    if (!validEmail(email)) {
      return respond({ error: 'Format email tidak valid.' }, 400);
    }
    if (password.length < 6) {
      return respond({ error: 'Password minimal 6 karakter.' }, 400);
    }

    // Validasi peran (skema baru: siswa, guru, staf)
    const validRoles = ['siswa', 'guru', 'staf'];
    if (typeof peran !== 'string' || !validRoles.includes(peran)) {
      return respond({ error: 'Jenis akun tidak valid. Gunakan: siswa, guru, atau staf.' }, 400);
    }

    // 1. Buat akun auth Supabase
    const { data: created, error: createError } =
      await adminClient.auth.admin.createUser({
        email,
        password,
        email_confirm: true,
        user_metadata: { nama_lengkap: nama },
      });
    if (createError || !created.user) {
      return respond({
        error: createError?.message ?? 'Akun Auth tidak berhasil dibuat.',
      }, 409);
    }

    // 2. Insert ke tabel pengguna (trigger tangani_pengguna_auth_baru mungkin
    //    sudah membuat baris — kita pakai upsert agar aman)
    const { error: insertError } = await adminClient.from('pengguna').upsert({
      id:              created.user.id,
      nama_lengkap:    nama,
      email:           email,
      nomor_induk:     nomorInduk,
      peran:           peran,
      kelas_atau_unit: optionalString(body, 'kelas'),
      telepon:         optionalString(body, 'nomor_telepon'),
      aktif:           aktif,
    }, { onConflict: 'id' });

    if (insertError) {
      // Rollback: hapus akun auth yang sudah terbuat
      await adminClient.auth.admin.deleteUser(created.user.id);
      return respond({ error: insertError.message }, 409);
    }

    return respond({ id: created.user.id }, 201);
  }

  // ---------------------------------------------------------------------------
  // ACTION: delete — hapus akun pengguna (auth + profil)
  // ---------------------------------------------------------------------------
  if (action === 'delete') {
    const id = requiredString(body, 'id');
    if (!id || !validUuid(id)) {
      return respond({ error: 'ID akun tidak valid.' }, 400);
    }
    if (id === authData.user.id) {
      return respond({ error: 'Anda tidak dapat menghapus akun sendiri.' }, 400);
    }

    const { data: target, error: targetError } = await adminClient
      .from('pengguna')
      .select('id, peran')
      .eq('id', id)
      .maybeSingle();

    if (targetError) {
      return respond({ error: 'Gagal memeriksa akun tujuan.' }, 500);
    }
    if (!target) {
      return respond({ error: 'Akun tidak ditemukan.' }, 404);
    }
    if (target.peran === 'admin') {
      return respond({ error: 'Akun admin tidak dapat dihapus.' }, 403);
    }

    const { count: activeBorrowingCount, error: activeBorrowingError } =
      await adminClient
        .from('peminjaman')
        .select('id', { count: 'exact', head: true })
        .eq('peminjam_id', id)
        .in('status', activeBorrowingStatuses);
    if (activeBorrowingError) {
      return respond(
        { error: 'Gagal memeriksa proses peminjaman akun.' },
        500,
      );
    }
    if ((activeBorrowingCount ?? 0) > 0) {
      return activeBorrowingResponse();
    }

    const { error: deleteError } = await adminClient.auth.admin.deleteUser(id);
    if (deleteError) {
      const msg = deleteError.message ?? '';
      const isFk =
        msg.toLowerCase().includes('foreign key') ||
        msg.toLowerCase().includes('still referenced') ||
        msg.toLowerCase().includes('violat') ||
        msg.toLowerCase().includes('database error deleting user');
      if (isFk) {
        const { count: currentActiveBorrowingCount, error: recheckError } =
          await adminClient
            .from('peminjaman')
            .select('id', { count: 'exact', head: true })
            .eq('peminjam_id', id)
            .in('status', activeBorrowingStatuses);
        if (recheckError) {
          return respond(
            { error: 'Gagal memeriksa proses peminjaman akun.' },
            500,
          );
        }
        if ((currentActiveBorrowingCount ?? 0) > 0) {
          return activeBorrowingResponse();
        }
        if (msg.toLowerCase().includes('database error deleting user')) {
          return respond(
            {
              error:
                'Penghapusan ditolak oleh database. Pastikan migrasi anonimisasi riwayat akun sudah diterapkan.',
            },
            409,
          );
        }
        return respond(
          {
            error:
              'Akun tidak dapat dihapus karena masih memiliki data terkait yang membatasi penghapusan.',
          },
          409,
        );
      }
      return respond({ error: msg || 'Gagal menghapus akun.' }, 400);
    }

    return respond({ ok: true });
  }

  // ---------------------------------------------------------------------------
  // ACTION: set_email / set_password
  // ---------------------------------------------------------------------------
  if (action === 'set_email' || action === 'set_password') {
    const id = requiredString(body, 'id');
    if (!id || !validUuid(id)) {
      return respond({ error: 'ID akun tidak valid.' }, 400);
    }

    // Ambil data target dari tabel pengguna
    const { data: target, error: targetError } = await adminClient
      .from('pengguna')
      .select('id, email, peran')
      .eq('id', id)
      .maybeSingle();

    if (targetError) {
      return respond({ error: 'Gagal memeriksa akun tujuan.' }, 500);
    }
    if (!target || (target.peran === 'admin' && target.id !== authData.user.id)) {
      return respond({ error: 'Akun tujuan tidak dapat dikelola.' }, 404);
    }

    if (action === 'set_email') {
      const rawEmail = requiredString(body, 'email');
      if (!rawEmail) return respond({ error: 'Email wajib diisi.' }, 400);
      const email = rawEmail.toLowerCase();
      if (!validEmail(email)) return respond({ error: 'Format email tidak valid.' }, 400);

      // Update email di tabel pengguna
      const { error: profileError } = await adminClient
        .from('pengguna')
        .update({ email })
        .eq('id', id);
      if (profileError) {
        return respond({ error: profileError.message }, 409);
      }

      // Update email di auth
      const { error: authUpdateError } =
        await adminClient.auth.admin.updateUserById(id, {
          email,
          email_confirm: true,
        });
      if (authUpdateError) {
        // Rollback
        await adminClient.from('pengguna').update({ email: target.email }).eq('id', id);
        return respond({ error: authUpdateError.message }, 409);
      }

      return respond({ ok: true });
    }

    // set_password
    const password = body.password;
    if (typeof password !== 'string' || password.length < 6) {
      return respond({ error: 'Password minimal 6 karakter.' }, 400);
    }
    const { error: passwordError } =
      await adminClient.auth.admin.updateUserById(id, { password });
    if (passwordError) {
      return respond({ error: passwordError.message }, 400);
    }
    return respond({ ok: true });
  }

  return respond({ error: 'Aksi pengelolaan akun tidak dikenal.' }, 400);
});
