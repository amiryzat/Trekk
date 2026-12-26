-- Whether a reset email can reach this address: Supabase stays silent when it can't, and the apps have to say why.
--   yes         a login has it, proven by a code or by Google
--   unverified  it was only typed at sign-up
--   unknown     nobody has it (a code that was never entered leaves an unproven login behind, which doesn't count)
create function public.trekk_can_reset(address text) returns text
language sql stable security definer set search_path = '' as $$
    select case
        when exists (select 1 from auth.users u where lower(u.email) = lower(address) and u.email_confirmed_at is not null) then 'yes'
        when exists (select 1 from public.usernames n where n.email_key = lower(address)) then 'unverified'
        else 'unknown'
    end;
$$;
revoke execute on function public.trekk_can_reset(text) from public, anon, authenticated;
grant execute on function public.trekk_can_reset(text) to service_role;
