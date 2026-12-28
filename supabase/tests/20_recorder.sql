-- Port of MatchRecorderTests.swift, through the real API functions as a staff member.
\set basic '[["aa1","A",10,5,4,1,2],["aa2","A",5,3,2,0,1],["bb1","B",9,4,3,0,1],["bb2","B",0,0,0,0,0]]'
create or replace function t.four() returns void language sql as $$ select t.reset(); select t.member(n, 50) from unnest(array['aa1','aa2','bb1','bb2']) n $$;
create or replace function t.rps4() returns text language sql as $$ select concat_ws(',', t.rp('aa1'), t.rp('aa2'), t.rp('bb1'), t.rp('bb2')) $$;

select t.four();
select t.record(:'basic', 'A') as m \gset
select t.is(t.rps4(), '76,60,49,25', 'testRecordAppliesRPAndAwards: RP');
select t.is((select string_agg(g.rp_delta || ':' || coalesce(g.award,'-') || ':' || g.won, ' ' order by p.username) from public.games g join public.profiles p on p.id = g.profile_id), '26:MVP:true 10:-:true -1:SVP:false -25:-:false', 'testRecordAppliesRPAndAwards: lines');
select t.is((select number || ' ' || name || ' ' || is_active from public.seasons), '1 Season 1 true', 'first game starts Season 1');
select t.is((select end_at from public.seasons), (select ((start_at at time zone 'America/Chicago') + interval '3 months') at time zone 'America/Chicago' from public.seasons), 'a season is scheduled for 3 months');

select t.reset(); select t.member('win', 50), t.member('lose', 4);
select t.record('[["win","A",5,3,2,0,1],["lose","B",0,0,0,0,0]]', 'A') as m \gset
select t.is(t.rp('lose'), 0::bigint, 'testRPNeverGoesBelowZero');
select t.is((t.game(:'m', 'lose')).rp_delta, -4::bigint, 'delta reflects the floor');

select t.reset(); select t.member('newbie', 0, 5), t.member('other', 50);
select t.record('[["newbie","A",10,5,4,1,2],["other","B",5,3,2,0,1]]', 'A') as m \gset
select t.is(t.rp('newbie'), 52::bigint, 'testPlacementDoublesAndCountsDown: RP');
select t.is((select placement_games_remaining from public.profiles where username = 'newbie'), 4, 'placement counts down');
select t.is((t.game(:'m', 'newbie')).is_placement, true, 'line marked as placement');

select t.reset(); select t.member('casual', 50, 0, 'Casual'), t.member('other', 50), t.member('q_q', 50);
select t.throws($$select t.record('[["casual","A",5,3,2,0,1],["other","B",5,3,2,0,1]]', 'A')$$, 'not_competitive', 'testCasualPlayersAreRejected');
select t.throws($$select t.record('[["other","A",5,3,2,0,1]]', 'A')$$, 'invalid_lineup', 'testOneTeamOnlyIsRejected');
select t.throws($$select t.record('[["other","A",5,3,2,0,1],["other","B",5,3,2,0,1],["q_q","B",5,3,2,0,1]]', 'A')$$, 'duplicate_player', 'testDuplicatePlayerIsRejected');
select t.throws($$select t.record('[["other","A",151,3,2,0,1],["q_q","B",5,3,2,0,1]]', 'A')$$, 'invalid_stats', '151 points is refused');
select t.throws($$select t.record('[["other","A",5,-3,2,0,1],["q_q","B",5,3,2,0,1]]', 'A')$$, 'invalid_stats', 'negative stats are refused');
select t.throws($$select t.record('[["other","A",5.5,3,2,0,1],["q_q","B",5,3,2,0,1]]', 'A')$$, '22P02', 'fractional stats are refused');
select t.throws($$select t.record('[["nobody","A",5,3,2,0,1],["q_q","B",5,3,2,0,1]]', 'A')$$, 'unknown_player', 'unknown player is refused');
select t.throws($$select t.record('[["other","C",5,3,2,0,1],["other","A",5,3,2,0,1],["q_q","B",5,3,2,0,1]]', 'A')$$, 'invalid_lineup', 'team C is refused');
select t.throws($$select t.record('[["other","A",5,3,2,0,1],["q_q","B",5,3,2,0,1]]', 'C')$$, 'invalid_game', 'winner C is refused');
select t.is((select count(*) from public.matches) + (select count(*) from public.games) + (select count(*) from public.seasons), 0::bigint, 'refused games leave nothing behind');
select t.is(t.rp('other'), 50::bigint, 'refused games change no RP');

select t.four();
select t.record(:'basic', 'A') as m \gset
select t.act('ref', format('select public.update_game_stats(%L,9,4,3,0,1)', (t.game(:'m','bb1')).id)) \g /dev/null
select t.is(t.rps4(), '76,60,49,25', 'testEditingWithSameStatsChangesNothing');
select t.act('ref', format('select public.update_game_stats(%L,20,8,5,1,2)', (t.game(:'m','aa2')).id)) \g /dev/null
select t.is(t.rps4(), '71,82,49,25', 'testEditingCanMoveMVP: RP');
select t.is(coalesce((t.game(:'m','aa1')).award,'-') || (t.game(:'m','aa2')).award, '-MVP', 'testEditingCanMoveMVP: award');
select t.refused('ref', format('select public.update_game_stats(%L,151,8,5,1,2)', (t.game(:'m','aa2')).id), 'invalid_stats', 'edits keep the stat limits');
select t.is(t.rps4(), '71,82,49,25', 'a refused edit changes nothing');

