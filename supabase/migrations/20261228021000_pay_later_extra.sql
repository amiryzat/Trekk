-- Optional details of a plan, such as its subcategory, as the other tables have them.
alter table public.pay_later_purchases add column extra jsonb;
