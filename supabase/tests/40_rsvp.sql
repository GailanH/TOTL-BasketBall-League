-- Port of RSVPTests.swift (store and policy), through the API functions.
create or replace function t.people(p_n integer) returns void language sql as $$ select t.member('p_' || i, 100 + i) from generate_series(1, p_n) i $$;
create or replace function t.join(p_night uuid, p_names text[]) returns void language plpgsql as $$
declare n text; r text; begin foreach n in array p_names loop r := t.act(n, format('select public.rsvp(%L)', p_night)); end loop; end $$;
create or replace function t.upto(a integer, b integer) returns text[] language sql as $$ select array_agg('p_' || i order by i) from generate_series(a, b) i $$;

-- testAcceptanceFlow: capacity 10, the 11th is waitlisted, a cancellation moves them up.
select t.reset(); select t.people(11); select t.venue() \g /dev/null
select t.night(now() + interval '2 days') as n \gset
select t.join(:'n', t.upto(1, 10));
select t.is(t.names(:'n', 'confirmed'), array_to_string(t.upto(1, 10), ','), '10 confirmed in order');
select t.is((select status || ' ' || confirmed_count from public.game_nights), 'full 10', 'night is full');
select t.is(t.act('p_11', format('select public.rsvp(%L)', :'n')), 'waitlisted', '11th RSVP is waitlisted');
select t.is(t.act('p_11', format('select public.my_rsvp(%L)', :'n'))::jsonb, '{"state":"waitlisted","position":1}'::jsonb, 'first in line');
select t.is(t.act('p_3', format('select public.cancel_rsvp(%L)', :'n')), '{}', 'a member isn''t told who moved up');
select t.is(t.act('p_11', format('select public.my_rsvp(%L)', :'n'))::jsonb, '{"state":"confirmed","checked_in":false}'::jsonb, 'waitlisted player confirmed');
select t.is(t.act('p_3', format('select public.my_rsvp(%L)', :'n'))::jsonb, '{"state":"none"}'::jsonb, 'canceller is off the list');
select t.is((select confirmed_count || ' ' || waitlist_count || ' ' || status from public.game_nights), '10 0 full', 'counts follow');
select t.act('ref', format('select public.check_in(%L,%L)', :'n', id)) from public.profiles where username like 'p\_%' and username <> 'p_3' \g /dev/null
select t.is((select count(*) from public.rsvps where checked_in_at is not null), 10::bigint, '10 checked in (days early: the time window is only in the app''s UI)');

-- testWaitlistIsFirstComeFirstServed
select t.reset(); select t.people(13); select t.venue() \g /dev/null
select t.night(now() + interval '2 days') as n \gset
select t.join(:'n', t.upto(1, 13));
select t.is(t.names(:'n', 'waitlisted'), 'p_11,p_12,p_13', 'waitlist in order');
select t.is(t.act('p_13', format('select public.my_rsvp(%L)', :'n'))::jsonb ->> 'position', '3', 'third in line');
select t.is(t.act('ref', format('select public.cancel_rsvp(%L,%L)', :'n', t.uid('p_1'))), '{p_11}', 'staff removing someone see who moved up');
select t.is(t.names(:'n', 'waitlisted'), 'p_12,p_13', 'front of the line moved up');
-- testCancellingAndRejoiningGoesToTheBackOfTheLine
select t.is(t.act('p_1', format('select public.rsvp(%L)', :'n')), 'waitlisted', 'rejoining lands on the waitlist');
select t.is(t.names(:'n', 'waitlisted'), 'p_12,p_13,p_1', 'and at the back of it');
select t.is(t.act('p_13', format('select public.cancel_rsvp(%L)', :'n')), '{}', 'leaving the waitlist moves nobody');
select t.is(t.names(:'n', 'waitlisted'), 'p_12,p_1', 'just leaves the line');

