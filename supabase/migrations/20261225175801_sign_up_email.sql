-- The address someone typed when they signed up, before Trekk can send email to prove whose it is. It signs its owner in
-- together with their password and does nothing else: it is never the login's own address, or a Google login with the same
-- one would open an account that somebody else made. Only functions/username and functions/account write it.
alter table public.usernames
    add column email text check (email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' and char_length(email) <= 254),
    add column email_key text generated always as (lower(email)) stored unique;
grant update (email) on public.usernames to service_role;

-- Whether an address belongs to any login, proven or only typed.
create function public.trekk_email_taken(address text) returns boolean
language sql stable security definer set search_path = '' as $$
    select exists (select 1 from auth.users u where lower(u.email) = lower(address))
        or exists (select 1 from public.usernames n where n.email_key = lower(address));
$$;
revoke execute on function public.trekk_email_taken(text) from public, anon, authenticated;
grant execute on function public.trekk_email_taken(text) to service_role;
