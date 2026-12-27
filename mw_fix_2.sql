-- ============================================================================
-- MAWASHI — ملف إكمال (٢ من ٢) — المُشغّلات والصلاحيات والبيانات الأساسية ودوال الدعوات
-- نفّذ الملف (١ من ٢) أولًا. آمن للتشغيل أكثر من مرة.
-- ============================================================================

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

grant usage on schema public to anon, authenticated;
do $$
declare r record;
begin
  for r in select tablename from pg_tables where schemaname = 'public' and tablename like 'mw\_%' loop
    execute format('grant select on public.%I to anon', r.tablename);
    execute format('grant select, insert, update, delete on public.%I to authenticated', r.tablename);
  end loop;
  for r in select sequencename from pg_sequences where schemaname = 'public' and sequencename like 'mw\_%' loop
    execute format('grant usage, select on sequence public.%I to anon, authenticated', r.sequencename);
  end loop;
  for r in select viewname from pg_views where schemaname = 'public' and viewname like 'mw\_%' loop
    execute format('revoke all on public.%I from anon, authenticated', r.viewname);
  end loop;
end $$;
grant execute on function mw_is_active_user() to anon, authenticated;
grant execute on function mw_can(text, text) to anon, authenticated;
grant execute on function mw_is_admin() to anon, authenticated;
grant execute on function mw_next_code(text, text) to authenticated;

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


-- ------------------------------------------------------- دعوة/تفعيل الحسابات
-- يستدعيها التطبيق بعد تسجيل الدخول: تُفعّل حساب مستخدم مسجّل في المشروع
-- (مثل مستخدم فلوسي) فقط إذا كان بريده مدعوًا من مدير النظام.
create or replace function mw_accept_invite() returns boolean
language plpgsql security definer set search_path = public as $$
declare v_inv mw_invites; v_email text; v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  if exists (select 1 from mw_profiles where id = v_uid) then return true; end if;
  v_email := lower(coalesce(auth.jwt() ->> 'email',''));
  if v_email = '' then return false; end if;
  select * into v_inv from mw_invites
    where lower(email) = v_email and status = 'pending' limit 1;
  if v_inv.id is null then return false; end if;
  insert into mw_profiles(id, full_name, email, role_id, status)
  values (v_uid, coalesce(nullif(v_inv.full_name,''), split_part(v_email,'@',1)), v_email, v_inv.role_id, 'active')
  on conflict (id) do nothing;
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
