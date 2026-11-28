-- ============================================================================
-- FCM push Android LAPAK8: token perangkat + log pengiriman
-- Aman dijalankan ulang. Tidak mengubah tabel public.notifications.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Token FCM per akun. Satu perangkat represented by one (user_id, token).
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.fcm_tokens (
  user_id uuid NOT NULL REFERENCES public.pengguna(id) ON DELETE CASCADE,
  token text NOT NULL,
  platform text NOT NULL DEFAULT 'android',
  dibuat_pada timestamptz NOT NULL DEFAULT now(),
  diperbarui_pada timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fcm_tokens_user_token_key UNIQUE (user_id, token)
);

CREATE INDEX IF NOT EXISTS fcm_tokens_user_id_idx
  ON public.fcm_tokens (user_id);

ALTER TABLE public.fcm_tokens ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.fcm_tokens TO authenticated;

DROP POLICY IF EXISTS fcm_tokens_select_owner ON public.fcm_tokens;
CREATE POLICY fcm_tokens_select_owner ON public.fcm_tokens
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS fcm_tokens_insert_owner ON public.fcm_tokens;
CREATE POLICY fcm_tokens_insert_owner ON public.fcm_tokens
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS fcm_tokens_update_owner ON public.fcm_tokens;
CREATE POLICY fcm_tokens_update_owner ON public.fcm_tokens
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS fcm_tokens_delete_owner ON public.fcm_tokens;
CREATE POLICY fcm_tokens_delete_owner ON public.fcm_tokens
  FOR DELETE TO authenticated
  USING (user_id = auth.uid());

-- ----------------------------------------------------------------------------
-- Dedupe pengiriman. Edge Function menulis log ini SEBELUM memanggil FCM;
-- bila sudah ada, webhook retry tidak akan mengirim push kedua kali.
-- Service role bypass RLS, sehingga Function bisa menulis log untuk user mana pun.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.fcm_push_log (
  notification_id uuid NOT NULL REFERENCES public.notifications(id) ON DELETE CASCADE,
  token text NOT NULL,
  dikirim_pada timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fcm_push_log_pkey PRIMARY KEY (notification_id, token)
);

ALTER TABLE public.fcm_push_log ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.fcm_push_log TO authenticated;

DROP POLICY IF EXISTS fcm_push_log_select_owner ON public.fcm_push_log;
CREATE POLICY fcm_push_log_select_owner ON public.fcm_push_log
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.notifications AS n
      WHERE n.id = fcm_push_log.notification_id
        AND n.user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS fcm_push_log_insert_owner ON public.fcm_push_log;
CREATE POLICY fcm_push_log_insert_owner ON public.fcm_push_log
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.notifications AS n
      WHERE n.id = fcm_push_log.notification_id
        AND n.user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS fcm_push_log_update_owner ON public.fcm_push_log;
CREATE POLICY fcm_push_log_update_owner ON public.fcm_push_log
  FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.notifications AS n
      WHERE n.id = fcm_push_log.notification_id
        AND n.user_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.notifications AS n
      WHERE n.id = fcm_push_log.notification_id
        AND n.user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS fcm_push_log_delete_owner ON public.fcm_push_log;
CREATE POLICY fcm_push_log_delete_owner ON public.fcm_push_log
  FOR DELETE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.notifications AS n
      WHERE n.id = fcm_push_log.notification_id
        AND n.user_id = auth.uid()
    )
  );
