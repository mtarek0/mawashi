-- ============================================================================
-- MAWASHI — تصحيح صلاحيات الملفات الشخصية (٤)
-- 1) لا يستطيع أي مستخدم تعديل ملفه الشخصي بنفسه (كان يمكنه تغيير دوره أو
--    جعل نفسه مديرًا). التعديل الآن لمدير النظام فقط.
-- 2) تسجيل وقت آخر دخول يتم عبر دالة آمنة لا تفتح أي تعديل آخر.
-- 3) سجل النشاط لا يُسجّل تحديث «آخر دخول» وحده حتى لا يمتلئ بضجيج.
-- آمن للتشغيل أكثر من مرة.
-- ============================================================================

drop policy if exists mw_p_prof_upd on mw_profiles;
create policy mw_p_prof_upd on mw_profiles for update to authenticated
  using (mw_is_admin()) with check (mw_is_admin());

create or replace function mw_touch_login() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return; end if;
  update mw_profiles set last_login = now() where id = auth.uid();
end $$;
grant execute on function mw_touch_login() to authenticated;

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

select 'تم تصحيح صلاحيات الملفات الشخصية' as النتيجة;
