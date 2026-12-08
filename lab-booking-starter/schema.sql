-- 只在新项目中运行一次。建表和权限设置在同一事务中完成。
begin;

create schema lab_private;
create extension if not exists btree_gist with schema extensions;
set local search_path = public, extensions, pg_catalog;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'student' check (role in ('student', 'admin')),
  student_number text unique,
  full_name text not null check (char_length(btrim(full_name)) between 1 and 80),
  group_name text,
  supervisor text,
  co_supervisor text check (char_length(co_supervisor) <= 80),
  position text check (position in ('博士', '硕士', '博后', '科研助理', '本科生')),
  phone text,
  check (role = 'admin' or (
    student_number is not null and char_length(btrim(student_number)) between 1 and 40
    and group_name is not null and char_length(btrim(group_name)) between 1 and 80
    and supervisor is not null and char_length(btrim(supervisor)) between 1 and 80
    and phone is not null and char_length(btrim(phone)) between 1 and 40
  ))
);

create table public.instruments (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 100),
  model text not null check (char_length(btrim(model)) between 1 and 100),
  location text not null check (char_length(btrim(location)) between 1 and 120),
  group_name text check (char_length(group_name) <= 80),
  manager text not null check (char_length(btrim(manager)) between 1 and 80),
  phone text not null check (char_length(btrim(phone)) between 1 and 40),
  notes text check (char_length(notes) <= 1500),
  status text not null check (status in ('available', 'maintenance', 'unavailable')),
  archived_at timestamptz
);

create table public.instrument_permissions (
  student_id uuid references public.profiles(id) on delete cascade,
  instrument_id uuid references public.instruments(id) on delete cascade,
  primary key (student_id, instrument_id)
);

create table public.bookings (
  id uuid primary key default gen_random_uuid(),
  student_id uuid references public.profiles(id) on delete set null,
  instrument_id uuid not null references public.instruments(id),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  cancelled_at timestamptz,
  check (starts_at < ends_at),
  exclude using gist (
    instrument_id with =,
    tstzrange(starts_at, ends_at, '[)') with &&
  ) where (cancelled_at is null)
);
create index bookings_student_id_idx on public.bookings(student_id);
create index bookings_instrument_time_idx on public.bookings(instrument_id, starts_at);

alter table public.profiles enable row level security;
alter table public.instruments enable row level security;
alter table public.instrument_permissions enable row level security;
alter table public.bookings enable row level security;

revoke all on public.profiles, public.instruments, public.instrument_permissions, public.bookings
  from public, anon, authenticated;
grant select on public.profiles, public.instruments, public.instrument_permissions, public.bookings
  to authenticated;

create function lab_private.signup_profile()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  details jsonb := new.raw_user_meta_data;
begin
  -- 控制台新建老师账号时可以没有学生资料。
  if details ? 'student_number' then
    insert into public.profiles (id, student_number, full_name, group_name, supervisor, co_supervisor, position, phone)
    values (new.id, upper(btrim(details->>'student_number')), btrim(details->>'full_name'),
      btrim(details->>'group_name'), btrim(details->>'supervisor'), nullif(btrim(details->>'co_supervisor'), ''),
      nullif(details->>'position', ''), btrim(details->>'phone'));
  end if;
  return new;
end;
$$;

revoke all on function lab_private.signup_profile() from public, anon, authenticated;
create trigger lab_signup_profile after insert on auth.users
  for each row execute function lab_private.signup_profile();

create function lab_private.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$;

create function lab_private.is_member()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where id = auth.uid());
$$;

revoke all on function lab_private.is_admin(), lab_private.is_member() from public, anon, authenticated;
grant usage on schema lab_private to authenticated;
grant execute on function lab_private.is_admin(), lab_private.is_member() to authenticated;

create policy profiles_read on public.profiles for select to authenticated
  using (id = (select auth.uid()) or (select lab_private.is_admin()));
create policy instruments_read on public.instruments for select to authenticated
  using ((select lab_private.is_admin()) or ((select lab_private.is_member()) and (archived_at is null
    or exists (select 1 from public.bookings b where b.instrument_id = instruments.id and b.student_id = (select auth.uid())))));
