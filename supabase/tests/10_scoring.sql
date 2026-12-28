-- Port of MatchScoringTests.swift and the scoring half of RankSystemTests.swift.
\set gen `echo $TOTL_WORK/gen`
\i :gen/constants.sql

-- '[["A",pts,reb,ast,blk,stl,"rank",placement], ...]'
create or replace function t.parts(p jsonb) returns private.participant[] language sql stable as $$
  select array_agg(row(l ->> 0, (l ->> 1)::bigint, (l ->> 2)::bigint, (l ->> 3)::bigint, (l ->> 4)::bigint, (l ->> 5)::bigint,
    coalesce(l ->> 6, 'Rookie'), coalesce((l ->> 7)::boolean, false))::private.participant order by o)
  from jsonb_array_elements(p) with ordinality x(l, o) $$;
create or replace function t.avg(p_team text, p_rank text) returns jsonb language sql stable as $$
  select jsonb_build_array(p_team, avg_points, avg_rebounds, avg_assists, avg_blocks, avg_steals, name) from public.rank_tiers where name = p_rank $$;
create or replace function t.rps(p jsonb, w text) returns text language sql stable as $$
  select string_agg(rp_change::text, ',' order by ord) from private.score_match(t.parts(p), w) $$;
create or replace function t.awards(p jsonb, w text) returns text language sql stable as $$
  select string_agg(coalesce(award, '-'), ',' order by ord) from private.score_match(t.parts(p), w) $$;
create or replace function t.bonus(p jsonb, w text) returns text language sql stable as $$
  select string_agg(underdog_bonus::text, ',' order by ord) from private.score_match(t.parts(p), w) $$;
create or replace function t.perf(p jsonb) returns bigint language sql stable as $$ select private.performance_score((t.parts(jsonb_build_array(p)))[1]) $$;

\set basic '[["A",10,5,4,1,2],["A",5,3,2,0,1],["B",9,4,3,0,1],["B",0,0,0,0,0]]'
select t.is(t.rps(:'basic', 'A'), '26,10,-1,-25', 'testBasicGame RP');
select t.is(t.awards(:'basic', 'A'), 'MVP,-,SVP,-', 'testBasicGame awards');
select t.is((select string_agg(won::text, ',' order by ord) from private.score_match(t.parts(:'basic'), 'A')), 'true,true,false,false', 'testBasicGame won');
select t.is((select string_agg(performance::text, ',' order by ord) from private.score_match(t.parts(:'basic'), 'A')), '22,0,12,-22', 'testBasicGame performance');
select t.ok((select bool_and(rp_change > 0) from private.score_match(t.parts('[["A",0,0,0,0,0],["A",0,0,0,0,0],["B",0,0,0,0,0]]'), 'A') where won), 'testEveryWinnerGains');
select t.is(t.rps('[["A",30,10,8,2,3],["B",20,8,6,2,3],["B",15,6,5,1,2]]', 'A') || ' ' || t.awards('[["A",30,10,8,2,3],["B",20,8,6,2,3],["B",15,6,5,1,2]]', 'A'), '39,5,0 MVP,SVP,-', 'testLosersOtherThanSVPNeverGain');
select t.is(t.rps('[["A",20,8,5,1,2],["B",2,1,1,0,0],["B",0,0,0,0,0]]', 'A'), '32,-14,-25', 'testSVPLosesWhenEveryLoserPlayedBadly');
select t.is(split_part(t.rps('[["A",99,99,99,99,99],["B",5,3,2,0,1]]', 'A'), ',', 1), '40', 'testWinnerGainIsBounded');
select t.is(t.rps('[["A",5,3,2,0,1],["B",30,10,8,2,3],["B",0,0,0,0,0]]', 'A'), '15,5,-25', 'testGreatSVPGameCanGainALittle');
select t.is(t.rps('[["A",5,3,2,0,1],["A",5,3,2,0,1],["B",5,3,2,0,1],["B",5,3,2,0,1]]', 'A'), '15,10,-7,-15', 'testAverageLossCostsMoreThanAverageWinEarns');
select t.is(t.rps('[["A",10,5,4,1,2,"Rookie",true],["B",0,0,0,0,0,"Rookie",true]]', 'A'), '52,-34', 'testPlacementDoublesGainsAndLosses');
select t.is(t.rps('[["A",18,9,6,2,4,"Elite"],["A",10,5,3,1,2],["B",5,3,2,0,1]]', 'A') || ' ' || t.awards('[["A",18,9,6,2,4,"Elite"],["A",10,5,3,1,2],["B",5,3,2,0,1]]', 'A'), '10,25,-7 -,MVP,SVP', 'testMVPUsesPerformanceAgainstOwnTier');
select t.is(t.awards('[["A",5,4,2,0,1],["A",6,3,2,0,1],["B",5,3,2,0,1]]', 'A'), '-,MVP,SVP', 'testTieGoesToMorePoints');
select t.is(t.awards('[["A",6,3,2,0,1],["A",6,3,2,0,1],["B",5,3,2,0,1]]', 'A'), 'MVP,-,SVP', 'testTieGoesToFirstListed');

