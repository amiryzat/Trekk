-- Trekk cloud copy. Each phone keeps its own full database; these tables hold what it syncs.
-- Money is integer sen. Enum values are the iPhone app's raw strings.

create table public.accounts (
    name text not null,
    provider text not null,
    starting_balance_sen bigint not null default 0,
    balance_baseline_at timestamptz
);

create table public.categories (
    name text not null,
    symbol_name text not null default 'tag',
    color_hex integer not null default 15234094
);

create table public.budgets (
    category_id uuid,
    limit_sen bigint not null
);

create table public.savings_goals (
    name text not null,
    target_sen bigint not null,
    saved_sen bigint not null
);

create table public.recurring_items (
    type text not null,
    amount_sen bigint not null,
    account_id uuid not null,
    category_id uuid,
    merchant text,
    note text,
    day_of_month integer not null,
    next_due_date timestamptz not null,
    is_active boolean not null
);

create table public.subscriptions (
    name text not null,
    amount_sen bigint not null,
    cycle text not null,
    next_billing_date timestamptz not null,
    billing_day integer not null,
    shows_in_bills boolean not null,
    payment text not null,
    account_id uuid,
    payment_method text,
    category_id uuid,
    latest_payment_id uuid,
    reminder_dates jsonb,
    reopened_dates jsonb,
    logo text
);

create table public.pay_later_accounts (
    provider text not null,
    credit_limit_sen bigint,
    available_limit_sen bigint,
    limits_updated_at timestamptz,
    billing_day integer not null,
    due_day integer not null,
    reminders_on boolean not null,
    reminder_days_before integer not null,
    is_running_balance boolean not null,
    logo text
);

create table public.pay_later_purchases (
    account_id uuid not null,
    item text not null,
    merchant text,
    purchase_date timestamptz not null,
    original_price_sen bigint not null,
    discount_sen bigint not null,
    down_payment_sen bigint not null,
    down_payment_account_id uuid,
    tenure integer not null,
    fees_sen bigint not null,
    tax_sen bigint not null,
    method text not null,
    rule_id text,
    monthly_rate_basis_points integer,
    tax_basis_points integer,
    schedule jsonb not null,
    adjustments jsonb not null,
    category_id uuid,
    expense_transaction_id uuid,
    down_payment_transaction_id uuid,
    is_charge boolean not null,
    charge_mode text not null,
    paid_from_account_id uuid,
    paid_before_count integer not null,
    tracks_in_bills boolean not null,
    payment_mode text not null,
    reminder_paid_numbers jsonb,
    auto_processed_through timestamptz,
    logo text
);

create table public.transactions (
    type text,
    amount_sen bigint,
    occurred_at timestamptz,
    account_id uuid,
    destination_account_id uuid,
    category_id uuid,
    merchant text,
    note text,
    source text not null,
    status text not null,
    payment_method text,
    raw_notification_text text,
    review_reason text,
    provider_reference text,
    linked_transaction_id uuid,
    csv_metadata text,
    csv_import_key text,
    category_is_automatic boolean,
    subscription_id uuid,
    subscription_billing_date timestamptz,
    previous_subscription_payment_id uuid,
    automatic_subscription_payment boolean,
    pay_later_purchase_id uuid,
    pay_later_instalment integer,
    -- The phone that logged it, to spot one payment logged by two phones.
    logged_by text
);

create table public.money_settings (
    setting text not null check (setting in ('trekk.cashBufferSen', 'trekk.essentialMonthlySen', 'trekk.repaymentBudgetSen')),
    value_sen bigint not null
);

-- The latest edit wins. Edits carry the time they were made, not the time they were uploaded, so a phone that
-- was offline can't overwrite something newer. Sending the same edit again changes nothing.
create function public.trekk_stamp() returns trigger
language plpgsql set search_path = '' as $$
begin
    -- A phone whose clock runs ahead must not win forever.
    new.edited_at := least(new.edited_at, clock_timestamp());
    if tg_op = 'UPDATE' then
        if new.user_id <> old.user_id or new.id <> old.id then
            raise exception 'Immutable row identity';
        end if;
        if (new.edited_at, new.mutation_id) <= (old.edited_at, old.mutation_id) then
            return null;
        end if;
        new.created_at := old.created_at;
        new.updated_at := greatest(clock_timestamp(), old.updated_at + interval '1 microsecond');
    else
        new.updated_at := clock_timestamp();
    end if;
    return new;
end;
$$;
revoke execute on function public.trekk_stamp() from public, anon, authenticated;

do $$
declare
    t text;
begin
    foreach t in array array['accounts','categories','budgets','savings_goals','recurring_items',
        'subscriptions','pay_later_accounts','pay_later_purchases','transactions','money_settings']
    loop
        execute format('alter table public.%I
            add user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
            add id uuid not null,
            add created_at timestamptz not null default now(),
            add edited_at timestamptz not null,
            add mutation_id uuid not null,
            add updated_at timestamptz not null,
            add deleted_at timestamptz', t);
        execute format('alter table public.%I add primary key (user_id, id)', t);
        execute format('create index on public.%I (user_id, updated_at, id)', t);
        execute format('create trigger stamp before insert or update on public.%I
            for each row execute function public.trekk_stamp()', t);
        execute format('alter table public.%I enable row level security', t);
        execute format('revoke all on public.%I from public, anon, authenticated', t);
        execute format('grant select, insert, update on public.%I to authenticated', t);
        execute format('create policy own_rows on public.%I to authenticated
            using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id)', t);
    end loop;
end;
$$;

create unique index on public.money_settings (user_id, setting);

-- A deleted transaction keeps only its id, so the other phones learn about it. What it said is erased.
create function public.trekk_scrub() returns trigger
language plpgsql set search_path = '' as $$
begin
    new.amount_sen := null; new.merchant := null; new.note := null; new.raw_notification_text := null;
    new.review_reason := null; new.provider_reference := null; new.csv_metadata := null; new.csv_import_key := null;
    return new;
end;
$$;
revoke execute on function public.trekk_scrub() from public, anon, authenticated;
create trigger scrub before insert or update on public.transactions
    for each row when (new.deleted_at is not null) execute function public.trekk_scrub();

-- "Delete my account and cloud data". Every table cascades from auth.users.
create function public.delete_my_account() returns void
language sql security definer set search_path = '' as $$
    delete from auth.users where id = (select auth.uid());
$$;
revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
