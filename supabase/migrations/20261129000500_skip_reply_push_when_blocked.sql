-- Don't send "You got a reply" when the update's author and the replier have
-- blocked each other (either direction): that reply is hidden from the author.
create or replace function public.notify_reply_received() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_author uuid; v_replier text;
begin
  select author_id into v_author from public.updates where id = new.update_id;
  if public.is_blocked_between(v_author, new.author_id) then
    return new;
  end if;
  select coalesce(nullif(display_name, ''), 'A member') into v_replier
  from public.profiles where id = new.author_id;
  insert into public.notifications (user_id, kind, title, body, data)
  values (v_author, 'reply', 'You got a reply',
          v_replier || ' replied to your update.',
          jsonb_build_object('update_id', new.update_id));
  return new;
end $$;
