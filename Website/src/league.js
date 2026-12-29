/* Prototype only: schedule and leaderboard. Everything shown comes from the object passed to start(). */

function start(league) {
  const venueOf = (night) => league.venues.find((v) => v.id === night.venueId);
  const upcoming = league.gameNights
    .filter((n) => new Date(n.endsAt) > new Date())
    .sort((a, b) => a.startsAt.localeCompare(b.startsAt));
  const spotsLeft = (n) => Math.max(0, n.capacity - n.confirmed);

  // ---------- Game nights ----------

  function nightRow(n) {
    const v = venueOf(n);
    const left = spotsLeft(n);
    const state = n.status === 'cancelled' ? 'cancelled' : left === 0 ? 'full' : 'open';
    const spots = {
      cancelled: '<p class="spots">Cancelled<small>Don’t travel to this one.</small></p>',
      full: `<p class="spots">Full, waitlist open<small>${plural(n.waitlisted, 'player')} waiting. Spots pass down in order.</small></p>`,
      open: `<p class="spots">${left} of ${n.capacity} spots left</p>`,
    }[state];
    const seats = state === 'cancelled' ? '' : `<div class="seats" aria-hidden="true">${Array.from({ length: n.capacity }, (_, i) => `<i${i < n.confirmed ? ' class="taken"' : ''}></i>`).join('')}</div>`;
    const which = `${v.name}, ${dayShort(n.startsAt)}`;
    return `<article class="night ${state}" aria-label="${esc(which)}">
      <p class="night-date"><span>${fmt(n.startsAt, { weekday: 'long' })}</span>${fmt(n.startsAt, { month: 'short', day: 'numeric' })}</p>
      <div><h3>${esc(v.name)}</h3><p class="time">${timeRange(n)}</p><p class="muted">${esc(v.address)}, ${esc(v.area)}<br>${esc(v.notes)}</p></div>
      <div>${seats}${spots}</div>
      <div class="night-actions">${state === 'cancelled' ? '' : `
        <a class="link" href="https://www.google.com/maps/search/?api=1&amp;query=${encodeURIComponent(v.mapQuery)}" target="_blank" rel="noopener" aria-label="Open map for ${esc(which)} (new tab)">Open map</a>
        <button class="link" type="button" data-ics="${esc(n.id)}" aria-label="Add ${esc(which)} to calendar">Add to calendar</button>`}</div>
    </article>`;
  }

  let venueFilter = 'all';
  function drawSchedule() {
    const shown = upcoming.filter((n) => venueFilter === 'all' || n.venueId === venueFilter);
    $('#nights').innerHTML = shown.map(nightRow).join('')
      || '<p class="empty">No game nights at this gym yet. Choose another gym to see what’s on.</p>';
    $('#night-count').textContent = `${plural(shown.length, 'game night')} shown`;
  }
  $('#venue-filter').innerHTML = [{ id: 'all', name: 'All gyms' }, ...league.venues]
    .map((v) => `<button type="button" data-venue="${esc(v.id)}" aria-pressed="${v.id === 'all'}">${esc(v.name)}</button>`).join('');
  $('#venue-filter').addEventListener('click', (e) => {
    const b = e.target.closest('button');
    if (!b) return;
    venueFilter = b.dataset.venue;
    $$('#venue-filter button').forEach((x) => x.setAttribute('aria-pressed', x === b));
    drawSchedule();
  });
  drawSchedule();
  $('#home-nights').innerHTML = upcoming.slice(0, 3).map(nightRow).join('')
    || '<p class="empty">No game nights are booked yet. Join the waitlist and we’ll send you the first dates.</p>';

  const next = upcoming.find((n) => n.status !== 'cancelled' && spotsLeft(n) > 0);
  if (next) {
    const v = venueOf(next);
    $('#hero-next').innerHTML = `Next night with room (sample): <strong>${dayShort(next.startsAt)}, ${clock(next.startsAt)}, ${esc(v.name)}, ${esc(v.area)}</strong>. ${plural(spotsLeft(next), 'spot')} left.`;
  }

  function icsFor(n) {
    const v = venueOf(n);
    const stamp = (d) => new Date(d).toISOString().replace(/[-:]|\.\d{3}/g, '');
    const text = (s) => s.replace(/[\\;,]/g, '\\$&').replace(/\n/g, '\\n');
    const lines = [
      'BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//TOTL//Website prototype//EN', 'CALSCALE:GREGORIAN', 'BEGIN:VEVENT',
      `UID:${n.id}-${stamp(n.startsAt)}@totl.example`, `DTSTAMP:${stamp(Date.now())}`,
      `DTSTART:${stamp(n.startsAt)}`, `DTEND:${stamp(n.endsAt)}`,
      `SUMMARY:${text(`TOTL game night at ${v.name} (sample)`)}`,
      `LOCATION:${text(`${v.name}, ${v.address}, ${v.area}`)}`,
      `DESCRIPTION:${text(`${v.notes}\nSample event from the TOTL website prototype. This is not a real game night.`)}`,
      'END:VEVENT', 'END:VCALENDAR',
    ];
    // RFC 5545: lines are at most 75 octets, continued with a leading space. All text is ASCII here.
    return lines.map((l) => l.replace(/(.{73})(?=.)/g, '$1\r\n ')).join('\r\n') + '\r\n';
  }
  document.addEventListener('click', (e) => {
    const b = e.target.closest('[data-ics]');
    if (!b) return;
    const n = league.gameNights.find((x) => x.id === b.dataset.ics);
    const url = URL.createObjectURL(new Blob([icsFor(n)], { type: 'text/calendar;charset=utf-8' }));
    const a = Object.assign(document.createElement('a'), { href: url, download: `totl-${new Intl.DateTimeFormat('en-CA', { timeZone: TZ }).format(new Date(n.startsAt))}.ics` });
    document.body.append(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 10000);
    b.textContent = 'Calendar file made';
    setTimeout(() => { b.textContent = 'Add to calendar'; }, 2500);
  });

  // ---------- Leaderboard ----------

  let season = league.seasons.find((s) => s.status === 'active') || league.seasons[0];
  const active = season;
  let open = null;

  $('#home-top').innerHTML = active.standings.slice(0, 5).map((p, i) =>
    `<li><span class="pl">${i + 1}</span><span class="nm">${esc(p.name)}</span>${badge(tierFor(p.rankPoints))}<span class="pts">${p.rankPoints} RP</span></li>`).join('');

  function journey(p) {
    const pts = [p.startPoints];
    p.changes.forEach((c) => pts.push(pts[pts.length - 1] + c));
    const W = 460, H = 210, L = 106, R = 52, T = 14, B = 26;
    const lo = Math.min(...pts), hi = Math.max(...pts);
    const pad = Math.max(12, (hi - lo) * 0.08);
    const min = Math.max(0, lo - pad), max = hi + pad;
    const x = (i) => L + (i / (pts.length - 1)) * (W - L - R);
    const y = (v) => T + (1 - (v - min) / (max - min)) * (H - T - B);
    let lines = TIERS.filter((t) => t.min > min && t.min < max);
    if (lines.length > 4) lines = lines.filter((t) => t.metal === 'Elite' || t.name.endsWith(' III'));
    const last = pts.length - 1;
    return `<svg class="chart" viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(p.name)} went from ${p.startPoints} to ${p.rankPoints} RP over ${last} games">
      ${lines.map((t) => `<line class="grid" x1="${L}" x2="${W - R}" y1="${y(t.min)}" y2="${y(t.min)}"/><text x="${L - 8}" y="${y(t.min) + 4}" text-anchor="end">${t.name}</text>`).join('')}
      <polyline class="path" points="${pts.map((v, i) => `${x(i).toFixed(1)},${y(v).toFixed(1)}`).join(' ')}"/>
      <circle cx="${x(last)}" cy="${y(pts[last])}" r="5.5"/><text class="now" x="${x(last) + 10}" y="${y(pts[last]) + 5}">${pts[last]}</text>
      <text x="${L}" y="${H - 6}">Season start</text><text x="${W - R}" y="${H - 6}" text-anchor="end">${plural(last, 'game')}</text>
    </svg>`;
  }

  function seasonLine(p) {
    const games = p.wins + p.losses;
    const fact = (k, v) => `<div><dt>${k}</dt><dd>${v}</dd></div>`;
    return `<div class="line-in"><div>
        <h4>${esc(season.name)}</h4>
        <dl class="facts">${fact('W–L', `${p.wins}–${p.losses}`)}${fact('Win %', `${Math.round((100 * p.wins) / games)}%`)}${fact('MVP', p.mvp)}${fact('SVP', p.svp)}${fact('Nights', p.nights)}</dl>
        <h4>Averages per game</h4>
        <dl class="facts">${STATS.map((s, i) => fact(`<abbr title="${s.label}" style="text-decoration:none">${s.short}</abbr>`, p.averages[i].toFixed(1))).join('')}</dl>
      </div><div>
        <h4>RP by game: ${tierFor(p.startPoints).name} to ${tierFor(p.rankPoints).name}, ${signed(p.rankPoints - p.startPoints)} RP</h4>
        ${journey(p)}
      </div></div>`;
  }

  function drawBoard() {
    const q = $('#search').value.trim().toLowerCase();
    const rows = season.standings
      .map((p, i) => ({ p, place: i + 1, tier: tierFor(p.rankPoints) }))
      .filter(({ p, tier }) => p.name.toLowerCase().includes(q) || tier.name.toLowerCase().startsWith(q));
    if (!rows.some(({ p }) => p.name === open)) open = null;
    $('#board').innerHTML = rows.map(({ p, place, tier }) => {
      const on = p.name === open;
      return `<tr><td class="place">${place}</td>
        <td><button class="who" type="button" aria-expanded="${on}" data-player="${esc(p.name)}">${esc(p.name)}</button></td>
        <td>${badge(tier)}</td><td class="num opt">${p.wins}–${p.losses}</td><td class="num opt">${p.mvp}</td><td class="pts">${p.rankPoints}</td></tr>
        ${on ? `<tr class="line"><td colspan="6">${seasonLine(p)}</td></tr>` : ''}`;
    }).join('') || `<tr><td colspan="6"><p class="note" style="margin-block:20px">No player matches “${esc($('#search').value.trim())}”. Check the spelling or clear the search.</p></td></tr>`;
    $('#board-count').textContent = `${plural(rows.length, 'player')} shown`;
  }

  function drawSeason() {
    const done = season.status === 'finished';
    $('#season-note').textContent = done
      ? `Final standings for ${season.name}. Ranks reset at the end of a season: everyone drops three tiers and plays five placement games.`
      : `${season.name} is in progress. The ladder moves after every game night. Choose a player to see their season.`;
    $('#placement-note').textContent = season.inPlacement && !done
      ? `${plural(season.inPlacement, 'player')} still in placement. Players show up here after their first five games.` : '';
    const [a, b, c] = season.standings;
    $('#podium').innerHTML = [[b, 2], [a, 1], [c, 3]].filter(([p]) => p).map(([p, place]) =>
      `<button type="button" class="p${place}" data-podium="${esc(p.name)}" aria-label="${['First', 'Second', 'Third'][place - 1]}: ${esc(p.name)}, ${tierFor(p.rankPoints).name}, ${p.rankPoints} RP. Show season.">
        <span class="who"><span class="nm">${esc(p.name)}</span>${badge(tierFor(p.rankPoints))}<span class="pts">${p.rankPoints} RP</span></span><span class="blk">${place}</span></button>`).join('');
    drawBoard();
  }
  $('#season').innerHTML = league.seasons.map((s) => `<option value="${esc(s.id)}">${esc(s.name)} (${s.status === 'finished' ? 'finished' : 'in progress'})</option>`).join('');
  $('#season').value = season.id;
  $('#season').addEventListener('change', (e) => { season = league.seasons.find((s) => s.id === e.target.value); drawSeason(); });
  $('#search').addEventListener('input', drawBoard);
  const rowButton = (name) => $$('#board .who').find((b) => b.dataset.player === name);
  $('#board').addEventListener('click', (e) => {
    const b = e.target.closest('.who');
    if (!b) return;
    const name = b.dataset.player;
    open = open === name ? null : name;
    drawBoard();
    rowButton(name).focus({ preventScroll: true });
  });
  $('#podium').addEventListener('click', (e) => {
    const b = e.target.closest('[data-podium]');
    if (!b) return;
    $('#search').value = '';
    open = b.dataset.podium;
    drawBoard();
    const row = rowButton(open);
    row.focus({ preventScroll: true });
    row.scrollIntoView({ block: 'start', behavior: calm() ? 'auto' : 'smooth' });
  });
  drawSeason();

  startPhone({
    seasonName: active.name,
    placeFor: (rp) => active.standings.filter((p) => p.rankPoints > rp).length + 1,
    players: active.standings.length + 1,
    nights: upcoming.filter((n) => n.status !== 'cancelled').slice(0, 2).map((n) => ({
      ...n, venue: venueOf(n), spots: spotsLeft(n) ? `${spotsLeft(n)} of ${n.capacity} spots left` : `Full · ${n.waitlisted} waiting`,
    })),
  });
}
