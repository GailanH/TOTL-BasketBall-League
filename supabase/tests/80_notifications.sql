-- The outbox: who gets a notice, when, and what it says.
create or replace function t.outbox() returns text language sql stable security definer as $$
  select coalesce(string_agg(o.kind || '>' || p.username, ' ' order by o.kind, p.username), '') from public.notification_outbox o join public.profiles p on p.id = o.profile_id $$;
select t.reset(); select t.member('ann'), t.member('ben'), t.member('cat'), t.member('dee'), t.member('cas', 0, 5, 'Casual'); select t.venue('Ramirez') as v \gset
select t.at('2027-01-04 12:00-06');
select t.act(x, 'select public.set_notification_preferences(true, true, true)') from unnest(array['ann','cas']) x \g /dev/null
select gen_random_uuid() as n \gset
create or replace function t.move(p_id uuid, p_venue uuid, s timestamptz, cap integer) returns void language sql as $$
  select t.act('ref', format('select public.save_game_night(%L,%L,%L,%L,1,%s,%L)', p_id, p_venue, s, s + interval '2 hours', cap, 'note')) $$;
select t.move(:'n', :'v', '2027-01-05 19:00-06', 2);
select t.is(t.outbox(), 'new_night>ann', 'new night: opted-in Competitive members only');
select t.is((select title || ': ' || body from public.notification_outbox), 'New game night: Tue, Jan 5 · 7:00 – 9:00 PM at Ramirez, 1 Main St', 'says when and where, in San Antonio time');
truncate public.notification_outbox;
select t.act(x, format('select public.rsvp(%L)', :'n')) from unnest(array['ann','ben','cat']) x \g /dev/null
select t.is(t.outbox(), '', 'an RSVP sends no push');
select t.move(:'n', :'v', '2027-01-05 19:00-06', 2);
select t.is(t.outbox(), '', 'saving without a real change sends nothing');
select t.act('ben', 'select public.set_notification_preferences(false, false, false)') \g /dev/null
select t.move(:'n', :'v', '2027-01-05 20:00-06', 2);
select t.is(t.outbox(), 'night_moved>ann night_moved>cat', 'moved: confirmed and waitlisted, unless they turned it off');
select t.is((select body || (payload ->> 'time_changed') || (payload ->> 'venue_changed') from public.notification_outbox limit 1), 'Now Tue, Jan 5 · 8:00 – 10:00 PM at Ramirez, 1 Main Sttruefalse', 'moved: the new time');
truncate public.notification_outbox;
select t.act('ben', format('select public.cancel_rsvp(%L)', :'n')) \g /dev/null
select t.is(t.outbox(), 'waitlist_promoted>cat', 'a freed spot tells the player who moved up');
truncate public.notification_outbox;
select t.act('dee', format('select public.rsvp(%L)', :'n')) \g /dev/null
select t.move(:'n', :'v', '2027-01-05 20:00-06', 3);
select t.is(t.outbox(), 'waitlist_promoted>dee', 'so does a bigger capacity');
truncate public.notification_outbox;
begin;
select t.act('ref', format('select public.cancel_night(%L)', :'n')) \g /dev/null
select t.act('ref', format('select public.cancel_night(%L)', :'n')) \g /dev/null
select t.is(t.outbox(), 'night_cancelled>ann night_cancelled>cat night_cancelled>dee', 'cancelled: everyone on the list, once');
\i tests/rollback.inc
-- A change that fails leaves no notice behind.
select t.throws(format('do $x$ begin perform t.move(%L,%L,%L,3); raise exception %L; end $x$', :'n', :'v', '2027-01-05 21:00-06', 'boom'), 'P0001', 'a failed change…');
select t.is(t.outbox(), '', '…sends nothing');
-- Results
select t.at('2027-01-05 20:10-06');
select t.act('ref', format('select public.check_in(%L,%L)', :'n', t.uid(x))) from unnest(array['ann','cat','dee']) x \g /dev/null
select t.record('[["ann","A",10,5,4,1,2],["cat","B",0,0,0,0,0]]', 'A', null, :'n') as m \gset
select t.record('[["ann","A",10,5,4,1,2],["cat","B",0,0,0,0,0]]', 'A', null, :'n') as m2 \gset
select t.is(t.outbox(), '', 'recording a game doesn''t push yet');
select t.act('ref', format('select public.close_night(%L)', :'n')) \g /dev/null
select t.is(t.outbox(), 'results>ann results>cat', 'closing the night sends results to those who played');
select t.is((select body from public.notification_outbox o where profile_id = t.uid('ann')), '+51 RP over 2 games · MVP ×2 · Up to Bronze II', 'results text: net RP, awards, new rank');
select t.is((select body from public.notification_outbox o where profile_id = t.uid('cat')), '-34 RP over 2 games · SVP ×2 · Rookie', 'results text: a bad night');
select t.act('ref', format('select public.reopen_night(%L)', :'n')) \g /dev/null
select t.act('ref', format('select public.delete_game(%L)', (t.game(:'m2','ann')).id)) \g /dev/null
select t.act('ref', format('select public.close_night(%L)', :'n')) \g /dev/null
select t.is((select count(*) || ' ' || max(body) from public.notification_outbox where profile_id = t.uid('ann')), '1 +26 RP over 1 game · MVP ×1 · Up to Bronze III', 'closing again corrects the unsent notice instead of adding one');

-- The sender's side
select t.act('ann', format('select public.register_device_token(%L,%L)', repeat('AB', 32), 'sandbox')) \g /dev/null
set role service_role;
create temp table batch as select * from public.claim_notifications(10);
reset role;
select t.is((select string_agg(devices::text, ' ' order by devices = '[]' desc) from batch), '[] [{"token": "' || repeat('ab', 32) || '", "environment": "sandbox"}]', 'the sender gets each player''s phones');
select t.is((select count(*) from public.claim_notifications(10)), 0::bigint, 'a claimed notice isn''t handed out twice');
select public.finish_notification((select id from batch where devices <> '[]'), null, array[repeat('ab', 32)]);
select t.is((select count(*) from public.device_tokens), 0::bigint, 'a phone Apple says is gone is forgotten');
select public.finish_notification((select id from batch where devices = '[]'), 'APNs 503');
select t.at('2027-01-05 20:20-06');
select t.is((select count(*) from public.claim_notifications(10)), 1::bigint, 'a failed one is offered again after 5 minutes; a sent one never');
select t.at('2027-01-06 20:20-06');
select t.is((select count(*) from public.claim_notifications(10)), 0::bigint, 'stale notices are never sent');
-- A shared phone follows whoever signed in last.
select t.act(x, format('select public.register_device_token(%L,%L)', repeat('cd', 32), 'production')) from unnest(array['ann','ben']) x \g /dev/null
select t.is((select string_agg(p.username, ',') from public.device_tokens d join public.profiles p on p.id = d.profile_id), 'ben', 'a shared phone gets only the latest member''s pushes');
select t.act('ann', format('select public.unregister_device_token(%L)', repeat('cd', 32))) \g /dev/null
select t.is((select count(*) from public.device_tokens), 1::bigint, 'and only that member can unregister it');
