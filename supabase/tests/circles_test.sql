begin;
select plan(40);

-- Users: Ada hosts, Ben, Cy and Dee join, Eve is in no circle.
insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', '{"display_name":"Ada"}'),
  ('00000000-0000-0000-0000-00000000000b', '{"display_name":"Ben"}'),
  ('00000000-0000-0000-0000-00000000000c', '{"display_name":"Cy"}'),
  ('00000000-0000-0000-0000-00000000000d', '{"display_name":"Dee"}'),
  ('00000000-0000-0000-0000-00000000000e', '{"display_name":"Eve"}');

create function pg_temp.act_as(p_user text) returns void language plpgsql as $$
begin
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-0000-0000-00000000000' || p_user, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.as_admin() returns void language sql as $$
  select set_config('role', 'postgres', true), set_config('request.jwt.claims', '', true)
$$;

select is((select display_name from public.profiles where id = '00000000-0000-0000-0000-00000000000a'),
  'Ada', 'sign-up creates a profile');

create temp table t (k text primary key, v text);
grant all on t to authenticated;
insert into t select 'code', admin.create_circle('Mobile devs', '00000000-0000-0000-0000-00000000000a', 'Ada app');

-- Joining
select pg_temp.act_as('b');
select throws_ok($$ select public.join_circle('NOPE', 'x') $$, 'invalid invite code', 'bad invite code is rejected');
select lives_ok(format($$ select public.join_circle(%L, 'Ben app', '{ios}') $$, (select v from t where k = 'code')), 'Ben joins');
select throws_ok(format($$ select public.join_circle(%L, 'again') $$, (select v from t where k = 'code')),
  'already in a circle', 'one circle per person');
select pg_temp.act_as('c');
select public.join_circle((select v from t where k = 'code'), 'Cy app', '{android}');
select pg_temp.act_as('d');
select public.join_circle((select v from t where k = 'code'), 'Dee app', '{flutter}');

select pg_temp.as_admin();
update public.circles set max_members = 4;
select pg_temp.act_as('e');
select throws_ok(format($$ select public.join_circle(%L, 'Eve app') $$, (select v from t where k = 'code')),
  'circle is full', 'a full circle rejects joins');
select pg_temp.as_admin();
update public.circles set max_members = 10;

-- Posting and assignment
select pg_temp.act_as('a');
insert into t select 'ua', public.post_update('Shipped onboarding', 'Is the paywall too early?');
select is((select count(*) from public.review_assignments)::int, 0, 'first poster has nobody to review');
select throws_ok($$ select public.post_update('Again', 'Again?') $$, 'already posted this week', 'one update per week');
select throws_ok($$ insert into public.updates (author_id, project_id, circle_id, week_start, shipped, ask)
  select author_id, project_id, circle_id, week_start, 'x', 'y' from public.updates limit 1 $$,
  '42501', null, 'clients cannot insert updates directly');

select pg_temp.act_as('b');
select throws_ok($$ select public.post_update('x', 'y', null, 'https://example.com/app') $$,
  '23514', null, 'link must be TestFlight, App Store or Play');
insert into t select 'ub', public.post_update('Shipped sync', 'Is offline mode worth it?', 'Widgets',
  'https://testflight.apple.com/join/abc');
select is((select count(*) from public.review_assignments where reviewer_id = auth.uid())::int, 1,
  'second poster is assigned the one other update');

select pg_temp.act_as('c');
insert into t select 'uc', public.post_update('Shipped login', 'Does the form feel slow?');
select is((select count(*) from public.review_assignments where reviewer_id = auth.uid())::int, 2,
  'third poster is assigned 2 updates');
select set_eq($$ select update_id::text from public.review_assignments $$,
  $$ select v from t where k in ('ua', 'ub') $$, 'Cy reviews Ada and Ben');

select pg_temp.act_as('d');
insert into t select 'ud', public.post_update('Shipped charts', 'Which chart reads better?');
select set_eq($$ select update_id::text from public.review_assignments $$,
  $$ select v from t where k in ('uc', 'ub') $$, 'Dee gets the updates with the fewest reviewers');

-- Visibility
select pg_temp.act_as('e');
select is((select count(*) from public.updates)::int, 0, 'outsiders see no updates');
select pg_temp.act_as('b');
select is((select count(*) from public.updates)::int, 4, 'members see the circle''s updates');
select set_config('role', 'anon', true);
select throws_ok($$ select count(*) from public.updates $$, '42501', null, 'anon has no access');

-- Replies
select pg_temp.act_as('c');
select throws_ok(format($$ select public.submit_reply(%L, 'too short') $$, (select v from t where k = 'ua')),
  '23514', null, 'replies need 20 characters');
