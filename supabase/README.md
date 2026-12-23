# Trekk cloud copy

Supabase project **Trekk** (`rnfbwkezotwdwdqletms`, Singapore, free plan). All four migrations are applied. Each phone keeps its own full database; these tables only hold what it syncs.

## Google login

Switched on 23 December 2026 (Google Cloud project Trekk, app in Testing). Email login was switched on the same day, for people who add a password in Profile. To let another address log in, add it under **Audience → Test users**. The steps below are only needed to set it up again.

1. Open [Google Cloud → Google Auth Platform](https://console.cloud.google.com/auth/overview) and create a project named Trekk. Choose **Get started**: app name Trekk, your email, audience **External**, then Create.
2. **Audience → Test users → Add users**: add each Google address that will log in. While the app is in Testing, nobody else can.
3. **Clients → Create client → Web application**. Under Authorized redirect URIs add exactly
   `https://rnfbwkezotwdwdqletms.supabase.co/auth/v1/callback`
   Create it and keep the page with the client ID and secret open.
4. In [Supabase → Authentication → Sign In / Providers](https://supabase.com/dashboard/project/rnfbwkezotwdwdqletms/auth/providers) open **Google**, switch it on, paste the client ID and secret, and save. Never put the secret in chat, code or git.
5. On the same page switch **Email** on, with a minimum password length of 8 and the other settings as they come. The apps offer password login only while this is on.
6. In [Authentication → URL Configuration](https://supabase.com/dashboard/project/rnfbwkezotwdwdqletms/auth/url-configuration) add the redirect URL `com.amiryzat.trekk://auth/callback`.

## Passwords

- Accounts are made with Google. Email sign-up isn't offered: Supabase's built-in mail only reaches the project's own team, two messages an hour, so nobody else could confirm an address. Add a mail service first if that is ever wanted.
- Creating a password in Profile doesn't add an `email` identity on the live server (checked 23 December 2026), so the apps also write `has_password` in the user's metadata to know that one exists.
- A forgotten password is replaced by logging in with Google and setting a new one.

## Rules

- Row level security limits every login to its own rows; nothing is readable while logged out. After a schema change, run [tests/isolation.sql](tests/isolation.sql) as postgres. It uses made-up users, rolls back, and must end in PASS.
- The newest edit wins per row (`edited_at`, then `mutation_id`). Sending the same edit twice changes nothing. `updated_at` is the server's clock and drives the download cursor.
- Deletions set `deleted_at`. A deleted transaction's details are erased; its id stays so other phones learn about it.
- `delete_my_account()` removes the caller's login, and every row with it. Supabase's security check warns that logged-in users can call it. That is intended.
- It isn't end-to-end encrypted: whoever manages this Supabase project can read the data.
- The free plan pauses unused projects and has no downloadable backups. While paused, the apps keep working and sync after it is restored.
- The app holds only the project URL and the publishable key. Never add a `service_role` key.
- `items` holds the newer kinds of record (`kind` + JSON), and `extra` holds newer fields of older tables. Adding to those needs no migration, only the same name in both apps.
- New column: add a migration, the field in `SyncModels.swift`, and the field in `Records.kt` on Android. Enum values are the iPhone's raw strings; add new cases to both apps.

## Setting a balance from here

Only when the user asks. It does the same as Change Opening Balance in the app, and both phones pick it up at their next sync. In one `update` of the account's row:

- `starting_balance_sen`: the new balance in sen.
- `balance_baseline_at` and `edited_at`: the same current time. Payments recorded before it no longer move the balance; the history stays.
- `mutation_id`: a new `gen_random_uuid()`.

First check that no payment on that account has a `created_at` at or after that time, because it would count on top. Never write real balances in this repository.
