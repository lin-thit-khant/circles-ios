-- Push notifications: device tokens, a notification queue filled by triggers and
-- a Sunday job, and a once-a-minute job that asks the send-push Edge Function to
-- drain the queue. Exactly three kinds: review, reply, reminder.

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- ---------------------------------------------------------------- tables

create table public.device_tokens (
  token text primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  environment text not null check (environment in ('sandbox', 'production')),
  updated_at timestamptz not null default now()
);
create index on public.device_tokens (user_id);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('review', 'reply', 'reminder')),
  title text not null,
  body text not null,
  data jsonb not null default '{}',
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  error text
);
create index on public.notifications (created_at) where sent_at is null and error is null;

-- The APNs provider token (a signed JWT). Apple rejects a new one more often
-- than every 20 minutes, so send-push reuses this one for up to 40.
create table public.apns_provider_token (
  id int primary key default 1 check (id = 1),
  token text not null,
  issued_at timestamptz not null
);

-- Server-only: RLS on with no policies, and no grants to clients.
alter table public.device_tokens enable row level security;
alter table public.notifications enable row level security;
alter table public.apns_provider_token enable row level security;
revoke all on public.device_tokens, public.notifications, public.apns_provider_token from anon, authenticated;

-- ---------------------------------------------------------------- client functions

-- Saves this device's APNs token for the signed-in user. A token moves to
-- whoever registered it last (a shared or handed-down phone).
create function public.register_device(p_token text, p_environment text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if p_token !~ '^[0-9a-f]{64,200}$' then raise exception 'invalid device token'; end if;
  insert into public.device_tokens (token, user_id, environment)
  values (p_token, auth.uid(), p_environment)
  on conflict (token) do update
    set user_id = excluded.user_id, environment = excluded.environment, updated_at = now();
end $$;

create function public.unregister_device(p_token text) returns void
language sql security definer set search_path = '' as $$
  delete from public.device_tokens where token = p_token and user_id = auth.uid()
$$;

revoke execute on function public.register_device(text, text), public.unregister_device(text)
  from public, anon;
grant execute on function public.register_device(text, text), public.unregister_device(text)
  to authenticated;

-- ---------------------------------------------------------------- triggers

create function public.notify_review_assigned() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_author text;
begin
  select coalesce(nullif(p.display_name, ''), 'A member') into v_author
  from public.updates u join public.profiles p on p.id = u.author_id
  where u.id = new.update_id;
  insert into public.notifications (user_id, kind, title, body, data)
  values (new.reviewer_id, 'review', 'You have a review',
          v_author || ' posted an update. Your reply is due in 48 hours.',
          jsonb_build_object('update_id', new.update_id));
  return new;
end $$;

create trigger review_assigned_notify after insert on public.review_assignments
  for each row execute function public.notify_review_assigned();

create function public.notify_reply_received() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_author uuid; v_replier text;
begin
  select author_id into v_author from public.updates where id = new.update_id;
  select coalesce(nullif(display_name, ''), 'A member') into v_replier
  from public.profiles where id = new.author_id;
  insert into public.notifications (user_id, kind, title, body, data)
  values (v_author, 'reply', 'You got a reply',
          v_replier || ' replied to your update.',
          jsonb_build_object('update_id', new.update_id));
  return new;
end $$;

create trigger reply_received_notify after insert on public.replies
  for each row execute function public.notify_reply_received();

-- ---------------------------------------------------------------- Sunday reminder

-- Queues "Time to post" for every circle member who hasn't posted this week.
-- Returns how many were queued.
create function public.queue_post_reminders() returns int
language sql security definer set search_path = '' as $$
  with queued as (
    insert into public.notifications (user_id, kind, title, body)
    select m.user_id, 'reminder', 'Time to post',
           'Share what you shipped this week and get 2 replies.'
    from public.circle_members m
    where not exists (
      select 1 from public.updates u
      where u.author_id = m.user_id and u.week_start = public.current_week_start())
    returning 1
  )
  select count(*)::int from queued
$$;

-- ---------------------------------------------------------------- delivery

-- Asks the send-push Edge Function to drain the queue, if anything is waiting.
-- Needs two Vault secrets; without them it does nothing:
--   shipweek_functions_url    e.g. https://<ref>.supabase.co/functions/v1
--   shipweek_push_cron_secret the same value as the function's PUSH_CRON_SECRET
create function public.kick_send_push() returns void
language plpgsql security definer set search_path = '' as $$
declare v_url text; v_secret text;
begin
  if not exists (select 1 from public.notifications where sent_at is null and error is null) then
    return;
  end if;
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'shipweek_functions_url';
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'shipweek_push_cron_secret';
  if v_url is null or v_secret is null then return; end if;
  perform net.http_post(
    url := v_url || '/send-push',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_secret),
    body := '{}'::jsonb
  );
end $$;

revoke execute on function public.queue_post_reminders(), public.kick_send_push(),
  public.notify_review_assigned(), public.notify_reply_received() from public, anon, authenticated;

select cron.schedule('shipweek-sunday-reminder', '0 12 * * 0', 'select public.queue_post_reminders()');
select cron.schedule('shipweek-send-push', '* * * * *', 'select public.kick_send_push()');
