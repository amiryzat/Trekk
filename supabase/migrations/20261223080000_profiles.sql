-- The user's own name and picture for the app. One row per login, synced like every other table.
create table public.profiles (
    user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
    id uuid not null,
    username text check (char_length(username) <= 60),
    -- A small square JPEG, base64.
    picture text check (char_length(picture) <= 400000),
    created_at timestamptz not null default now(),
    edited_at timestamptz not null,
    mutation_id uuid not null,
    updated_at timestamptz not null,
    deleted_at timestamptz,
    primary key (user_id, id)
);
create index on public.profiles (user_id, updated_at, id);
create trigger stamp before insert or update on public.profiles
    for each row execute function public.trekk_stamp();
alter table public.profiles enable row level security;
revoke all on public.profiles from public, anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
create policy own_rows on public.profiles to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
