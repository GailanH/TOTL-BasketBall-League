-- TOTL backend, part 7: the notification outbox. Triggers write one row per player; the
-- send-push Edge Function (drafted, not deployed) sends them. Writing the row is part of the same
-- transaction as the change, so a notice exists exactly when the change really happened.

create table public.notification_outbox (
  id            uuid primary key default gen_random_uuid(),
  profile_id    uuid not null references public.profiles (id) on delete cascade,
  kind          text not null check (kind in ('new_night', 'night_moved', 'night_cancelled', 'waitlist_promoted', 'results')),
  game_night_id uuid references public.game_nights (id) on delete cascade,
  title         text not null,
  body          text not null,
  payload       jsonb not null default '{}'::jsonb,
  dedupe_key    text unique,
  created_at    timestamptz not null,
  expires_at    timestamptz not null,   -- never sent after this: stale news is worse than none
  claimed_at    timestamptz,
  attempts      integer not null default 0,
  sent_at       timestamptz,
  last_error    text
);
create index outbox_pending_idx on public.notification_outbox (created_at) where sent_at is null;
create index outbox_profile_idx on public.notification_outbox (profile_id);

-- "Tue, Nov 3 · 7:00 – 9:00 PM" in league time (GameNightFormat.dayAndTimes).
create function private.day_and_times(p_start timestamptz, p_end timestamptz) returns text
language sql stable set search_path = '' as $$
  select to_char(a, 'Dy, Mon FMDD') || ' · '
      || case when to_char(a, 'AM') = to_char(b, 'AM') then to_char(a, 'FMHH12:MI') else to_char(a, 'FMHH12:MI AM') end
      || ' – ' || to_char(b, 'FMHH12:MI AM')
  from (select p_start at time zone time_zone as a, p_end at time zone time_zone as b from public.league_settings) x
$$;

-- When and where: every notice about a night says both.
create function private.when_and_where(p_night public.game_nights) returns text
language sql stable set search_path = '' as $$
  select private.day_and_times((p_night).start_at, (p_night).end_at) || ' at ' || v.name || ', ' || btrim(split_part(v.address, ',', 1))
  from public.venues v where v.id = (p_night).venue_id
$$;

create function private.notify(p_profile_id uuid, p_kind text, p_night public.game_nights, p_title text, p_body text,
                               p_extra jsonb default '{}', p_dedupe text default null) returns void
language sql volatile set search_path = '' as $$
  insert into public.notification_outbox (profile_id, kind, game_night_id, title, body, payload, dedupe_key, created_at, expires_at)
  select p_profile_id, p_kind, (p_night).id, p_title, p_body,
         jsonb_build_object('kind', p_kind, 'game_night_id', (p_night).id) || p_extra, p_dedupe, t, t + interval '12 hours'
  from (select private.now() as t) x
  on conflict (dedupe_key) do update set body = excluded.body, payload = excluded.payload, created_at = excluded.created_at,
    expires_at = excluded.expires_at
  where public.notification_outbox.sent_at is null and public.notification_outbox.claimed_at is null
$$;

create function private.on_night_created() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status in ('scheduled', 'full') and new.start_at > private.now() then
    -- Opted-in players who could actually RSVP.
    perform private.notify(p.id, 'new_night', new, 'New game night', private.when_and_where(new))
    from public.profiles p join public.notification_preferences f on f.profile_id = p.id
    where p.deleted_at is null and f.new_nights
      and (p.membership = 'Competitive' or not (select rsvp_requires_competitive from public.league_settings));
  end if;
  return null;
end $$;
create trigger notify_created after insert on public.game_nights
  for each row execute function private.on_night_created();