-- testCapacityIncreasePromotesTheWaitlist
select t.reset(); select t.people(12); select t.venue() as v \gset
select t.night(now() + interval '2 days') as n \gset
select t.join(:'n', t.upto(1, 12));
create or replace function t.resize(p_night uuid, p_cap integer) returns jsonb language sql as $$
  select t.act('ref', format('select public.save_game_night(%L,%L,%L,%L,1,%s)', n.id, n.venue_id, n.start_at, n.end_at, p_cap))::jsonb from public.game_nights n where id = p_night $$;
select t.is(t.resize(:'n', 11) -> 'promoted', '["p_11"]'::jsonb, 'one more spot, one moves up');
select t.is((select status from public.game_nights), 'full', 'still full');
select t.is(t.resize(:'n', 14) -> 'promoted', '["p_12"]'::jsonb, 'three more spots, the last one moves up');
select t.is((select status from public.game_nights), 'scheduled', 'open again');
select t.is(t.resize(:'n', 5) -> 'promoted', '[]'::jsonb, 'shrinking removes nobody');
select t.is((select status || confirmed_count from public.game_nights), 'full12', 'over capacity reads full');
select t.is(t.act('p_1', format('select public.cancel_rsvp(%L)', :'n')), '{}', 'cancel while over capacity');
select t.is((select status || confirmed_count from public.game_nights), 'full11', 'still full while over capacity');

-- testRefusals and the order of the checks
select t.reset(); select t.member('casual', 100, 0, 'Casual'), t.member('comp'), t.member('late'); select t.venue() \g /dev/null
select t.night(now() + interval '2 days') as n \gset
select t.refused('casual', format('select public.rsvp(%L)', :'n'), 'not_competitive', 'Casual members can''t RSVP');
select t.act('comp', format('select public.rsvp(%L)', :'n')) \g /dev/null
select t.refused('comp', format('select public.rsvp(%L)', :'n'), 'already_in', 'double RSVP');
select t.act('ref', format('select public.cancel_night(%L)', :'n')) \g /dev/null
select t.refused('late', format('select public.rsvp(%L)', :'n'), 'cancelled_night', 'cancelled night');
select t.refused('late', format('select public.rsvp(%L)', gen_random_uuid()), 'not_found', 'unknown night');
select t.is(t.status(:'n', 'comp'), 'confirmed', 'cancelling a night leaves its RSVPs in place');

-- testRSVPsCloseAtTheCutoff, to the exact moment
select t.reset(); select t.member('comp'), t.member('late'); select t.venue() \g /dev/null
select t.night('2027-01-05 19:00-06') as n \gset
select t.at('2027-01-05 16:59:59.999-06');
select t.is(t.act('comp', format('select public.rsvp(%L)', :'n')), 'confirmed', 'just before the cutoff');
select t.at('2027-01-05 17:00-06');
select t.refused('late', format('select public.rsvp(%L)', :'n'), 'closed', 'exactly at the cutoff it is closed');
select t.at('2027-01-05 21:00:00.001-06');
select t.refused('late', format('select public.rsvp(%L)', :'n'), 'night_over', 'after the end');