create policy permissions_read on public.instrument_permissions for select to authenticated
  using ((select lab_private.is_admin()) or (student_id = (select auth.uid()) and (select lab_private.is_member())));
create policy bookings_read on public.bookings for select to authenticated
  using ((select lab_private.is_admin()) or (student_id = (select auth.uid()) and (select lab_private.is_member())));

-- 显示与输入使用同一个实验室时区。如需改时区，请在第一次预约前修改。
create function public.lab_timezone()
returns text language sql immutable set search_path = '' as $$
  select 'Asia/Shanghai'::text;
$$;

-- 已登录成员可查看占用时段，返回值不含预约人资料。
create function public.lab_busy_times(p_instrument uuid, p_day date)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select b.starts_at, b.ends_at
  from public.bookings b
  join public.instruments i on i.id = b.instrument_id and i.archived_at is null
  where lab_private.is_member() and b.cancelled_at is null and b.instrument_id = p_instrument
    and b.ends_at > (p_day::timestamp at time zone public.lab_timezone())
    and b.starts_at < ((p_day + 1)::timestamp at time zone public.lab_timezone())
  order by b.starts_at;
$$;

-- 写操作共用一把事务锁，避免预约与撤权、删除或下架同时发生。
create function public.lab_save_booking(
  p_booking uuid, p_instrument uuid, p_start timestamp, p_end timestamp
)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  owner_id uuid := actor;
  previous public.bookings;
  administrator boolean;
  start_time timestamptz := p_start at time zone public.lab_timezone();
  end_time timestamptz := p_end at time zone public.lab_timezone();
  saved_id uuid;
begin
  perform pg_catalog.pg_advisory_xact_lock(22015, 1);
  if not lab_private.is_member() then raise exception '请使用有效账号登录。'; end if;
  administrator := lab_private.is_admin();

  if p_booking is not null then
    select * into previous from public.bookings where id = p_booking;
    if not found or previous.cancelled_at is not null or
       (not administrator and (previous.student_id is distinct from actor or previous.starts_at <= clock_timestamp())) then
      raise exception '这条预约无法修改。';
    end if;
    owner_id := previous.student_id;
  elsif administrator then
    raise exception '请使用学生账号提交新预约。';
  end if;

  if start_time is null or end_time is null or not isfinite(start_time) or not isfinite(end_time)
    or start_time <= clock_timestamp() or end_time <= start_time then
    raise exception '请选择未来的开始时间，结束时间须晚于开始时间。';
  end if;
  if not exists (select 1 from public.instruments where id = p_instrument and archived_at is null and status = 'available') then
    raise exception '该仪器当前不可预约。';
  end if;
  if not exists (select 1 from public.instrument_permissions where student_id = owner_id and instrument_id = p_instrument) then
    raise exception '该学生尚未获得这台仪器的预约权限。';
  end if;

  if p_booking is null then
    insert into public.bookings (student_id, instrument_id, starts_at, ends_at)
    values (owner_id, p_instrument, start_time, end_time) returning id into saved_id;
  else
    update public.bookings set instrument_id = p_instrument, starts_at = start_time, ends_at = end_time
    where id = p_booking returning id into saved_id;
  end if;
  return saved_id;
exception
  when exclusion_violation then
    raise exception '这个时段已被占用，请换一个时间。';
end;
$$;

