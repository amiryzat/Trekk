-- Synthetic only, and rolled back. Run the whole file as postgres. Must end in PASS.
begin;
do $$
declare
    them uuid[] := array[gen_random_uuid(), gen_random_uuid()];
    bad text;
    n integer;
begin
    insert into auth.users(id) values (them[1]), (them[2]);
    set local role authenticated;
    perform set_config('request.jwt.claims', json_build_object('sub',them[1],'role','authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', them[1]::text, true);
    -- As the apps send it: a second one replaces the first.
    insert into public.usernames(username) values ('Zz_Synthetic.1') on conflict (user_id) do update set username = excluded.username;
    insert into public.usernames(username) values ('Zz_Synthetic.2') on conflict (user_id) do update set username = excluded.username;
    foreach bad in array array['ab','has space','zz@synthetic','zzz😀zzz','ámir','twenty_one_characters', 'line
break'] loop
        begin
            update public.usernames set username = bad;
            raise exception 'Allowed %', bad;
        exception when check_violation then null;
        end;
    end loop;

    perform set_config('request.jwt.claims', json_build_object('sub',them[2],'role','authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', them[2]::text, true);
    select count(*) into n from public.usernames;
    if n <> 0 then raise exception 'Another login''s username is visible'; end if;
    begin
        insert into public.usernames(username) values ('zZ_sYNTHETIC.2') on conflict (user_id) do update set username = excluded.username;
        raise exception 'The same username twice';
    exception when unique_violation then null;
    end;
    insert into public.usernames(username) values ('zz_synthetic.1');  -- free again after the change above
    update public.usernames set username = 'zz_stolen' where user_id = them[1];
    get diagnostics n = row_count;
    if n <> 0 then raise exception 'Changed another login''s username'; end if;
    begin
        insert into public.usernames(user_id, username) values (them[1], 'zz_other');
        raise exception 'Chose the login';
    exception when insufficient_privilege then null;
    end;
    begin
        delete from public.usernames;
        raise exception 'Hard delete permission';
    exception when insufficient_privilege then null;
    end;
    begin
        select count(*) into n from public.login_attempts;
        raise exception 'Login attempts are readable';
    exception when insufficient_privilege then null;
    end;
    begin
        perform public.trekk_attempt(array['x'], array[1], 1);
        raise exception 'Login attempts can be written';
    exception when insufficient_privilege then null;
    end;

    set local role anon;
    begin
        select count(*) into n from public.usernames;
        raise exception 'Usernames are readable while logged out';
    exception when insufficient_privilege then null;
    end;

    set local role service_role;
    if not (public.trekk_attempt(array['zz a','zz b'], array[2,5], 15) and public.trekk_attempt(array['zz a','zz b'], array[2,5], 15))
        then raise exception 'Stopped too early'; end if;
    if public.trekk_attempt(array['zz a','zz b'], array[2,5], 15) then raise exception 'Not stopped'; end if;
    if not public.trekk_attempt(array['zz b'], array[3], 15) then raise exception 'A refused try was counted'; end if;

    reset role;
    delete from auth.users where id = them[2];
    select count(*) into n from public.usernames where key = 'zz_synthetic.1';
    if n <> 0 then raise exception 'A deleted account keeps its username'; end if;
end $$;
select 'PASS' as result;
rollback;
