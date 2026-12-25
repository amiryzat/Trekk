-- Synthetic only, and rolled back. Run the whole file as postgres. Must end in PASS.
begin;
do $$
declare
    them uuid[] := array[gen_random_uuid(), gen_random_uuid()];
    n integer;
begin
    insert into auth.users(id) values (them[1]), (them[2]);
    insert into public.usernames(user_id, username) values (them[1], 'Zz_Synthetic.1');

    set local role authenticated;
    perform set_config('request.jwt.claims', json_build_object('sub',them[2],'role','authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', them[2]::text, true);
    select count(*) into n from public.login_options;
    if n <> 1 then raise exception 'Options aren''t readable'; end if;
    begin
        update public.login_options set linking = true;
        raise exception 'Options can be changed';
    exception when insufficient_privilege then null;
    end;
    if public.username_is_free('zZ_synthetic.1') then raise exception 'A taken name looks free'; end if;
    if not public.username_is_free('zz_synthetic.2') then raise exception 'A free name looks taken'; end if;
    if public.username_is_free('a b') or public.username_is_free(null) then raise exception 'A bad name looks free'; end if;
    for i in 1..58 loop perform public.username_is_free('zz_synthetic.2'); end loop;
    if public.username_is_free('zz_synthetic.2') is not null then raise exception 'Not stopped after 60'; end if;

    perform set_config('request.jwt.claims', json_build_object('sub',them[1],'role','authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', them[1]::text, true);
    if not public.username_is_free('zz_synthetic.1') then raise exception 'Their own name looks taken'; end if;

    set local role anon;
    select count(*) into n from public.login_options;
    if n <> 1 then raise exception 'Options aren''t readable while logged out'; end if;
    begin
        perform public.username_is_free('zz_synthetic.2');
        raise exception 'Names can be checked while logged out';
    exception when insufficient_privilege then null;
    end;
end $$;
select 'PASS' as result;
rollback;
