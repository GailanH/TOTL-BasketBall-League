-- The 41-game sample league from DebugTools/SampleLeague.swift, replayed through record_match,
-- must end where Tests/SampleLeagueTests.swift says it does.
\set gen `echo $TOTL_WORK/gen`
select t.reset();
\i :gen/sample.sql
select t.is((select count(*) from public.matches), 41::bigint, '41 games recorded');
\i :gen/sample_expected.sql
select t.is((select placement_games_remaining from public.profiles where username = 'rookie_ray'), 0, 'rookie_ray finished placement');
select t.is((select count(*) from public.seasons), 1::bigint, 'all in Season 1');
select t.ok(not exists (select 1 from public.games g join public.matches m on m.id = g.match_id group by m.id having count(*) filter (where award = 'MVP') <> 1 or count(*) filter (where award = 'SVP') <> 1), 'every game has exactly one MVP and one SVP');
