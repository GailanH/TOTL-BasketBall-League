-- TOTL backend, part 8: what the website may see without signing in, and nothing else.
--
-- These two views run with their owner's rights on purpose (Supabase's linter will point that
-- out): anonymous visitors have no access to the tables underneath, and get only the columns
-- listed here. No emails, no ids of people, no staff notes, no names of who is going.

create view public.public_leaderboard with (security_barrier = true) as
  select row_number() over (order by p.rank_points desc, lower(p.username) collate "en-x-icu") as place,
         p.username, p.rank_points, t.name as rank, s.name as season
  from public.profiles p
  join public.rank_tiers t on p.rank_points between t.min_points and t.max_points
  left join public.seasons s on s.is_active
  where p.membership = 'Competitive' and p.placement_games_remaining <= 0 and p.deleted_at is null;

-- Same rule as upcomingGameNights: everything that hasn't ended, plus this week's cancelled nights.
create view public.public_schedule with (security_barrier = true) as
  select n.id, n.start_at, n.end_at, n.status, v.name as venue_name, v.address as venue_address,
         v.latitude, v.longitude, v.map_url, n.capacity,
         greatest(0, n.capacity - n.confirmed_count) as spots_left, n.waitlist_count
  from public.game_nights n join public.venues v on v.id = n.venue_id cross join public.league_settings s
  where (n.status <> 'cancelled' and n.end_at >= private.now())
     or (n.status = 'cancelled' and n.start_at >= private.now() and n.start_at <= private.now() + s.show_cancelled_within);

-- Email waitlist sign-up. Always succeeds quietly for a valid address, so the form can't be used
-- to find out who is already on the list.
create function public.join_waitlist(p_email text, p_name text default null, p_source text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v_email text := btrim(p_email);
begin
  if v_email is null or length(v_email) > 254 or v_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]+$' then
    perform private.refuse('invalid_email', 'Enter a valid email address.');
  end if;
  insert into public.waitlist_signups (email, name, source, created_at)
  values (v_email, nullif(left(btrim(p_name), 100), ''), nullif(left(btrim(p_source), 50), ''), private.now())
  on conflict (lower(email)) do nothing;
end $$;
