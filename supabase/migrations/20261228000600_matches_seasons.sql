-- TOTL backend, part 6: recording games and rolling seasons. Mirrors MatchRecorder.swift,
-- SeasonManager.swift and SeasonHistory.swift. The only code that changes anyone's RP.

create function private.make_season(p_number bigint, p_start timestamptz) returns uuid
language sql volatile set search_path = '' as $$
  -- The scheduled end is 3 calendar months later in league time.
  insert into public.seasons (number, name, start_at, end_at, is_active)
  select p_number, 'Season ' || p_number, p_start,
         ((p_start at time zone s.time_zone) + make_interval(months => r.season_length_months)) at time zone s.time_zone, true
  from public.league_settings s cross join public.competitive_rules r
  returning id
$$;

create function private.ensure_active_season(p_now timestamptz) returns uuid
language plpgsql volatile set search_path = '' as $$
declare v_id uuid := private.active_season_id();
begin
  if v_id is not null then return v_id; end if;
  v_id := private.make_season(coalesce((select max(number) from public.seasons), 0) + 1, p_now);
  -- Nights posted before the first season belong to it, so their no-shows count.
  update public.game_nights set season_id = v_id where season_id is null;
  return v_id;
end $$;

create function private.record_rank_change(p_profile_id uuid, p_old_rank text, p_season_id uuid, p_reason text, p_at timestamptz)
returns boolean language plpgsql volatile set search_path = '' as $$
declare v_new text;
begin
  select private.rank_name(rank_points) into v_new from public.profiles where id = p_profile_id;
  if v_new = p_old_rank then return false; end if;
  insert into public.rank_changes (profile_id, season_id, new_rank, reason, changed_at)
  values (p_profile_id, p_season_id, v_new, p_reason, p_at);
  update public.profiles set last_rank = v_new where id = p_profile_id;
  return true;
end $$;

-- Locks everyone in a match, always in the same order.
create function private.lock_match_players(p_match_id uuid) returns void
language plpgsql volatile set search_path = '' as $$
begin
  perform 1 from public.profiles p
  where p.id in (select profile_id from public.games where match_id = p_match_id)
  order by p.id for no key update;
end $$;

-- {profile id: rank name} as things stand now.
create function private.match_ranks(p_match_id uuid) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_object_agg(p.id, private.rank_name(p.rank_points)), '{}'::jsonb)
  from public.games g join public.profiles p on p.id = g.profile_id where g.match_id = p_match_id
$$;

-- Everyone's RP right now, {profile id: RP}: the starting point for scoring a new game.
create function private.match_points(p_match_id uuid) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_object_agg(p.id, p.rank_points), '{}'::jsonb)
  from public.games g join public.profiles p on p.id = g.profile_id where g.match_id = p_match_id
$$;

-- Scores a match for players standing at p_points. Lines are ordered by username, byte by byte,
-- because that's what MatchRecorder.games(in:) does (it decides full MVP ties). Someone below 0
-- (possible mid-edit) is judged as a Rookie.
create function private.score_recorded_match(p_match_id uuid, p_points jsonb)
returns table (game_id uuid, won boolean, award text, rp_change bigint)
language plpgsql stable set search_path = '' as $$
declare v_games uuid[]; v_lines private.participant[];
begin
  select array_agg(g.id order by p.username collate "C"),
         array_agg(row(g.team, g.points, g.rebounds, g.assists, g.blocks, g.steals,
                       private.rank_name(greatest(0, (p_points ->> p.id::text)::bigint)), g.is_placement)::private.participant
                   order by p.username collate "C")
    into v_games, v_lines
  from public.games g join public.profiles p on p.id = g.profile_id where g.match_id = p_match_id;
  return query select v_games[s.ord], s.won, s.award, s.rp_change
    from private.score_match(v_lines, (select winning_team from public.matches where id = p_match_id)) s;
end $$;

