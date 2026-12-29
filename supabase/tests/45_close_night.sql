-- Port of CloseNightTests and NoShowPenaltyTests (SeasonHistoryTests.swift).
select t.reset(); select t.member(n) from unnest(array['p_1','p_2','p_3','p_4','walker']) n; select t.venue() \g /dev/null
select t.night('2027-01-05 19:00-06', 4) as n \gset
select t.at('2027-01-04 12:00-06');
select t.act(x, format('select public.rsvp(%L)', :'n')) from unnest(array['p_1','p_2','p_3','p_4']) x \g /dev/null
select t.at('2027-01-05 18:59-06');
select t.refused('ref', format('select public.close_night(%L)', :'n'), 'not_started', 'can''t close before the start');
select t.at('2027-01-05 18:50-06'); select t.act('p_3', format('select public.cancel_rsvp(%L)', :'n')) \g /dev/null
select t.at('2027-01-05 19:30-06');
select t.refused('p_4', format('select public.cancel_rsvp(%L)', :'n'), 'night_started', 'too late: the night has started');
select t.act('ref', format('select public.check_in(%L,%L)', :'n', t.uid(x))) from unnest(array['p_1','p_2']) x \g /dev/null
select t.act('ref', format('select public.add_walk_in(%L,%L)', :'n', t.uid('walker'))) \g /dev/null
select t.is(t.act('ref', format('select public.close_night(%L)', :'n'))::jsonb,
  '{"attended":3,"walk_ins":1,"no_shows":1,"late":2,"still_waitlisted":0,"games_recorded":0,"capacity":4}'::jsonb, 'testCloseMarksNoShowsAndSavesAttendance');
select t.is((select status from public.game_nights), 'completed', 'night completed');
select t.is(t.act('p_4', format('select public.my_rsvp(%L)', :'n'))::jsonb, '{"state":"noShow"}'::jsonb, 'p_4 is a no-show');
select t.is(t.names(:'n', 'noShow'), 'p_4', 'only p_4');
select t.refused('ref', format('select public.check_in(%L,%L)', :'n', t.uid('p_1')), 'night_closed', 'closed nights are read-only: check-in');
select t.refused('ref', format('select public.close_night(%L)', :'n'), 'night_closed', 'can''t close twice');
select t.refused('p_1', format('select public.cancel_rsvp(%L)', :'n'), 'night_closed', 'closed nights are read-only: cancel');
select t.refused('ref', format('select public.add_walk_in(%L,%L)', :'n', t.uid('p_3')), 'night_closed', 'closed nights are read-only: walk-in');
select t.act('ref', format('select public.reopen_night(%L)', :'n')) \g /dev/null
select t.is(t.act('p_4', format('select public.my_rsvp(%L)', :'n'))::jsonb, '{"state":"confirmed","checked_in":false}'::jsonb, 'reopening restores p_4');
select t.is((select status from public.game_nights), 'full', 'status follows the count again');
select t.act('ref', format('select public.check_in(%L,%L)', :'n', t.uid('p_4'))) \g /dev/null
select t.is(t.act('ref', format('select public.close_night(%L)', :'n'))::jsonb ->> 'no_shows', '0', 'no no-shows the second time');

