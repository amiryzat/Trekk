-- Whether an address belongs to an account, proven or only typed. Asking for a sign-up code already makes a login, and
-- entering it proves the address, but it is only an account once it has a username, a password or another way in. Before,
-- someone who left sign-up halfway could never finish it with that address. SyncEngine.verify and Sync.verify ask the same.
create or replace function public.trekk_email_taken(address text) returns boolean
language sql stable security definer set search_path = '' as $$
    select exists (select 1 from public.usernames n where n.email_key = lower(address))
        or exists (select 1 from auth.users u
                   where lower(u.email) = lower(address)
                     and (coalesce(u.raw_user_meta_data->>'has_password', '') = 'true'
                          or exists (select 1 from public.usernames n where n.user_id = u.id)
                          or exists (select 1 from auth.identities i where i.user_id = u.id and i.provider <> 'email')));
$$;

-- Whether the account that has proven this address signs in with Google and has no password yet, so the apps can say that
-- instead of "wrong password". The apps write has_password, because Supabase doesn't tell.
create function public.trekk_google_only(address text) returns boolean
language sql stable security definer set search_path = '' as $$
    select exists (select 1 from auth.users u
                   where lower(u.email) = lower(address) and u.email_confirmed_at is not null
                     and coalesce(u.raw_user_meta_data->>'has_password', '') <> 'true'
                     and exists (select 1 from auth.identities i where i.user_id = u.id and i.provider = 'google'));
$$;
revoke execute on function public.trekk_google_only(text) from public, anon, authenticated;
grant execute on function public.trekk_google_only(text) to service_role;
