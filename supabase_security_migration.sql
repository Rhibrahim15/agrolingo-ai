-- AgroLingo AI: security and profile-integrity migration
-- Apply AFTER supabase_schema.sql in the Supabase SQL Editor.
-- Review in staging and take a database backup before applying to production.
BEGIN;

-- 1. Align profile fields with the application while preserving legacy location data.
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS location TEXT,
  ADD COLUMN IF NOT EXISTS farm_type TEXT;

ALTER TABLE public.chat_messages
  ADD COLUMN IF NOT EXISTS image_path TEXT;

ALTER TABLE public.market_intelligence
  ADD COLUMN IF NOT EXISTS source_name TEXT,
  ADD COLUMN IF NOT EXISTS source_url TEXT,
  ADD COLUMN IF NOT EXISTS observed_at TIMESTAMPTZ;

DO $migration$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'profiles'
      AND column_name = 'farm_location'
  ) THEN
    UPDATE public.profiles
    SET location = COALESCE(location, farm_location)
    WHERE farm_location IS NOT NULL;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'market_intelligence_requires_provenance'
      AND conrelid = 'public.market_intelligence'::regclass
  ) THEN
    ALTER TABLE public.market_intelligence
      ADD CONSTRAINT market_intelligence_requires_provenance
      CHECK (
        source_name IS NOT NULL
        AND BTRIM(source_name) <> ''
        AND observed_at IS NOT NULL
      ) NOT VALID;
  END IF;
END;
$migration$;

