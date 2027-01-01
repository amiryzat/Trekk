-- Synthetic only, and rolled back. Run the whole file as postgres. Must end in PASS.
begin;
do $$
declare
    ids uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
begin
    insert into auth.users(id, email, email_confirmed_at, raw_user_meta_data) values
        (ids[1], 'zz.left@example.invalid', null, '{}'),            -- asked for a code and left
        (ids[2], 'zz.halfway@example.invalid', now(), '{}'),        -- entered it and left
        (ids[3], 'zz.google@example.invalid', now(), '{}'),         -- Google, no password
        (ids[4], 'zz.both@example.invalid', now(), '{"has_password": true}'),
        (ids[5], 'zz.named@example.invalid', now(), '{}');
    insert into auth.identities(provider_id, user_id, identity_data, provider)
        select 'zz-' || id, id, '{}', case when id in (ids[3], ids[4]) then 'google' else 'email' end from unnest(ids) id;
    insert into public.usernames(user_id, username, email) values (ids[5], 'zz_synthetic.5', 'ZZ.Typed@example.invalid');

    if public.trekk_email_taken('zz.left@example.invalid') or public.trekk_email_taken('zz.halfway@example.invalid')
        or public.trekk_email_taken('zz.nobody@example.invalid') then raise exception 'An unfinished sign-up is in the way'; end if;
    if not (public.trekk_email_taken('ZZ.google@example.invalid') and public.trekk_email_taken('zz.both@example.invalid')
        and public.trekk_email_taken('zz.named@example.invalid') and public.trekk_email_taken('zz.typed@example.invalid'))
        then raise exception 'An account looks free'; end if;
    if not public.trekk_google_only('ZZ.google@example.invalid') then raise exception 'Google isn''t seen'; end if;
    if public.trekk_google_only('zz.both@example.invalid') or public.trekk_google_only('zz.named@example.invalid')
        or public.trekk_google_only('zz.nobody@example.invalid') then raise exception 'Google is seen where a password or nothing is'; end if;
    if has_function_privilege('anon', 'public.trekk_google_only(text)', 'execute')
        or has_function_privilege('authenticated', 'public.trekk_google_only(text)', 'execute')
        or has_function_privilege('anon', 'public.trekk_email_taken(text)', 'execute') then raise exception 'The apps can ask directly'; end if;
end $$;
select 'PASS' as result;
rollback;
