-- Host tools for the test. Run these from the Supabase SQL editor (as postgres).
-- Clients can't call them: execute is revoked from anon and authenticated.

create schema if not exists admin;
revoke all on schema admin from public, anon, authenticated;

-- Creates a Circle and returns its invite code. Pass the host's user id to
-- make them a member with a project too.
create function admin.create_circle(p_name text, p_host_id uuid default null, p_host_project text default null)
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
  end if;
  return v_code;
end $$;

-- This week's updates with fewer than 2 reviewers who haven't missed the
-- 48 hours. "overdue" counts assignments past due and still open.
create view admin.updates_needing_reviewers as
select u.id as update_id, p.display_name as author, u.circle_id, u.week_start, u.created_at,
  count(ra.id) filter (where ra.completed_at is not null or ra.due_at > now()) as active_reviewers,
  count(ra.id) filter (where ra.completed_at is null and ra.due_at <= now()) as overdue,
  count(ra.id) filter (where ra.completed_at is not null) as replies
from public.updates u
join public.profiles p on p.id = u.author_id
left join public.review_assignments ra on ra.update_id = u.id
where u.week_start = public.current_week_start() and u.status = 'visible'
group by u.id, p.display_name
having count(ra.id) filter (where ra.completed_at is not null or ra.due_at > now()) < 2
order by u.created_at;

-- Adds a reviewer to an update, with a fresh 48 hours.
create function admin.assign_reviewer(p_update_id uuid, p_reviewer_id uuid) returns uuid
language plpgsql set search_path = '' as $$
declare v_id uuid;
begin
  if exists (select 1 from public.updates u where u.id = p_update_id and u.author_id = p_reviewer_id) then
    raise exception 'cannot review your own update';
  end if;
  if not exists (
    select 1 from public.updates u join public.circle_members m on m.circle_id = u.circle_id
    where u.id = p_update_id and m.user_id = p_reviewer_id) then
    raise exception 'reviewer is not in this circle';
  end if;
  insert into public.review_assignments (update_id, reviewer_id)
  values (p_update_id, p_reviewer_id) returning id into v_id;
  return v_id;
end $$;

-- Moves an open, missed assignment to someone else. The old one is deleted,
-- so it no longer locks the original reviewer's own replies.
create function admin.reassign_review(p_assignment_id uuid, p_new_reviewer_id uuid) returns uuid
language plpgsql set search_path = '' as $$
declare v_update uuid;
begin
  delete from public.review_assignments
  where id = p_assignment_id and completed_at is null
  returning update_id into v_update;
  if v_update is null then raise exception 'assignment not found or already done'; end if;
  return admin.assign_reviewer(v_update, p_new_reviewer_id);
end $$;

-- Moderation: open reports, and the host's decision on held content.
create view admin.open_reports as
select r.id as report_id, r.created_at, rp.display_name as reporter, r.reason,
  r.update_id, r.reply_id, coalesce(u.shipped, re.body) as content
from public.reports r
join public.profiles rp on rp.id = r.reporter_id
left join public.updates u on u.id = r.update_id
left join public.replies re on re.id = r.reply_id
where r.resolved_at is null
order by r.created_at;

create function admin.resolve_report(p_report_id uuid, p_decision public.moderation_status) returns void
language plpgsql set search_path = '' as $$
declare v_report public.reports;
begin
  if p_decision = 'held' then raise exception 'decide visible or removed'; end if;
  update public.reports set resolved_at = now() where id = p_report_id and resolved_at is null
  returning * into v_report;
  if not found then raise exception 'report not found or already resolved'; end if;
  update public.updates set status = p_decision where id = v_report.update_id;
  update public.replies set status = p_decision where id = v_report.reply_id;
end $$;

revoke execute on all functions in schema admin from public, anon, authenticated;
