# Trekk cloud copy

Supabase project **Trekk** (`rnfbwkezotwdwdqletms`, Singapore, free plan). All ten migrations and the functions [username](functions/username/index.ts) and [account](functions/account/index.ts) are applied. Each phone keeps its own full database; these tables only hold what it syncs.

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

## Email: codes and password resets

Supabase's own mail only reaches the project's team, two an hour, and without a code in it. So the code step of sign-up stays hidden, new emails stay unconfirmed, and a reset email only arrives for the project owner, until this is done once. **Done on 26 December 2026**, with a Gmail address of the owner's; run it again only to change that address or its app password:

1. Make a Gmail address only for Trekk, switch on 2-Step Verification, and create an app password at [myaccount.google.com/apppasswords](https://myaccount.google.com/apppasswords).
2. Create an access token at [supabase.com/dashboard/account/tokens](https://supabase.com/dashboard/account/tokens): 24 hours, only the Trekk project, "Read and write" for Project settings, Database and Auth config.
3. In the Terminal app, in the Trekk folder: `./supabase/setup-login.py`. It asks for the three, checks Gmail first, sets the mail service, the texts, 6-digit codes that work for 10 minutes and manual linking, and then switches on `login_options`. Nothing is stored on the Mac. Delete the token afterwards.

`login_options` has one row that both apps read: `email_codes` (ask for a code at sign-up, and offer changing the email) and `linking` (connect or disconnect Google). Setting them back to false hides those steps again, without an app update. Never set them before the mail service works.

- The function `account` does what Supabase's own calls can't: `adopt_email` gives a username account a real address (a login to that address is the proof, and only an unused one is accepted; the typed address in `usernames` is cleared then), `adopt_google` runs after connecting Google: it gives an account without an address the Google one, and disconnects Google again when another account has proven that address (`trekk_email_of_another`), and `keep_password` lets someone disconnect Google. It checks the caller's token itself, so `verify_jwt` is off.
- After a change, run [tests/login_options.sql](tests/login_options.sql) and [tests/sign_up_email.sql](tests/sign_up_email.sql) as postgres. They roll back and must end in PASS.

## Passwords

- New passwords have at least 8 characters, checked by the apps and by the function `username`. Older, shorter ones keep working. Supabase's own minimum stays at 8.
- Creating a password in Profile doesn't add an `email` identity on the live server (checked 23 December 2026), so the apps also write `has_password` in the user's metadata to know that one exists.
- A forgotten password is replaced through an email: a link that opens Trekk (PKCE, redirect `com.amiryzat.trekk://auth/callback`) or its code. An account whose email isn't confirmed can't be reset this way: its password can only be changed on a phone that is still logged in, until the email is confirmed. Supabase says nothing about it, so the apps ask `username` first (`reset`), which uses `trekk_can_reset`. An account that only uses Google gets its first password the same way.

- Signing out ends only that phone's login (`scope=local`). Changing the password ends the others.

## Usernames

- `usernames` holds one name per login, unique whatever the capitals. A login sees and changes only its own. Saving a taken name fails with 409. Deleting the account frees the name. `profiles.username` is the copy the phones show; this table decides.
- Supabase can't log in with a username, so the Edge Function `username` does (`{"action": "login", "username" (or an email), "password"}`, `{"action": "signup", "username", "password", "email"}` and `{"action": "email", "email"}`, which says whether an address is free, and `{"action": "reset", "email"}`, which says why a reset email can't reach an address). It answers with the same session as Supabase's own login. It never tells anyone the email behind a name, and an unknown name looks like a wrong password.
- It gives a new account the address `<random>@username.trekk.invalid`, which can't exist. The apps never show it. Don't switch on automatic email confirmation instead: anyone could then claim someone else's address.
- The email typed at sign-up is only in `usernames.email` (one account each, whatever the capitals) and in the login's `typed_email`. It signs in with that account's password and does nothing else. If its owner later comes with Google, they get their own account, and at a login with the address the confirmed one is tried first. Never copy it to the login's real address without a code.
- The apps ask `email` before every sign-up code, because Supabase's code also signs in to an account that exists. An address counts as taken (`trekk_email_taken`) once its login has a username, a password or Google, or when someone typed it at sign-up. A login left behind by a code alone doesn't count, so an unfinished sign-up can be repeated.
- `"google": true` in the answers of `email` and of a refused `login` means that the account signs in with Google and has no password yet (`trekk_google_only`).
- `email` tells anyone whether an address has an account, as most sign-up pages do, and whether it only uses Google. It counts towards the limit of tries.
- It uses the secret key that Supabase puts in the function's own environment. It is deployed with `verify_jwt` off, because people call it before they are logged in. After changing the file, deploy it again.
- `login_attempts` counts tries for an hour. Only the function can use it, so the security check's note that it has no policies is intended.
- After a change, run [tests/usernames.sql](tests/usernames.sql) as postgres. It rolls back and must end in PASS.

## Rules

- Row level security limits every login to its own rows; nothing is readable while logged out. After a schema change, run [tests/isolation.sql](tests/isolation.sql) as postgres. It uses made-up users, rolls back, and must end in PASS.
- The newest edit wins per row (`edited_at`, then `mutation_id`). Sending the same edit twice changes nothing. `updated_at` is the server's clock and drives the download cursor.
- Deletions set `deleted_at`. A deleted transaction's details are erased; its id stays so other phones learn about it.
- `delete_my_account()` removes the caller's login, and every row with it. Supabase's security check warns that logged-in users can call it. That is intended.
- It isn't end-to-end encrypted: whoever manages this Supabase project can read the data.
- The free plan pauses unused projects and has no downloadable backups. While paused, the apps keep working and sync after it is restored.
- The app holds only the project URL and the publishable key. Never add a `service_role` key.
- `items` holds the newer kinds of record (`kind` + JSON), and `extra` holds newer fields of older tables. Adding to those needs no migration, only the same name in both apps.
- The `qrPhoto` item is the user's own picture behind the shared bank QR, a JPEG in base64 of up to about 700 KB. The apps download it only when it changed.
- Bill Splits use `sharedBill` and one `billPayment` item per repayment. Transaction extras `groupID` and `personalSen` separate cash and personal spending. The existing owner policy and conflict rules apply. Images, raw OCR and assignment prompts are excluded. Participant names, items and accepted receipt details sync with the bill.
- Paybacks (build 255, Android 0.34.0) adds the kind `personPayment` (`personID`, `person`, `incoming`, `amountSen`, `date`), `personID` on debts and on the people of a bill, and the transaction extras `personID`, `person`, `linkedPerson`, `before` and `notPayback`. No migration.
- New column: add a migration, the field in `SyncModels.swift`, and the field in `Records.kt` on Android. Enum values are the iPhone's raw strings; add new cases to both apps.

## Setting a balance from here

Only when the user asks. It does the same as Change Opening Balance in the app, and both phones pick it up at their next sync. In one `update` of the account's row:

- `starting_balance_sen`: the new balance in sen.
- `balance_baseline_at` and `edited_at`: the same current time. Payments recorded before it no longer move the balance; the history stays.
- `mutation_id`: a new `gen_random_uuid()`.

First check that no payment on that account has a `created_at` at or after that time, because it would count on top. Never write real balances in this repository.