select throws_ok(format($$ select public.submit_reply(%L, 'This is a long enough reply.') $$, (select v from t where k = 'ud')),
  'no open review for this update', 'you can only reply to updates assigned to you');
select lives_ok(format($$ select public.submit_reply(%L, 'Paywall after the first win, not before.') $$, (select v from t where k = 'ua')),
  'Cy replies to Ada');
select lives_ok(format($$ select public.submit_reply(%L, 'Offline mode: yes, your users commute.') $$, (select v from t where k = 'ub')),
  'Cy replies to Ben');

-- Reply lock
select pg_temp.act_as('a');
select is((select count(*) from public.replies)::int, 1, 'Ada has no reviews due, so sees her reply');
select pg_temp.act_as('b');
select is((select count(*) from public.replies)::int, 0, 'Ben cannot see replies until his review is done');
select is(public.replies_unlocked((select v::uuid from t where k = 'ub')), false, 'Ben''s update is locked');
select public.submit_reply((select v::uuid from t where k = 'ua'), 'The paywall felt fine to me, honestly.');
select is((select count(*) from public.replies where update_id = (select v::uuid from t where k = 'ub'))::int, 1,
  'after reviewing, Ben sees the reply on his update');
select is((select count(*) from public.replies where update_id = (select v::uuid from t where k = 'ua'))::int, 1,
  'Ben sees only his own reply on Ada''s update');

-- Helpful
select throws_ok(format($$ select public.set_reply_helpful((select id from public.replies where author_id = %L), true) $$,
  '00000000-0000-0000-0000-00000000000b'), 'not allowed', 'only the update owner marks helpful');
select pg_temp.act_as('a');
select lives_ok($$ select public.set_reply_helpful((select id from public.replies where author_id = '00000000-0000-0000-0000-00000000000c'), true) $$,
  'owner marks a reply helpful');

-- Report and block
select pg_temp.act_as('b');
select public.report_content('spam', (select v::uuid from t where k = 'ud'));
select is((select count(*) from public.updates)::int, 3, 'a reported update is hidden');
select pg_temp.act_as('d');
select is((select count(*) from public.updates where author_id = auth.uid())::int, 1, 'its author still sees it');
select public.block_user('00000000-0000-0000-0000-00000000000a');
select is((select count(*) from public.updates where author_id = '00000000-0000-0000-0000-00000000000a')::int, 0,
  'blocked users'' updates are hidden');

-- Admin
select pg_temp.act_as('a');
select throws_ok($$ select admin.create_circle('x') $$, '42501', null, 'members cannot run admin functions');
select pg_temp.as_admin();
select ok(exists (select 1 from admin.updates_needing_reviewers where update_id = (select v::uuid from t where k = 'uc')),
  'host sees updates short of reviewers');
select lives_ok($$ select admin.assign_reviewer((select v::uuid from t where k = 'uc'), '00000000-0000-0000-0000-00000000000a') $$,
  'host adds a reviewer');
select ok(not exists (select 1 from admin.updates_needing_reviewers where update_id = (select v::uuid from t where k = 'uc')),
  'the update now has 2 reviewers');

-- A review you can no longer see (blocked or held) must not keep your replies locked
select pg_temp.act_as('d');
select public.submit_reply((select v::uuid from t where k = 'ub'), 'Offline mode matters for commuters.');
select is(public.replies_unlocked((select v::uuid from t where k = 'ud')), false, 'Dee still has a review open');
select public.block_user('00000000-0000-0000-0000-00000000000c');
select is(public.replies_unlocked((select v::uuid from t where k = 'ud')), true,
  'a review on an update you can no longer see does not lock your replies');

-- Reply count counts replies hidden from the owner, and only for the owner
select pg_temp.as_admin();
insert into t select 'rc', id from public.replies where author_id = '00000000-0000-0000-0000-00000000000c'
  and update_id = (select v::uuid from t where k = 'ua');
select pg_temp.act_as('a');
select public.report_content('rude', null, (select v::uuid from t where k = 'rc'));
select pg_temp.as_admin();
select is((select status::text from public.replies where id = (select v::uuid from t where k = 'rc')), 'held',
  'the reported reply is held');
select pg_temp.act_as('a');
select is(public.my_reply_count((select v::uuid from t where k = 'ua')), 2, 'reply count includes the hidden reply');
select pg_temp.act_as('b');
select is(public.my_reply_count((select v::uuid from t where k = 'ua')), 0, 'reply count is 0 on someone else''s update');

-- Host name
select pg_temp.as_admin();
select admin.create_circle('Second', '00000000-0000-0000-0000-00000000000e', 'Eve app', ' Eve H ');
select is((select display_name from public.profiles where id = '00000000-0000-0000-0000-00000000000e'),
  'Eve H', 'create_circle sets the host''s name');

select * from finish();
rollback;