create function public.lab_cancel_booking(p_booking uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(22015, 1);
  if not lab_private.is_member() then raise exception '请使用有效账号登录。'; end if;
  update public.bookings set cancelled_at = clock_timestamp()
  where id = p_booking and cancelled_at is null
    and (lab_private.is_admin() or (student_id = auth.uid() and starts_at > clock_timestamp()));
  if not found then raise exception '这条预约无法取消。'; end if;
end;
$$;

create function public.lab_save_instrument(p_instrument uuid, p_fields jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare saved_id uuid;
begin
  perform pg_catalog.pg_advisory_xact_lock(22015, 1);
  if not lab_private.is_admin() then raise exception '此操作需要管理员权限。'; end if;
  if p_instrument is null then
    insert into public.instruments (name, model, location, group_name, manager, phone, notes, status)
    values (btrim(p_fields->>'name'), btrim(p_fields->>'model'), btrim(p_fields->>'location'),
      nullif(btrim(p_fields->>'group_name'), ''), btrim(p_fields->>'manager'), btrim(p_fields->>'phone'),
      nullif(btrim(p_fields->>'notes'), ''), p_fields->>'status')
    returning id into saved_id;
  else
    update public.instruments
    set name = btrim(p_fields->>'name'), model = btrim(p_fields->>'model'),
      location = btrim(p_fields->>'location'), group_name = nullif(btrim(p_fields->>'group_name'), ''),
      manager = btrim(p_fields->>'manager'), phone = btrim(p_fields->>'phone'),
      notes = nullif(btrim(p_fields->>'notes'), ''), status = p_fields->>'status'
    where id = p_instrument and archived_at is null returning id into saved_id;
    if not found then raise exception '找不到可编辑的仪器。'; end if;
  end if;
  return saved_id;
end;
$$;

create function public.lab_archive_instrument(p_instrument uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare changed_at timestamptz;
begin
  perform pg_catalog.pg_advisory_xact_lock(22015, 1);
  if not lab_private.is_admin() then raise exception '此操作需要管理员权限。'; end if;
  changed_at := clock_timestamp();
  update public.instruments set archived_at = changed_at, status = 'unavailable'
  where id = p_instrument and archived_at is null;
  if not found then raise exception '找不到可删除的仪器。'; end if;
  delete from public.instrument_permissions where instrument_id = p_instrument;
  update public.bookings set cancelled_at = changed_at
  where instrument_id = p_instrument and cancelled_at is null and starts_at > changed_at;
end;
$$;

create function public.lab_set_permission(p_student uuid, p_instrument uuid, p_allow boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(22015, 1);
  if not lab_private.is_admin() then raise exception '此操作需要管理员权限。'; end if;
  if not exists (select 1 from public.profiles where id = p_student and role = 'student')
    or not exists (select 1 from public.instruments where id = p_instrument and archived_at is null) then
    raise exception '找不到该学生或仪器。';
  end if;
  if p_allow then
    if not exists (select 1 from auth.users where id = p_student and email_confirmed_at is not null) then
      raise exception '请让学生先完成邮箱确认。';
    end if;
    insert into public.instrument_permissions values (p_student, p_instrument) on conflict do nothing;
  else
    delete from public.instrument_permissions where student_id = p_student and instrument_id = p_instrument;
  end if;
end;
$$;

create function public.lab_delete_student(p_student uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare changed_at timestamptz;
begin
  perform pg_catalog.pg_advisory_xact_lock(22015, 1);
  if not lab_private.is_admin() then raise exception '此操作需要管理员权限。'; end if;
  perform 1 from public.profiles where id = p_student and role = 'student' for update;
  if not found then raise exception '找不到该学生账号。'; end if;
  changed_at := clock_timestamp();
  update public.bookings set cancelled_at = changed_at
  where student_id = p_student and cancelled_at is null and starts_at > changed_at;
  delete from auth.users where id = p_student;
end;
$$;

revoke all on function public.lab_timezone(), public.lab_busy_times(uuid, date),
  public.lab_save_booking(uuid, uuid, timestamp, timestamp), public.lab_cancel_booking(uuid),
  public.lab_save_instrument(uuid, jsonb), public.lab_archive_instrument(uuid),
  public.lab_set_permission(uuid, uuid, boolean), public.lab_delete_student(uuid)
  from public, anon, authenticated;
grant execute on function public.lab_timezone(), public.lab_busy_times(uuid, date),
  public.lab_save_booking(uuid, uuid, timestamp, timestamp), public.lab_cancel_booking(uuid),
  public.lab_save_instrument(uuid, jsonb), public.lab_archive_instrument(uuid),
  public.lab_set_permission(uuid, uuid, boolean), public.lab_delete_student(uuid)
  to authenticated;
commit;