-- testNobodyMovesUpFromTheWaitlistOnceTheNightStarts
select t.reset(); select t.people(3); select t.venue() \g /dev/null
select t.night('2027-01-05 19:00-06', 1) as n \gset
select t.at('2027-01-04 12:00-06'); select t.join(:'n', t.upto(1, 3));
select t.at('2027-01-05 19:00-06');
select t.refused('p_1', format('select public.cancel_rsvp(%L)', :'n'), 'night_started', 'exactly at the start it''s too late to cancel');
select t.refused('ref', format('select public.cancel_rsvp(%L,%L)', :'n', t.uid('p_1')), 'night_started', 'for staff too');
select t.is(t.act('p_2', format('select public.cancel_rsvp(%L)', :'n')), '{}', 'someone on the waitlist can still leave it');
select t.is(t.status(:'n', 'p_1') || t.status(:'n', 'p_2') || t.status(:'n', 'p_3'), 'confirmedcancelledwaitlisted', 'nobody moved');
select t.is(t.resize(:'n', 5) -> 'promoted', '[]'::jsonb, 'more capacity after the start moves nobody up');
select t.is((select status from public.game_nights), 'scheduled', 'but the night shows open spots');
select t.act('ref', format('select public.add_walk_in(%L,%L)', :'n', t.uid('p_3'))) \g /dev/null
select t.is((select status || is_walk_in from public.rsvps where profile_id = t.uid('p_3')), 'confirmedfalse', 'staff can still let in a waitlisted player who is there');
select t.night('2027-01-06 19:00-06', 1) as n2 \gset
select t.join(:'n2', t.upto(1, 2));
select t.at('2027-01-06 18:59:59.999-06');
select t.is(t.act('ref', format('select public.cancel_rsvp(%L,%L)', :'n2', t.uid('p_1'))), '{p_2}', 'a moment before the start, cancelling and moving up still work');
-- testCheckInIsRefusedOnACancelledNight
select t.act('ref', format('select public.cancel_night(%L)', :'n2')) \g /dev/null
select t.refused('ref', format('select public.check_in(%L,%L)', :'n2', t.uid('p_2')), 'cancelled_night', 'testCheckInIsRefusedOnACancelledNight');

-- The waiver: no RSVP until the current version is accepted.
select t.reset(); select t.signup('unsigned', '{"waiver_version":"old"}'); select t.venue() \g /dev/null
select t.night(now() + interval '2 days') as n \gset
select t.refused('unsigned', format('select public.rsvp(%L)', :'n'), 'waiver_needed', 'no RSVP without the current waiver');
select t.refused('ref', format('select public.add_walk_in(%L,%L)', :'n', t.uid('unsigned')), 'waiver_needed', 'no walk-in without it either');
select t.refused('unsigned', 'select public.accept_waiver(''old'', true)', 'waiver_outdated', 'an old waiver version is refused');
select t.refused('unsigned', 'select public.accept_waiver(''2026-11-draft'', false)', 'age_not_confirmed', 'age must be confirmed');
select t.act('unsigned', 'select public.accept_waiver(''2026-11-draft'', true)') \g /dev/null
select t.is(t.act('unsigned', format('select public.rsvp(%L)', :'n')), 'confirmed', 'RSVP works once accepted');

-- testWalkInsOnlyWhenThereIsRoom, testWaitlistedPlayerCannotWalkInWhileTheNightIsFull
select t.reset(); select t.people(11); select t.member('walker'), t.member('casual', 0, 5, 'Casual'); select t.venue() \g /dev/null
select t.night(now() + interval '2 days') as n \gset
select t.join(:'n', t.upto(1, 9));
select t.is((select string_agg(x, ',' order by x) from (select username x from public.profiles p where t.act('ref', format('select %L in (select username from public.walk_in_candidates(%L))', p.username, :'n')) = 'true') q), 'p_10,p_11,walker', 'walk-in candidates: eligible and not confirmed');
select t.act('ref', format('select public.add_walk_in(%L,%L)', :'n', t.uid('walker'))) \g /dev/null
select t.is((select status || ' ' || is_walk_in || ' ' || (checked_in_at is not null) from public.rsvps where profile_id = t.uid('walker')), 'confirmed true true', 'walk-in is confirmed and checked in');
select t.refused('ref', format('select public.add_walk_in(%L,%L)', :'n', t.uid('p_10')), 'night_full', 'no walk-in when full');
select t.refused('ref', format('select public.add_walk_in(%L,%L)', :'n', t.uid('p_1')), 'already_in', 'already confirmed');
select t.join(:'n', array['p_11']);
select t.refused('ref', format('select public.add_walk_in(%L,%L)', :'n', t.uid('p_11')), 'night_full', 'waitlisted player can''t walk in while full');
select t.is(t.act('p_11', format('select public.my_rsvp(%L)', :'n'))::jsonb ->> 'position', '1', 'and keeps their place');
select t.is(t.names(:'n', 'confirmed'), array_to_string(t.upto(1, 9), ',') || ',walker', 'walk-ins are listed last');
select t.is((select string_agg(username, ',') from (select t.act('ref', format('select string_agg(username, %L) from public.night_roster(%L)', ',', :'n')) as username) q), array_to_string(t.upto(1, 9), ',') || ',walker,p_11', 'staff roster order');