-- Scores every line from p_points and saves the result. p_previous, for edits, is what each line
-- was worth before: {line id: {"scored": change before the 0 floor, "stored": change saved}}. A
-- line the edit didn't affect keeps its stored change exactly.
create function private.apply_match(p_match_id uuid, p_points jsonb, p_previous jsonb default '{}') returns void
language plpgsql volatile set search_path = '' as $$
declare v record; v_game public.games; v_old bigint; v_new bigint; v_change bigint;
begin
  for v in select * from private.score_recorded_match(p_match_id, p_points) loop
    select * into v_game from public.games where id = v.game_id;
    v_old := (p_points ->> v_game.profile_id::text)::bigint;
    v_change := case when (p_previous -> v.game_id::text ->> 'scored')::bigint = v.rp_change
                     then (p_previous -> v.game_id::text ->> 'stored')::bigint else v.rp_change end;
    v_new := greatest(0, v_old + v_change);
    update public.profiles set rank_points = v_new,
      placement_games_remaining = case when v_game.is_placement then greatest(0, placement_games_remaining - 1)
                                       else placement_games_remaining end
    where id = v_game.profile_id;
    -- The real change (the 0 floor can clamp it), so it can be reversed.
    update public.games set won = v.won, award = v.award, rp_delta = v_new - v_old where id = v.game_id;
  end loop;
end $$;

-- Gives placement games back and returns everyone's RP without this match. That can be below 0
-- for a player who has since hit the floor; flooring it here would hand them RP when the match is
-- applied again. It is only ever passed along: profiles.rank_points itself never goes negative.
create function private.unapply_match(p_match_id uuid) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare v_points jsonb;
begin
  select coalesce(jsonb_object_agg(p.id, p.rank_points - g.rp_delta), '{}'::jsonb) into v_points
  from public.games g join public.profiles p on p.id = g.profile_id where g.match_id = p_match_id;
  update public.profiles p set placement_games_remaining =
    least((select placement_games from public.competitive_rules), p.placement_games_remaining + 1)
  from public.games g where g.match_id = p_match_id and g.profile_id = p.id and g.is_placement;
  return v_points;
end $$;

-- Rank-change records for everyone in the match, and the summary the app shows.
create function private.finish_match(p_match_id uuid, p_ranks_before jsonb) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare v_match public.matches; v record; v_changed boolean; v_out jsonb := '[]'; v_gap bigint; v_bonus bigint;
begin
  select * into v_match from public.matches where id = p_match_id;
  select private.underdog_gap(array_agg(row(g.team, g.points, g.rebounds, g.assists, g.blocks, g.steals,
           coalesce(p_ranks_before ->> g.profile_id::text, 'Rookie'), g.is_placement)::private.participant), v_match.winning_team)
    into v_gap from public.games g where g.match_id = p_match_id;
  select least(v_gap * underdog_bonus_per_metal, underdog_bonus_cap) into v_bonus from public.competitive_rules;
  for v in
    select g.id as game_id, g.profile_id, g.won, g.award, g.rp_delta, p.username, p.rank_points
    from public.games g join public.profiles p on p.id = g.profile_id
    where g.match_id = p_match_id order by p.username collate "C"
  loop
    v_changed := private.record_rank_change(v.profile_id,
      coalesce(p_ranks_before ->> v.profile_id::text, private.rank_name(v.rank_points)), v_match.season_id, 'game', v_match.played_at);
    v_out := v_out || jsonb_build_object('game_id', v.game_id, 'profile_id', v.profile_id, 'username', v.username,
      'won', v.won, 'award', v.award, 'rp_delta', v.rp_delta, 'new_rank', private.rank_name(v.rank_points),
      'rank_changed', v_changed, 'underdog_bonus', case when v.won then v_bonus else 0 end);
  end loop;
  return v_out;
end $$;

