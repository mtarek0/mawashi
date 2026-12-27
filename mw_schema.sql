-- ============================================================================
-- نظام إدارة المواشي والاشتراكات  |  Livestock & Subscription Management
-- Supabase schema: tables, views, permissions (RLS), audit log, seeds.
-- Runs inside the existing Flousy Supabase project, isolated by the mw_ prefix.
-- Every table, function, trigger, sequence, view and policy here is prefixed mw_,
-- and nothing reads or writes Flousy's fl_ tables. Logins are shared with Flousy:
-- a Flousy user who opens this app has no mw_profiles row and sees nothing until
-- an admin invites them (and vice versa).
-- Run once in Supabase Dashboard > SQL Editor. Safe to re-run.
-- ============================================================================
create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- utilities
create or replace function mw_touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;

-- ------------------------------------------------------------ reference data
create table if not exists mw_species (
  id uuid primary key default gen_random_uuid(),
  name text not null unique, sort_order int not null default 100,
  active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_animal_types (
  id uuid primary key default gen_random_uuid(),
  species_id uuid not null references mw_species(id) on delete restrict,
  name text not null, default_price numeric(14,2) not null default 0,
  sort_order int not null default 100, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (species_id, name));

create table if not exists mw_categories (
  id uuid primary key default gen_random_uuid(),
  name text not null, parent_id uuid references mw_categories(id) on delete restrict,
  notes text, sort_order int not null default 100, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (parent_id, name));

create table if not exists mw_groups (
  id uuid primary key default gen_random_uuid(),
  name text not null unique, code text,
  species_id uuid references mw_species(id) on delete restrict,
  notes text, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_share_systems (
  id uuid primary key default gen_random_uuid(),
  name text not null unique, parts numeric(6,2) not null check (parts > 0),
  notes text, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_invoice_types (
  id uuid primary key default gen_random_uuid(),
  name text not null unique, kind text not null default 'payment'
    check (kind in ('payment','receipt','other')),
  affects_treasury boolean not null default true,
  sort_order int not null default 100, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_expense_types (
  id uuid primary key default gen_random_uuid(),
  name text not null unique, sort_order int not null default 100, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_payment_methods (
  id uuid primary key default gen_random_uuid(),
  name text not null unique, needs_reference boolean not null default false,
  sort_order int not null default 100, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_suppliers (
  id uuid primary key default gen_random_uuid(),
  name text not null, phone text, address text, notes text,
  active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_partners (
  id uuid primary key default gen_random_uuid(),
  name text not null, phone text, share_percent numeric(6,2) not null default 0,
  notes text, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_keepers (
  id uuid primary key default gen_random_uuid(),
  name text not null, phone text, notes text, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_treasuries (
  id uuid primary key default gen_random_uuid(),
  name text not null unique, keeper_id uuid references mw_keepers(id) on delete restrict,
  opening_balance numeric(14,2) not null default 0, notes text,
  active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

-- ---------------------------------------------------------------- operations
create table if not exists mw_customers (
  id uuid primary key default gen_random_uuid(),
  code text unique, name text not null, phone text, phone2 text,
  national_id text, address text, category_id uuid references mw_categories(id) on delete set null,
  notes text, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_animals (
  id uuid primary key default gen_random_uuid(),
  code text unique, species_id uuid references mw_species(id) on delete restrict,
  animal_type_id uuid references mw_animal_types(id) on delete restrict,
  group_id uuid references mw_groups(id) on delete set null,
  supplier_id uuid references mw_suppliers(id) on delete set null,
  weight numeric(10,2), purchase_price numeric(14,2) not null default 0,
  purchase_date date default current_date,
  status text not null default 'available' check (status in ('available','sold','dead')),
  notes text, created_by uuid default auth.uid(),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_subscriptions (
  id uuid primary key default gen_random_uuid(),
  code text unique,
  customer_id uuid not null references mw_customers(id) on delete restrict,
  group_id uuid references mw_groups(id) on delete restrict,
  share_system_id uuid references mw_share_systems(id) on delete restrict,
  shares numeric(10,2) not null default 1 check (shares > 0),
  share_price numeric(14,2) not null default 0,
  total_amount numeric(14,2) not null default 0,
  start_date date not null default current_date,
  status text not null default 'active' check (status in ('active','completed','cancelled')),
  notes text, created_by uuid default auth.uid(),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_invoices (
  id uuid primary key default gen_random_uuid(),
  serial text unique,
  invoice_type_id uuid references mw_invoice_types(id) on delete restrict,
  customer_id uuid references mw_customers(id) on delete restrict,
  subscription_id uuid references mw_subscriptions(id) on delete restrict,
  treasury_id uuid references mw_treasuries(id) on delete restrict,
  payment_method_id uuid references mw_payment_methods(id) on delete restrict,
  amount numeric(14,2) not null check (amount > 0),
  reference text, invoice_date date not null default current_date,
  notes text,
  status text not null default 'approved' check (status in ('draft','approved','cancelled')),
  client_ref uuid not null default gen_random_uuid() unique,
  row_version int not null default 1,
  created_by uuid default auth.uid(), approved_by uuid, approved_at timestamptz,
  cancelled_reason text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_expenses (
  id uuid primary key default gen_random_uuid(),
  serial text unique,
  expense_type_id uuid references mw_expense_types(id) on delete restrict,
  supplier_id uuid references mw_suppliers(id) on delete set null,
  group_id uuid references mw_groups(id) on delete set null,
  treasury_id uuid references mw_treasuries(id) on delete restrict,
  amount numeric(14,2) not null check (amount > 0),
  expense_date date not null default current_date,
  description text,
  status text not null default 'approved' check (status in ('draft','approved','cancelled')),
  client_ref uuid not null default gen_random_uuid() unique,
  row_version int not null default 1,
  created_by uuid default auth.uid(), approved_by uuid, approved_at timestamptz,
  cancelled_reason text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table if not exists mw_transfers (
  id uuid primary key default gen_random_uuid(),
  serial text unique,
  from_treasury_id uuid not null references mw_treasuries(id) on delete restrict,
  to_treasury_id uuid not null references mw_treasuries(id) on delete restrict,
  amount numeric(14,2) not null check (amount > 0),
  transfer_date date not null default current_date, notes text,
  status text not null default 'approved' check (status in ('draft','approved','cancelled')),
  client_ref uuid not null default gen_random_uuid() unique,
  row_version int not null default 1,
  created_by uuid default auth.uid(), approved_by uuid, approved_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (from_treasury_id <> to_treasury_id));

-- ------------------------------------------------------- users & permissions
create table if not exists mw_roles (
  id uuid primary key default gen_random_uuid(),
  name text not null unique, description text,
  is_system boolean not null default false,
  created_at timestamptz not null default now());

create table if not exists mw_modules (
  code text primary key, name text not null, sort_order int not null default 100);

create table if not exists mw_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '', email text, phone text,
  role_id uuid references mw_roles(id) on delete restrict,
  status text not null default 'active' check (status in ('active','disabled')),
  is_owner boolean not null default false,
  created_at timestamptz not null default now(),
  last_login timestamptz);

create table if not exists mw_role_permissions (
  role_id uuid not null references mw_roles(id) on delete cascade,
  module text not null references mw_modules(code) on delete cascade,
  action text not null check (action in ('view','add','edit','delete','import','export','print','approve')),
  allowed boolean not null default false,
  primary key (role_id, module, action));

create table if not exists mw_user_permissions (
  user_id uuid not null references mw_profiles(id) on delete cascade,
  module text not null references mw_modules(code) on delete cascade,
  action text not null check (action in ('view','add','edit','delete','import','export','print','approve')),
  allowed boolean not null default false,
  primary key (user_id, module, action));

create table if not exists mw_invites (
  id uuid primary key default gen_random_uuid(),
  email text not null unique, full_name text, role_id uuid references mw_roles(id) on delete set null,
  status text not null default 'pending' check (status in ('pending','accepted','revoked')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now());

create table if not exists mw_audit_log (
  id bigserial primary key,
  table_name text not null, record_id text, action text not null,
  before_data jsonb, after_data jsonb,
  actor uuid, actor_name text, actor_email text,
  ts timestamptz not null default now());

create table if not exists mw_app_settings (
  key text primary key, value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(), updated_by uuid);

-- --------------------------------------------------------------- core funcs
create or replace function mw_is_active_user() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from mw_profiles p where p.id = auth.uid() and p.status = 'active');
$$;

-- user override wins; otherwise the role decides. Owner always passes.
create or replace function mw_can(p_module text, p_action text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
      when p.is_owner then true
      when up.allowed is not null then up.allowed
      else coalesce(rp.allowed, false)
    end
    from mw_profiles p
    left join mw_user_permissions up
      on up.user_id = p.id and up.module = p_module and up.action = p_action
    left join mw_role_permissions rp
      on rp.role_id = p.role_id and rp.module = p_module and rp.action = p_action
    where p.id = auth.uid() and p.status = 'active'
  ), false);
$$;

create or replace function mw_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select p.is_owner from mw_profiles p where p.id = auth.uid()), false)
      or mw_can('users','edit') or mw_can('roles','edit');
$$;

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
  if tg_op = 'UPDATE' and tg_table_name = 'mw_profiles' then
    if (to_jsonb(new) - 'last_login' - 'updated_at') = (to_jsonb(old) - 'last_login' - 'updated_at') then
      return new;
    end if;
  end if;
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
  using (mw_is_admin()) with check (mw_is_admin());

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

-- ------------------------------------------------------------ new-user hook
-- ملاحظة: لا نضع مُشغّلًا على auth.users (قد يفشل حسب صلاحيات المشروع، ولا حاجة له).
-- في مشروع فلوسي يوجد مُشغّل على auth.users يُنشئ صفًا بحالة «موقوف» عند التسجيل،
-- فالتفعيل هنا يعمل على الصف الموجود: عبر mw_accept_invite() للبريد المدعو،
-- أو مرة واحدة عبر mw_claim_owner() لحساب موجود بالفعل، أو من شاشة إدارة المستخدمين.

-- --------------------------------------------------------- triggers & grants
do $$
declare t text;
  touchables text[] := array['mw_species','mw_animal_types','mw_categories','mw_groups','mw_share_systems','mw_invoice_types','mw_expense_types','mw_payment_methods','mw_suppliers','mw_partners','mw_keepers','mw_treasuries','mw_customers','mw_animals','mw_subscriptions','mw_invoices','mw_expenses','mw_transfers'];
  audited text[] := array['mw_species','mw_animal_types','mw_categories','mw_groups','mw_share_systems','mw_invoice_types','mw_expense_types','mw_payment_methods','mw_suppliers','mw_partners','mw_keepers','mw_treasuries','mw_customers','mw_animals','mw_subscriptions','mw_invoices','mw_expenses','mw_transfers','mw_profiles','mw_roles','mw_invites'];
begin
  foreach t in array touchables loop
    execute format('drop trigger if exists mw_trg_touch on %I', t);
    execute format('create trigger mw_trg_touch before update on %I for each row execute function mw_touch_updated_at()', t);
  end loop;
  foreach t in array audited loop
    execute format('drop trigger if exists mw_trg_audit on %I', t);
    execute format('create trigger mw_trg_audit after insert or update or delete on %I for each row execute function mw_audit_row()', t);
  end loop;
  foreach t in array array['mw_invoices','mw_expenses','mw_transfers'] loop
    execute format('drop trigger if exists mw_trg_guard on %I', t);
    execute format('create trigger mw_trg_guard before insert or update or delete on %I for each row execute function mw_guard_financial()', t);
  end loop;
  foreach t in array array['mw_invoices','mw_expenses','mw_transfers'] loop
    execute format('drop trigger if exists mw_trg_serial on %I', t);
    execute format('create trigger mw_trg_serial before insert on %I for each row execute function mw_set_serial()', t);
  end loop;
  foreach t in array array['mw_customers','mw_subscriptions','mw_animals'] loop
    execute format('drop trigger if exists mw_trg_code on %I', t);
    execute format('create trigger mw_trg_code before insert on %I for each row execute function mw_set_codes()', t);
  end loop;
end $$;

grant usage on schema public to authenticated, anon;
do $$
declare r record;
begin
  for r in select tablename from pg_tables where schemaname = 'public' and tablename like 'mw\_%' loop
    execute format('grant select, insert, update, delete on public.%I to authenticated', r.tablename);
  end loop;
  for r in select sequencename from pg_sequences where schemaname = 'public' and sequencename like 'mw\_%' loop
    execute format('grant usage, select on sequence public.%I to authenticated', r.sequencename);
  end loop;
end $$;

-- ------------------------------------------------------------------- seeds
insert into mw_modules(code, name, sort_order) values
  ('customers','العملاء',10),('subscriptions','الاشتراكات',20),('invoices','الصكوك والسداد',30),
  ('expenses','المصروفات',40),('treasuries','الخزائن',50),('animals','المواشي',60),
  ('groups','المجموعات',70),('suppliers','الموردين',80),('partners','الشركاء',90),
  ('refs','التصنيفات والبيانات الأساسية',100),('reports','التقارير',110),
  ('users','إدارة المستخدمين',120),('roles','الأدوار والصلاحيات',130),
  ('audit','سجل النشاط',140),('settings','الإعدادات',150)
on conflict (code) do update set name = excluded.name, sort_order = excluded.sort_order;

insert into mw_roles(name, description, is_system) values
  ('مدير النظام','وصول كامل لكل الصفحات والإعدادات والمستخدمين', true),
  ('مسؤول الحسابات','السداد والمشتريات والمصروفات والخزائن والتقارير المالية', true),
  ('مسؤول إدخال البيانات','تسجيل العملاء والصكوك والاشتراكات والمواشي', true),
  ('مستخدم مشاهدة','اطلاع فقط دون أي تعديل', true)
on conflict (name) do nothing;

-- full access for the system-admin role
insert into mw_role_permissions(role_id, module, action, allowed)
select r.id, m.code, a.action, true
from mw_roles r cross join mw_modules m cross join
  (values ('view'),('add'),('edit'),('delete'),('import'),('export'),('print'),('approve')) a(action)
where r.name = 'مدير النظام'
on conflict (role_id, module, action) do update set allowed = true;

-- accountant
insert into mw_role_permissions(role_id, module, action, allowed)
select r.id, v.module, v.action, true
from mw_roles r,
  (values ('invoices','view'),('invoices','add'),('invoices','edit'),('invoices','delete'),
          ('invoices','import'),('invoices','export'),('invoices','print'),
          ('expenses','view'),('expenses','add'),('expenses','edit'),('expenses','delete'),
          ('expenses','import'),('expenses','export'),('expenses','print'),
          ('treasuries','view'),('treasuries','add'),('treasuries','edit'),('treasuries','export'),('treasuries','print'),
          ('customers','view'),('customers','print'),('subscriptions','view'),('subscriptions','print'),
          ('suppliers','view'),('suppliers','add'),('suppliers','edit'),
          ('partners','view'),('animals','view'),('groups','view'),('refs','view'),
          ('reports','view'),('reports','export'),('reports','print')
  ) v(module, action)
where r.name = 'مسؤول الحسابات'
on conflict (role_id, module, action) do nothing;

-- data entry
insert into mw_role_permissions(role_id, module, action, allowed)
select r.id, v.module, v.action, true
from mw_roles r,
  (values ('customers','view'),('customers','add'),('customers','edit'),('customers','print'),
          ('subscriptions','view'),('subscriptions','add'),('subscriptions','edit'),('subscriptions','print'),
          ('invoices','view'),('invoices','add'),('invoices','print'),
          ('animals','view'),('animals','add'),('animals','edit'),('animals','import'),
          ('groups','view'),('suppliers','view'),('partners','view'),('refs','view'),
          ('treasuries','view'),('reports','view')
  ) v(module, action)
where r.name = 'مسؤول إدخال البيانات'
on conflict (role_id, module, action) do nothing;

-- viewer
insert into mw_role_permissions(role_id, module, action, allowed)
select r.id, m.code, a.action, true
from mw_roles r cross join mw_modules m cross join (values ('view'),('print')) a(action)
where r.name = 'مستخدم مشاهدة' and m.code in
  ('customers','subscriptions','invoices','expenses','treasuries','animals','groups','suppliers','partners','refs','reports')
on conflict (role_id, module, action) do nothing;

insert into mw_species(name, sort_order) values ('عجول',10),('خرفان',20),('جديان',30),('جمال',40)
on conflict (name) do nothing;

insert into mw_animal_types(species_id, name, sort_order)
select s.id, v.t, v.o from mw_species s join (values
  ('عجول','بلدي',10),('عجول','برقي',20),('عجول','خليط',30),
  ('خرفان','بلدي',10),('خرفان','برقي',20),('خرفان','صعيدي',30),
  ('جديان','بلدي',10),('جديان','شامي',20),
  ('جمال','بلدي',10),('جمال','سوداني',20)) v(sp, t, o) on v.sp = s.name
on conflict (species_id, name) do nothing;

insert into mw_share_systems(name, parts) values
  ('النصف',2),('الربع',4),('السدس',6),('السبع',7),('الثمن',8)
on conflict (name) do nothing;

insert into mw_invoice_types(name, kind) values
  ('سداد اشتراك','payment'),('استلام نقدية','receipt'),('دفعة مقدمة','payment'),('مرتجع','other')
on conflict (name) do nothing;

insert into mw_expense_types(name) values ('أعلاف'),('أدوية'),('عمالة'),('نقل'),('كهرباء ومياه'),('صيانة'),('مصاريف إدارية'),('أخرى')
on conflict (name) do nothing;

insert into mw_payment_methods(name) values ('نقدي'),('تحويل بنكي'),('محفظة إلكترونية'),('شيك')
on conflict (name) do nothing;

insert into mw_app_settings(key, value) values
  ('org', '{"name":"نظام إدارة المواشي والاشتراكات","phone":"","currency":"ج.م"}'::jsonb),
  ('whatsapp', '{"template":"السلام عليكم {الاسم}،\nإجمالي اشتراكك: {الإجمالي} {العملة}\nالمسدد: {المسدد} {العملة}\nالمتبقي: {المتبقي} {العملة}\nشكرًا لتعاملكم معنا."}'::jsonb)
on conflict (key) do nothing;



-- وقت آخر دخول (دالة آمنة لا تفتح أي تعديل آخر)
create or replace function mw_touch_login() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return; end if;
  update mw_profiles set last_login = now() where id = auth.uid();
end $$;
grant execute on function mw_touch_login() to authenticated;

-- ------------------------------------------------------- دعوة/تفعيل الحسابات
-- يستدعيها التطبيق بعد تسجيل الدخول: تُفعّل حساب مستخدم مسجّل في المشروع
-- (مثل مستخدم فلوسي) فقط إذا كان بريده مدعوًا من مدير النظام.
create or replace function mw_accept_invite() returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_email text;
  v_inv mw_invites;
  v_prof mw_profiles;
begin
  if v_uid is null then return false; end if;
  v_email := lower(coalesce(auth.jwt() ->> 'email',''));

  select * into v_prof from mw_profiles where id = v_uid;
  if v_prof.id is not null and v_prof.status = 'active' then return true; end if;

  if v_email = '' then return false; end if;
  select * into v_inv from mw_invites
    where lower(email) = v_email and status = 'pending' limit 1;
  if v_inv.id is null then return false; end if;

  if v_prof.id is null then
    insert into mw_profiles(id, full_name, email, role_id, status)
    values (v_uid,
            coalesce(nullif(v_inv.full_name,''), split_part(v_email,'@',1)),
            v_email, v_inv.role_id, 'active')
    on conflict (id) do update
      set status = 'active', role_id = coalesce(excluded.role_id, mw_profiles.role_id);
  else
    update mw_profiles
       set status = 'active',
           role_id = coalesce(v_inv.role_id, role_id),
           full_name = coalesce(nullif(full_name,''), nullif(v_inv.full_name,''), split_part(v_email,'@',1))
     where id = v_uid;
  end if;

  update mw_invites set status = 'accepted' where id = v_inv.id;
  return true;
end $$;
grant execute on function mw_accept_invite() to authenticated;

-- تُشغَّل مرة واحدة من SQL Editor فقط (غير متاحة للتطبيق) لتعيين مدير النظام
-- على حساب موجود بالفعل في المشروع:  select mw_claim_owner('email@example.com');
create or replace function mw_claim_owner(p_email text) returns text
language plpgsql security definer set search_path = public as $$
declare v_uid uuid; v_role uuid; v_name text;
begin
  select id, coalesce(raw_user_meta_data->>'full_name', split_part(email,'@',1))
    into v_uid, v_name from auth.users where lower(email) = lower(p_email) limit 1;
  if v_uid is null then return 'لا يوجد مستخدم بهذا البريد في المشروع'; end if;
  select id into v_role from mw_roles where name = 'مدير النظام' limit 1;
  insert into mw_profiles(id, full_name, email, role_id, is_owner, status)
  values (v_uid, v_name, lower(p_email), v_role, true, 'active')
  on conflict (id) do update set is_owner = true, status = 'active', role_id = excluded.role_id;
  return 'تم تعيين ' || p_email || ' مديرًا للنظام في تطبيق المواشي';
end $$;
revoke all on function mw_claim_owner(text) from public;
revoke all on function mw_claim_owner(text) from anon, authenticated;

-- ============================================================================
-- خطوات التشغيل (مرة واحدة):
-- 1) افتح مشروع فلوسي في Supabase ← SQL Editor ← New query.
-- 2) الصق هذا الملف كاملًا واضغط Run (آمن للتشغيل أكثر من مرة).
-- 3) فعّل حسابك مديرًا للنظام: استبدل البريد في السطر التالي ونفّذه:
--      select mw_claim_owner('your-email@example.com');
--    أو أنشئ مستخدمًا جديدًا من Authentication ← Users فيصبح هو المدير تلقائيًا.
-- 4) أي مستخدم آخر: أضفه من صفحة «إدارة المستخدمين» بالبريد والدور، ثم يسجّل
--    الدخول بنفس البريد (أو يفتح الموقع إن كان له حساب فلوسي) ويُفعَّل تلقائيًا.
-- ملاحظة: تسجيل الدخول مشترك مع فلوسي (نفس مشروع Supabase)، لكن بيانات كل
-- تطبيق معزولة تمامًا: مستخدم فلوسي لا يرى شيئًا هنا حتى تدعوه.
-- ============================================================================
