-- TOTL backend, part 5: venues, game nights, RSVPs, check-in. Mirrors CoreDataGameNightStore,
-- RSVPPolicy and NoShowPolicy.
--
-- Locking: a function takes the player's row (if any), then the night's row, and only then
-- counts spots. Two phones going for the last spot are therefore handled one after the other.

create function private.sync_rsvp_counts() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_night uuid := coalesce(new.game_night_id, old.game_night_id);
begin
  update public.game_nights n set
    confirmed_count = (select count(*) from public.rsvps r where r.game_night_id = v_night and r.status = 'confirmed'),
    waitlist_count  = (select count(*) from public.rsvps r where r.game_night_id = v_night and r.status = 'waitlisted')
  where n.id = v_night;
  return null;
end $$;
create trigger sync_counts after insert or delete or update of status, game_night_id on public.rsvps
  for each row execute function private.sync_rsvp_counts();

-- RSVPPolicy.Refusal: the same words the app shows.
create function private.refuse_rsvp(p_code text) returns void
language plpgsql stable set search_path = '' as $$
declare s public.league_settings; v_hours integer;
begin
  select * into s from public.league_settings;
  v_hours := (extract(epoch from s.rsvp_cutoff) / 3600)::integer;
  perform private.refuse(p_code, case p_code
    when 'cancelled_night' then 'This game night is cancelled.'
    when 'night_over'      then 'This game night has already happened.'
    when 'closed'          then format('RSVPs closed %s hour%s before the start. Check with staff at the venue.',
                                       v_hours, case when v_hours = 1 then '' else 's' end)
    when 'not_competitive' then 'Game nights are ranked play, for Competitive members.'
    when 'already_in'      then 'You''re already on the list for this night.'
    when 'night_full'      then 'The night is full.'
    when 'night_closed'    then 'This night is closed. Reopen it to make changes.'
    when 'sitting_out'     then format('Sitting out this night: %s no-shows this season. You can RSVP again for the next one.',
                                       s.no_show_penalty_threshold)
    when 'not_started'     then 'A night can be closed once it has started.'
    when 'night_started'   then 'This night has started, so it''s too late to cancel. Talk to staff at the venue.'
    when 'not_found'       then 'That game night no longer exists.'
    when 'unknown_player'  then 'No such member.'
    when 'waiver_needed'   then 'Accept the current player waiver in the app first.'
  end);
end $$;

-- RSVPPolicy.status: full/scheduled follows the count; cancelled and completed stay put.
create function private.refresh_night_status(p_night_id uuid) returns void
language sql volatile set search_path = '' as $$
  update public.game_nights
  set status = case when confirmed_count >= capacity then 'full' else 'scheduled' end
  where id = p_night_id and status in ('scheduled', 'full')
    and status <> case when confirmed_count >= capacity then 'full' else 'scheduled' end
$$;

-- Fills open spots from the front of the waitlist, until the night starts: nobody should become a
-- no-show for a spot they were given mid-night. The caller must hold the night's row lock.
create function private.promote_from_waitlist(p_night_id uuid, p_now timestamptz default null) returns text[]
language plpgsql volatile set search_path = '' as $$
declare v_night public.game_nights; v_names text[] := '{}';
begin
  select * into v_night from public.game_nights where id = p_night_id;
  if v_night.status in ('cancelled', 'completed') then return v_names; end if;
  if v_night.capacity > v_night.confirmed_count and v_night.waitlist_count > 0
    and coalesce(p_now, private.now()) < v_night.start_at then
    with moving as (
      select id, profile_id, is_walk_in, created_at from public.rsvps
      where game_night_id = p_night_id and status = 'waitlisted'
      order by is_walk_in, created_at, id
      limit v_night.capacity - v_night.confirmed_count
    ), moved as (
      update public.rsvps r set status = 'confirmed' from moving m where r.id = m.id returning r.id
    )
    select coalesce(array_agg(p.username order by m.is_walk_in, m.created_at, m.id), '{}') into v_names
    from moving m join moved using (id) join public.profiles p on p.id = m.profile_id;
  end if;
  perform private.refresh_night_status(p_night_id);
  return v_names;