-- What was recorded, for a repeated request.
create function private.match_summary(p_match_id uuid) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('game_id', g.id, 'profile_id', p.id, 'username', p.username, 'won', g.won,
           'award', g.award, 'rp_delta', g.rp_delta, 'new_rank', private.rank_name(p.rank_points))
           order by p.username collate "C"), '[]'::jsonb)
  from public.games g join public.profiles p on p.id = g.profile_id where g.match_id = p_match_id
$$;

-- Records one game. p_lines: [{"profile_id", "team": "A"|"B", "points", "rebounds", "assists",
-- "blocks", "steals"}, ...]. There is no field for an award or for RP; extra fields are ignored.
-- The app makes up p_match_id once per game and sends the same one if it has to retry, so a
-- dropped connection can never count a game twice.
create function public.record_match(p_match_id uuid, p_lines jsonb, p_winner text,
                                    p_played_at timestamptz default null, p_game_night_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := private.require_staff(); v_at timestamptz := coalesce(p_played_at, private.now());
  v record; v_seen uuid[] := '{}'; v_profile public.profiles; v_problem text; v_season uuid; v_night uuid; v_ranks jsonb;
begin
  perform private.lock_league();
  if p_match_id is null then perform private.refuse('invalid_game', 'The game needs an id.'); end if;
  if exists (select 1 from public.matches where id = p_match_id) then
    return jsonb_build_object('match_id', p_match_id, 'already_recorded', true, 'results', private.match_summary(p_match_id));
  end if;
  if p_winner is null or p_winner not in ('A', 'B') then perform private.refuse('invalid_game', 'Pick the winning team.'); end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' then
    perform private.refuse('invalid_lineup', 'Team A needs at least one player.');
  end if;

  if private.active_season_id() is null then perform private.lock_many_nights(); end if;   -- see ensure_active_season
  perform 1 from public.profiles
  where id in (select x.profile_id from jsonb_to_recordset(p_lines) as x(profile_id uuid)) order by id for no key update;

  for v in select * from jsonb_to_recordset(p_lines)
             as x(profile_id uuid, team text, points bigint, rebounds bigint, assists bigint, blocks bigint, steals bigint) loop
    select * into v_profile from public.profiles where id = v.profile_id;
    if not found then perform private.refuse('unknown_player', 'No such member.'); end if;
    if v.profile_id = any (v_seen) then
      perform private.refuse('duplicate_player', format('%s is listed more than once.', v_profile.username));
    end if;
    v_seen := v_seen || v.profile_id;
    if v_profile.membership is distinct from 'Competitive' then
      perform private.refuse('not_competitive',
        format('%s isn''t a Competitive member. Only Competitive members play ranked games.', v_profile.username));
    end if;
    v_problem := private.stat_problem(v.points, v.rebounds, v.assists, v.blocks, v.steals);
    if v_problem is not null then perform private.refuse('invalid_stats', format('%s: %s', v_profile.username, v_problem)); end if;
    if v.team is null or v.team not in ('A', 'B') then
      perform private.refuse('invalid_lineup', format('%s needs a team, A or B.', v_profile.username));
    end if;
  end loop;
  for v in select t from unnest(array['A', 'B']) t loop
    if not exists (select 1 from jsonb_array_elements(p_lines) l where l ->> 'team' = v.t) then
      perform private.refuse('invalid_lineup', format('Team %s needs at least one player.', v.t));
    end if;
  end loop;

  if p_game_night_id is not null then
    select id into v_night from public.game_nights where id = p_game_night_id;
    if not found then
      perform private.refuse('unknown_night', 'That game night no longer exists. Record the game without it.');
    end if;
  end if;
  v_season := private.ensure_active_season(v_at);
  insert into public.matches (id, season_id, game_night_id, played_at, winning_team, recorded_by)
  values (p_match_id, v_season, v_night, v_at, p_winner, v_me);
  insert into public.games (match_id, profile_id, team, points, rebounds, assists, blocks, steals, is_placement)
  select p_match_id, x.profile_id, x.team, x.points, x.rebounds, x.assists, x.blocks, x.steals, p.placement_games_remaining > 0
  from jsonb_to_recordset(p_lines)
         as x(profile_id uuid, team text, points bigint, rebounds bigint, assists bigint, blocks bigint, steals bigint)
  join public.profiles p on p.id = x.profile_id;

  v_ranks := private.match_ranks(p_match_id);
  perform private.apply_match(p_match_id, private.match_points(p_match_id));
  return jsonb_build_object('match_id', p_match_id, 'already_recorded', false,
                            'results', private.finish_match(p_match_id, v_ranks));
end $$;

-- The match a line belongs to, locked and checked: games from finished seasons can't change.
create function private.editable_match(p_game_id uuid) returns uuid
language plpgsql volatile set search_path = '' as $$
declare v_match uuid; v_active boolean;
begin
  perform private.lock_league();
  select m.id, s.is_active into v_match, v_active
  from public.games g join public.matches m on m.id = g.match_id join public.seasons s on s.id = m.season_id where g.id = p_game_id;
  if v_match is null then perform private.refuse('unknown_game', 'That game no longer exists.'); end if;
  if not v_active then
    perform private.refuse('past_season', 'This game belongs to a finished season and can''t be changed.');
  end if;
  perform private.lock_match_players(v_match);
  return v_match;
end $$;

-- Corrects one player's stats and re-scores the whole game (MVP/SVP can move).
create function public.update_game_stats(p_game_id uuid, p_points bigint, p_rebounds bigint, p_assists bigint,
                                         p_blocks bigint, p_steals bigint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_match uuid; v_ranks jsonb; v_stored jsonb; v_points jsonb; v_previous jsonb; v_problem text := private.stat_problem(p_points, p_rebounds, p_assists, p_blocks, p_steals);
begin
  perform private.require_staff();
  v_match := private.editable_match(p_game_id);
  if v_problem is not null then
    perform private.refuse('invalid_stats', format('%s: %s',
      (select p.username from public.games g join public.profiles p on p.id = g.profile_id where g.id = p_game_id), v_problem));
  end if;
  v_ranks := private.match_ranks(v_match);
  select jsonb_object_agg(id, rp_delta) into v_stored from public.games where match_id = v_match;
  v_points := private.unapply_match(v_match);
  select jsonb_object_agg(s.game_id, jsonb_build_object('scored', s.rp_change, 'stored', v_stored -> s.game_id::text))
    into v_previous from private.score_recorded_match(v_match, v_points) s;
  update public.games set points = p_points, rebounds = p_rebounds, assists = p_assists, blocks = p_blocks, steals = p_steals
  where id = p_game_id;
  perform private.apply_match(v_match, v_points, v_previous);
  update public.matches set updated_at = private.now() where id = v_match;   -- tells listening phones to refresh
  return jsonb_build_object('match_id', v_match, 'results', private.finish_match(v_match, v_ranks));
end $$;

-- Removes one player's line and re-scores the rest. If a team is left empty the whole game goes
-- and everyone's RP from it is reversed.
create function public.delete_game(p_game_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_match uuid; v_ranks jsonb; v_removed uuid; v_season uuid; v_now timestamptz := private.now();
  v_left uuid[]; v_id uuid; v_points jsonb; v_results jsonb := '[]'; v_playable boolean;
begin
  perform private.require_staff();
  v_match := private.editable_match(p_game_id);
  select season_id into v_season from public.matches where id = v_match;
  v_ranks := private.match_ranks(v_match);
  v_points := private.unapply_match(v_match);
  delete from public.games where id = p_game_id returning profile_id into v_removed;
  select count(distinct team) = 2 into v_playable from public.games where match_id = v_match;
  if v_playable then
    perform private.apply_match(v_match, v_points);
    v_results := private.finish_match(v_match, v_ranks);
    update public.matches set updated_at = private.now() where id = v_match;
    v_left := array[v_removed];
  else
    select coalesce(array_agg(profile_id order by profile_id), '{}') || v_removed into v_left from public.games where match_id = v_match;
    delete from public.matches where id = v_match;
  end if;
  foreach v_id in array v_left loop
    update public.profiles set rank_points = greatest(0, (v_points ->> v_id::text)::bigint) where id = v_id;
    perform private.record_rank_change(v_id, v_ranks ->> v_id::text, v_season, 'game', v_now);
  end loop;
  return jsonb_build_object('match_id', v_match, 'match_removed', not v_playable, 'results', v_results);
end $$;

-- SeasonHistory.snapshot: final RP, rank and position for every Competitive member and anyone
-- who played. Taken once per season.
create function private.snapshot_season(p_season_id uuid, p_now timestamptz) returns void
language plpgsql volatile set search_path = '' as $$
begin
  if exists (select 1 from public.season_results where season_id = p_season_id) then return; end if;
  insert into public.season_results (season_id, profile_id, final_rank_points, final_rank, position,
                                     ranked_player_count, was_in_placement, recorded_at)
  with players as (
    select p.*, (p.membership is not distinct from 'Competitive' and p.placement_games_remaining <= 0) as is_placed
    from public.profiles p
    where p.membership = 'Competitive'
       or exists (select 1 from public.games g join public.matches m on m.id = g.match_id
                  where g.profile_id = p.id and m.season_id = p_season_id)
  ), placed as (
    select id, row_number() over (order by rank_points desc, lower(username) collate "en-x-icu") as pos from players where is_placed
  )
  select p_season_id, p.id, p.rank_points, private.rank_name(p.rank_points), coalesce(d.pos, 0),
         (select count(*) from placed), p.placement_games_remaining > 0, p_now
  from players p left join placed d on d.id = p.id;
end $$;

-- Ends the active season and starts the next: standings saved, everyone soft-reset, placement
-- games restored. The caller names the season they're ending (null if there is none), so a double
-- tap or two staff phones can't reset the league twice.
create function public.start_new_season(p_ending_season_number bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_prev public.seasons; v_new uuid; v_now timestamptz; v_number bigint;
begin
  perform private.require_staff();
  perform private.lock_league();
  perform private.lock_many_nights();
  v_now := private.now();
  select * into v_prev from public.seasons where is_active;
  if v_prev.number is distinct from p_ending_season_number then
    perform private.refuse('season_changed', 'The season has already changed. Refresh and check before starting another.');
  end if;
  perform 1 from public.profiles order by id for no key update;
  if v_prev.id is not null then
    update public.seasons set is_active = false, end_at = v_now where id = v_prev.id;
    perform private.snapshot_season(v_prev.id, v_now);
  end if;
  v_number := coalesce((select max(number) from public.seasons), 0) + 1;
  v_new := private.make_season(v_number, v_now);
  -- Nights still to come are played in the new season; nights that never had one join it too.
  update public.game_nights set season_id = v_new where start_at > v_now or season_id is null;

  insert into public.rank_changes (profile_id, season_id, new_rank, reason, changed_at)
  select id, v_new, private.rank_name(private.soft_reset_points(rank_points)), 'seasonReset', v_now
  from public.profiles
  where private.rank_name(private.soft_reset_points(rank_points)) <> private.rank_name(rank_points);
  update public.profiles set
    last_rank = case when private.rank_name(private.soft_reset_points(rank_points)) <> private.rank_name(rank_points)
                     then private.rank_name(private.soft_reset_points(rank_points)) else last_rank end,
    rank_points = private.soft_reset_points(rank_points),
    placement_games_remaining = (select placement_games from public.competitive_rules);
  return jsonb_build_object('season_id', v_new, 'number', v_number);
end $$;
