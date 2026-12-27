-- MAWASHI — فحص سريع لقاعدة البيانات. نفّذه في SQL Editor وابعت النتيجة.
with checks as (
  select 1 as ord, 'المستخدمون (mw_profiles)' as item, count(*)::text as value from mw_profiles
  union all select 2, 'منهم مدير النظام', count(*)::text from mw_profiles where is_owner
  union all select 3, 'منهم نشط', count(*)::text from mw_profiles where status = 'active'
  union all select 4, 'بريد المدير', coalesce(string_agg(email, ', '), '—') from mw_profiles where is_owner
  union all select 5, 'الأدوار', count(*)::text from mw_roles
  union all select 6, 'الوحدات (لازم 15)', count(*)::text from mw_modules
  union all select 7, 'أصناف المواشي', count(*)::text from mw_species
  union all select 8, 'أنواع المواشي', count(*)::text from mw_animal_types
  union all select 9, 'التصنيفات', count(*)::text from mw_categories
  union all select 10, 'أنظمة النصيب', count(*)::text from mw_share_systems
  union all select 11, 'أنواع الفواتير', count(*)::text from mw_invoice_types
  union all select 12, 'أنواع المصروفات', count(*)::text from mw_expense_types
  union all select 13, 'طرق الدفع', count(*)::text from mw_payment_methods
  union all select 14, 'الموردون', count(*)::text from mw_suppliers
  union all select 15, 'الشركاء', count(*)::text from mw_partners
  union all select 16, 'مسؤولو الخزائن', count(*)::text from mw_keepers
  union all select 17, 'الخزائن', count(*)::text from mw_treasuries
  union all select 18, 'المجموعات', count(*)::text from mw_groups
  union all select 19, 'العملاء', count(*)::text from mw_customers
  union all select 20, 'جداول mw_ عليها RLS', count(*)::text from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relkind = 'r' and c.relname like 'mw\_%' and c.relrowsecurity
  union all select 21, 'عدد السياسات (policies)', count(*)::text from pg_policies where tablename like 'mw\_%'
  union all select 22, 'مُشغّل سجل النشاط (جداول)', count(distinct tgrelid)::text from pg_trigger where tgname = 'mw_trg_audit'
  union all select 23, 'مُشغّل حماية السجلات المعتمدة', count(*)::text from pg_trigger where tgname = 'mw_trg_guard'
  union all select 24, 'مُشغّلات الترقيم', count(*)::text from pg_trigger where tgname = 'mw_trg_serial'
  union all select 25, 'دوال الدعوات موجودة', (
      select count(*)::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname in ('mw_accept_invite','mw_claim_owner'))
  union all select 26, 'سجلات سجل النشاط', count(*)::text from mw_audit_log
)
select item as "البند", value as "القيمة" from checks order by ord;