-- testCheckInCanBeUndone, testCheckInRequiresAConfirmedRSVP
select t.act('ref', format('select public.check_in(%L,%L)', :'n', t.uid('p_1'))) \g /dev/null
select t.is(t.act('p_1', format('select public.my_rsvp(%L)', :'n'))::jsonb ->> 'checked_in', 'true', 'checked in');
select t.act('ref', format('select public.check_in(%L,%L,false)', :'n', t.uid('p_1'))) \g /dev/null
select t.is(t.act('p_1', format('select public.my_rsvp(%L)', :'n'))::jsonb ->> 'checked_in', 'false', 'check-in undone');
select t.refused('ref', format('select public.check_in(%L,%L)', :'n', t.uid('p_10')), 'not_on_list', 'not on the list');
select t.refused('ref', format('select public.check_in(%L,%L)', :'n', t.uid('p_11')), 'not_on_list', 'waitlisted isn''t confirmed');

-- GameNightTests: validation and what counts as a change
select t.reset(); select t.member('coach', 0, 5, null, 'employee'); select t.venue('Gym', 2) as v \gset
create or replace function t.save(p_id uuid, p_venue uuid, s timestamptz, e timestamptz, c integer, cap integer) returns jsonb language sql as $$
  select t.act('coach', format('select public.save_game_night(%L,%L,%L,%L,%L,%L)', p_id, p_venue, s, e, c, cap))::jsonb $$;
select t.at('2026-11-01 12:00-06');
select gen_random_uuid() as n \gset
select t.is(t.save(:'n', :'v', '2026-11-03 19:00-06', '2026-11-03 21:00-06', 1, 20) - 'id', '{"changes":[],"promoted":[]}'::jsonb, 'new night saved, no changes to report');
select t.is((select p.username || coalesce(n.season_id::text, ' no season') from public.game_nights n join public.profiles p on p.id = n.created_by), 'coach no season', 'creator recorded; no season exists yet');
select t.is(t.save(:'n', :'v', '2026-11-03 20:00-06', '2026-11-03 22:00-06', 1, 20) -> 'changes', '["time"]'::jsonb, 'moving the time is reported');
select t.is(t.save(:'n', t.venue('Other'), '2026-11-03 20:00-06', '2026-11-03 22:00-06', 1, 24) -> 'changes', '["venue"]'::jsonb, 'moving the venue is reported');
select t.is(t.act('coach', format('select public.cancel_night(%L)', :'n'))::jsonb -> 'changes', '["cancelled"]'::jsonb, 'cancelling is reported');
select t.is(t.act('coach', format('select public.cancel_night(%L)', :'n'))::jsonb -> 'changes', '[]'::jsonb, 'cancelling twice reports nothing new');
select t.save(:'n', :'v', '2026-11-03 20:00-06', '2026-11-03 22:00-06', 1, 24) \g /dev/null
select t.is((select status from public.game_nights), 'cancelled', 'editing can''t un-cancel a night');
select t.throws(format('select t.save(null,%L,%L,%L,%s,%s)', :'v', s, e, c, cap), 'invalid_night', label) from (values
  ('2026-11-03 19:00-06', '2026-11-03 18:59-06', 1, 20, 'ends before it starts'),
  ('2026-11-03 19:00-06', '2026-11-04 03:01-06', 1, 20, 'longer than 8 hours'),
  ('2026-10-31 19:00-06', '2026-10-31 21:00-06', 1, 20, 'new night in the past'),
  ('2026-11-03 19:00-06', '2026-11-03 21:00-06', 3, 20, 'more courts than the venue has'),
  ('2026-11-03 19:00-06', '2026-11-03 21:00-06', 0, 20, 'no courts'),
  ('2026-11-03 19:00-06', '2026-11-03 21:00-06', 1, 1, 'capacity too small'),
  ('2026-11-03 19:00-06', '2026-11-03 21:00-06', 1, 201, 'capacity too large')) x(s, e, c, cap, label);
