-- ============================================================================
-- MAWASHI — سجل كلمات المرور (للمالك فقط)
-- Supabase يخزّن كلمة المرور مشفّرة ولا يمكن قراءتها، فهذا جدول منفصل يحتفظ
-- بالكلمة التي يضعها المالك، ليتمكن من عرضها ونسخها وتغييرها.
-- القراءة والكتابة لمالك النظام فقط (is_owner)، وليس لأي مدير آخر.
-- لا يوجد أي مُشغّل سجل نشاط على هذا الجدول: القيم لا تُسجَّل أبدًا.
-- آمن للتشغيل أكثر من مرة.
-- ============================================================================

create table if not exists mw_credentials (
  user_id uuid primary key references auth.users(id) on delete cascade,
  password text not null,
  updated_at timestamptz not null default now(),
  updated_by uuid
);

alter table mw_credentials enable row level security;

drop policy if exists mw_p_cred_owner on mw_credentials;
create policy mw_p_cred_owner on mw_credentials for all to authenticated
  using (coalesce((select p.is_owner from mw_profiles p where p.id = auth.uid()), false))
  with check (coalesce((select p.is_owner from mw_profiles p where p.id = auth.uid()), false));

grant select, insert, update, delete on mw_credentials to authenticated;

select 'تم تجهيز سجل كلمات المرور (للمالك فقط)' as النتيجة;
