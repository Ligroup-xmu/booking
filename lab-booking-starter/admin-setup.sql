-- 老师在 Authentication → Users 创建已确认的账户后，填写实际邮箱及姓名，再运行。
do $$
declare
  admin_email text := 'teacher@example.com';
  admin_name text := '老师姓名';
  account_id uuid;
begin
  select id into strict account_id from auth.users where lower(email) = lower(admin_email);
  insert into public.profiles (id, role, full_name)
  values (account_id, 'admin', admin_name)
  on conflict (id) do update set role = 'admin', full_name = excluded.full_name;
end;
$$;