select t.reset(); select t.member('aaa', 50, 5), t.member('bbb', 50, 5);
select t.record('[["aaa","A",10,5,4,1,2],["bbb","B",0,0,0,0,0]]', 'A') as m \gset
select t.ok(t.rp('aaa') <> 50, 'game counted before the delete');
select t.act('ref', format('select public.delete_game(%L)', (t.game(:'m','bbb')).id)) \g /dev/null
select t.is(t.rp('aaa') || ',' || t.rp('bbb'), '50,50', 'testDeletingLastPlayerOnATeamRemovesTheWholeGame: RP');
select t.is((select string_agg(placement_games_remaining::text, ',') from public.profiles where username in ('aaa','bbb')), '5,5', 'placement games given back');
select t.is((select count(*) from public.matches) + (select count(*) from public.games), 0::bigint, 'match and lines removed');

select t.four();
select t.record(:'basic', 'A') as m \gset
select t.act('ref', format('select public.delete_game(%L)', (t.game(:'m','aa1')).id)) \g /dev/null
select t.is(t.rps4(), '50,65,49,25', 'testDeletingOneLineRescoresTheRest');
select t.is((t.game(:'m','aa2')).award, 'MVP', 'a2 becomes MVP');

-- Full ties go to the alphabetically first username, whatever order staff entered them in,
-- because MatchRecorder sorts lines by username before scoring.
select t.reset(); select t.member('zed', 50), t.member('abe', 50), t.member('opp', 50), t.member('Zoe', 50);
select t.record('[["zed","A",6,3,2,0,1],["abe","A",6,3,2,0,1],["opp","B",5,3,2,0,1]]', 'A') as m \gset
select t.is((t.game(:'m','abe')).award, 'MVP', 'full tie: alphabetical, not first listed (as in Swift)');
select t.record('[["abe","A",6,3,2,0,1],["Zoe","A",6,3,2,0,1],["opp","B",5,3,2,0,1]]', 'A') as m \gset
select t.is((t.game(:'m','Zoe')).award, 'MVP', 'full tie: capitals sort first (as in Swift)');

-- Known Swift quirk, matched: re-saving an older game can create RP once a player has been at 0.
select t.reset(); select t.member('dip', 10), t.member('opp', 300);
select t.record('[["dip","A",5,3,2,0,1],["opp","B",12,5,3,1,2]]', 'A') as m \gset
select t.is(t.rp('dip'), 35::bigint, 'floor quirk: 10 + win 10 + MVP 5 + underdog 10');
select t.record('[["dip","B",0,0,0,0,0],["opp","A",12,5,3,1,2]]', 'A') from generate_series(1, 3) \g /dev/null
select t.is(t.rp('dip'), 0::bigint, 'floor quirk: losses take them to 0');
select t.act('ref', format('select public.update_game_stats(%L,5,3,2,0,1)', (t.game(:'m','dip')).id)) \g /dev/null
select t.is(t.rp('dip'), 25::bigint, 'floor quirk: re-saving the old win unchanged lifts them from 0 to 25 (as in Swift)');

-- Rank changes
select t.reset(); select t.member('up1', 95), t.member('opp', 105);
select t.record('[["up1","A",5,3,2,0,1],["opp","B",0,0,0,0,0]]', 'A', '2026-09-07 18:00-05') as m \gset
select t.is((select string_agg(p.username || '>' || c.new_rank || ':' || c.reason, ' ' order by p.username) from public.rank_changes c join public.profiles p on p.id = c.profile_id where c.reason is not null), 'opp>Rookie:game up1>Bronze III:game', 'rank changes recorded both ways');
select t.ok((select bool_and(changed_at = '2026-09-07 18:00-05' and season_id is not null) from public.rank_changes where reason = 'game'), 'rank changes carry the game date and season');
select t.is((select last_rank from public.profiles where username = 'up1'), 'Bronze III', 'last rank follows');

-- The same game sent twice (a retry after a dropped connection) counts once.
select t.four(); select gen_random_uuid() as id \gset
select t.act('ref', format('select public.record_match(%L,%L,%L)', :'id', t.lines(:'basic'), 'A')) \g /dev/null
select t.is(t.act('ref', format('select public.record_match(%L,%L,%L) ->> %L', :'id', t.lines(:'basic'), 'A', 'already_recorded')), 'true', 'a retry is recognized');
select t.is(t.rps4(), '76,60,49,25', 'a retry changes no RP');
-- Nothing in the request can choose the award or the RP (D13).
select t.four();
select t.act('ref', format('select public.record_match(%L,%L,%L)', gen_random_uuid(), (select jsonb_agg(l || '{"award":"MVP","rp_delta":999,"won":true,"is_placement":true}') from jsonb_array_elements(t.lines(:'basic')) l), 'A')) \g /dev/null
select t.is(t.rps4() || (select string_agg(coalesce(award,'-'), '' order by p.username) from public.games g join public.profiles p on p.id = g.profile_id), '76,60,49,25MVP-SVP-', 'award and RP fields in the request are ignored');
