-- TOTL backend, part 10: live updates. Messages say only "this changed" (a table name and an id);
-- the phone then re-reads it through the normal, checked route. Nothing private is broadcast.
--   league            game nights, games and seasons, for signed-in members
--   player:<user id>  that player's own RSVP
-- https://supabase.com/docs/guides/realtime/authorization

create function private.broadcast_change() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_row jsonb := to_jsonb(coalesce(new, old)); v_topic text := 'league';
begin
  if tg_table_name = 'rsvps' then v_topic := 'player:' || (v_row ->> 'profile_id'); end if;
  begin
    perform realtime.send(jsonb_build_object('table', tg_table_name, 'id',
      case when tg_table_name = 'rsvps' then v_row ->> 'game_night_id' else v_row ->> 'id' end), 'changed', v_topic, true);
  exception when others then
    -- A live update is a nicety. It must never undo an RSVP or a recorded game.
    raise warning 'TOTL live update not sent: %', sqlerrm;
  end;
  return null;
end $$;
revoke all on function private.broadcast_change() from public, anon, authenticated;

create trigger broadcast after insert or update or delete on public.game_nights for each row execute function private.broadcast_change();
create trigger broadcast after insert or update or delete on public.matches     for each row execute function private.broadcast_change();
create trigger broadcast after insert or update or delete on public.seasons     for each row execute function private.broadcast_change();
create trigger broadcast after insert or update or delete on public.rsvps       for each row execute function private.broadcast_change();

create policy "TOTL members listen to the league and themselves" on realtime.messages for select to authenticated
using (
  realtime.messages.extension = 'broadcast'
  and (select private.is_member())
  and (select realtime.topic()) in ('league', 'player:' || (select auth.uid())::text)
);
