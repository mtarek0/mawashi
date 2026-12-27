-- ============================================================================
-- MAWASHI — ملف إكمال (١ من ٢) — الجداول المساعدة والدوال والعروض والسياسات
-- استخدمه إذا توقف الملف الكبير في المنتصف. آمن للتشغيل أكثر من مرة.
-- ينشئ: التسلسلات، الدوال الناقصة، العروض، تفعيل RLS وسياساته، المُشغّلات،
-- الصلاحيات (GRANT)، البيانات الأساسية، ودوال الدعوات.
-- لا يلمس أي جدول من جداول فلوسي (fl_).
-- ============================================================================

-- ---------------------------------------------------------------- utilities
create or replace function mw_touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;

-- serial numbers -------------------------------------------------------------
create sequence if not exists mw_seq_invoice;
create sequence if not exists mw_seq_expense;
create sequence if not exists mw_seq_transfer;
create sequence if not exists mw_seq_customer;
create sequence if not exists mw_seq_subscription;
create sequence if not exists mw_seq_animal;

create or replace function mw_next_code(p_prefix text, p_seq text) returns text
language plpgsql as $$
declare v bigint;
begin
  execute format('select nextval(%L)', p_seq) into v;
  return p_prefix || '-' || to_char(now(), 'YY') || '-' || lpad(v::text, 5, '0');
end $$;

create or replace function mw_set_serial() returns trigger
language plpgsql as $$
begin
  if new.serial is null or new.serial = '' then
    new.serial := mw_next_code(case tg_table_name when 'mw_invoices' then 'INV'
                     when 'mw_expenses' then 'EXP' else 'TRF' end,
                     case tg_table_name when 'mw_invoices' then 'mw_seq_invoice'
                     when 'mw_expenses' then 'mw_seq_expense' else 'mw_seq_transfer' end);
  end if;
  return new;
end $$;

create or replace function mw_set_codes() returns trigger
language plpgsql as $$
begin
  if tg_table_name = 'mw_customers' and (new.code is null or new.code = '') then
    new.code := mw_next_code('CUS', 'mw_seq_customer');
  elsif tg_table_name = 'mw_subscriptions' and (new.code is null or new.code = '') then
    new.code := mw_next_code('SUB', 'mw_seq_subscription');
  elsif tg_table_name = 'mw_animals' and (new.code is null or new.code = '') then
    new.code := mw_next_code('ANI', 'mw_seq_animal');
  end if;
  return new;
end $$;

-- audit ---------------------------------------------------------------------
create or replace function mw_audit_row() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_name text; v_email text;
begin
  select p.full_name, p.email into v_name, v_email from mw_profiles p where p.id = auth.uid();
  insert into mw_audit_log(table_name, record_id, action, before_data, after_data, actor, actor_name, actor_email)
  values (tg_table_name,
          coalesce((case when tg_op = 'DELETE' then old.id else new.id end)::text, ''),
          lower(tg_op),
          case when tg_op in ('UPDATE','DELETE') then to_jsonb(old) end,
          case when tg_op in ('INSERT','UPDATE') then to_jsonb(new) end,
          auth.uid(), v_name, v_email);
  return case when tg_op = 'DELETE' then old else new end;
end $$;

-- financial guards: approved records are immutable; approval needs permission
create or replace function mw_guard_financial() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_module text := case tg_table_name when 'mw_invoices' then 'invoices'
                         when 'mw_expenses' then 'expenses' else 'treasuries' end;
begin
  if tg_op = 'DELETE' and old.status = 'approved' then
    raise exception 'لا يمكن حذف سجل مالي معتمد. استخدم الإلغاء بدلًا من الحذف.';
  end if;
  if tg_op = 'UPDATE' then
    if old.status = 'approved' and new.status = 'approved' and old.row_version = new.row_version then
      raise exception 'السجل المعتمد غير قابل للتعديل. سجّل قيدًا عكسيًا أو ألغِه أولًا.';
    end if;
    if new.status = 'approved' and old.status <> 'approved' and not mw_can(v_module, 'approve') then
      raise exception 'تحتاج صلاحية الاعتماد لتأكيد هذا السجل.';
    end if;
    new.row_version := old.row_version + 1;
    if new.status = 'approved' and old.status <> 'approved' then
      new.approved_by := auth.uid(); new.approved_at := now();
    end if;
  end if;
  if tg_op = 'INSERT' and new.status = 'approved' and not mw_can(v_module, 'approve') then
    new.status := 'draft';
  end if;
  return new;