-- Fourth no-show scenario from the Swift test: capacity 2, five nights, "flaky" never shows.
select t.reset(); select t.member(n) from unnest(array['flaky','w_1','w_2','w_3','late_guy']) n; select t.venue() \g /dev/null
select private.make_season(1, '2027-01-01') \g /dev/null
create temp table nn as select i, t.night('2027-01-05 19:00-06'::timestamptz + (i - 1) * interval '3 days', 2) as id from generate_series(1, 5) i;
grant select on nn to public;
select t.at('2027-01-04 12:00-06');
select t.act('flaky', format('select public.rsvp(%L)', id)) from nn order by i \g /dev/null
select t.act('w_1', format('select public.rsvp(%L)', id)) from nn where i = 4 \g /dev/null
select t.act('w_2', format('select public.rsvp(%L)', id)) from nn where i = 4 \g /dev/null
select t.act('late_guy', format('select public.rsvp(%L)', id)) from nn where i = 1 \g /dev/null
select t.is(t.status(id, 'w_2'), 'waitlisted', 'w_2 waits for night 4') from nn where i = 4;
select t.at('2027-01-05 19:20-06');
select t.act('ref', format('select public.check_in(%L,%L)', id, t.uid('late_guy'))) from nn where i = 1 \g /dev/null
select t.is(t.act('ref', format('select public.close_night(%L)', id))::jsonb ->> 'late', '1', 'late_guy is late, not a no-show') from nn where i = 1;
select t.at('2027-01-08 21:00-06'); select t.act('ref', format('select public.close_night(%L)', id)) from nn where i = 2 \g /dev/null
select t.is(t.act('flaky', 'select public.no_show_status()')::jsonb, '{"count":2,"sitting_out_night_ids":[]}'::jsonb, 'two no-shows: no penalty yet');
select t.at('2027-01-11 21:00-06'); select t.act('ref', format('select public.close_night(%L)', id)) from nn where i = 3 \g /dev/null
select t.is(t.act('late_guy', 'select public.no_show_status()')::jsonb ->> 'count', '0', 'late is not a no-show');
select t.is(t.act('flaky', 'select public.no_show_status()')::jsonb, (select jsonb_build_object('count', 3, 'sitting_out_night_ids', jsonb_build_array(id)) from nn where i = 4), 'third no-show: sits out night 4');
select t.is(t.act('flaky', format('select public.my_rsvp(%L)', id))::jsonb, '{"state":"sittingOut"}'::jsonb, 'lost the spot on night 4') from nn where i = 4;
select t.is(t.status(id, 'w_2'), 'confirmed', 'the waitlist moved up') from nn where i = 4;
select t.at('2027-01-12 12:00-06');
select t.act('w_1', format('select public.cancel_rsvp(%L)', id)) from nn where i = 4 \g /dev/null
select t.refused('flaky', format('select public.rsvp(%L)', id), 'sitting_out', 'can''t RSVP to the night they sit out') from nn where i = 4;
select t.refused('ref', format('select public.add_walk_in(%L,%L)', id, t.uid('flaky')), 'sitting_out', 'can''t walk in either') from nn where i = 4;
select t.is(t.act('ref', format('select count(*) from public.walk_in_candidates(%L) where username = %L', id, 'flaky')), '0', 'not offered as a walk-in') from nn where i = 4;
select t.is(t.status(id, 'flaky'), 'confirmed', 'night 5 is unaffected') from nn where i = 5;
select t.is(t.act('ref', format('select past_no_shows from public.night_roster(%L) where username = %L', id, 'flaky')), '3', 'staff see past no-shows (testNoShowsFollowThePlayerToLaterNights)') from nn where i = 5;
-- Cancelling night 4 pushes the penalty to night 5 (cancelled nights don't count).
select t.act('ref', format('select public.cancel_night(%L)', id)) from nn where i = 4 \g /dev/null
select t.is(t.act('flaky', 'select public.no_show_status()')::jsonb -> 'sitting_out_night_ids' ->> 0, id::text, 'penalty moves to the next night that happens') from nn where i = 5;

-- testSixthNoShowTriggersAgainAndCancelledNightsAreSkipped
select t.reset(); select t.member('flaky'); select t.venue() \g /dev/null
truncate nn; insert into nn select i, t.night('2027-01-01 19:00-06'::timestamptz + i * interval '1 day') from generate_series(1, 12) i;
update public.game_nights set status = 'cancelled' where id = (select id from nn where i = 4);
insert into public.rsvps (game_night_id, profile_id, status, created_at) select id, t.uid('flaky'), 'noShow', now() from nn where i in (1, 2, 3, 5, 6, 7);
select t.is((select string_agg(nn.i::text, ',' order by nn.i) from private.sitting_out_nights(t.uid('flaky')) o join nn on nn.id = o), '5,8', 'testSixthNoShowTriggersAgainAndCancelledNightsAreSkipped');


-- Nights posted before the first season join it, so their no-shows keep counting.
select t.is(t.act('flaky', 'select public.no_show_status()')::jsonb ->> 'count', '6', 'before any season, every night counts');
select private.ensure_active_season(now()) \g /dev/null
select t.is(t.act('flaky', 'select public.no_show_status()')::jsonb ->> 'count', '6', 'and still does once Season 1 exists');

-- Closing nights out of order never undoes one they attended, or one they're checked in to.
select t.reset(); select t.member('flaky'), t.member('w_1'); select t.venue() \g /dev/null
truncate nn; insert into nn select i, t.night('2027-01-01 19:00-06'::timestamptz + i * interval '1 day', 1) from generate_series(1, 4) i;
select t.at('2027-01-01 12:00-06'); select t.act('flaky', format('select public.rsvp(%L)', id)) from nn \g /dev/null
select t.act('w_1', format('select public.rsvp(%L)', id)) from nn where i = 4 \g /dev/null
select t.at('2027-01-05 18:30-06'); select t.act('ref', format('select public.check_in(%L,%L)', id, t.uid('flaky'))) from nn where i = 4 \g /dev/null
select t.act('ref', format('select public.close_night(%L)', (select id from nn where i = x))) from unnest(array[1, 2, 3]) x \g /dev/null
select t.is(t.status(id, 'flaky') || ' ' || t.status(id, 'w_1'), 'confirmed waitlisted', 'already checked in: keeps the spot') from nn where i = 4;
select t.at('2027-01-05 20:00-06');
select t.act('ref', format('select public.reopen_night(%L)', id)) from nn where i = 3 \g /dev/null
select t.act('ref', format('select public.close_night(%L)', (select id from nn where i = x))) from unnest(array[4, 3]) x \g /dev/null
select t.is((select status || (checked_in_at is not null) from public.rsvps where game_night_id = nn.id and profile_id = t.uid('flaky')), 'confirmedtrue', 'already attended and closed: attendance stays') from nn where i = 4;
select t.reset(); select t.member('flaky'), t.member('w_1'); select t.venue() \g /dev/null
truncate nn; insert into nn select i, t.night('2027-01-01 19:00-06'::timestamptz + i * interval '1 day', 1) from generate_series(1, 4) i;
select t.at('2027-01-01 12:00-06'); select t.act('w_1', format('select public.rsvp(%L)', id)) from nn where i = 4 \g /dev/null
select t.act('flaky', format('select public.rsvp(%L)', id)) from nn \g /dev/null
select t.at('2027-01-05 20:00-06'); select t.act('ref', format('select public.close_night(%L)', (select id from nn where i = x))) from unnest(array[4, 1, 2, 3]) x \g /dev/null
select t.is(t.status(id, 'flaky'), 'waitlisted', 'a closed night''s waitlist record isn''t rewritten either') from nn where i = 4;
