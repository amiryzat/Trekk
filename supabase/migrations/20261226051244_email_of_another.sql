-- Whether another login has proven this address, by a code or by Google. A Google account with it can't be connected:
-- its owner has an account already, and Google would open that one or this one depending on who came first.
create function public.trekk_email_of_another(address text, me uuid) returns boolean
language sql stable security definer set search_path = '' as $$
    select exists (select 1 from auth.users u
                   where lower(u.email) = lower(address) and u.email_confirmed_at is not null and u.id <> me);
$$;
revoke execute on function public.trekk_email_of_another(text, uuid) from public, anon, authenticated;
grant execute on function public.trekk_email_of_another(text, uuid) to service_role;