end $$;

-- ------------------------------------------------------------- view & totals
create or replace view mw_v_subscription_totals as
select s.id, s.code, s.customer_id, s.group_id, s.total_amount, s.status,
       coalesce(sum(i.amount) filter (where i.status = 'approved' and i.invoice_type_id is not null), 0) as paid,
       s.total_amount - coalesce(sum(i.amount) filter (where i.status = 'approved'), 0) as remaining,
       max(i.invoice_date) filter (where i.status = 'approved') as last_payment
from mw_subscriptions s
left join mw_invoices i on i.subscription_id = s.id
group by s.id;

create or replace view mw_v_treasury_balances as
select t.id, t.name, t.keeper_id, t.opening_balance, t.active,
  t.opening_balance
  + coalesce((select sum(i.amount) from mw_invoices i where i.treasury_id = t.id and i.status = 'approved'), 0)
  - coalesce((select sum(e.amount) from mw_expenses e where e.treasury_id = t.id and e.status = 'approved'), 0)
  + coalesce((select sum(tr.amount) from mw_transfers tr where tr.to_treasury_id = t.id and tr.status = 'approved'), 0)
  - coalesce((select sum(tr.amount) from mw_transfers tr where tr.from_treasury_id = t.id and tr.status = 'approved'), 0)
  as balance
from mw_treasuries t;

create or replace view mw_v_customer_totals as
select c.id, c.code, c.name, c.phone, c.active,
  coalesce((select sum(s.total_amount) from mw_subscriptions s where s.customer_id = c.id and s.status <> 'cancelled'), 0) as total_subscribed,
  coalesce((select sum(i.amount) from mw_invoices i where i.customer_id = c.id and i.status = 'approved'), 0) as total_paid,
  coalesce((select sum(s.total_amount) from mw_subscriptions s where s.customer_id = c.id and s.status <> 'cancelled'), 0)
  - coalesce((select sum(i.amount) from mw_invoices i where i.customer_id = c.id and i.status = 'approved'), 0) as remaining
from mw_customers c;

-- ---------------------------------------------------------------- RLS matrix
do $$
declare r record;
begin
  for r in select * from (values
    ('mw_species','refs'),
    ('mw_animal_types','refs'),
    ('mw_categories','refs'),
    ('mw_groups','groups'),
    ('mw_share_systems','refs'),
    ('mw_invoice_types','refs'),
    ('mw_expense_types','refs'),
    ('mw_payment_methods','refs'),
    ('mw_suppliers','suppliers'),
    ('mw_partners','partners'),
    ('mw_keepers','refs'),
    ('mw_treasuries','treasuries'),
    ('mw_customers','customers'),
    ('mw_animals','animals'),
    ('mw_subscriptions','subscriptions'),
    ('mw_invoices','invoices'),
    ('mw_expenses','expenses'),
    ('mw_transfers','treasuries'),
    ('mw_app_settings','settings')
  ) v(tbl, module) loop
    execute format('alter table %I enable row level security', r.tbl);
    execute format('drop policy if exists mw_p_sel on %I', r.tbl);
    execute format('drop policy if exists mw_p_ins on %I', r.tbl);
    execute format('drop policy if exists mw_p_upd on %I', r.tbl);
    execute format('drop policy if exists mw_p_del on %I', r.tbl);
    if r.module = 'refs' then
      execute format('create policy mw_p_sel on %I for select to authenticated using (mw_is_active_user())', r.tbl);
      execute format('create policy mw_p_ins on %I for insert to authenticated with check (mw_can(''refs'',''add''))', r.tbl);
      execute format('create policy mw_p_upd on %I for update to authenticated using (mw_can(''refs'',''edit'')) with check (mw_can(''refs'',''edit''))', r.tbl);
      execute format('create policy mw_p_del on %I for delete to authenticated using (mw_can(''refs'',''delete''))', r.tbl);
    else
      execute format('create policy mw_p_sel on %I for select to authenticated using (mw_can(%L,''view''))', r.tbl, r.module);
      execute format('create policy mw_p_ins on %I for insert to authenticated with check (mw_can(%L,''add''))', r.tbl, r.module);
      execute format('create policy mw_p_upd on %I for update to authenticated using (mw_can(%L,''edit'')) with check (mw_can(%L,''edit''))', r.tbl, r.module, r.module);
      execute format('create policy mw_p_del on %I for delete to authenticated using (mw_can(%L,''delete''))', r.tbl, r.module);
    end if;
  end loop;
