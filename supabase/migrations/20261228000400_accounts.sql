-- TOTL backend, part 4: accounts. Supabase Auth owns emails and passwords; this keeps the
-- league profile in step with it. Mirrors AccountService.swift.

-- A profile for every new login. Usernames etc. arrive as sign-up metadata, which the person
-- controls, so nothing in it can grant anything: a staff request is only ever "pending".
-- An error here cancels the sign-up.
create function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_meta       jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_username   text  := btrim(v_meta ->> 'username');
  v_membership text  := v_meta ->> 'membership';
  v_now        timestamptz := private.now();
begin
  if new.email is null or btrim(new.email) = '' then
    perform private.refuse('invalid_email', 'Enter a valid email address.');
  end if;
  if v_username is null or v_username !~ '^[A-Za-z0-9_]{3,20}$' then
    perform private.refuse('invalid_username',
      'Username must be 3-20 characters: letters, numbers, and underscores only.');
  end if;
  if v_membership is not null and v_membership not in ('Casual', 'Competitive') then
    perform private.refuse('invalid_membership', 'Choose Casual or Competitive.');
  end if;

  begin
    insert into public.profiles (id, auth_user_id, username, role, membership, rank_points, last_rank,
                                 placement_games_remaining)
    values (new.id, new.id, v_username,
            case when v_meta ->> 'wants_staff_access' = 'true' then 'employee_pending' else 'player' end,
            v_membership, 0, private.rank_name(0), (select placement_games from public.competitive_rules));
  exception when unique_violation then
    perform private.refuse('username_taken', 'That username is taken.');
  end;
  insert into public.member_private (profile_id, email) values (new.id, new.email);
  insert into public.notification_preferences (profile_id) values (new.id);
  insert into public.rank_changes (profile_id, new_rank, changed_at) values (new.id, private.rank_name(0), v_now);

  -- Recorded only if they accepted the current text and confirmed their age. Without it the
  -- account exists but can't RSVP until accept_waiver() is called.
  if v_meta ->> 'adult_confirmed' = 'true'
     and v_meta ->> 'waiver_version' = (select current_waiver_version from public.league_settings) then
    insert into public.waiver_acceptances (profile_id, version, accepted_at, adult_confirmed_at)
    values (new.id, v_meta ->> 'waiver_version', v_now, v_now);
  end if;
  return new;
end $$;
create trigger totl_new_user after insert on auth.users
  for each row execute function private.handle_new_user();

create function private.handle_email_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.member_private set email = new.email where profile_id = new.id;
  return new;
end $$;
create trigger totl_email_change after update of email on auth.users
  for each row when (new.email is distinct from old.email)
  execute function private.handle_email_change();

-- The first administrator. Not callable from any app: run it once in the Supabase SQL editor.
create function private.bootstrap_administrator(p_username text) returns text
language plpgsql set search_path = '' as $$
declare v_name text;
begin
  update public.profiles set role = 'administrator'
  where lower(username) = lower(p_username) and deleted_at is null returning username into v_name;
  if v_name is null then raise exception 'No member named %', p_username; end if;
  return v_name || ' is now an administrator';
end $$;

-- For the sign-up form. Usernames are public on the leaderboard, so this reveals nothing new.
create function public.username_available(p_username text) returns boolean
language sql stable security definer set search_path = '' as $$
  select btrim(p_username) ~ '^[A-Za-z0-9_]{3,20}$'
     and not exists (select 1 from public.profiles where lower(username) = lower(btrim(p_username)))
$$;

create function private.has_current_waiver(p_profile_id uuid) returns boolean
language sql stable set search_path = '' as $$
  select exists (select 1 from public.waiver_acceptances w join public.league_settings s on s.current_waiver_version = w.version
                 where w.profile_id = p_profile_id)
$$;

