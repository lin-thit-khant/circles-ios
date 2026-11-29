-- 1. create_circle can set the host's display name, so a host made from SQL
--    doesn't show up as "Member".
drop function admin.create_circle(text, uuid, text);

create function admin.create_circle(
  p_name text, p_host_id uuid default null, p_host_project text default null, p_host_name text default null)
returns text
language plpgsql set search_path = '' as $$
declare
  v_code text := upper(substr(md5(gen_random_uuid()::text), 1, 8));
  v_circle uuid;
begin
  insert into public.circles (name, invite_code, host_id)
  values (p_name, v_code, p_host_id) returning id into v_circle;
  if p_host_id is not null then
    insert into public.circle_members (user_id, circle_id) values (p_host_id, v_circle);
    insert into public.projects (owner_id, circle_id, name)
    values (p_host_id, v_circle, coalesce(p_host_project, 'My app'));
    if nullif(btrim(p_host_name), '') is not null then
      update public.profiles set display_name = btrim(p_host_name) where id = p_host_id;
    end if;
  end if;
  return v_code;
end $$;

revoke execute on function admin.create_circle(text, uuid, text, text) from public, anon, authenticated;

-- 2. How many replies your own update has, including ones hidden from you
--    (reported or from someone blocked). Lets the app tell "no replies yet"
--    from "replies you can't see". Counts only; never the content.
create function public.my_reply_count(p_update_id uuid) returns int
language sql stable security definer set search_path = '' as $$
  select count(*)::int
  from public.replies r
  join public.updates u on u.id = r.update_id
  where r.update_id = p_update_id and u.author_id = auth.uid()
$$;

revoke execute on function public.my_reply_count(uuid) from public, anon;
grant execute on function public.my_reply_count(uuid) to authenticated;
