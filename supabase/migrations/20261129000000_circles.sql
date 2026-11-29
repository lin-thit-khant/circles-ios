-- Shipweek: circles, weekly updates, give-2-get-2 reviews, reply lock, moderation.
-- Clients only SELECT through RLS. Every write goes through a function below,
-- so the rules (one update a week, assignments, 20-char replies, the reply
-- lock) live in the database, not the app.

-- ---------------------------------------------------------------- tables

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 50),
  created_at timestamptz not null default now()
);

create table public.circles (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 60),
  invite_code text not null unique,
  max_members int not null default 10 check (max_members between 2 and 50),
  host_id uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);

-- user_id is the primary key: one Circle per person.
create table public.circle_members (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  circle_id uuid not null references public.circles (id) on delete cascade,
  joined_at timestamptz not null default now()
);
create index on public.circle_members (circle_id);

-- owner_id is unique: one project per member.
create table public.projects (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references public.profiles (id) on delete cascade,
  circle_id uuid not null references public.circles (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 80),
  platforms text[] not null default '{}'
    check (platforms <@ array['ios', 'android', 'flutter', 'react-native']),
  created_at timestamptz not null default now()
);

create type public.moderation_status as enum ('visible', 'held', 'removed');

create table public.updates (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles (id) on delete cascade,
  project_id uuid not null references public.projects (id) on delete cascade,
  circle_id uuid not null references public.circles (id) on delete cascade,
  week_start date not null, -- Monday, UTC
  shipped text not null check (char_length(btrim(shipped)) between 1 and 2000),
  next text check (char_length(next) <= 2000),
  ask text not null check (char_length(btrim(ask)) between 1 and 500),
  link text check (
    link ~ '^https://(testflight\.apple\.com|apps\.apple\.com|play\.google\.com)/'
    and char_length(link) <= 500
  ),
  status public.moderation_status not null default 'visible',
  created_at timestamptz not null default now(),
  unique (author_id, week_start) -- one update per member per week
);
create index on public.updates (circle_id, week_start);
create index on public.updates (project_id, week_start desc);

create table public.review_assignments (
  id uuid primary key default gen_random_uuid(),
  update_id uuid not null references public.updates (id) on delete cascade,
  reviewer_id uuid not null references public.profiles (id) on delete cascade,
  assigned_at timestamptz not null default now(),
  due_at timestamptz not null default now() + interval '48 hours',
  completed_at timestamptz,
  unique (update_id, reviewer_id)
);
create index on public.review_assignments (reviewer_id) where completed_at is null;

create table public.replies (
  id uuid primary key default gen_random_uuid(),
  update_id uuid not null references public.updates (id) on delete cascade,
  author_id uuid not null references public.profiles (id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 20 and 4000),
  helpful boolean not null default false,
  status public.moderation_status not null default 'visible',
  created_at timestamptz not null default now(),
  unique (update_id, author_id)
);

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  update_id uuid references public.updates (id) on delete cascade,
  reply_id uuid references public.replies (id) on delete cascade,
  reason text not null check (char_length(reason) between 1 and 500),
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  check (num_nonnulls(update_id, reply_id) = 1)
);

create table public.blocks (
  blocker_id uuid not null references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

-- ---------------------------------------------------------------- profiles from sign-up

create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, left(coalesce(new.raw_user_meta_data ->> 'display_name', ''), 50));
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------- helpers

create function public.current_week_start() returns date
language sql stable set search_path = '' as $$
  select date_trunc('week', now() at time zone 'utc')::date
$$;

create function public.my_circle_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select circle_id from public.circle_members where user_id = auth.uid()
$$;

create function public.is_blocked_between(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.blocks
    where (blocker_id = a and blocked_id = b) or (blocker_id = b and blocked_id = a)
  )
$$;

-- The reply lock: the owner of an update can read its replies only once every
-- review assigned to them for that week is done.
create function public.replies_unlocked(p_update_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.updates u
    where u.id = p_update_id
      and u.author_id = auth.uid()
      and not exists (
        select 1
        from public.review_assignments ra
        join public.updates u2 on u2.id = ra.update_id
        where ra.reviewer_id = auth.uid()
          and u2.week_start = u.week_start
          and ra.completed_at is null
      )
  )
$$;

-- ---------------------------------------------------------------- member actions

create function public.join_circle(p_invite_code text, p_project_name text, p_platforms text[] default '{}')
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_circle public.circles;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if exists (select 1 from public.circle_members where user_id = auth.uid()) then
    raise exception 'already in a circle';
  end if;

  select * into v_circle from public.circles
  where invite_code = upper(btrim(p_invite_code))
  for update;
  if not found then raise exception 'invalid invite code'; end if;

  if (select count(*) from public.circle_members where circle_id = v_circle.id) >= v_circle.max_members then
    raise exception 'circle is full';
  end if;

  insert into public.circle_members (user_id, circle_id) values (auth.uid(), v_circle.id);
  insert into public.projects (owner_id, circle_id, name, platforms)
  values (auth.uid(), v_circle.id, btrim(p_project_name), coalesce(p_platforms, '{}'));
  return v_circle.id;
end $$;

