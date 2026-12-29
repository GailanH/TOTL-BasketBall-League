/*
 * SAMPLE DATA. Everything the site shows about venues, nights and players comes from this one
 * object, and all of it is invented.
 *
 * To go live, replace SAMPLE with the backend's public, read-only schedule and leaderboard:
 *   const LEAGUE = { venues, gameNights } from the public schedule feed
 *                + { seasons } from the public leaderboard feed
 * in the same shape, then call start(LEAGUE) in app.js. The rest of the page doesn't change.
 * The feeds must hold only what a stranger may see: display names, ranks and stats. Never
 * emails, RSVP names or waiver data. Remove the "Prototype" marker in template.html then too.
 *
 * Shapes
 *   venue      { id, name, address, area, mapQuery, notes }
 *   gameNight  { id, venueId, startsAt, endsAt (UTC ISO), capacity, confirmed, waitlisted, status }
 *              status: scheduled | cancelled. Full = confirmed >= capacity.
 *   season     { id, name, status: active | finished, startsAt, endsAt, inPlacement, standings }
 *   standing   { name, rankPoints, startPoints, wins, losses, mvp, svp, nights,
 *                averages: [pts, reb, ast, blk, stl], changes: [RP change per game, oldest first] }
 *
 * Dates are worked out from today so the prototype never looks out of date. The standings were
 * made by tools/simulate-season.mjs with the real scoring rules, so the numbers add up.
 */
