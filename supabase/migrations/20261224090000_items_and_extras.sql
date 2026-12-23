-- Small records (templates, debts, trips, reminders, assets and so on) share one table. `data` is that kind's own JSON,
-- written by both apps the same way as the plans' schedules, so a new kind needs no migration.
create table public.items (
    user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
    id uuid not null,
    kind text not null check (char_length(kind) <= 40),
    data jsonb not null,
    created_at timestamptz not null default now(),
    edited_at timestamptz not null,
    mutation_id uuid not null,
    updated_at timestamptz not null,
    deleted_at timestamptz,
    primary key (user_id, id)
);
create index on public.items (user_id, updated_at, id);
create trigger stamp before insert or update on public.items
    for each row execute function public.trekk_stamp();
alter table public.items enable row level security;
revoke all on public.items from public, anon, authenticated;
grant select, insert, update on public.items to authenticated;
create policy own_rows on public.items to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- A deleted item keeps only its id, like a deleted transaction.
create function public.trekk_scrub_item() returns trigger
language plpgsql set search_path = '' as $$
begin
    new.data := '{}'::jsonb;
    return new;
end;
$$;
revoke execute on function public.trekk_scrub_item() from public, anon, authenticated;
create trigger scrub before insert or update on public.items
    for each row when (new.deleted_at is not null) execute function public.trekk_scrub_item();

-- Optional details of the existing records.
alter table public.accounts add column extra jsonb;
alter table public.categories add column extra jsonb;
alter table public.budgets add column extra jsonb;
alter table public.savings_goals add column extra jsonb;
alter table public.recurring_items add column extra jsonb;
alter table public.subscriptions add column extra jsonb;
alter table public.transactions add column extra jsonb;

create or replace function public.trekk_scrub() returns trigger
language plpgsql set search_path = '' as $$
begin
    new.amount_sen := null; new.merchant := null; new.note := null; new.raw_notification_text := null;
    new.review_reason := null; new.provider_reference := null; new.csv_metadata := null; new.csv_import_key := null;
    new.extra := null;
    return new;
end;
$$;
