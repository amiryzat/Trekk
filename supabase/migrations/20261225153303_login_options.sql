-- What the login pages may offer. Both need settings only the owner of the project can change (see README), so they start
-- as false. Changing a value here reaches installed apps without an update.
create table public.login_options (
    only_row boolean primary key default true check (only_row),
    -- A mail service is set up, so codes reach everyone.
    email_codes boolean not null default false,
    -- "Allow manual linking" is on in Supabase.
    linking boolean not null default false
);
insert into public.login_options default values;
alter table public.login_options enable row level security;
revoke all on public.login_options from public, anon, authenticated;
grant select on public.login_options to anon, authenticated;
create policy everyone_reads on public.login_options for select to anon, authenticated using (true);

-- While someone types a new username. Null = asked too often; the app then says nothing. Only logged in and one name at a
-- time, so the names can't be listed. The table's unique key still decides when the name is saved.
create function public.username_is_free(name text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
    if auth.uid() is null or name is null or name !~ '^[A-Za-z0-9_.]{3,20}$' then return false; end if;
    if not public.trekk_attempt(array['free ' || auth.uid()], array[60], 15) then return null; end if;
    return not exists (select 1 from public.usernames u where u.key = lower(name) and u.user_id <> auth.uid());
end $$;
revoke execute on function public.username_is_free(text) from public, anon;
grant execute on function public.username_is_free(text) to authenticated;