-- Underdog wins
select t.is(t.rps(x, 'A') || ' ' || t.bonus(x, 'A'), '20,15,15,-7,-15,-15 5,5,5,0,0,0', 'testThreeSilversBeatingThreeGoldsIsAnUnderdogWin')
  from (select jsonb_build_array(t.avg('A','Silver I'), t.avg('A','Silver I'), t.avg('A','Silver I'), t.avg('B','Gold III'), t.avg('B','Gold III'), t.avg('B','Gold III')) x) q;
select t.is(t.rps(x, 'A') || ' ' || t.bonus(x, 'A'), '10,10,15,-7,-15,-15 0,0,0,0,0,0', 'testOneGoldOnTheWinningTeamMeansNoUnderdogBonus')
  from (select jsonb_build_array(t.avg('A','Silver I'), t.avg('A','Silver I'), t.avg('A','Gold III'), t.avg('B','Gold III'), t.avg('B','Gold III'), t.avg('B','Gold III')) x) q;
select t.is(private.underdog_gap(t.parts(jsonb_build_array(t.avg('A','Silver I'), t.avg('B','Gold III'))), 'B'), 0::bigint, 'testFavoritesWinningIsNotAnUnderdogWin');
select t.is(private.underdog_gap(t.parts(jsonb_build_array(t.avg('A','Silver III'), t.avg('A','Silver I'), t.avg('A','Silver II'), t.avg('B','Gold III'), t.avg('B','Gold I'), t.avg('B','Diamond III'))), 'A'), 1::bigint, 'testMixedHigherTeamStillCountsWhenAllAreAboveTheWinners');
select t.is(private.underdog_gap(t.parts(x), 'A') || ' ' || t.bonus(x, 'A') || ' ' || t.rps(x, 'A'), '2 10,10,0,0 25,20,-15,-7', 'testTwoMetalGapPaysTen')
  from (select jsonb_build_array(t.avg('A','Bronze I'), t.avg('A','Bronze II'), t.avg('B','Gold III'), t.avg('B','Gold I')) x) q;
select t.is(private.underdog_gap(t.parts(x), 'A') || ' ' || t.bonus(x, 'A'), '4 10,0', 'testBonusIsCappedAtTenForAnyGap')
  from (select jsonb_build_array(t.avg('A','Rookie'), t.avg('B','Diamond II')) x) q;
select t.is(substr(t.rps(jsonb_build_array(t.avg('A','Bronze I'), t.avg('A','Bronze I'), t.avg('B','Gold I'), t.avg('B','Gold I')), 'A'), 7),
            substr(t.rps(jsonb_build_array(t.avg('A','Gold I'), t.avg('A','Gold I'), t.avg('B','Gold I'), t.avg('B','Gold I')), 'A'), 7), 'testFavoritesLoseOnlyTheNormalAmount');

-- RankSystemTests
select t.is(private.rank_name(p), w, 'rank at ' || p) from (values (0::bigint,'Rookie'),(100,'Rookie'),(101,'Bronze III'),(501,'Gold I'),(550,'Gold I'),(551,'Diamond III'),(701,'Elite'),(10000,'Elite'),(9223372036854775807,'Elite'),(-1,'Unranked')) v(p, w);
select t.is((select string_agg(metal::text, '' order by idx) from public.rank_tiers), '01112223334445', 'testMetalGroups');
select t.ok(not exists (select 1 from public.rank_tiers a join public.rank_tiers b on b.idx = a.idx + 1 where b.min_points <> a.max_points + 1), 'testTiersAreContiguous');
select t.is(t.perf(t.avg('A','Rookie')), 0::bigint, 'testExactAverageScoresZero');
select t.is(t.perf('["A",40,3,2,0,1]'), 15::bigint, 'testSingleStatIsCappedPerStat');
select t.is(t.perf('["A",99,99,99,99,99]'), 75::bigint, 'testBaseRPCapsAtGameGainCap (performance)');
select t.is(t.perf('["A",0,0,0,0,0,"Gold I"]'), -41::bigint, 'testBaseRPCapsAtGameLossCap (performance)');
select t.is(t.perf('["A",10,5,4,1,2]'), 22::bigint, 'testMixedLine');
select t.is(private.soft_reset_points(p), w, 'soft reset from ' || p) from (values (480::bigint,301::bigint),(5000,551),(260,101),(0,0),(120,0),(210,0)) v(p, w);
-- Swift: -15 / 2 == -7, not -8.
select t.is((-15::bigint) / 2::bigint, -7::bigint, 'division truncates toward zero like Swift');
-- Today's numbers can never exceed the per-game cap (10+25+5+10 = 50), so raise one to prove the
-- cap is applied last, after the MVP and underdog bonuses, as in Swift.
begin;
update public.competitive_rules set win_bonus = 20;
select t.is(t.rps('[["A",99,99,99,99,99,"Rookie"],["A",99,99,99,99,99,"Rookie",true],["B",0,0,0,0,0,"Gold I"]]', 'A'), '50,100,-17', 'clamp order: cap after bonuses, then placement doubles');
\i tests/rollback.inc
