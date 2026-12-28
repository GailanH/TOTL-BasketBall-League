-- Port of the parts of AccountServiceTests.swift that belong to the database. (Passwords,
-- lockout and reset emails are Supabase Auth's job.)
select t.reset();
select t.signup('Hooper', '{"role":"administrator","rank_points":999,"membership":"Competitive"}', 'Hoop@x.com') as h \gset
select t.is((select concat_ws('|', username, role, membership, rank_points, placement_games_remaining, last_rank) from public.profiles where id = :'h'), 'Hooper|player|Competitive|0|5|Rookie', 'sign-up makes a player at 0 RP, whatever else the request asked for');
select t.is((select version from public.waiver_acceptances where profile_id = :'h'), '2026-11-draft', 'testSignUpRecordsTheWaiverVersionAndTime');
select t.is((select email from public.member_private where profile_id = :'h'), 'Hoop@x.com', 'email kept privately');
select t.is((select count(*) from public.rank_changes where profile_id = :'h' and new_rank = 'Rookie' and reason is null), 1::bigint, 'starting rank recorded');
select t.signup('wants_staff', '{"wants_staff_access":true}') as w \gset
select t.is((select role from public.profiles where id = :'w'), 'employee_pending', 'a staff request is only ever pending');
select t.throws($$select t.signup('xx')$$, 'invalid_username', 'username too short');
select t.throws($$select t.signup('a b c')$$, 'invalid_username', 'username with spaces');
select t.throws($$select t.signup('good_name', '{"membership":"Deactivated"}')$$, 'invalid_membership', 'made-up membership');
select t.throws($$select t.signup('hooper')$$, 'username_taken', 'testDuplicatesAreCaseInsensitive: username');
select t.throws($$select t.signup('someone', '{}', 'hoop@X.com')$$, '23505', 'testDuplicatesAreCaseInsensitive: email (Supabase Auth''s own rule)');
select t.is((select count(*) from auth.users where email like 'xx%' or email like 'good%' or email like 'hooper@%'), 0::bigint, 'a refused sign-up leaves no login behind');
select t.signup('minor_1', '{"adult_confirmed":false}') as k \gset
select t.is((select count(*) from public.waiver_acceptances where profile_id = :'k'), 0::bigint, 'no age confirmation, no waiver on record (so no RSVP)');
select t.act('minor_1', $$select public.accept_waiver('2026-11-draft', true)$$) \g /dev/null
update public.league_settings set current_waiver_version = 'v2';
select t.is(private.has_current_waiver(:'h'), false, 'testNewWaiverVersionIsRequired');
select t.act('Hooper', $$select public.accept_waiver('v2', true)$$) \g /dev/null
select t.is((select string_agg(version, ',' order by accepted_at) from public.waiver_acceptances where profile_id = :'h'), '2026-11-draft,v2', 'every accepted version is kept');
update public.league_settings set current_waiver_version = '2026-11-draft';

-- testProfileEditsAreValidatedAndUnique
select t.member('taken_name') \g /dev/null
select t.refused('Hooper', $$select public.update_my_profile('taken_NAME')$$, 'username_taken', 'can''t take someone''s name');
select t.refused('Hooper', $$select public.update_my_profile('a b')$$, 'invalid_username', 'bad name');
select t.refused('Hooper', $$select public.update_my_profile('Hooper', null, 'someone-else/pic.jpg')$$, 'invalid_avatar', 'can''t point at someone else''s picture');
select t.act('Hooper', $$select public.update_my_profile('hooper', ' 210-555-0100 ')$$) \g /dev/null
select t.is((select username || '|' || phone from public.profiles join public.member_private on profile_id = id where id = :'h'), 'hooper|210-555-0100', 'own case change and phone');
update auth.users set email = 'new@x.com' where id = :'h';
select t.is((select email from public.member_private where profile_id = :'h'), 'new@x.com', 'email follows Supabase Auth');

-- Roles and memberships
select t.act('ref', format('select public.set_membership(%L,%L)', :'h', 'Casual')) \g /dev/null
select t.is((select membership from public.profiles where id = :'h'), 'Casual', 'staff change a tier');
select t.act('boss', format('select public.set_role(%L,%L)', :'w', 'employee')) \g /dev/null
select t.is((select role from public.profiles where id = :'w'), 'employee', 'an administrator approves staff');
select t.refused('boss', format('select public.set_role(%L,%L)', :'h', 'owner'), 'invalid_role', 'made-up role');
select t.is(private.bootstrap_administrator('HOOPER'), 'hooper is now an administrator', 'the first administrator is set from the SQL editor');

-- testDeletingAnAccountErasesItKeepsGamesAndFreesTheSpot
select t.reset(); select t.member('leaving', 50), t.member('other_one', 50), t.member('waiting', 50); select t.venue() \g /dev/null
select t.night(now() + interval '1 day', 2) as n \gset
select t.record('[["leaving","A",10,2,2,0,1],["other_one","B",4,2,1,0,0]]', 'A') as m \gset
select t.act(x, format('select public.rsvp(%L)', :'n')) from unnest(array['leaving','other_one','waiting']) x \g /dev/null
select t.act('leaving', format('select public.register_device_token(%L,%L)', repeat('ab', 32), 'production')) \g /dev/null
select t.uid('leaving') as gone \gset
select t.act('leaving', 'select public.delete_my_account()') \g /dev/null
select t.ok((select username ~ '^deleted_[0-9a-f]{8}$' and deleted_at is not null and membership = 'Deactivated' and role = 'player' and auth_user_id is null from public.profiles where id = :'gone'), 'profile anonymized');
select t.is((select count(*) from auth.users where id = :'gone') + (select count(*) from public.member_private where profile_id = :'gone') + (select count(*) from public.device_tokens), 0::bigint, 'login, email, phone and devices erased');
select t.is((select count(*) from public.games where profile_id = :'gone'), 1::bigint, 'past games stay');
select t.is(t.status(:'n', 'waiting'), 'confirmed', 'waitlist moved up');
select t.is((select count(*) from public.waiver_acceptances where profile_id = :'gone'), 1::bigint, 'waiver record stays, under the anonymous name (as in Swift)');
select t.ok(t.signup('leaving') is not null, 'the name is free again');
select t.throws(format('select set_config(%L, %L, true), public.my_rsvp(%L)', 'request.jwt.claims', jsonb_build_object('sub', :'gone'), :'n'), '42501', 'a phone still holding the old session is refused');
delete from auth.users where id = t.uid('other_one');
select t.is((select count(*) from public.profiles where deleted_at is not null), 2::bigint, 'deleting the login in the dashboard anonymizes too');
