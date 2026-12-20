create or replace function public.trekk_stamp() returns trigger
language plpgsql set search_path = '' as $$
begin
    -- A phone whose clock runs far ahead must not win forever.
    if new.edited_at > clock_timestamp() + interval '5 minutes' then new.edited_at := clock_timestamp(); end if;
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