-- Keep the signup trigger safe and let it create profiles without client INSERT access.
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.profiles (id, email, full_name, location, farm_type)
  VALUES (
    NEW.id,
    NEW.email,
    NULLIF(NEW.raw_user_meta_data->>'full_name', ''),
    NULLIF(NEW.raw_user_meta_data->>'location', ''),
    NULLIF(NEW.raw_user_meta_data->>'farm_type', '')
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

-- Backfill profiles for accounts created before this migration.
INSERT INTO public.profiles (id, email, full_name, location, farm_type)
SELECT
  id,
  email,
  NULLIF(raw_user_meta_data->>'full_name', ''),
  NULLIF(raw_user_meta_data->>'location', ''),
  NULLIF(raw_user_meta_data->>'farm_type', '')
FROM auth.users
ON CONFLICT (id) DO UPDATE SET
  email = COALESCE(public.profiles.email, EXCLUDED.email),
  full_name = COALESCE(public.profiles.full_name, EXCLUDED.full_name),
  location = COALESCE(public.profiles.location, EXCLUDED.location),
  farm_type = COALESCE(public.profiles.farm_type, EXCLUDED.farm_type);

-- 2. Ensure RLS is enabled.
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.farm_journal ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.crop_progress ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.market_intelligence ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.broadcasts ENABLE ROW LEVEL SECURITY;

-- Remove direct browser-table privileges from anonymous sessions. Authenticated grants
-- are reintroduced explicitly below; service-role privileges are not changed.
REVOKE ALL PRIVILEGES ON TABLE
  public.profiles,
  public.chat_messages,
  public.farm_journal,
  public.crop_progress,
  public.notification_history,
  public.market_intelligence,
  public.broadcasts
FROM anon, authenticated;

-- The least-privilege grants for authenticated users are reintroduced below.
-- This also removes TRUNCATE, TRIGGER and REFERENCES from browser roles.

-- 3. Replace known broad policies with explicit least-privilege policies.
DROP POLICY IF EXISTS "profiles_select_own" ON public.profiles;
DROP POLICY IF EXISTS "profiles_update_own" ON public.profiles;
DROP POLICY IF EXISTS "profiles_insert_own" ON public.profiles;
-- Remove the legacy admin policy: there is no client-facing admin profile workflow.
DROP POLICY IF EXISTS "Admins can do everything on profiles" ON public.profiles;
CREATE POLICY profiles_select_own ON public.profiles
  FOR SELECT TO authenticated USING (auth.uid() = id);
CREATE POLICY profiles_update_own ON public.profiles
  FOR UPDATE TO authenticated
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

-- Profiles are created by the trusted auth.users trigger, not browser clients.
REVOKE INSERT, DELETE ON public.profiles FROM anon, authenticated;
REVOKE UPDATE ON public.profiles FROM anon, authenticated;
GRANT SELECT ON public.profiles TO authenticated;
GRANT UPDATE (full_name, location, farm_type, avatar_url)
  ON public.profiles TO authenticated;

DROP POLICY IF EXISTS "chat_messages_own" ON public.chat_messages;
DROP POLICY IF EXISTS chat_messages_select_own ON public.chat_messages;
DROP POLICY IF EXISTS chat_messages_insert_user_own ON public.chat_messages;
DROP POLICY IF EXISTS chat_messages_insert_own ON public.chat_messages;
DROP POLICY IF EXISTS chat_messages_delete_own ON public.chat_messages;
CREATE POLICY chat_messages_select_own ON public.chat_messages
  FOR SELECT TO authenticated USING (auth.uid() = user_id);
CREATE POLICY chat_messages_insert_own ON public.chat_messages
  FOR INSERT TO authenticated
  WITH CHECK (
    auth.uid() = user_id
    AND role IN ('user', 'assistant')
    AND (
      image_path IS NULL
      OR (
        role = 'user'
        AND split_part(image_path, '/', 1) = auth.uid()::text
        AND split_part(image_path, '/', 2) <> ''
        AND split_part(image_path, '/', 3) = ''
      )
    )
  );
CREATE POLICY chat_messages_delete_own ON public.chat_messages
  FOR DELETE TO authenticated USING (auth.uid() = user_id);
REVOKE UPDATE ON public.chat_messages FROM anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.chat_messages TO authenticated;

DROP POLICY IF EXISTS "farm_journal_own" ON public.farm_journal;
CREATE POLICY farm_journal_own ON public.farm_journal
  FOR ALL TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.farm_journal TO authenticated;

DROP POLICY IF EXISTS "crop_progress_own" ON public.crop_progress;
CREATE POLICY crop_progress_own ON public.crop_progress
  FOR ALL TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.crop_progress TO authenticated;

DROP POLICY IF EXISTS "notifications_own" ON public.notification_history;
DROP POLICY IF EXISTS notifications_select_own ON public.notification_history;
DROP POLICY IF EXISTS notifications_update_read_own ON public.notification_history;
DROP POLICY IF EXISTS notifications_delete_own ON public.notification_history;
CREATE POLICY notifications_select_own ON public.notification_history
  FOR SELECT TO authenticated USING (auth.uid() = user_id);
CREATE POLICY notifications_update_read_own ON public.notification_history
  FOR UPDATE TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);
CREATE POLICY notifications_delete_own ON public.notification_history
  FOR DELETE TO authenticated USING (auth.uid() = user_id);
REVOKE INSERT, UPDATE, DELETE ON public.notification_history FROM anon, authenticated;
GRANT SELECT, DELETE ON public.notification_history TO authenticated;
GRANT UPDATE (is_read) ON public.notification_history TO authenticated;

-- No browser-facing admin write workflow is currently supported.
DROP POLICY IF EXISTS "market_admin_write" ON public.market_intelligence;
DROP POLICY IF EXISTS "market_read_all" ON public.market_intelligence;
DROP POLICY IF EXISTS market_read_authenticated ON public.market_intelligence;
CREATE POLICY market_read_authenticated ON public.market_intelligence
  FOR SELECT TO authenticated USING (true);
REVOKE INSERT, UPDATE, DELETE ON public.market_intelligence FROM anon, authenticated;
GRANT SELECT ON public.market_intelligence TO authenticated;