end $$;

create function private.active_season_id() returns uuid
language sql stable set search_path = '' as $$ select id from public.seasons where is_active $$;

-- The player's no-show nights in the active season (every night, before any season exists).
create function private.no_show_nights(p_profile_id uuid) returns table (night_id uuid, start_at timestamptz)
language sql stable set search_path = '' as $$
  select n.id, n.start_at from public.rsvps r join public.game_nights n on n.id = r.game_night_id
  where r.profile_id = p_profile_id and r.status = 'noShow'
    and (private.active_season_id() is null or n.season_id = private.active_season_id())
$$;

-- NoShowPolicy.sittingOutNights: every 3rd no-show costs the next night that isn't cancelled.
create function private.sitting_out_nights(p_profile_id uuid) returns setof uuid
language sql stable set search_path = '' as $$
  with s as (select no_show_penalty_threshold t, no_show_penalty_nights n from public.league_settings),
  numbered as (
    select start_at, row_number() over (order by start_at) as nth from private.no_show_nights(p_profile_id)
  ), triggers as (
    select x.start_at, s.n from numbered x cross join s
    where s.t > 0 and s.n > 0 and x.nth % greatest(s.t, 1) = 0
  )
  select distinct o.id from triggers t cross join lateral (
    select g.id from public.game_nights g
    where g.status <> 'cancelled' and g.start_at > t.start_at
      and (private.active_season_id() is null or g.season_id = private.active_season_id())
    order by g.start_at, g.id limit t.n
  ) o
$$;

