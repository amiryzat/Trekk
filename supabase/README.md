# Trekk cloud copy

Supabase project **Trekk** (`rnfbwkezotwdwdqletms`, Singapore, free plan). Both migrations are applied. Each phone keeps its own full database; these tables only hold what it syncs.

## Google login

Switched on 23 December 2026 (Google Cloud project Trekk, app in Testing, Email login off). To let another address log in, add it under **Audience → Test users**. The steps below are only needed to set it up again.

1. Open [Google Cloud → Google Auth Platform](https://console.cloud.google.com/auth/overview) and create a project named Trekk. Choose **Get started**: app name Trekk, your email, audience **External**, then Create.
2. **Audience → Test users → Add users**: add each Google address that will log in. While the app is in Testing, nobody else can.
3. **Clients → Create client → Web application**. Under Authorized redirect URIs add exactly
   `https://rnfbwkezotwdwdqletms.supabase.co/auth/v1/callback`
   Create it and keep the page with the client ID and secret open.
4. In [Supabase → Authentication → Sign In / Providers](https://supabase.com/dashboard/project/rnfbwkezotwdwdqletms/auth/providers) open **Google**, switch it on, paste the client ID and secret, and save. Never put the secret in chat, code or git.
5. On the same page switch **Email** off, so Google is the only way in.
6. In [Authentication → URL Configuration](https://supabase.com/dashboard/project/rnfbwkezotwdwdqletms/auth/url-configuration) add the redirect URL `com.amiryzat.trekk://auth/callback`.

## Rules

- Row level security limits every login to its own rows; nothing is readable while logged out. After a schema change, run [tests/isolation.sql](tests/isolation.sql) as postgres. It uses made-up users, rolls back, and must end in PASS.
- The newest edit wins per row (`edited_at`, then `mutation_id`). Sending the same edit twice changes nothing. `updated_at` is the server's clock and drives the download cursor.
- Deletions set `deleted_at`. A deleted transaction's details are erased; its id stays so other phones learn about it.
- `delete_my_account()` removes the caller's login, and every row with it. Supabase's security check warns that logged-in users can call it. That is intended.
- It isn't end-to-end encrypted: whoever manages this Supabase project can read the data.
- The free plan pauses unused projects and has no downloadable backups. While paused, the apps keep working and sync after it is restored.
- The app holds only the project URL and the publishable key. Never add a `service_role` key.
- New column: add a migration, the field in `SyncModels.swift`, and, if Android shows it, `SyncStore.kt`. Enum values are the iPhone's raw strings; add new cases to both apps.