const SAMPLE = (() => {
  /** UTC ISO time for a San Antonio wall-clock hour, `days` after the coming Tuesday. */
  const at = (days, hour) => {
    const now = new Date();
    const [y, m, d] = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Chicago' }).format(now).split('-').map(Number);
    const today = new Date(Date.UTC(y, m - 1, d));
    const toTuesday = ((2 - today.getUTCDay() + 7) % 7) || 7;
    const guess = Date.UTC(y, m - 1, d + toTuesday + days, hour);
    const local = new Date(guess).toLocaleString('en-US', { timeZone: 'America/Chicago', hourCycle: 'h23', hour: 'numeric' });
    const offset = (hour - Number(local) + 24) % 24; // 5 in summer, 6 in winter
    return new Date(guess + offset * 3600e3).toISOString();
  };
  const night = (id, venueId, days, hour, capacity, confirmed, waitlisted = 0, status = 'scheduled') => ({
    id, venueId, startsAt: at(days, hour), endsAt: at(days, hour + 2), capacity, confirmed, waitlisted, status,
  });

  return {
    venues: [
      { id: 'a', name: 'Sample Gym A', address: '100 Placeholder St', area: 'Northeast San Antonio', mapQuery: 'Northeast San Antonio, TX', notes: 'Two courts. Park in the north lot and use the side door.' },
      { id: 'b', name: 'Sample Gym B', address: '200 Placeholder Ave', area: 'West San Antonio', mapQuery: 'West San Antonio, TX', notes: 'One court. Check in at the front desk.' },
      { id: 'c', name: 'Sample Gym C', address: '300 Placeholder Blvd', area: 'South San Antonio', mapQuery: 'South San Antonio, TX', notes: 'One court. Street parking only.' },
    ],

    gameNights: [
      night('n1', 'a', 0, 19, 24, 18),
      night('n2', 'b', 2, 19, 20, 20, 3),
      night('n3', 'a', 7, 19, 24, 11),
      night('n4', 'c', 9, 18, 20, 9, 0, 'cancelled'),
      night('n5', 'b', 14, 19, 20, 6),
      night('n6', 'a', 16, 19, 24, 4),
      night('n7', 'c', 21, 18, 20, 2),
      night('n8', 'a', 23, 19, 24, 0),
    ],

    seasons: [
      { id: 's2', name: 'Season 2', status: 'active', inPlacement: 1, standings: [
        {"name":"Odessa R.","rankPoints":790,"startPoints":551,"wins":17,"losses":7,"mvp":4,"svp":1,"nights":6,"averages":[19.5,8.4,6.4,2.1,3.5],"changes":[42,4,-38,-32,66,17,19,-7,15,-17,21,15,15,18,28,-19,13,-19,17,27,19,10,15,10]},
        {"name":"Tavi G.","rankPoints":638,"startPoints":351,"wins":15,"losses":9,"mvp":5,"svp":4,"nights":6,"averages":[17.9,8.6,5.1,1.6,2.5],"changes":[-10,58,36,-18,36,-12,30,5,5,14,15,29,18,-4,19,19,-1,22,13,13,12,-17,-14,19]},
        {"name":"Keyon B.","rankPoints":600,"startPoints":401,"wins":10,"losses":18,"mvp":7,"svp":10,"nights":7,"averages":[19.8,7.1,5.8,2.1,3.1],"changes":[10,-34,-12,42,10,-11,5,34,5,-10,5,27,34,25,-7,5,-3,30,2,-19,25,13,-18,5,4,26,28,-22]},
        {"name":"Marlow T.","rankPoints":599,"startPoints":401,"wins":12,"losses":12,"mvp":4,"svp":2,"nights":6,"averages":[16.4,8.3,4.7,2.2,3.5],"changes":[60,48,40,62,24,8,-21,-3,9,15,-14,-10,-23,-24,-12,28,-13,1,29,-16,-13,11,-2,14]},
        {"name":"Bexley M.","rankPoints":570,"startPoints":451,"wins":10,"losses":10,"mvp":3,"svp":2,"nights":5,"averages":[15.9,8.2,5.5,1.6,2.3],"changes":[-34,48,36,18,-16,-13,28,20,-11,4,31,-6,16,-18,-17,18,14,1,12,-12]},
        {"name":"Rocco D.","rankPoints":409,"startPoints":251,"wins":12,"losses":12,"mvp":5,"svp":3,"nights":6,"averages":[12.3,7.9,4.9,1,1.8],"changes":[-44,-30,54,10,60,1,9,28,17,26,-8,35,-15,9,19,17,23,-12,-14,16,-17,-10,-13,-3]},
        {"name":"Ines V.","rankPoints":368,"startPoints":201,"wins":12,"losses":12,"mvp":2,"svp":6,"nights":6,"averages":[14.5,4.6,3.5,1.4,1.6],"changes":[-2,44,60,22,-14,-15,-6,14,4,8,6,2,-5,19,3,-3,18,12,14,-7,-10,16,3,-16]},
        {"name":"Junie P.","rankPoints":355,"startPoints":151,"wins":9,"losses":9,"mvp":5,"svp":4,"nights":5,"averages":[11.6,6.1,4.6,1,2.3],"changes":[10,42,24,64,48,-13,26,4,-1,9,-15,16,15,-17,-10,-6,-16,24]},
        {"name":"Cassius W.","rankPoints":341,"startPoints":201,"wins":10,"losses":14,"mvp":2,"svp":6,"nights":6,"averages":[13.8,5.2,3.8,1.2,1.7],"changes":[34,42,10,38,2,18,-10,-7,-25,-1,3,11,-13,-15,26,16,3,-21,-15,24,12,-16,22,2]},
        {"name":"Dorian K.","rankPoints":302,"startPoints":0,"wins":13,"losses":14,"mvp":11,"svp":5,"nights":7,"averages":[11.7,3.9,4.1,1,2.5],"changes":[64,8,10,52,50,32,28,-9,-9,-1,-12,26,13,-12,-15,-13,-13,-15,3,-1,26,23,25,18,27,11,-14]},
        {"name":"Santos J.","rankPoints":260,"startPoints":0,"wins":11,"losses":2,"mvp":2,"svp":1,"nights":6,"averages":[9.5,4.7,3.8,0.5,1.2],"changes":[0,22,56,30,32,16,-3,13,13,19,14,29,19]},
        {"name":"Thatcher L.","rankPoints":183,"startPoints":0,"wins":13,"losses":11,"mvp":2,"svp":2,"nights":7,"averages":[9.7,4,2.3,0.8,1.6],"changes":[0,38,-16,30,36,20,1,20,15,14,-13,19,-17,27,25,0,-15,10,-15,-13,-10,-11,19,19]},
        {"name":"Paloma S.","rankPoints":145,"startPoints":0,"wins":8,"losses":11,"mvp":3,"svp":3,"nights":6,"averages":[10.5,4.3,2.8,1.1,2.2],"changes":[40,-10,-10,-16,60,-11,18,18,28,25,-11,18,16,5,2,-5,-16,4,-10]},
        {"name":"Wren A.","rankPoints":125,"startPoints":0,"wins":8,"losses":10,"mvp":1,"svp":5,"nights":7,"averages":[8.1,4.6,2.7,0.6,1.6],"changes":[40,26,26,10,-6,12,-1,-16,5,-6,-8,-13,16,16,10,4,22,-12]},
        {"name":"Beckett N.","rankPoints":23,"startPoints":0,"wins":4,"losses":3,"mvp":0,"svp":1,"nights":6,"averages":[6.6,3.6,1.6,0.1,1],"changes":[22,22,-34,32,-28,13,-4]},
        {"name":"Imara C.","rankPoints":0,"startPoints":0,"wins":2,"losses":5,"mvp":0,"svp":0,"nights":6,"averages":[7.3,3,1.4,0,0.7],"changes":[0,32,20,-26,-26,0,0]},
        {"name":"Lennox H.","rankPoints":0,"startPoints":0,"wins":2,"losses":5,"mvp":0,"svp":0,"nights":7,"averages":[5.6,3.6,2.6,0.1,1.4],"changes":[0,30,-12,-18,0,12,-12]},
      ] },
      { id: 's1', name: 'Season 1', status: 'finished', inPlacement: 0, standings: [
        {"name":"Odessa R.","rankPoints":754,"startPoints":0,"wins":30,"losses":10,"mvp":9,"svp":2,"nights":10,"averages":[19.1,8.4,6.3,1.9,3.7],"changes":[56,72,70,76,80,5,25,26,31,16,23,19,29,34,11,20,-16,7,29,5,-7,17,-8,-8,-15,-13,13,29,13,30,22,19,-20,19,10,12,-15,18,15,5]},
        {"name":"Bexley M.","rankPoints":617,"startPoints":0,"wins":23,"losses":18,"mvp":14,"svp":7,"nights":11,"averages":[17.1,8.3,5.3,1.8,2.3],"changes":[38,76,0,80,10,22,19,-2,34,-1,-5,5,34,-11,31,-3,30,5,33,-4,32,28,22,-7,5,8,23,5,-10,20,22,29,-10,13,-16,3,-21,-2,24,24,34]},
        {"name":"Marlow T.","rankPoints":599,"startPoints":0,"wins":18,"losses":24,"mvp":10,"svp":18,"nights":11,"averages":[17.6,8.3,5,2,3.8],"changes":[10,10,66,76,72,32,-4,24,5,5,5,5,35,-5,5,36,5,5,24,1,24,-9,4,3,28,5,12,-6,32,5,13,2,-8,13,2,32,19,26,17,-22,-7,2]},
        {"name":"Keyon B.","rankPoints":578,"startPoints":0,"wins":24,"losses":24,"mvp":12,"svp":12,"nights":12,"averages":[19.7,7,5.6,2.1,2.8],"changes":[72,64,10,10,10,-1,5,31,30,5,32,26,34,25,-4,5,28,5,32,21,30,-13,4,20,20,5,16,17,31,-8,20,27,29,15,-15,-12,-20,-8,3,-24,14,5,-23,-12,-14,0,8,23]},
        {"name":"Tavi G.","rankPoints":545,"startPoints":0,"wins":22,"losses":13,"mvp":9,"svp":7,"nights":11,"averages":[17.2,7.6,5.3,1.3,2.5],"changes":[10,10,52,48,62,23,33,34,35,31,17,5,-3,29,33,21,14,2,17,1,14,22,15,-15,-11,8,25,-12,17,-4,-1,29,14,-23,-7]},
        {"name":"Rocco D.","rankPoints":414,"startPoints":0,"wins":20,"losses":22,"mvp":8,"svp":6,"nights":11,"averages":[12.6,7.6,4.5,1.1,1.6],"changes":[10,66,58,46,0,-1,5,30,5,-2,36,-8,-21,-6,-8,-14,5,18,-4,26,24,-5,21,-6,22,32,16,3,-13,-8,1,13,-9,26,11,23,-13,16,16,13,-22,12]},
        {"name":"Ines V.","rankPoints":380,"startPoints":0,"wins":20,"losses":16,"mvp":4,"svp":4,"nights":10,"averages":[13.9,4.3,3.7,1,1.9],"changes":[0,46,40,30,58,-4,22,18,-6,-13,-15,-10,22,-7,-5,-10,-4,1,-9,18,17,5,31,17,18,16,25,4,22,13,13,10,14,0,15,-12]},
        {"name":"Cassius W.","rankPoints":364,"startPoints":0,"wins":26,"losses":22,"mvp":6,"svp":1,"nights":12,"averages":[14.7,5.3,3.9,1,1.5],"changes":[46,44,48,-6,50,21,22,-14,-6,-14,23,27,19,16,15,-15,-13,22,27,20,-8,-15,21,-14,11,21,-8,-18,17,17,-11,-11,3,-6,21,23,28,-12,-14,-22,26,-15,-15,9,14,-20,21,-11]},
        {"name":"Junie P.","rankPoints":345,"startPoints":0,"wins":23,"losses":20,"mvp":9,"svp":3,"nights":11,"averages":[12.3,6.3,4.2,1,2],"changes":[64,0,-2,62,10,23,-3,5,26,31,18,23,-5,21,16,10,20,-6,-15,0,29,14,12,-7,25,29,13,-17,19,-24,19,-12,24,6,-21,-21,-19,-21,-18,-7,10,-5,19]},
        {"name":"Paloma S.","rankPoints":230,"startPoints":0,"wins":18,"losses":24,"mvp":4,"svp":10,"nights":12,"averages":[9.9,4.3,3.2,1.2,2.4],"changes":[8,-8,32,8,34,4,-9,25,13,31,22,-11,1,-7,16,24,17,11,27,-12,3,30,-13,-13,1,-16,-16,4,11,-14,14,15,-7,15,2,11,-1,-12,-11,-11,10,2]},
        {"name":"Santos J.","rankPoints":223,"startPoints":0,"wins":18,"losses":21,"mvp":5,"svp":6,"nights":12,"averages":[10.4,4.7,2.9,0.7,1.3],"changes":[38,-12,-6,-2,-2,-6,-7,-3,0,20,16,27,0,19,18,3,1,21,-13,-9,-15,26,5,26,28,-21,11,24,17,11,15,16,-21,15,-2,1,-11,-17,12]},
        {"name":"Dorian K.","rankPoints":209,"startPoints":0,"wins":10,"losses":16,"mvp":5,"svp":9,"nights":12,"averages":[12,3.6,4,0.8,2.7],"changes":[0,0,10,-10,0,19,17,26,5,18,34,3,20,24,-13,1,5,-15,5,19,-13,5,29,26,5,-11]},
        {"name":"Thatcher L.","rankPoints":164,"startPoints":0,"wins":15,"losses":21,"mvp":2,"svp":5,"nights":11,"averages":[8.9,4,2.3,0.7,2.1],"changes":[42,34,30,44,34,-8,-13,-12,18,-16,-15,17,-12,-7,16,5,-6,10,11,-12,-14,3,0,-16,17,12,-23,-13,17,-11,2,-10,-3,28,-10,25]},
        {"name":"Wren A.","rankPoints":88,"startPoints":0,"wins":7,"losses":12,"mvp":1,"svp":6,"nights":10,"averages":[7.4,4.6,2.3,1.2,1.7],"changes":[38,-14,28,-38,52,4,5,-11,11,3,-13,-3,11,-11,8,-1,3,3,13]},
        {"name":"Lennox H.","rankPoints":56,"startPoints":0,"wins":6,"losses":9,"mvp":1,"svp":1,"nights":10,"averages":[6.5,3.7,2.8,0.3,1.3],"changes":[0,0,32,-30,26,1,-9,-15,-5,11,-11,0,19,14,23]},
        {"name":"Imara C.","rankPoints":46,"startPoints":0,"wins":7,"losses":10,"mvp":1,"svp":1,"nights":11,"averages":[9.2,3.7,1.9,0.2,0.9],"changes":[0,0,30,-28,34,-14,-7,-15,17,-13,19,0,-10,15,22,13,-17]},
        {"name":"Beckett N.","rankPoints":10,"startPoints":0,"wins":5,"losses":7,"mvp":0,"svp":1,"nights":10,"averages":[5.9,2.7,1.8,0.2,1],"changes":[0,0,0,24,-24,7,-3,10,8,13,-11,-14]},
        {"name":"Zadie F.","rankPoints":0,"startPoints":0,"wins":8,"losses":11,"mvp":0,"svp":1,"nights":11,"averages":[5.3,3.1,2,0.2,1.4],"changes":[0,18,20,24,18,-13,-16,14,10,-13,-14,17,-18,-13,11,-16,-16,-13,0]},
      ] },
    ],
  };
})();