create function public.accept_waiver(p_version text, p_confirmed_adult boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.require_member(); v_now timestamptz := private.now();
begin
  if p_confirmed_adult is not true then
    perform private.refuse('age_not_confirmed', 'You must be at least 18 to play in TOTL.');
  end if;
  if p_version is distinct from (select current_waiver_version from public.league_settings) then
    perform private.refuse('waiver_outdated', 'The waiver has changed. Update the app and read the current version.');
  end if;
  insert into public.waiver_acceptances (profile_id, version, accepted_at, adult_confirmed_at)
  values (v_me, p_version, v_now,
          coalesce((select min(adult_confirmed_at) from public.waiver_acceptances where profile_id = v_me), v_now))
  on conflict (profile_id, version) do nothing;
end $$;

-- Your own username, phone and picture. Role, membership and RP aren't parameters, on purpose.
-- Email and password changes go through Supabase Auth.
create function public.update_my_profile(p_username text, p_phone text default null, p_avatar_path text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.require_member(); v_name text := btrim(p_username);
begin
  if v_name is null or v_name !~ '^[A-Za-z0-9_]{3,20}$' then
    perform private.refuse('invalid_username',
      'Username must be 3-20 characters: letters, numbers, and underscores only.');
  end if;
  if p_avatar_path is not null and p_avatar_path !~ ('^' || v_me::text || '/[A-Za-z0-9._-]+$') then
    perform private.refuse('invalid_avatar', 'That picture can''t be used.');
  end if;
  if length(p_phone) > 30 then perform private.refuse('invalid_phone', 'Enter a valid phone number.'); end if;
  begin
    update public.profiles set username = v_name, avatar_path = p_avatar_path where id = v_me;
  exception when unique_violation then
    perform private.refuse('username_taken', 'That username is taken.');
  end;
  update public.member_private set phone = nullif(btrim(p_phone), '') where profile_id = v_me;
end $$;

create function public.set_notification_preferences(p_new_nights boolean, p_changes boolean, p_results boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.require_member();
begin
  insert into public.notification_preferences (profile_id, new_nights, changes, results)
  values (v_me, p_new_nights, p_changes, p_results)
  on conflict (profile_id) do update
    set new_nights = excluded.new_nights, changes = excluded.changes, results = excluded.results;
end $$;

-- A phone belongs to whoever signed in on it last, so a shared phone never gets someone else's pushes.
create function public.register_device_token(p_token text, p_environment text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.require_member();
begin
  insert into public.device_tokens (profile_id, token, environment) values (v_me, lower(p_token), p_environment)
  on conflict (token) do update set profile_id = excluded.profile_id, environment = excluded.environment;
end $$;
create function public.unregister_device_token(p_token text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.require_member();
begin
  delete from public.device_tokens where token = lower(p_token) and profile_id = v_me;
end $$;

-- Staff change a member's tier (Edit Player Accounts). Nobody can change their own, and only an
-- administrator can touch another staff member. Losing Competitive gives up the player's spots on
-- nights that haven't started, and the waitlists move up.
create function public.set_membership(p_profile_id uuid, p_membership text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.require_staff(); v_role text; v_old text;
begin
  if p_profile_id = v_me then
    raise exception using errcode = '42501', message = 'You can''t change your own membership.', hint = 'own_account';
  end if;
  if p_membership is null or p_membership not in ('Casual', 'Competitive', 'Deactivated') then
    perform private.refuse('invalid_membership', 'Choose Casual, Competitive or Deactivated.');
  end if;
  perform private.lock_many_nights();
  select role, membership into v_role, v_old from public.profiles where id = p_profile_id and deleted_at is null for no key update;
  if not found then perform private.refuse('unknown_player', 'No such member.'); end if;
  if v_role in ('employee', 'administrator') then perform private.require_admin(); end if;
  update public.profiles set membership = p_membership where id = p_profile_id;
  if v_old = 'Competitive' and p_membership <> 'Competitive' then
    perform private.release_upcoming_rsvps(p_profile_id, private.now());
  end if;
end $$;

create function public.set_role(p_profile_id uuid, p_role text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.require_admin();
begin
  if p_profile_id = v_me then
    raise exception using errcode = '42501', message = 'You can''t change your own role.', hint = 'own_account';
  end if;
  if p_role is null or p_role not in ('player', 'employee', 'administrator') then
    perform private.refuse('invalid_role', 'Choose player, employee or administrator.');
  end if;
  update public.profiles set role = p_role where id = p_profile_id and deleted_at is null;
  if not found then perform private.refuse('unknown_player', 'No such member.'); end if;
end $$;
