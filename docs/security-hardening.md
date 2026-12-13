# AgroLingo security hardening

## Supabase setup

For a new project, run `supabase_schema.sql` first and then
`supabase_security_migration.sql`. For an existing project, take a backup and
review the migration in a staging project before running it in production.

The migration archives and removes market rows without a source and observation timestamp, preserving them in a table unavailable to browser roles.

The migration:
- aligns `profiles.location` and `profiles.farm_type` with the frontend;
- makes the signup trigger create profiles, backfills older accounts, and removes
  browser-client profile INSERT privileges;
- narrows profile updates to editable profile fields;
- restricts chat history and private image paths to the authenticated owner;
- limits notification updates to the `is_read` column;
- keeps market and broadcast tables read-only to authenticated clients;
- keeps avatar uploads inside the authenticated user's folder; and
- makes the `scans` bucket private with owner-scoped object access.

Avatars remain publicly readable because the current client stores public avatar
URLs. Do not place private documents or crop scans in that bucket.

## Check existing policies before production

PostgreSQL policies are permissive by default: multiple applicable policies are
combined with OR. Review any custom policies that may remain after the migration:

```sql
SELECT schemaname, tablename, policyname, roles, cmd, qual, with_check
FROM pg_policies
WHERE (schemaname = 'public' AND tablename IN (
  'profiles', 'chat_messages', 'farm_journal', 'crop_progress',
  'notification_history', 'market_intelligence', 'broadcasts'
))
OR (schemaname = 'storage' AND tablename = 'objects')
ORDER BY schemaname, tablename, policyname;
```

Confirm bucket visibility and limits:

```sql
SELECT id, public, file_size_limit, allowed_mime_types
FROM storage.buckets
WHERE id IN ('avatars', 'scans')
ORDER BY id;
```

Expected: `avatars.public = true`, `scans.public = false`; both buckets
should allow only JPEG, PNG and WebP with the configured size limits.

If the policy query shows additional permissive policies for these tables or
buckets, review and remove any that are broader than the intended rules. Do not
drop policies belonging to unrelated application tables or storage buckets.

## Required manual verification

Use two separate test accounts:
1. Account A cannot read or modify Account B's profile, journal, crop records,
   notifications, or private scan objects.
2. Account A can update only its own profile fields and notification read state.
3. An authenticated user cannot create notifications or write market prices
   or broadcasts from the browser client.
4. A user cannot upload an avatar or scan into another user's storage folder.
5. A public request can read avatar images, but cannot read private scan objects.
6. Signup with email confirmation enabled does not enter the authenticated app
   until a valid session exists.

The migration file changes database configuration only when you execute it in
Supabase. Committing it to GitHub does not apply it to the live database.

## Authentication and deployment checks

- Configure the Supabase Auth password policy on the server to match or exceed
  the password requirements shown by the client. Client-side checks alone can
  be bypassed.
- Confirm email-verification settings and the allowed redirect URL list in
  Supabase Auth.
- Keep only the Supabase anon/publishable key in the browser. Never place a
  Supabase service-role key or an AI provider key in any `VITE_*` variable.
- Restrict production API and Supabase URLs to HTTPS.

## Production deployment caution

The protected `main` branch still contains direct references to several
`VITE_*_API_KEY` provider variables in its frontend. Vite embeds those values
in browser assets at build time. If any real provider keys were configured for
a deployment built from `main`, treat them as exposed and rotate them. The
audit branch routes model requests through the server-side Go API instead.
Do not merge or deploy the audit branch until its local build, Go tests, and
database migration have been verified.
