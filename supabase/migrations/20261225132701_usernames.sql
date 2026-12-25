-- One username per login, and nobody else can have it. Capitals don't make another name.
-- Not a synced table: the server says no at once, instead of a sync that can't be uploaded later.
create table public.usernames (
    user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
    -- The same rule is in Username.swift, Username.kt and functions/username.
    username text not null check (username ~ '^[A-Za-z0-9_.]{3,20}$'),
    key text not null generated always as (lower(username)) stored unique,
    created_at timestamptz not null default now()
);
alter table public.usernames enable row level security;
revoke all on public.usernames from public, anon, authenticated;
grant select, insert (username), update (username) on public.usernames to authenticated;
grant select, insert, delete on public.usernames to service_role;
create policy own_rows on public.usernames to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- Names people already chose, where they fit. The oldest login keeps a name that two of them have.
insert into public.usernames (user_id, username)
select p.user_id, btrim(p.username) from public.profiles p join auth.users u on u.id = p.user_id
where p.deleted_at is null and btrim(p.username) ~ '^[A-Za-z0-9_.]{3,20}$'
order by u.created_at
on conflict do nothing;

-- Slows down guessing. Only functions/username uses it; rows live for an hour.
create table public.login_attempts (key text not null, at timestamptz not null default now());
create index on public.login_attempts (key, at);
create index on public.login_attempts (at);
alter table public.login_attempts enable row level security;
revoke all on public.login_attempts from public, anon, authenticated;
grant select, insert, delete on public.login_attempts to service_role;

-- False when one of the keys had its number of tries already. Those tries aren't counted, so nobody stays locked out.
create function public.trekk_attempt(keys text[], limits integer[], minutes integer) returns boolean
language plpgsql set search_path = '' as $$
begin
    delete from public.login_attempts where at < now() - interval '1 hour';
    if exists (select 1 from unnest(keys, limits) k(key, most)
               where (select count(*) from public.login_attempts a
                      where a.key = k.key and a.at > now() - make_interval(mins => minutes)) >= k.most) then
        return false;
    end if;
    insert into public.login_attempts (key) select unnest(keys);
    return true;
end $$;
revoke execute on function public.trekk_attempt(text[], integer[], integer) from public, anon, authenticated;
grant execute on function public.trekk_attempt(text[], integer[], integer) to service_role;
