-- Synthetic only, and rolled back. Run the whole file as postgres.
begin;
do $$
declare
    users uuid[] := array[gen_random_uuid(), gen_random_uuid()];
    shared_id uuid := gen_random_uuid();
    edit uuid := gen_random_uuid();
    owner_id uuid;
    other_id uuid;
    t text;
    n integer;
    stamp timestamptz;
begin
    insert into auth.users(id) values (users[1]), (users[2]);
    set local role authenticated;
    foreach owner_id in array users loop
        perform set_config('request.jwt.claim.sub', owner_id::text, true);
        perform set_config('request.jwt.claims', json_build_object('sub',owner_id,'role','authenticated')::text, true);
        insert into public.accounts(id,edited_at,mutation_id,name,provider,updated_at)
            values(shared_id,now(),edit,'Synthetic','cash','infinity');
        insert into public.categories(id,edited_at,mutation_id,name) values(shared_id,now(),edit,'Synthetic');
        insert into public.budgets(id,edited_at,mutation_id,limit_sen) values(shared_id,now(),edit,100);
        insert into public.savings_goals(id,edited_at,mutation_id,name,target_sen,saved_sen)
            values(shared_id,now(),edit,'Synthetic',100,0);
        insert into public.recurring_items(id,edited_at,mutation_id,type,amount_sen,account_id,day_of_month,next_due_date,is_active)
            values(shared_id,now(),edit,'expense',100,shared_id,1,now(),true);
        insert into public.subscriptions(id,edited_at,mutation_id,name,amount_sen,cycle,next_billing_date,billing_day,shows_in_bills,payment)
            values(shared_id,now(),edit,'Synthetic',100,'monthly',now(),1,false,'reminder');
        insert into public.pay_later_accounts(id,edited_at,mutation_id,provider,billing_day,due_day,reminders_on,reminder_days_before,is_running_balance)
            values(shared_id,now(),edit,'custom',1,2,false,1,false);
        insert into public.pay_later_purchases(id,edited_at,mutation_id,account_id,item,purchase_date,original_price_sen,
            discount_sen,down_payment_sen,tenure,fees_sen,tax_sen,method,schedule,adjustments,is_charge,charge_mode,
            paid_before_count,tracks_in_bills,payment_mode)
            values(shared_id,now(),edit,shared_id,'Synthetic',now(),100,0,0,1,0,0,'confirmedTotal','[]','[]',false,'perMonth',0,false,'onCheck');
        insert into public.transactions(id,edited_at,mutation_id,source,status,merchant)
            values(shared_id,now(),edit,'notification','needsReview','Synthetic');
        insert into public.money_settings(id,edited_at,mutation_id,setting,value_sen)
            values(shared_id,now(),edit,'trekk.cashBufferSen',100);
        insert into public.profiles(id,edited_at,mutation_id,username) values(shared_id,now(),edit,'Synthetic');
        insert into public.items(id,edited_at,mutation_id,kind,data) values(shared_id,now(),edit,'template','{"name":"Synthetic"}');
    end loop;

    foreach owner_id in array users loop
        other_id := case when owner_id = users[1] then users[2] else users[1] end;
        perform set_config('request.jwt.claim.sub', owner_id::text, true);
        perform set_config('request.jwt.claims', json_build_object('sub',owner_id,'role','authenticated')::text, true);
        foreach t in array array['accounts','categories','budgets','savings_goals','recurring_items',
            'subscriptions','pay_later_accounts','pay_later_purchases','transactions','money_settings','profiles','items']
        loop
            execute format('select count(*) from public.%I where id=$1',t) into n using shared_id;
            if n <> 1 then raise exception 'Visibility failed for %',t; end if;
            execute format('update public.%I set deleted_at=now(), edited_at=now()+interval ''1 day'' where user_id=$1',t) using other_id;
            get diagnostics n = row_count;
            if n <> 0 then raise exception 'Foreign update allowed on %',t; end if;
            begin
                execute format('delete from public.%I where user_id=$1',t) using other_id;
                raise exception 'Hard delete permission on %',t;
            exception when insufficient_privilege then null;
            end;
            execute format('update public.%I set deleted_at=now(), edited_at=clock_timestamp(),
                mutation_id=gen_random_uuid() where user_id=$1 and id=$2 returning updated_at',t)
                into stamp using owner_id,shared_id;
            if stamp is null or not isfinite(stamp) then raise exception 'Owner update failed on %',t; end if;
            execute format('update public.%I set deleted_at=null where id=$1',t) using shared_id;
            get diagnostics n = row_count;
            if n <> 0 then raise exception 'Replay applied on %',t; end if;
            execute format('update public.%I set edited_at=now(),deleted_at=null where id=$1',t) using shared_id;
            get diagnostics n = row_count;
            if n <> 0 then raise exception 'Stale resurrection on %',t; end if;
        end loop;
        begin
            insert into public.categories(user_id,id,edited_at,mutation_id,name)
                values(other_id,gen_random_uuid(),now(),edit,'Synthetic');
            raise exception 'Foreign insert allowed';
        exception when insufficient_privilege then null;
        end;
        if (select merchant from public.transactions where id=shared_id) is not null
            then raise exception 'Deleted transaction kept its details'; end if;
        if (select data from public.items where id=shared_id) <> '{}'::jsonb
            then raise exception 'Deleted item kept its details'; end if;
    end loop;

    -- Signed out: nothing at all.
    set local role anon;
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    foreach t in array array['accounts','categories','budgets','savings_goals','recurring_items',
        'subscriptions','pay_later_accounts','pay_later_purchases','transactions','money_settings','profiles','items']
    loop
        begin
            execute format('select count(*) from public.%I',t) into n;
            raise exception 'Signed-out read allowed on %',t;
        exception when insufficient_privilege then null;
        end;
    end loop;

    -- Deleting one account removes all of its rows and none of the other's.
    set local role authenticated;
    perform set_config('request.jwt.claim.sub', users[1]::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub',users[1],'role','authenticated')::text, true);
    perform public.delete_my_account();
    reset role;
    foreach t in array array['accounts','categories','budgets','savings_goals','recurring_items',
        'subscriptions','pay_later_accounts','pay_later_purchases','transactions','money_settings','profiles','items']
    loop
        execute format('select count(*) from public.%I where user_id=$1',t) into n using users[1];
        if n <> 0 then raise exception 'Account deletion left rows in %',t; end if;
        execute format('select count(*) from public.%I where user_id=$1',t) into n using users[2];
        if n <> 1 then raise exception 'Account deletion touched another user in %',t; end if;
    end loop;
end;
$$;
rollback;
select 'PASS: two synthetic users, twelve tables, rolled back' as result;