end $$;

-- mw_profiles: read self; admins read all; only admins write
alter table mw_profiles enable row level security;
drop policy if exists mw_p_prof_sel on mw_profiles;
drop policy if exists mw_p_prof_ins on mw_profiles;
drop policy if exists mw_p_prof_upd on mw_profiles;
create policy mw_p_prof_sel on mw_profiles for select to authenticated
  using (id = auth.uid() or mw_is_admin());
create policy mw_p_prof_ins on mw_profiles for insert to authenticated with check (mw_is_admin());
create policy mw_p_prof_upd on mw_profiles for update to authenticated
  using (id = auth.uid() or mw_is_admin()) with check (id = auth.uid() or mw_is_admin());

-- mw_roles / permissions / mw_modules / mw_invites: readable, admin-managed
alter table mw_roles enable row level security;
alter table mw_modules enable row level security;
alter table mw_role_permissions enable row level security;
alter table mw_user_permissions enable row level security;
alter table mw_invites enable row level security;
drop policy if exists mw_p_roles_sel on mw_roles;   create policy mw_p_roles_sel on mw_roles for select to authenticated using (mw_is_active_user());
drop policy if exists mw_p_roles_w on mw_roles;     create policy mw_p_roles_w on mw_roles for all to authenticated using (mw_can('roles','edit')) with check (mw_can('roles','edit'));
drop policy if exists mw_p_mod_sel on mw_modules;   create policy mw_p_mod_sel on mw_modules for select to authenticated using (mw_is_active_user());
drop policy if exists mw_p_rp_sel on mw_role_permissions; create policy mw_p_rp_sel on mw_role_permissions for select to authenticated using (mw_is_active_user());
drop policy if exists mw_p_rp_w on mw_role_permissions;   create policy mw_p_rp_w on mw_role_permissions for all to authenticated using (mw_can('roles','edit')) with check (mw_can('roles','edit'));
drop policy if exists mw_p_up_sel on mw_user_permissions; create policy mw_p_up_sel on mw_user_permissions for select to authenticated using (user_id = auth.uid() or mw_is_admin());
drop policy if exists mw_p_up_w on mw_user_permissions;   create policy mw_p_up_w on mw_user_permissions for all to authenticated using (mw_can('users','edit')) with check (mw_can('users','edit'));
drop policy if exists mw_p_inv_sel on mw_invites;   create policy mw_p_inv_sel on mw_invites for select to authenticated using (mw_can('users','view'));
drop policy if exists mw_p_inv_w on mw_invites;     create policy mw_p_inv_w on mw_invites for all to authenticated using (mw_can('users','edit')) with check (mw_can('users','edit'));

-- audit log: append-only, read with permission
alter table mw_audit_log enable row level security;
drop policy if exists mw_p_audit_sel on mw_audit_log;
drop policy if exists mw_p_audit_ins on mw_audit_log;
create policy mw_p_audit_sel on mw_audit_log for select to authenticated using (mw_can('audit','view'));
create policy mw_p_audit_ins on mw_audit_log for insert to authenticated with check (false);
revoke update, delete on mw_audit_log from authenticated, anon;