create function private.on_night_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'cancelled' and old.status <> 'cancelled' then
    if new.end_at > private.now() then
      perform private.notify(r.profile_id, 'night_cancelled', new, 'Game night cancelled', private.when_and_where(new) || ' is off.')
      from public.rsvps r join public.notification_preferences f on f.profile_id = r.profile_id
      where r.game_night_id = new.id and r.status in ('confirmed', 'waitlisted') and f.changes;
    end if;
  elsif new.status in ('scheduled', 'full')
    and (new.start_at, new.end_at, new.venue_id) is distinct from (old.start_at, old.end_at, old.venue_id) then
    if new.end_at > private.now() then
      perform private.notify(r.profile_id, 'night_moved', new, 'Game night changed', 'Now ' || private.when_and_where(new),
        jsonb_build_object('time_changed', (new.start_at, new.end_at) is distinct from (old.start_at, old.end_at),
                           'venue_changed', new.venue_id <> old.venue_id))
      from public.rsvps r join public.notification_preferences f on f.profile_id = r.profile_id
      where r.game_night_id = new.id and r.status in ('confirmed', 'waitlisted') and f.changes;
    end if;
  elsif new.status = 'completed' and old.status <> 'completed' then
    -- Results go out when staff close the night. Closing again after a correction refreshes a
    -- notice that hasn't been sent yet and never sends a second one.
    perform private.notify(x.profile_id, 'results', new, 'Results are in',
        case when x.rp >= 0 then '+' else '' end || x.rp || ' RP over ' || x.n || case when x.n = 1 then ' game' else ' games' end
          || case when x.mvps > 0 then ' · MVP ×' || x.mvps else '' end
          || case when x.svps > 0 then ' · SVP ×' || x.svps else '' end
          || ' · ' || case when x.after_idx > x.before_idx then 'Up to ' when x.after_idx < x.before_idx then 'Down to ' else '' end
          || private.rank_name(x.rank_points),
        jsonb_build_object('rp', x.rp, 'games', x.n, 'mvps', x.mvps, 'svps', x.svps, 'rank', private.rank_name(x.rank_points)),
        'results:' || new.id || ':' || x.profile_id)
    from (
      select t.*, (select idx from public.rank_tiers where t.rank_points between min_points and max_points) as after_idx,
             (select idx from public.rank_tiers where greatest(0, t.rank_points - t.rp) between min_points and max_points) as before_idx
      from (
        select g.profile_id, p.rank_points, sum(g.rp_delta)::bigint as rp, count(*) as n,
               count(*) filter (where g.award = 'MVP') as mvps, count(*) filter (where g.award = 'SVP') as svps
        from public.games g join public.matches m on m.id = g.match_id join public.profiles p on p.id = g.profile_id
        join public.notification_preferences f on f.profile_id = p.id
        where m.game_night_id = new.id and p.deleted_at is null and f.results
        group by g.profile_id, p.rank_points
      ) t
    ) x;
  end if;
  return null;
end $$;
create trigger notify_changed after update of status, start_at, end_at, venue_id on public.game_nights
  for each row execute function private.on_night_changed();

-- Moving up always notifies, whatever the preferences: being confirmed without knowing it is how
-- someone collects a no-show. A waitlisted player checked in at the door already knows.
create function private.on_rsvp_promoted() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_night public.game_nights;
begin
  select * into v_night from public.game_nights where id = new.game_night_id;
  if v_night.end_at > private.now() then
    perform private.notify(new.profile_id, 'waitlist_promoted', v_night, 'You''re in!',
      'A spot opened up: ' || private.when_and_where(v_night) || '. Can''t make it? Cancel in the app.');
  end if;
  return null;
end $$;
create trigger notify_promoted after update of status on public.rsvps for each row
  when (old.status = 'waitlisted' and new.status = 'confirmed' and new.checked_in_at is null)
  execute function private.on_rsvp_promoted();

-- For the sender only (service_role). Hands out unsent notices; one claimed by a sender that
-- crashed becomes available again after 5 minutes, up to 5 tries.
create function public.claim_notifications(p_limit integer default 100)
returns table (id uuid, kind text, game_night_id uuid, title text, body text, payload jsonb, expires_at timestamptz, devices jsonb)
language plpgsql security definer set search_path = '' as $$
declare v_now timestamptz := private.now();
begin
  return query
    with due as (
      select o.id from public.notification_outbox o
      where o.sent_at is null and o.expires_at > v_now and o.attempts < 5
        and (o.claimed_at is null or o.claimed_at < v_now - interval '5 minutes')
      order by o.created_at limit least(greatest(p_limit, 1), 500) for update skip locked
    ), claimed as (
      update public.notification_outbox o set claimed_at = v_now, attempts = o.attempts + 1
      from due where o.id = due.id returning o.*
    )
    select c.id, c.kind, c.game_night_id, c.title, c.body, c.payload, c.expires_at,
           (select coalesce(jsonb_agg(jsonb_build_object('token', d.token, 'environment', d.environment)), '[]'::jsonb)
              from public.device_tokens d where d.profile_id = c.profile_id)
    from claimed c order by c.created_at;
end $$;

create function public.finish_notification(p_id uuid, p_error text default null, p_dead_tokens text[] default '{}') returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.notification_outbox set sent_at = case when p_error is null then private.now() end,
    last_error = left(p_error, 500) where id = p_id;
  delete from public.device_tokens where token = any (p_dead_tokens);
end $$;
