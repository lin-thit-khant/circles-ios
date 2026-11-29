begin;
select plan(19);

-- Ada hosts; Ben, Cy and Dee join.
insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', '{"display_name":"Ada"}'),
  ('00000000-0000-0000-0000-00000000000b', '{"display_name":"Ben"}'),
  ('00000000-0000-0000-0000-00000000000c', '{"display_name":"Cy"}'),
  ('00000000-0000-0000-0000-00000000000d', '{"display_name":"Dee"}');

create function pg_temp.act_as(p_user text) returns void language plpgsql as $$
begin
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-0000-0000-00000000000' || p_user, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.as_admin() returns void language sql as $$
  select set_config('role', 'postgres', true), set_config('request.jwt.claims', '', true)
$$;
create function pg_temp.uid(p_user text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-00000000000' || p_user)::uuid
$$;

create temp table t (k text primary key, v text);
grant all on t to authenticated;
insert into t select 'code', admin.create_circle('Push circle', pg_temp.uid('a'), 'Ada app');
select pg_temp.act_as('b'); select public.join_circle((select v from t where k = 'code'), 'Ben app');
select pg_temp.act_as('c'); select public.join_circle((select v from t where k = 'code'), 'Cy app');
select pg_temp.act_as('d'); select public.join_circle((select v from t where k = 'code'), 'Dee app');

-- Review assigned
select pg_temp.act_as('a');
insert into t select 'ua', public.post_update('Shipped A', 'Ask A?');
select pg_temp.act_as('b');
insert into t select 'ub', public.post_update('Shipped B', 'Ask B?');
select pg_temp.as_admin();
select is((select count(*) from public.notifications where kind = 'review')::int, 1,
  'one review notification after the second post');
select is((select user_id from public.notifications where kind = 'review'), pg_temp.uid('b'),
  'it goes to the reviewer');
select is((select data->>'update_id' from public.notifications where kind = 'review'), (select v from t where k = 'ua'),
  'it points at the update to review');
select is((select title from public.notifications where kind = 'review'), 'You have a review', 'review title');
select ok((select body from public.notifications where kind = 'review') like 'Ada posted%', 'review body names the author');

-- Reply received
select pg_temp.act_as('b');
select public.submit_reply((select v::uuid from t where k = 'ua'), 'This is a long enough reply for Ada.');
select pg_temp.as_admin();
select is((select user_id from public.notifications where kind = 'reply'), pg_temp.uid('a'),
  'a reply notifies the update author');
select is((select title from public.notifications where kind = 'reply'), 'You got a reply', 'reply title');

-- No reply push when the author and replier have blocked each other (the reply is hidden)
select pg_temp.act_as('a');
select public.block_user(pg_temp.uid('c'));
select pg_temp.as_admin();
select admin.assign_reviewer((select v::uuid from t where k = 'ua'), pg_temp.uid('c'));
select pg_temp.act_as('c');
select public.submit_reply((select v::uuid from t where k = 'ua'), 'Another long enough reply for Ada.');
select pg_temp.as_admin();
select is((select count(*) from public.notifications where kind = 'reply' and user_id = pg_temp.uid('a'))::int, 1,
  'no reply push from someone the author blocked');
select pg_temp.act_as('d');
select public.block_user(pg_temp.uid('a'));
select pg_temp.as_admin();
select admin.assign_reviewer((select v::uuid from t where k = 'ua'), pg_temp.uid('d'));
select pg_temp.act_as('d');
select public.submit_reply((select v::uuid from t where k = 'ua'), 'A third long enough reply for Ada.');
select pg_temp.as_admin();
select is((select count(*) from public.notifications where kind = 'reply' and user_id = pg_temp.uid('a'))::int, 1,
  'no reply push from someone who blocked the author');

-- Sunday reminder targets only members who haven't posted
-- (Scoped to this test's users, so other data in the database doesn't matter.)
select ok(public.queue_post_reminders() >= 2, 'the Sunday job queues reminders');
select set_eq($$ select user_id from public.notifications where kind = 'reminder'
                 and user_id in (select pg_temp.uid(x) from unnest(array['a','b','c','d']) x) $$,
  $$ values (pg_temp.uid('c')), (pg_temp.uid('d')) $$, 'reminders go to Cy and Dee only, not to Ada or Ben who posted');
select ok(exists (select 1 from cron.job where jobname = 'shipweek-sunday-reminder' and schedule = '0 12 * * 0'),
  'Sunday job runs at 12:00 UTC on Sundays');

-- Device tokens
select pg_temp.act_as('b');
select lives_ok($$ select public.register_device(repeat('ab', 32), 'sandbox') $$, 'a member registers a device');
select throws_ok($$ select public.register_device('not-a-token', 'sandbox') $$, 'invalid device token',
  'garbage tokens are rejected');
select pg_temp.act_as('c');
select public.register_device(repeat('ab', 32), 'production');
select pg_temp.as_admin();
select is((select user_id from public.device_tokens where token = repeat('ab', 32)), pg_temp.uid('c'),
  'a token moves to whoever registered it last');
select pg_temp.act_as('b');
select public.unregister_device(repeat('ab', 32));
select pg_temp.as_admin();
select is((select count(*) from public.device_tokens)::int, 1, 'you cannot unregister someone else''s device');

-- Clients can't read the server tables
select pg_temp.act_as('c');
select throws_ok($$ select * from public.device_tokens $$, '42501', null, 'clients cannot read device tokens');
select throws_ok($$ select * from public.notifications $$, '42501', null, 'clients cannot read notifications');
select throws_ok($$ select * from public.apns_provider_token $$, '42501', null, 'clients cannot read the APNs token');

select * from finish();
rollback;