update public.venues set is_active = false where id = :'v';
select t.throws(format('select t.save(null,%L,%L,%L,1,20)', :'v', '2026-11-03 19:00-06', '2026-11-03 21:00-06'), 'invalid_night', 'inactive venue');
select t.throws(format('select t.save(null,%L,%L,%L,1,20)', gen_random_uuid(), '2026-11-03 19:00-06', '2026-11-03 21:00-06'), 'invalid_night', 'unknown venue');
select t.refused('ref', $$select public.save_venue(null, '', 'x')$$, 'invalid_venue', 'venue needs a name');
select t.refused('ref', $$select public.save_venue(null, 'Gym', ' ')$$, 'invalid_venue', 'venue needs an address');
select t.refused('ref', $$select public.save_venue(null, 'Gym', 'x', null, null, 'not a url')$$, 'invalid_venue', 'bad map link');
select t.refused('ref', $$select public.save_venue(null, 'Gym', 'x', null, null, 'javascript:alert(1)')$$, 'invalid_venue', 'script map link');
select t.refused('ref', $$select public.save_venue(null, 'Gym', 'x', null, null, null, 0)$$, 'invalid_venue', 'venue needs a court');
select t.act('ref', format($$select public.save_venue(%L, ' Ramirez ', '1523 Rigsby Ave', 29.4, -98.4, '', 2, 'Side door', true)$$, :'v')) \g /dev/null
select t.is((select concat_ws('|', name, address, latitude, coalesce(map_url,'-'), notes, is_active) from public.venues where id = :'v'), 'Ramirez|1523 Rigsby Ave|29.4|-|Side door|t', 'venue updated and trimmed');

-- Losing Competitive frees upcoming spots; nights already started keep theirs.
select t.reset(); select t.people(3); select t.venue() \g /dev/null
select t.night('2027-01-05 19:00-06', 1) as past \gset
select t.night('2027-01-07 19:00-06', 1) as full \gset
select t.night('2027-01-09 19:00-06', 1) as wait \gset
select t.at('2027-01-04 12:00-06');
select t.join(:'past', t.upto(1, 1)); select t.join(:'full', t.upto(1, 2)); select t.join(:'wait', array['p_3', 'p_1']);
select t.at('2027-01-05 19:30-06');
select t.act('ref', format('select public.set_membership(%L,%L)', t.uid('p_1'), 'Competitive')) \g /dev/null
select t.is(t.status(:'full', 'p_1'), 'confirmed', 'saving the same tier releases nothing');
select t.act('ref', format('select public.set_membership(%L,%L)', t.uid('p_1'), 'Casual')) \g /dev/null
select t.is(t.status(:'full', 'p_1') || ' ' || t.status(:'full', 'p_2'), 'cancelled confirmed', 'to Casual: spot released, waitlist moves up');
select t.is(t.status(:'wait', 'p_1') || ' ' || t.status(:'wait', 'p_3'), 'cancelled confirmed', 'waitlist places are released too');
select t.is(t.status(:'past', 'p_1'), 'confirmed', 'a night that has started is left alone');
select t.is((select count(*) from public.notification_outbox where kind = 'waitlist_promoted' and profile_id = t.uid('p_2')), 1::bigint, 'the player who moved up is told');
select t.act('boss', format('select public.set_membership(%L,%L)', t.uid('p_2'), 'Deactivated')) \g /dev/null
select t.is(t.status(:'full', 'p_2'), 'cancelled', 'to Deactivated: same');
