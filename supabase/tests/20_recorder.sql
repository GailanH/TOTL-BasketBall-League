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

-- testResavingAnOldGameNeverCreatesRP
select t.reset(); select t.member('xxx', 0), t.member('yyy', 50);
select t.record('[["xxx","A",10,5,4,1,2],["yyy","B",5,3,2,0,1]]', 'A') as m \gset
select t.ok(t.rp('xxx') > 0, 'testResavingAnOldGameNeverCreatesRP: won the first');
select t.record('[["xxx","A",0,0,0,0,0],["yyy","B",10,5,4,1,2]]', 'B') from generate_series(1, 3) \g /dev/null
select t.rp('yyy') as ybefore \gset
select t.is(t.rp('xxx'), 0::bigint, '…then lost everything');
select t.act('ref', format('select public.update_game_stats(%L,10,5,4,1,2)', (t.game(:'m','xxx')).id)) \g /dev/null
select t.is(t.rp('xxx') || ',' || t.rp('yyy'), '0,' || :'ybefore', '…re-saving the old win changes nobody');
select t.act('ref', format('select public.delete_game(%L)', (t.game(:'m','xxx')).id)) \g /dev/null
select t.is(t.rp('xxx'), 0::bigint, '…and deleting it leaves them at 0, not below');
-- testResavingAFlooredLossChangesNothing
select t.reset(); select t.member('www', 60), t.member('lll', 4);
select t.record('[["www","A",5,3,2,0,1],["lll","B",0,0,0,0,0]]', 'A') as m \gset
update public.profiles set rank_points = rank_points + 40 where username = 'lll';
select t.act('ref', format('select public.update_game_stats(%L,0,0,0,0,0)', (t.game(:'m','lll')).id)) \g /dev/null
select t.is(t.rp('lll') || ' ' || (t.game(:'m','lll')).rp_delta, '40 -4', 'testResavingAFlooredLossChangesNothing');
-- Editing a teammate doesn't touch a floored line either; editing the line itself re-scores it.
select t.act('ref', format('select public.update_game_stats(%L,6,3,2,0,1)', (t.game(:'m','www')).id)) \g /dev/null
select t.is(t.rp('lll') || ' ' || (t.game(:'m','lll')).rp_delta, '40 -4', 'an edit to someone else keeps the stored loss');
select t.act('ref', format('select public.update_game_stats(%L,5,3,2,0,1)', (t.game(:'m','lll')).id)) \g /dev/null
select t.is(t.rp('lll') || ' ' || (t.game(:'m','lll')).rp_delta, '37 -7', 'an edit that changes the line re-scores it from the RP without this game');
-- A player below 0 mid-edit is judged as a Rookie, so correcting someone else can't hand them the MVP.
select t.reset(); select t.member('xxx', 0), t.member('zzz', 50), t.member('opp', 50);
select t.record('[["xxx","A",5,3,2,0,1],["zzz","A",8,4,3,0,1],["opp","B",5,3,2,0,1]]', 'A') as m \gset
select t.record('[["xxx","A",0,0,0,0,0],["opp","B",5,3,2,0,1]]', 'B') \g /dev/null
select t.is(t.rp('xxx'), 0::bigint, 'below 0 mid-edit: they have since lost it all');
select t.act('ref', format('select public.update_game_stats(%L,9,4,3,0,1)', (t.game(:'m','opp')).id)) \g /dev/null
select t.is(t.rp('xxx') || coalesce((t.game(:'m','xxx')).award, '-') || (t.game(:'m','zzz')).award, '0-MVP', 'below 0 mid-edit: scored as a Rookie, MVP stays put');

-- testUnknownNightIsRejectedWithoutChanges
select t.reset(); select t.member('aaa', 50), t.member('bbb', 50);
select t.throws(format($$select t.record('[["aaa","A",1,0,0,0,0],["bbb","B",0,0,0,0,0]]', 'A', null, %L)$$, gen_random_uuid()), 'unknown_night', 'testUnknownNightIsRejectedWithoutChanges');
select t.is(t.rp('aaa') || ' ' || (select count(*) from public.seasons), '50 0', '…no RP and no season');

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