DROP POLICY IF EXISTS "broadcasts_admin_all" ON public.broadcasts;
DROP POLICY IF EXISTS "broadcasts_read_active" ON public.broadcasts;
CREATE POLICY broadcasts_read_active ON public.broadcasts
  FOR SELECT TO authenticated USING (is_active = true);
REVOKE INSERT, UPDATE, DELETE ON public.broadcasts FROM anon, authenticated;
GRANT SELECT ON public.broadcasts TO authenticated;

-- Preserve legacy market rows without provenance in a table unavailable to browser roles.
CREATE TABLE IF NOT EXISTS public.market_intelligence_unverified_archive AS
SELECT market_row.*, NOW() AS archived_at
FROM public.market_intelligence AS market_row
WITH NO DATA;

ALTER TABLE public.market_intelligence_unverified_archive ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.market_intelligence_unverified_archive FROM PUBLIC, anon, authenticated;

INSERT INTO public.market_intelligence_unverified_archive
SELECT market_row.*, NOW()
FROM public.market_intelligence AS market_row
WHERE market_row.source_name IS NULL
   OR BTRIM(market_row.source_name) = ''
   OR market_row.observed_at IS NULL;

DELETE FROM public.market_intelligence
WHERE source_name IS NULL
   OR BTRIM(source_name) = ''
   OR observed_at IS NULL;

-- Legacy unverified rows are preserved in a private archive and removed from the
-- authenticated market table. The NOT VALID constraint protects any remaining legacy rows.

-- 4. Configure storage buckets and per-user object ownership.
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
-- Avatars remain public because the current UI uses public avatar URLs.
-- Crop scans are private because they may contain sensitive farm information.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  ('avatars', 'avatars', TRUE, 5242880, ARRAY['image/jpeg', 'image/png', 'image/webp']),
  ('scans', 'scans', FALSE, 10485760, ARRAY['image/jpeg', 'image/png', 'image/webp'])
ON CONFLICT (id) DO UPDATE SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- Remove legacy policies observed in the live project. Leaving permissive policies
-- in place would combine them with the replacement policies using OR.
DROP POLICY IF EXISTS "Avatar Management" ON storage.objects;
DROP POLICY IF EXISTS "Farmers can upload crop scans" ON storage.objects;

DROP POLICY IF EXISTS avatars_public_read ON storage.objects;
DROP POLICY IF EXISTS avatars_insert_own ON storage.objects;
DROP POLICY IF EXISTS avatars_update_own ON storage.objects;
DROP POLICY IF EXISTS avatars_delete_own ON storage.objects;
CREATE POLICY avatars_public_read ON storage.objects
  FOR SELECT TO public USING (bucket_id = 'avatars');
CREATE POLICY avatars_insert_own ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND array_length(storage.foldername(name), 1) = 1
  );
CREATE POLICY avatars_update_own ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND array_length(storage.foldername(name), 1) = 1
  )
  WITH CHECK (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND array_length(storage.foldername(name), 1) = 1
  );
CREATE POLICY avatars_delete_own ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND array_length(storage.foldername(name), 1) = 1
  );

DROP POLICY IF EXISTS scans_select_own ON storage.objects;
DROP POLICY IF EXISTS scans_insert_own ON storage.objects;
DROP POLICY IF EXISTS scans_update_own ON storage.objects;
DROP POLICY IF EXISTS scans_delete_own ON storage.objects;
CREATE POLICY scans_select_own ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'scans'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND array_length(storage.foldername(name), 1) = 1
  );
CREATE POLICY scans_insert_own ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'scans'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND array_length(storage.foldername(name), 1) = 1
  );
CREATE POLICY scans_update_own ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'scans'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND array_length(storage.foldername(name), 1) = 1
  )
  WITH CHECK (
    bucket_id = 'scans'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND array_length(storage.foldername(name), 1) = 1
  );
CREATE POLICY scans_delete_own ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'scans'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND array_length(storage.foldername(name), 1) = 1
  );

COMMIT;
