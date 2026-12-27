-- ============================================================================
-- MAWASHI — تصحيح دالة تفعيل الدعوات (٣ من ٣)
-- السبب: عند تسجيل مستخدم جديد يُنشأ له صف في mw_profiles بحالة «موقوف»
-- تلقائيًا، فكانت الدعوة لا تُفعّله لأن الدالة كانت تخرج بمجرد وجود الصف.
-- الآن: تُفعّل الدعوة الحسابَ الموجود (بالبريد المدعو) وتضبط دوره.
-- آمن للتشغيل أكثر من مرة.
-- ============================================================================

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

select 'تم تصحيح دالة تفعيل الدعوات' as النتيجة;