-- Posts this week's update and assigns the poster up to 2 other members'
-- updates to review: the ones with the fewest reviewers first, then oldest.
create function public.post_update(p_shipped text, p_ask text, p_next text default null, p_link text default null)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_circle uuid;
  v_project uuid;
  v_week date := public.current_week_start();
  v_update uuid;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select circle_id into v_circle from public.circle_members where user_id = v_uid;
  if v_circle is null then raise exception 'not in a circle'; end if;
  select id into v_project from public.projects where owner_id = v_uid;

  -- Serialize posting per circle so two posters can't race for the same slots.
  perform 1 from public.circles where id = v_circle for update;

  if exists (select 1 from public.updates where author_id = v_uid and week_start = v_week) then
    raise exception 'already posted this week';
  end if;

  insert into public.updates (author_id, project_id, circle_id, week_start, shipped, next, ask, link)
  values (v_uid, v_project, v_circle, v_week, btrim(p_shipped), nullif(btrim(p_next), ''),
          btrim(p_ask), nullif(btrim(p_link), ''))
  returning id into v_update;

  insert into public.review_assignments (update_id, reviewer_id)
  select u.id, v_uid
  from public.updates u
  where u.circle_id = v_circle
    and u.week_start = v_week
    and u.author_id <> v_uid
    and u.status = 'visible'
    and not public.is_blocked_between(v_uid, u.author_id)
  order by (select count(*) from public.review_assignments ra where ra.update_id = u.id),
           u.created_at
  limit 2;

  return v_update;
end $$;

create function public.submit_reply(p_update_id uuid, p_body text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_assignment uuid;
  v_reply uuid;
begin
  select id into v_assignment from public.review_assignments
  where update_id = p_update_id and reviewer_id = auth.uid() and completed_at is null
  for update;
  if v_assignment is null then raise exception 'no open review for this update'; end if;

  insert into public.replies (update_id, author_id, body)
  values (p_update_id, auth.uid(), btrim(p_body))
  returning id into v_reply;

  update public.review_assignments set completed_at = now() where id = v_assignment;
  return v_reply;
end $$;

create function public.set_reply_helpful(p_reply_id uuid, p_helpful boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.replies r set helpful = p_helpful
  from public.updates u
  where r.id = p_reply_id and u.id = r.update_id and u.author_id = auth.uid()
    and public.replies_unlocked(u.id);
  if not found then raise exception 'not allowed'; end if;
end $$;

-- A report hides the item from everyone but its author until the host reviews it.
create function public.report_content(p_reason text, p_update_id uuid default null, p_reply_id uuid default null)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_circle uuid := public.my_circle_id();
begin
  if v_circle is null then raise exception 'not in a circle'; end if;
  if p_update_id is not null then
    update public.updates set status = 'held'
    where id = p_update_id and circle_id = v_circle and status = 'visible';
  elsif p_reply_id is not null then
    update public.replies r set status = 'held'
    from public.updates u
    where r.id = p_reply_id and u.id = r.update_id and u.circle_id = v_circle and r.status = 'visible';
  end if;
  insert into public.reports (reporter_id, update_id, reply_id, reason)
  values (auth.uid(), p_update_id, p_reply_id, p_reason);
end $$;

create function public.block_user(p_user_id uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.blocks (blocker_id, blocked_id) values (auth.uid(), p_user_id)
  on conflict do nothing
$$;

create function public.unblock_user(p_user_id uuid) returns void
language sql security definer set search_path = '' as $$
  delete from public.blocks where blocker_id = auth.uid() and blocked_id = p_user_id
$$;

create function public.update_profile(p_display_name text) returns void
language sql security definer set search_path = '' as $$
  update public.profiles set display_name = btrim(p_display_name) where id = auth.uid()
$$;

-- ---------------------------------------------------------------- row level security

alter table public.profiles enable row level security;
alter table public.circles enable row level security;
alter table public.circle_members enable row level security;
alter table public.projects enable row level security;
alter table public.updates enable row level security;
alter table public.review_assignments enable row level security;
alter table public.replies enable row level security;
alter table public.reports enable row level security;
alter table public.blocks enable row level security;

create policy "self or circle-mates" on public.profiles for select to authenticated
  using (id = auth.uid() or exists (
    select 1 from public.circle_members m where m.user_id = profiles.id and m.circle_id = public.my_circle_id()));

create policy "my circle" on public.circles for select to authenticated
  using (id = public.my_circle_id());

create policy "my circle" on public.circle_members for select to authenticated
  using (circle_id = public.my_circle_id());

create policy "my circle" on public.projects for select to authenticated
  using (circle_id = public.my_circle_id());

create policy "my circle, visible, not blocked" on public.updates for select to authenticated
  using (
    author_id = auth.uid()
    or (circle_id = public.my_circle_id()
        and status = 'visible'
        and not public.is_blocked_between(auth.uid(), author_id)));

create policy "mine" on public.review_assignments for select to authenticated
  using (reviewer_id = auth.uid());

create policy "my own, or on my update once unlocked" on public.replies for select to authenticated
  using (
    author_id = auth.uid()
    or (status = 'visible'
        and not public.is_blocked_between(auth.uid(), author_id)
        and public.replies_unlocked(update_id)));

create policy "mine" on public.blocks for select to authenticated
  using (blocker_id = auth.uid());

-- reports: no client access at all.

-- ---------------------------------------------------------------- privileges

revoke all on all tables in schema public from anon, authenticated;
grant select on public.profiles, public.circles, public.circle_members, public.projects,
  public.updates, public.review_assignments, public.replies, public.blocks to authenticated;

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function
  public.current_week_start(),
  public.replies_unlocked(uuid),
  public.join_circle(text, text, text[]),
  public.post_update(text, text, text, text),
  public.submit_reply(uuid, text),
  public.set_reply_helpful(uuid, boolean),
  public.report_content(text, uuid, uuid),
  public.block_user(uuid),
  public.unblock_user(uuid),
  public.update_profile(text)
to authenticated;
-- my_circle_id and is_blocked_between are used inside policies only.
grant execute on function public.my_circle_id(), public.is_blocked_between(uuid, uuid) to authenticated;

alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;
