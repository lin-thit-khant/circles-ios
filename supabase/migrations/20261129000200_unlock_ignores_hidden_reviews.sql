-- A review on an update the reviewer can no longer see (held after a report,
-- or by someone they blocked or who blocked them) can never be finished, so it
-- must not keep the reviewer's own replies locked.
create or replace function public.replies_unlocked(p_update_id uuid) returns boolean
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
          and u2.status = 'visible'
          and not public.is_blocked_between(auth.uid(), u2.author_id)
      )
  )
$$;
