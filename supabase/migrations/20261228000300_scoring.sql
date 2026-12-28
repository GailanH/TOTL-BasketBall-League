-- TOTL backend, part 3: scoring. A line-by-line port of RankSystem.swift and MatchScoring.swift.
-- Pure: nothing here changes data. bigint division truncates toward zero, like Swift's Int64.

create type private.participant as (
  team text, points bigint, rebounds bigint, assists bigint, blocks bigint, steals bigint,
  rank text, is_placement boolean
);

create function private.rank_name(p_points bigint) returns text
language sql stable set search_path = '' as $$
  select coalesce((select name from public.rank_tiers where p_points between min_points and max_points), 'Unranked')
$$;

create function private.soft_reset_points(p_points bigint) returns bigint
language sql stable set search_path = '' as $$
  select min_points from public.rank_tiers
  where idx = greatest(0, coalesce((select idx from public.rank_tiers where p_points between min_points and max_points), 0)
                          - (select soft_reset_tier_drop from public.competitive_rules))
$$;

create function private.stat_score(p_value bigint, p_average bigint) returns bigint
language sql stable set search_path = '' as $$
  select case
    when p_value > p_average then least((p_value - p_average) * r.gain_per_stat_unit, r.per_stat_gain_cap)
    when p_value < p_average then greatest((p_value - p_average) * r.loss_per_stat_unit, -r.per_stat_loss_cap)
    else 0 end
  from public.competitive_rules r
$$;

create function private.performance_score(p private.participant) returns bigint
language sql stable set search_path = '' as $$
  -- An unknown rank scores against all-zero averages, like Swift's `?? StatLine()`.
  select private.stat_score((p).points,   coalesce(t.avg_points, 0))
       + private.stat_score((p).rebounds, coalesce(t.avg_rebounds, 0))
       + private.stat_score((p).assists,  coalesce(t.avg_assists, 0))
       + private.stat_score((p).blocks,   coalesce(t.avg_blocks, 0))
       + private.stat_score((p).steals,   coalesce(t.avg_steals, 0))
  from (select 1) one left join public.rank_tiers t on t.name = (p).rank
$$;

-- Metals between the winners' highest player and the losers' lowest, when every winner is in a
-- lower metal than every loser; otherwise 0.
create function private.underdog_gap(p private.participant[], p_winner text) returns bigint
language sql stable set search_path = '' as $$
  select coalesce(greatest(0, min(t.metal) filter (where u.team <> p_winner)
                            - max(t.metal) filter (where u.team = p_winner)), 0)::bigint
  from unnest(p) u join public.rank_tiers t on t.name = u.rank
$$;

-- One row per participant, in the order given. MVP/SVP come out of the stats and nothing else:
-- there is deliberately no way to pass them in (ROADMAP D13).
create function private.score_match(p private.participant[], p_winner text)
returns table (ord integer, won boolean, award text, performance bigint, rp_change bigint, underdog_bonus bigint)
language sql stable set search_path = '' as $$
  with lines as (
    select u.ord::integer as ord, u.team, u.points, u.is_placement, (u.team = p_winner) as won,
           private.performance_score(p[u.ord]) as perf
    from unnest(p) with ordinality
      as u(team, points, rebounds, assists, blocks, steals, rank, is_placement, ord)
  ), ranked as (
    -- Best performance, then more points, then whoever is listed first.
    select l.*, row_number() over (partition by l.team order by l.perf desc, l.points desc, l.ord) = 1 as is_best
    from lines l
  ), parts as (
    select k.*, r as rules,
           least(greatest(k.perf, -r.game_loss_cap), r.game_gain_cap) / r.performance_divisor as stat_part,
           least(private.underdog_gap(p, p_winner) * r.underdog_bonus_per_metal, r.underdog_bonus_cap) as underdog
    from ranked k cross join public.competitive_rules r
  ), changed as (
    select x.*,
      greatest(
        case
          when x.won then
            least(greatest((x.rules).win_bonus + x.stat_part, (x.rules).winner_minimum_gain)
                  + case when x.is_best then (x.rules).mvp_bonus else 0 end
                  + x.underdog, (x.rules).game_gain_cap)
          when x.is_best then
            least(-(x.rules).svp_loss_penalty + x.stat_part, (x.rules).svp_max_gain)
          else
            least(-(x.rules).loss_penalty + x.stat_part, 0)
        end, -(x.rules).max_game_loss) as change
    from parts x
  )
  select c.ord, c.won,
         case when c.is_best and c.won then 'MVP' when c.is_best then 'SVP' end,
         c.perf,
         c.change * case when c.is_placement then (c.rules).placement_multiplier else 1 end,
         case when c.won then c.underdog else 0 end
  from changed c order by c.ord
$$;

-- GameStatBounds.validate: a readable problem, or null.
create function private.stat_problem(p_points bigint, p_rebounds bigint, p_assists bigint, p_blocks bigint, p_steals bigint)
returns text language sql stable set search_path = '' as $$
  select case
    when p_points is null or p_rebounds is null or p_assists is null or p_blocks is null or p_steals is null
      then 'Every stat needs a whole number.'
    when least(p_points, p_rebounds, p_assists, p_blocks, p_steals) < 0 then 'Stats can''t be negative.'
    when p_points   > r.max_points   then format('Points can''t exceed %s in a single game.', r.max_points)
    when p_rebounds > r.max_rebounds then format('Rebounds can''t exceed %s in a single game.', r.max_rebounds)
    when p_assists  > r.max_assists  then format('Assists can''t exceed %s in a single game.', r.max_assists)
    when p_blocks   > r.max_blocks   then format('Blocks can''t exceed %s in a single game.', r.max_blocks)
    when p_steals   > r.max_steals   then format('Steals can''t exceed %s in a single game.', r.max_steals)
  end from public.competitive_rules r
$$;
