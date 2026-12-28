-- Port of the season tests in MatchRecorderTests.swift and SeasonHistoryTests.swift.
select t.reset(); select t.member('gold', 480), t.member('rook', 40);
select private.make_season(1, now()) \g /dev/null
select t.is(t.act('ref', 'select public.start_new_season(1)')::jsonb ->> 'number', '2', 'Season 2 starts');
select t.is((select string_agg(number::text, ',') from public.seasons where is_active), '2', 'exactly one active season');
select t.is(t.rp('gold') || ',' || t.rp('rook'), '301,0', 'testNewSeasonSoftResetsAndRestoresPlacement: RP');
select t.is((select placement_games_remaining || last_rank from public.profiles where username = 'gold'), '5Silver II', 'placement restored, last rank updated');
select t.is((select string_agg(c.new_rank || ':' || s.number, ',') from public.rank_changes c join public.seasons s on s.id = c.season_id where reason = 'seasonReset'), 'Silver II:2', 'reset recorded in the new season, only for people whose rank changed');
select t.refused('ref', 'select public.start_new_season(1)', 'season_changed', 'a double tap can''t reset twice');
select t.refused('ref', 'select public.start_new_season(null)', 'season_changed', 'nor can one that doesn''t know there is a season');
select t.is(t.rp('gold'), 301::bigint, 'RP untouched by the refused reset');

-- testNewSeasonSavesFinalStandingsBeforeTheReset
select t.reset(); select t.member('top', 620), t.member('mid', 410), t.member('low', 150), t.member('rookie', 80, 3), t.member('casual', 0, 0, 'Casual');
select t.record('[["top","A",14,4,3,1,1],["low","A",6,4,3,1,1],["mid","B",9,4,3,1,1],["rookie","B",4,4,3,1,1]]', 'A') as m \gset
select t.rp('top') as topf, t.rp('mid') as midf \gset
select t.act('ref', 'select public.start_new_season(1)') \g /dev/null
select t.is((select string_agg(p.username || r.position, ',' order by r.position = 0, r.position) from public.season_results r join public.profiles p on p.id = r.profile_id), 'top1,mid2,low3,rookie0', 'final standings; placement players unplaced; Casual left out');
select t.is((select final_rank_points from public.season_results where position = 1), :topf::bigint, 'top''s final RP saved');
select t.is((select final_rank_points from public.season_results where position = 2), :midf::bigint, 'mid''s final RP saved');
select t.is((select max(ranked_player_count) from public.season_results), 3::bigint, '3 ranked players');
select t.is((select was_in_placement from public.season_results r where position = 0), true, 'rookie was in placement');
select t.ok(t.rp('top') < :topf, 'soft reset came after the snapshot');
select t.is((select final_rank_points - g.rp_delta from public.season_results r join public.games g using (profile_id) where r.position = 1), 620::bigint, 'season journey: final RP minus games gives the start (testPastSeasonJourneyEndsAtTheSavedFinalRP)');
-- testGamesFromFinishedSeasonsAreLocked
select t.refused('ref', format('select public.delete_game(%L)', (t.game(:'m','top')).id), 'past_season', 'finished season: delete refused');
select t.refused('ref', format('select public.update_game_stats(%L,1,1,1,1,1)', (t.game(:'m','top')).id), 'past_season', 'finished season: edit refused');
-- testSnapshotIsOnlyTakenOnce
select private.snapshot_season((select id from public.seasons where number = 1), now());
select t.is((select count(*) from public.season_results), 4::bigint, 'testSnapshotIsOnlyTakenOnce');

-- testStandingsSkipPlacementAndBreakTiesByName
select t.reset(); select t.member('bravo', 300), t.member('Alpha', 300), t.member('zed', 500), t.member('new1', 900, 2), t.member('a_x', 200), t.member('a1x', 200);
select private.make_season(1, now()) \g /dev/null
select t.act('ref', 'select public.start_new_season(1)') \g /dev/null
select t.is((select string_agg(p.username, ',' order by position) from public.season_results r join public.profiles p on p.id = r.profile_id where position > 0), 'zed,Alpha,bravo,a_x,a1x', 'ties by name, ignoring capitals, underscore before digits');
-- Someone who left mid-season still appears (they played), unplaced.
select t.reset(); select t.member('quit', 300), t.member('stay', 300);
select t.record('[["quit","A",9,4,3,1,1],["stay","B",9,4,3,1,1]]', 'A') as m \gset
select t.act('ref', format('select public.set_membership(%L, %L)', t.uid('quit'), 'Casual')) \g /dev/null
select t.act('ref', 'select public.start_new_season(1)') \g /dev/null
select t.is((select string_agg(p.username || position, ',' order by p.username) from public.season_results r join public.profiles p on p.id = r.profile_id), 'quit0,stay1', 'a player who left mid-season is kept, unplaced');
-- A brand-new league: nothing to end yet.
select t.reset();
select t.is(t.act('ref', 'select public.start_new_season(null)')::jsonb ->> 'number', '1', 'first season can be started by hand');
select t.throws('insert into public.seasons (number, name, start_at, end_at, is_active) values (9, ''x'', now(), now(), true)', '23505', 'the database itself refuses two active seasons');

-- testNightsFollowTheSeasonTheyArePlayedIn
create or replace function t.season_of(p_night uuid) returns text language sql stable security definer as $$
  select coalesce(s.name, 'none') from public.game_nights n left join public.seasons s on s.id = n.season_id where n.id = p_night $$;
select t.reset(); select t.member('aaa', 50), t.member('bbb', 50); select t.venue() \g /dev/null
select t.night(now() - interval '3 days') as played \gset
select t.night(now() + interval '3 days') as coming \gset
select t.is(t.season_of(:'coming'), 'none', 'no season yet');
select t.record('[["aaa","A",9,4,3,1,1],["bbb","B",9,4,3,1,1]]', 'A') as m \gset
select t.is(t.season_of(:'played') || ', ' || t.season_of(:'coming'), 'Season 1, Season 1', 'the first game creates Season 1 and waiting nights join it');
select t.act('ref', 'select public.start_new_season(1)') \g /dev/null
select t.is(t.season_of(:'played') || ', ' || t.season_of(:'coming'), 'Season 1, Season 2', 'after a rollover, only nights still to come move');
select t.reset(); select t.venue() \g /dev/null
select t.night(now() - interval '3 days') as played \gset
select t.act('ref', 'select public.start_new_season(null)') \g /dev/null
select t.is(t.season_of(:'played'), 'Season 1', 'Season 1 started by hand also takes in nights with no season');