-- Members act for themselves; staff may pass someone else's id.
create function private.acting_for(p_profile_id uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.require_member();
begin
  if p_profile_id is null or p_profile_id = v_me then return v_me; end if;
  perform private.require_staff();
  return p_profile_id;
end $$;

create function public.rsvp(p_night_id uuid, p_profile_id uuid default null) returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_player uuid := private.acting_for(p_profile_id);
  v_profile public.profiles; v_night public.game_nights; s public.league_settings;
  v_now timestamptz; v_status text;
begin
  select * into v_profile from public.profiles where id = v_player and deleted_at is null for share;
  if not found then perform private.refuse_rsvp('unknown_player'); end if;
  select * into v_night from public.game_nights where id = p_night_id for no key update;
  if not found then perform private.refuse_rsvp('not_found'); end if;
  select * into s from public.league_settings;
  v_now := private.now();   -- after the lock, so waitlist order is the order spots were decided in

  -- Same order of checks as RSVPPolicy.refusalToRSVP.
  if v_night.status = 'cancelled' then perform private.refuse_rsvp('cancelled_night'); end if;
  if v_night.status = 'completed' or v_night.end_at < v_now then perform private.refuse_rsvp('night_over'); end if;
  if v_now >= v_night.start_at - s.rsvp_cutoff then perform private.refuse_rsvp('closed'); end if;
  if s.rsvp_requires_competitive and v_profile.membership is distinct from 'Competitive' then
    perform private.refuse_rsvp('not_competitive');
  end if;
  if exists (select 1 from public.rsvps where game_night_id = p_night_id and profile_id = v_player and status <> 'cancelled') then
    perform private.refuse_rsvp('already_in');
  end if;
  if p_night_id in (select private.sitting_out_nights(v_player)) then perform private.refuse_rsvp('sitting_out'); end if;
  if not private.has_current_waiver(v_player) then perform private.refuse_rsvp('waiver_needed'); end if;

  v_status := case when v_night.confirmed_count < v_night.capacity then 'confirmed' else 'waitlisted' end;
  -- Someone who cancelled earlier reuses their row but goes to the back of the line.
  insert into public.rsvps (game_night_id, profile_id, status, created_at)
  values (p_night_id, v_player, v_status, v_now)
  on conflict (game_night_id, profile_id) do update
    set status = excluded.status, created_at = excluded.created_at, checked_in_at = null, is_walk_in = false;
  perform private.refresh_night_status(p_night_id);
  return v_status;
end $$;

-- Takes a player off a night (locking it) and returns who moved up. Cancelling is open until the
-- start; after that, a confirmed player who isn't there is a no-show.
create function private.cancel_rsvp(p_night_id uuid, p_profile_id uuid, p_now timestamptz default null) returns text[]
language plpgsql volatile set search_path = '' as $$
declare v_night public.game_nights; v_status text; v_now timestamptz;
begin
  select * into v_night from public.game_nights where id = p_night_id for no key update;
  if not found then perform private.refuse_rsvp('not_found'); end if;
  v_now := coalesce(p_now, private.now());
  if v_night.status = 'completed' then perform private.refuse_rsvp('night_closed'); end if;
  select status into v_status from public.rsvps
  where game_night_id = p_night_id and profile_id = p_profile_id and status <> 'cancelled';
  if not found then return '{}'; end if;
  if v_now >= v_night.start_at and v_status = 'confirmed' then perform private.refuse_rsvp('night_started'); end if;
  update public.rsvps set status = 'cancelled', checked_in_at = null
  where game_night_id = p_night_id and profile_id = p_profile_id;
  return private.promote_from_waitlist(p_night_id, v_now);
end $$;

-- Gives up all of a player's spots on nights that haven't started, and moves the waitlists up.
-- The caller holds lock_many_nights and the player's row.
create function private.release_upcoming_rsvps(p_profile_id uuid, p_now timestamptz) returns void
language plpgsql volatile set search_path = '' as $$
declare v_night uuid;
begin
  for v_night in
    select n.id from public.rsvps r join public.game_nights n on n.id = r.game_night_id
    where r.profile_id = p_profile_id and r.status in ('confirmed', 'waitlisted') and n.start_at > p_now order by n.id
  loop
    perform 1 from public.game_nights where id = v_night and status <> 'completed' and start_at > p_now for no key update;
    if found then perform private.cancel_rsvp(v_night, p_profile_id, p_now); end if;
  end loop;
end $$;

-- Staff get the names that moved up. Members get an empty list: who else is on a night's list
-- is not theirs to read, and the server notifies those players itself.
create function public.cancel_rsvp(p_night_id uuid, p_profile_id uuid default null) returns text[]
language plpgsql security definer set search_path = '' as $$
declare v_player uuid := private.acting_for(p_profile_id); v_promoted text[];
begin
  v_promoted := private.cancel_rsvp(p_night_id, v_player);
  return case when private.is_staff() then v_promoted else '{}' end;
end $$;

-- MyRSVPState for the caller: none, confirmed, waitlisted, noShow or sittingOut.
create function public.my_rsvp(p_night_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.require_member(); v_mine public.rsvps;
begin
  if not exists (select 1 from public.game_nights where id = p_night_id) then perform private.refuse_rsvp('not_found'); end if;
  select * into v_mine from public.rsvps where game_night_id = p_night_id and profile_id = v_me and status <> 'cancelled';
  if v_mine.status = 'confirmed' then
    return jsonb_build_object('state', 'confirmed', 'checked_in', v_mine.checked_in_at is not null);
  elsif v_mine.status = 'waitlisted' then
    return jsonb_build_object('state', 'waitlisted', 'position',
      (select count(*) from public.rsvps r where r.game_night_id = p_night_id and r.status = 'waitlisted'
         and (r.is_walk_in, r.created_at, r.id) <= (v_mine.is_walk_in, v_mine.created_at, v_mine.id)));
  elsif v_mine.status = 'noShow' then
    return jsonb_build_object('state', 'noShow');
  elsif p_night_id in (select private.sitting_out_nights(v_me)) then
    return jsonb_build_object('state', 'sittingOut');
  end if;
  return jsonb_build_object('state', 'none');
end $$;

create function public.no_show_status(p_profile_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_player uuid := private.acting_for(p_profile_id);
begin
  return jsonb_build_object(
    'count', (select count(*) from private.no_show_nights(v_player)),
    'sitting_out_night_ids', (select coalesce(jsonb_agg(x), '[]'::jsonb) from private.sitting_out_nights(v_player) x));
end $$;

-- The staff roster: confirmed and no-shows in RSVP order (walk-ins last), then the waitlist.
create function public.night_roster(p_night_id uuid)
returns table (rsvp_id uuid, profile_id uuid, username text, membership text, rank_points bigint, rank text,
               placement_games_remaining integer, status text, created_at timestamptz, checked_in_at timestamptz,
               is_walk_in boolean, past_no_shows bigint, is_late boolean, has_current_waiver boolean)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_staff();
  if not exists (select 1 from public.game_nights n where n.id = p_night_id) then perform private.refuse_rsvp('not_found'); end if;
  return query
    select r.id, p.id, p.username, p.membership, p.rank_points, private.rank_name(p.rank_points),
           p.placement_games_remaining, r.status, r.created_at, r.checked_in_at, r.is_walk_in,
           (select count(*) from public.rsvps o join public.game_nights m on m.id = o.game_night_id
             where o.profile_id = p.id and o.id <> r.id and o.status = 'noShow'
               and m.season_id is not distinct from n.season_id),
           coalesce(not r.is_walk_in and r.checked_in_at > n.start_at, false),
           private.has_current_waiver(p.id)
    from public.rsvps r join public.profiles p on p.id = r.profile_id join public.game_nights n on n.id = r.game_night_id
    where r.game_night_id = p_night_id and r.status <> 'cancelled'
    order by case r.status when 'confirmed' then 0 when 'waitlisted' then 1 else 2 end, r.is_walk_in, r.created_at, r.id;
end $$;

create function public.check_in(p_night_id uuid, p_profile_id uuid, p_checked_in boolean default true) returns void
language plpgsql security definer set search_path = '' as $$
declare v_night public.game_nights; v_name text;
begin
  perform private.require_staff();
  select * into v_night from public.game_nights where id = p_night_id for no key update;
  if not found then perform private.refuse_rsvp('not_found'); end if;
  if v_night.status = 'completed' then perform private.refuse_rsvp('night_closed'); end if;
  if v_night.status = 'cancelled' then perform private.refuse_rsvp('cancelled_night'); end if;
  update public.rsvps set checked_in_at = case when p_checked_in then private.now() end
  where game_night_id = p_night_id and profile_id = p_profile_id and status = 'confirmed';
  if not found then
    select username into v_name from public.profiles where id = p_profile_id;
    perform private.refuse('not_on_list', format('%s isn''t confirmed for this night.', coalesce(v_name, 'That player')));
  end if;
end $$;

create function public.add_walk_in(p_night_id uuid, p_profile_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_profile public.profiles; v_night public.game_nights; v_existing text; v_now timestamptz;
begin
  perform private.require_staff();
  select * into v_profile from public.profiles where id = p_profile_id and deleted_at is null for share;
  if not found then perform private.refuse_rsvp('unknown_player'); end if;
  select * into v_night from public.game_nights where id = p_night_id for no key update;
  if not found then perform private.refuse_rsvp('not_found'); end if;
  v_now := private.now();
  if v_night.status = 'cancelled' then perform private.refuse_rsvp('cancelled_night'); end if;
  if v_night.status = 'completed' then perform private.refuse_rsvp('night_closed'); end if;
  if (select rsvp_requires_competitive from public.league_settings) and v_profile.membership is distinct from 'Competitive' then
    perform private.refuse_rsvp('not_competitive');
  end if;
  if p_night_id in (select private.sitting_out_nights(p_profile_id)) then perform private.refuse_rsvp('sitting_out'); end if;
  select status into v_existing from public.rsvps where game_night_id = p_night_id and profile_id = p_profile_id;
  if v_existing = 'confirmed' then perform private.refuse_rsvp('already_in'); end if;
  if v_night.confirmed_count >= v_night.capacity then perform private.refuse_rsvp('night_full'); end if;
  if not private.has_current_waiver(p_profile_id) then perform private.refuse_rsvp('waiver_needed'); end if;

  -- A waitlisted player who shows up takes the open spot and keeps their place; anyone else is
  -- a walk-in, including someone who RSVP'd and then cancelled.
  insert into public.rsvps (game_night_id, profile_id, status, created_at, checked_in_at, is_walk_in)
  values (p_night_id, p_profile_id, 'confirmed', v_now, v_now, true)
  on conflict (game_night_id, profile_id) do update
    set status = 'confirmed', checked_in_at = v_now,
        is_walk_in = public.rsvps.status <> 'waitlisted',
        created_at = case when public.rsvps.status = 'waitlisted' then public.rsvps.created_at else v_now end;
  perform private.refresh_night_status(p_night_id);
end $$;

create function public.walk_in_candidates(p_night_id uuid)
returns table (profile_id uuid, username text, rank_points bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_staff();
  if not exists (select 1 from public.game_nights n where n.id = p_night_id) then perform private.refuse_rsvp('not_found'); end if;
  return query
    select p.id, p.username, p.rank_points from public.profiles p
    where p.deleted_at is null
      and (p.membership = 'Competitive' or not (select rsvp_requires_competitive from public.league_settings))
      and not exists (select 1 from public.rsvps r where r.game_night_id = p_night_id and r.profile_id = p.id and r.status = 'confirmed')
      and not exists (select 1 from private.sitting_out_nights(p.id) o where o = p_night_id)
    order by lower(p.username);
end $$;

create function private.attendance(p_night_id uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'attended',         count(*) filter (where r.status = 'confirmed' and r.checked_in_at is not null),
    'walk_ins',         count(*) filter (where r.status = 'confirmed' and r.checked_in_at is not null and r.is_walk_in),
    'no_shows',         count(*) filter (where r.status = 'noShow'),
    'late',             count(*) filter (where r.status = 'confirmed' and not r.is_walk_in and r.checked_in_at > n.start_at),
    'still_waitlisted', count(*) filter (where r.status = 'waitlisted'),
    'games_recorded',   (select count(*) from public.matches m where m.game_night_id = p_night_id),
    'capacity',         n.capacity)
  from public.game_nights n left join public.rsvps r on r.game_night_id = n.id
  where n.id = p_night_id group by n.id
$$;
create function public.night_attendance(p_night_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_staff();
  return private.attendance(p_night_id);
end $$;

create function public.close_night(p_night_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_night public.game_nights; v_new uuid[]; v_player uuid; v_other uuid;
begin
  perform private.require_staff();
  perform private.lock_many_nights();
  select * into v_night from public.game_nights where id = p_night_id for no key update;
  if not found then perform private.refuse_rsvp('not_found'); end if;
  if v_night.status = 'cancelled' then perform private.refuse_rsvp('cancelled_night'); end if;
  if v_night.status = 'completed' then perform private.refuse_rsvp('night_closed'); end if;
  if private.now() < v_night.start_at then perform private.refuse_rsvp('not_started'); end if;

  with missed as (
    update public.rsvps set status = 'noShow'
    where game_night_id = p_night_id and status = 'confirmed' and checked_in_at is null returning profile_id
  ) select coalesce(array_agg(profile_id order by profile_id), '{}') into v_new from missed;
  update public.game_nights set status = 'completed' where id = p_night_id;

  -- Anyone who just reached the penalty loses their spot on the night(s) they sit out, and the
  -- waitlist moves up. The other night is locked first, then read, so an RSVP that lands at the
  -- same moment is seen. Nights can be closed out of order, so one they already
  -- attended (completed, or checked in) is never undone.
  foreach v_player in array v_new loop
    for v_other in select x from private.sitting_out_nights(v_player) x order by x loop
      perform 1 from public.game_nights where id = v_other and status <> 'completed' for no key update;
      continue when not found;
      update public.rsvps set status = 'cancelled', checked_in_at = null
      where game_night_id = v_other and profile_id = v_player and status in ('confirmed', 'waitlisted')
        and checked_in_at is null;
      if found then perform private.promote_from_waitlist(v_other); end if;
    end loop;
  end loop;
  return private.attendance(p_night_id);
end $$;

create function public.reopen_night(p_night_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_night public.game_nights;
begin
  perform private.require_staff();
  select * into v_night from public.game_nights where id = p_night_id for no key update;
  if not found then perform private.refuse_rsvp('not_found'); end if;
  if v_night.status <> 'completed' then return; end if;
  update public.rsvps set status = 'confirmed' where game_night_id = p_night_id and status = 'noShow';
  update public.game_nights set status = case when confirmed_count >= capacity then 'full' else 'scheduled' end
  where id = p_night_id;
end $$;

create function public.save_venue(p_id uuid, p_name text, p_address text, p_latitude double precision default null,
                                  p_longitude double precision default null, p_map_url text default null,
                                  p_court_count integer default 1, p_notes text default '', p_is_active boolean default true)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_url text := nullif(btrim(p_map_url), '');
begin
  perform private.require_staff();
  if coalesce(btrim(p_name), '') = '' then perform private.refuse('invalid_venue', 'Give the venue a name.'); end if;
  if coalesce(btrim(p_address), '') = '' then
    perform private.refuse('invalid_venue', 'Add the venue''s address so players can find it.');
  end if;
  if p_court_count is null or p_court_count < 1 then perform private.refuse('invalid_venue', 'A venue needs at least 1 court.'); end if;
  if v_url !~* '^https?://' then perform private.refuse('invalid_venue', 'The map link should start with https://.'); end if;
  insert into public.venues (id, name, address, latitude, longitude, map_url, court_count, notes, is_active)
  values (coalesce(p_id, gen_random_uuid()), btrim(p_name), btrim(p_address), p_latitude, p_longitude, v_url,
          p_court_count, coalesce(p_notes, ''), coalesce(p_is_active, true))
  on conflict (id) do update set name = excluded.name, address = excluded.address, latitude = excluded.latitude,
    longitude = excluded.longitude, map_url = excluded.map_url, court_count = excluded.court_count,
    notes = excluded.notes, is_active = excluded.is_active
  returning id into p_id;
  return p_id;
end $$;

-- Creates or updates by id. There is no status parameter: a phone holding an old copy of the
-- night can't un-cancel it. Returns what changed that players hear about, and who moved up.
create function public.save_game_night(p_id uuid, p_venue_id uuid, p_start_at timestamptz, p_end_at timestamptz,
                                       p_courts_in_use integer, p_capacity integer, p_notes text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := private.require_staff();
  v_old public.game_nights; v_exists boolean; v_venue public.venues; s public.league_settings;
  v_id uuid := coalesce(p_id, gen_random_uuid()); v_changes text[] := '{}'; v_promoted text[];
begin
  select * into s from public.league_settings;
  select * into v_old from public.game_nights where id = v_id for no key update;
  v_exists := found;
  select * into v_venue from public.venues where id = p_venue_id;
  if not found then perform private.refuse('invalid_night', 'Pick a venue for this game night.'); end if;
  if not v_venue.is_active then
    perform private.refuse('invalid_night', format('%s is inactive. Pick an active venue.', v_venue.name));
  end if;
  if p_start_at is null or p_end_at is null or p_end_at <= p_start_at then
    perform private.refuse('invalid_night', 'The end time has to be after the start time.');
  end if;
  if p_end_at - p_start_at > s.max_duration then
    perform private.refuse('invalid_night', format('A game night can''t be longer than %s hours.',
      (extract(epoch from s.max_duration) / 3600)::integer));
  end if;
  if not v_exists and p_start_at < private.now() then
    perform private.refuse('invalid_night', 'New game nights have to start in the future.');
  end if;
  if p_capacity is null or p_capacity not between s.min_capacity and s.max_capacity then
    perform private.refuse('invalid_night', format('Capacity has to be between %s and %s players.', s.min_capacity, s.max_capacity));
  end if;
  if p_courts_in_use is null or p_courts_in_use < 1 then perform private.refuse('invalid_night', 'Use at least 1 court.'); end if;
  if p_courts_in_use > v_venue.court_count then
    perform private.refuse('invalid_night', format('%s only has %s court%s.', v_venue.name, v_venue.court_count,
      case when v_venue.court_count = 1 then '' else 's' end));
  end if;

  if v_exists then
    if (p_start_at, p_end_at) is distinct from (v_old.start_at, v_old.end_at) then v_changes := v_changes || 'time'::text; end if;
    if p_venue_id <> v_old.venue_id then v_changes := v_changes || 'venue'::text; end if;
    update public.game_nights set venue_id = p_venue_id, start_at = p_start_at, end_at = p_end_at,
      courts_in_use = p_courts_in_use, capacity = p_capacity, notes = coalesce(p_notes, '')
    where id = v_id;
  else
    insert into public.game_nights (id, venue_id, season_id, start_at, end_at, courts_in_use, capacity, notes, created_by)
    values (v_id, p_venue_id, private.active_season_id(), p_start_at, p_end_at, p_courts_in_use, p_capacity,
            coalesce(p_notes, ''), v_me);
  end if;
  v_promoted := private.promote_from_waitlist(v_id);
  return jsonb_build_object('id', v_id, 'changes', to_jsonb(v_changes), 'promoted', to_jsonb(v_promoted));
end $$;

create function public.cancel_night(p_night_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_old text;
begin
  perform private.require_staff();
  select status into v_old from public.game_nights where id = p_night_id for no key update;
  if not found then perform private.refuse_rsvp('not_found'); end if;
  update public.game_nights set status = 'cancelled' where id = p_night_id;
  return jsonb_build_object('id', p_night_id, 'promoted', '[]'::jsonb,
    'changes', case when v_old = 'cancelled' then '[]'::jsonb else '["cancelled"]'::jsonb end);
end $$;

-- Deletes the caller's account the way the app does: upcoming spots go to the waitlist, personal
-- details are erased, and past games stay under an anonymous name. The app should ask for the
-- password again first (sign in once more), because the database can't check passwords.
create function private.anonymize(p_profile_id uuid) returns void
language plpgsql volatile set search_path = '' as $$
declare v_profile public.profiles; v_now timestamptz := private.now(); v_name text;
begin
  perform private.lock_many_nights();
  select * into v_profile from public.profiles where id = p_profile_id for no key update;
  if not found or v_profile.deleted_at is not null then return; end if;
  perform private.release_upcoming_rsvps(p_profile_id, v_now);
  loop
    v_name := 'deleted_' || left(replace(gen_random_uuid()::text, '-', ''), 8);
    exit when not exists (select 1 from public.profiles where lower(username) = v_name);
  end loop;
  update public.profiles set username = v_name, avatar_path = null, membership = 'Deactivated', role = 'player',
    deleted_at = v_now where id = p_profile_id;
  delete from public.member_private where profile_id = p_profile_id;
  delete from public.device_tokens where profile_id = p_profile_id;
  delete from public.notification_preferences where profile_id = p_profile_id;
end $$;

create function public.delete_my_account() returns void
language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.require_member();
begin
  perform private.anonymize(v_me);
  delete from auth.users where id = auth.uid();
end $$;

-- Deleting the login from the Supabase dashboard does the same thing.
create function private.handle_user_deleted() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.anonymize(old.id);
  return old;
end $$;
create trigger totl_user_deleted before delete on auth.users
  for each row execute function private.handle_user_deleted();
