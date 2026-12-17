-- تحديث قاعدة بيانات النظام المركزي لوكالات التأمين والمعاش
-- نفّذ هذا الملف مرة واحدة في Supabase > SQL Editor > New query ثم Run.

alter table public.agencies
  add column if not exists agency_private_number text,
  add column if not exists agency_public_number text,
  add column if not exists agent_national_id text;

-- ترحيل الرقم القديم إلى حقل الرقم الخاص للمحافظة على السجلات السابقة.
update public.agencies
set agency_private_number = agency_number
where (agency_private_number is null or btrim(agency_private_number) = '')
  and agency_number is not null;

create index if not exists agencies_private_number_idx
  on public.agencies (agency_private_number);
create index if not exists agencies_public_number_idx
  on public.agencies (agency_public_number);
create index if not exists agencies_agent_national_id_idx
  on public.agencies (agent_national_id);

-- تاريخ الانتهاء = ثلاثة أشهر تقويمية من تاريخ الإصدار، وليس 90 يوماً.
create or replace function public.set_agency_expiry_three_months()
returns trigger
language plpgsql
as $$
begin
  if new.issue_date is not null then
    new.expiry_date := (new.issue_date + interval '3 months')::date;
    if new.status not in ('ملغاة', 'موقوفة') then
      if new.expiry_date < current_date then
        new.status := 'منتهية';
      else
        new.status := 'فعالة';
      end if;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_agency_expiry_three_months on public.agencies;
create trigger trg_agency_expiry_three_months
before insert or update of issue_date, status on public.agencies
for each row execute function public.set_agency_expiry_three_months();

-- تصحيح تواريخ الانتهاء للسجلات القديمة التي لديها تاريخ إصدار.
update public.agencies
set expiry_date = (issue_date + interval '3 months')::date,
    status = case
      when status in ('ملغاة', 'موقوفة') then status
      when (issue_date + interval '3 months')::date < current_date then 'منتهية'
      else 'فعالة'
    end
where issue_date is not null;

-- صلاحيات الجداول للمستخدمين المسجلين فقط (تبقى سياسات RLS هي طبقة التحكم الأساسية).
grant usage on schema public to authenticated;
grant select, insert, update on table public.agencies to authenticated;
grant select, insert on table public.agency_files to authenticated;