/* The site itself. Everything shown about the league comes from the object passed to start(). */

const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
const esc = (v) => String(v).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const signed = (n) => (n > 0 ? `+${n}` : n < 0 ? `−${-n}` : '0');
const tone = (n) => (n > 0 ? 'up' : n < 0 ? 'down' : '');
const plural = (n, word) => `${n} ${word}${n === 1 ? '' : 's'}`;
const badge = (tier) => `<span class="tier t-${tier.metal}">${tier.name}</span>`;

const TZ = 'America/Chicago';
const fmt = (iso, options) => new Intl.DateTimeFormat('en-US', { timeZone: TZ, ...options }).format(new Date(iso));
const dayShort = (iso) => fmt(iso, { weekday: 'short', month: 'short', day: 'numeric' });
const clock = (iso) => fmt(iso, { hour: 'numeric', minute: '2-digit' });
const timeRange = (n) => `${clock(n.startsAt)} to ${clock(n.endsAt)}`;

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

  startPhone(active, upcoming.filter((n) => n.status !== 'cancelled'), venueOf, spotsLeft);
}

// ---------- Phone: the app's result reveal (ResultRevealView.swift) over its Home tab ----------

function startPhone(season, [night, later], venueOf, spotsLeft) {
  // An invented game, scored with the real rules.
  const game = { stats: [13, 8, 7, 2, 4], score: '21–17', before: 430 };
  const gain = rpChange({ stats: game.stats, tier: tierFor(game.before), won: true, best: true });
  const after = game.before + gain;
  const tier = tierFor(after);
  const nextTier = (t) => TIERS[t.index + 1];
  const progress = (rp) => { const t = tierFor(rp), n = nextTier(t); return n ? (rp - t.min) / (n.min - t.min) : 1; };
  const toGo = (rp) => { const n = nextTier(tierFor(rp)); return n ? `${n.min - rp} RP to ${n.name}` : 'Top tier'; };
  const place = season.standings.filter((p) => p.rankPoints > after).length + 1;
  const played = new Date(Date.now() - 864e5).toISOString();

  const icon = (d) => `<svg viewBox="0 0 24 24"><path fill-rule="evenodd" d="${d}"/></svg>`;
  const status = '<div class="ph-status"><span>9:41</span><svg viewBox="0 0 26 12" width="26"><rect x=".5" y=".5" width="22" height="11" rx="3" fill="none" stroke="currentColor"/><rect x="2" y="2" width="19" height="8" rx="1.5" fill="currentColor"/><rect x="24" y="4" width="1.5" height="4" fill="currentColor"/></svg></div>';
  const nightCard = night ? `<div class="ph-card ph-next"><p class="ph-between"><span class="ph-eye">Next game night</span><span class="ph-in">You’re in</span></p>
      <p class="ph-day">${fmt(night.startsAt, { weekday: 'short', month: 'short', day: 'numeric' })}</p>
      <p class="ph-time">${clock(night.startsAt)} – ${clock(night.endsAt)}</p>
      <p class="ph-where">${esc(venueOf(night).name)} · ${esc(venueOf(night).address)}<br>${spotsLeft(night) ? `${spotsLeft(night)} of ${night.capacity} spots left` : `Full · ${night.waitlisted} waiting`}</p>
      <p class="ph-btns"><span class="ph-btn ph-main">Directions</span><span class="ph-btn">Details</span></p></div>` : '';

  $('#phone').innerHTML = `<div class="screen" role="img" aria-label="The app’s Home screen with sample data: ${tier.name}, ${after} RP, place ${place}, and the next game night">
      ${status}
      <div class="ph-mark">${$('.home-link svg').outerHTML}</div>
      <p class="ph-eye">${esc(season.name)} · Competitive member</p>
      <p class="ph-hello">Welcome, demo_user!</p>
      <div class="ph-card"><p class="ph-between"><span class="ph-eye">Your standing</span>${badge(tier)}</p>
        <p class="ph-between ph-stand"><span><b>#${place}</b> of ${season.standings.length + 1}</span><span><b class="sm">${after}</b> RP</span></p>
        <div class="ph-bar t-${tier.metal}"><i style="width:${progress(after) * 100}%"></i></div>
        <p class="ph-go">${toGo(after)}</p></div>
      <p class="ph-between ph-up"><span>Upcoming game nights</span><em>See all</em></p>
      ${nightCard}
      ${later ? `<div class="ph-card ph-later"><p class="ph-time">${dayShort(later.startsAt)} · ${clock(later.startsAt)}</p><p class="ph-where">${esc(venueOf(later).name)}</p></div>` : ''}
      <div class="ph-tabs"><span class="on">${icon('M12 3 2 12h3v8h5v-5h4v5h5v-8h3z')}Home</span><span>${icon('M5 4h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zm0 5v9h14V9zm2 2h2v2H7zm4 0h2v2h-2zm4 0h2v2h-2zm-8 3h2v2H7zm4 0h2v2h-2z')}Nights</span><span>${icon('M7 3v2H3v3a4 4 0 0 0 4.500 4A5 5 0 0 0 11 14.900V18H8v3h8v-3h-3v-3.100A5 5 0 0 0 16.500 12 4 4 0 0 0 21 8V5h-4V3zM5 7h2v3a2 2 0 0 1-2-2zm12 0h2v1a2 2 0 0 1-2 2z')}Ranks</span><span>${icon('M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20m0 4a3.500 3.500 0 1 1 0 7 3.500 3.500 0 0 1 0-7m0 9c3 0 5 1.200 6 2.800a8 8 0 0 1-12 0C7 16.200 9 15 12 15')}Profile</span></div>
    </div>
    <div class="reveal" id="reveal" role="group" aria-label="The app’s result screen, sample game">
      <div aria-hidden="true">${status}</div>
      <p class="ph-eye">Ranked game · ${fmt(played, { month: 'short', day: 'numeric' })}</p>
      <p class="rv-out">Win</p>
      <p class="rv-score">${game.score} <span class="rv-mvp">MVP</span></p>
      <dl class="ph-card rv-stats">${STATS.map((s, i) => `<div><dd>${game.stats[i]}</dd><dt>${s.short}</dt></div>`).join('')}</dl>
      <p class="sr">${signed(gain)} RP. Ranked up to ${tier.name}, ${after} RP.</p>
      <div class="rv-meter" aria-hidden="true"><p class="rv-rp"></p><p class="rv-tier"></p><div class="ph-bar"><i></i></div><p class="ph-between rv-foot"><span></span><span></span></p><p class="rv-up">Ranked up to ${tier.name}</p></div>
      <button type="button" class="ph-btn ph-main" id="ph-continue">Continue</button>
      <div class="confetti" aria-hidden="true"></div>
    </div>`;

  const reveal = $('#reveal');
  const bar = $('.ph-bar', reveal);
  const [footNow, footNext] = $$('.rv-foot span', reveal);
  let frame = 0;
  function meter(value) {
    const rp = Math.round(value), t = tierFor(rp);
    $('.rv-rp', reveal).textContent = `${rp === game.before ? '+0' : signed(rp - game.before)} RP`;
    $('.rv-tier', reveal).innerHTML = badge(t);
    bar.className = `ph-bar t-${t.metal}`;
    bar.firstChild.style.width = `${progress(rp) * 100}%`;
    footNow.textContent = `${rp} RP`;
    footNext.textContent = toGo(rp);
  }
  function settle() {
    meter(after);
    reveal.classList.add('settled');
    if (calm()) return;
    const colors = ['var(--tier)', 'var(--orange)', 'var(--maple)', 'var(--good)', 'var(--muted)'];
    const box = $('.confetti', reveal);
    box.className = `confetti t-${tier.metal}`;
    box.innerHTML = Array.from({ length: 34 }, (_, i) => `<i style="left:${Math.random() * 100}%;background:${colors[i % 5]};--spin:${Math.round(Math.random() * 900 - 450)}deg;animation-delay:${(Math.random() * 0.6).toFixed(2)}s;animation-duration:${(1.6 + Math.random()).toFixed(2)}s"></i>`).join('');
  }
  // Same timing as the app: half a second, then 1.6 seconds of counting. Reduced motion goes
  // straight to the result.
  function play() {
    cancelAnimationFrame(frame);
    reveal.hidden = false;
    reveal.classList.remove('settled');
    $('.confetti', reveal).innerHTML = '';
    if (calm()) { settle(); return; }
    meter(game.before);
    let began;
    const tick = (now) => {
      began ??= now;
      const t = clamp((now - began - 500) / 1600, 0, 1);
      if (t === 1) { settle(); return; }
      meter(game.before + gain * (t < 0.5 ? 2 * t * t : 1 - 2 * (1 - t) ** 2));
      frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
  }

  meter(game.before);
  if (calm() || !('IntersectionObserver' in window)) settle();
  else {
    const seen = new IntersectionObserver((entries) => {
      if (entries.some((e) => e.isIntersecting)) { seen.disconnect(); play(); }
    }, { threshold: 0.6 });
    seen.observe($('#phone'));
  }
  $('#ph-continue').addEventListener('click', () => {
    cancelAnimationFrame(frame);
    reveal.hidden = true;
    $('#replay').focus({ preventScroll: true });
  });
  $('#replay').addEventListener('click', () => {
    const { top, bottom } = $('#phone').getBoundingClientRect();
    if (top < 0 || bottom > innerHeight) $('#phone').scrollIntoView({ block: 'center', behavior: calm() ? 'auto' : 'smooth' });
    play();
  });
}

const calm = () => matchMedia('(prefers-reduced-motion: reduce)').matches;

// ---------- Ranking example ----------

function startCalculator() {
  const form = $('#calc');
  const range = $('#tier');
  $('.step-bars').innerHTML = TIERS.map((t, i) => `<i class="t-${t.metal}" style="height:${12 + i * 6.3}%"></i>`).join('');
  const example = [19, 7, 5, 1, 3];
  $('#stat-rows').innerHTML = STATS.map((s, i) => `<div class="stat">
      <label for="s-${s.key}">${s.label}<small id="avg-${s.key}"></small></label>
      <span class="stepper"><button type="button" data-step="-1" data-i="${i}" aria-label="One fewer ${s.label.toLowerCase().slice(0, -1)}">−</button><input id="s-${s.key}" type="number" inputmode="numeric" min="0" max="${s.max}" value="${example[i]}" aria-describedby="avg-${s.key}"><button type="button" data-step="1" data-i="${i}" aria-label="One more ${s.label.toLowerCase().slice(0, -1)}">+</button></span>
      <output for="s-${s.key}"></output></div>`).join('');
  const inputs = STATS.map((s) => $(`#s-${s.key}`));
  let sayLater;

  function draw() {
    const tier = TIERS[range.value];
    const stats = inputs.map((el, i) => clamp(Math.trunc(Number(el.value)) || 0, 0, STATS[i].max));
    const won = form.won.value === '1';
    const best = form.best.checked;
    const canUpset = won && tier.name !== 'Elite'; // nobody ranks above Elite
    form.underdog.disabled = !canUpset;
    const underdog = canUpset && form.underdog.checked ? underdogBonus(1) : 0;
    const placement = form.placement.checked;
    const change = rpChange({ stats, tier, won, best, underdog, placement });

    $$('.step-bars i').forEach((el, i) => { el.classList.toggle('on', i === tier.index); el.classList.toggle('got', i <= tier.index); });
    const span = tier.max === Infinity ? `${tier.min} RP and up` : `${tier.min} to ${tier.max} RP`;
    range.setAttribute('aria-valuetext', `${tier.name}, ${span}`);
    $('#tier-now').innerHTML = `${badge(tier)}<span>${span}. Drag or tap the steps to change tier.</span>`;
    $('#best-label').textContent = won ? 'Best game on my team (MVP)' : 'Best game on my team (SVP)';
    STATS.forEach((s, i) => {
      const score = statScore(stats[i], tier.averages[i]);
      $(`#avg-${s.key}`).textContent = `${tier.name} average: ${tier.averages[i]}`;
      const out = $$('.stat output')[i];
      out.textContent = signed(score);
      out.className = tone(score);
    });

    // The same steps as MatchScoring.score, shown as a sum.
    const raw = performanceScore(stats, tier);
    const half = Math.trunc(baseRP(stats, tier) / RULES.performanceDivisor);
    const rows = [[won ? 'Win' : best ? 'Loss, as SVP' : 'Loss', won ? RULES.winBonus : best ? -RULES.svpLossPenalty : -RULES.lossPenalty],
      [`Stat line (${signed(raw)}, counts half)`, half]];
    let running = rows[0][1] + half;
    const limit = (to, why) => { if (to !== running) { rows.push([why, to - running]); running = to; } };
    if (won) {
      limit(Math.max(running, RULES.winnerMinimumGain), `Winners gain at least ${RULES.winnerMinimumGain}`);
      if (best) { rows.push(['MVP', RULES.mvpBonus]); running += RULES.mvpBonus; }
      if (underdog) { rows.push(['Underdog win', underdog]); running += underdog; }
      limit(Math.min(running, RULES.gameGainCap), `Most a game can earn is ${RULES.gameGainCap}`);
    } else if (best) limit(Math.min(running, RULES.svpMaxGain), `Most an SVP can gain is ${RULES.svpMaxGain}`);
    else limit(Math.min(running, 0), 'Only the SVP can gain in a loss');
    limit(Math.max(running, -RULES.maxGameLoss), `Most a game can cost is ${RULES.maxGameLoss}`);
    if (placement) rows.push(['Placement game, double', running]);
    $('#sum').innerHTML = rows.map(([k, v]) => `<div><dt>${k}</dt><dd class="${tone(v)}">${signed(v)}</dd></div>`).join('');

    const from = tier.min + 24; // about the middle of the tier
    const to = Math.max(0, from + change);
    const after = tierFor(to);
    const verdict = after.index > tier.index ? `Rank up: ${after.name}` : after.index < tier.index ? `Down to ${after.name}` : '';
    $('#rp').innerHTML = `${signed(change)}<small>RP</small>${badge(after)}`;
    $('#move').innerHTML = `${verdict ? `<strong>${verdict}</strong>` : ''}From ${from} RP to ${to} RP ${badge(after)}`;
    clearTimeout(sayLater);
    sayLater = setTimeout(() => { $('#calc-live').textContent = `${change < 0 ? 'minus ' : ''}${Math.abs(change)} RP. ${from} to ${to}, ${after.name}.`; }, 600);
  }

  form.addEventListener('submit', (e) => e.preventDefault());
  form.addEventListener('input', draw);
  range.addEventListener('input', draw);
  form.addEventListener('click', (e) => {
    const b = e.target.closest('[data-step]');
    if (!b) return;
    const el = inputs[b.dataset.i];
    el.value = clamp((Math.trunc(Number(el.value)) || 0) + Number(b.dataset.step), 0, Number(el.max));
    draw();
  });
  // Tidy an empty or out-of-range entry when the field is left.
  inputs.forEach((el) => el.addEventListener('blur', () => { el.value = clamp(Math.trunc(Number(el.value)) || 0, 0, Number(el.max)); draw(); }));
  draw();
}

// ---------- Waitlist form (prototype: nothing leaves the page) ----------

function startJoinForm() {
  const form = $('#join-form');
  const done = $('#join-done');
  const rules = {
    name: () => (form.elements.name.value.trim() ? '' : 'Enter your name.'),
    email: () => {
      const v = form.elements.email.value.trim();
      if (!v) return 'Enter your email address.';
      return /^[^\s@]+@[^\s@.]+(\.[^\s@.]+)+$/.test(v) ? '' : 'Enter an email like name@example.com.';
    },
    side: () => (form.elements.side.value ? '' : 'Choose Competitive or Casual.'),
    level: () => (form.elements.level.value ? '' : 'Choose the level that fits best.'),
    adult: () => (form.elements.adult.checked ? '' : 'TOTL is 18 and older. Check the box to confirm your age.'),
  };
  const fields = (key) => { const f = form.elements[key]; return f instanceof RadioNodeList ? [...f] : [f]; };
  function check(key) {
    const message = rules[key]();
    $(`#${key}-err`).textContent = message;
    fields(key).forEach((el) => (message ? el.setAttribute('aria-invalid', 'true') : el.removeAttribute('aria-invalid')));
    return !message;
  }
  let tried = false;
  form.addEventListener('input', (e) => { if (tried && rules[e.target.name]) check(e.target.name); });
  form.addEventListener('submit', (e) => {
    e.preventDefault();
    tried = true;
    const bad = Object.keys(rules).filter((key) => !check(key));
    if (bad.length) { fields(bad[0])[0].focus(); return; }
    const f = form.elements;
    // Going live: send these values to the backend here, and say "You're on the list" only
    // after it answers.
    done.innerHTML = `<h2 tabindex="-1">That would put you on the line</h2>
      <p class="plainly">Prototype: nothing was sent.</p>
      <p>You are not on a waitlist, and these details weren’t saved. This is what the real form would send:</p>
      <dl><dt>Name</dt><dd>${esc(f.name.value.trim())}</dd><dt>Email</dt><dd>${esc(f.email.value.trim())}</dd><dt>Side</dt><dd>${esc(f.side.value)}</dd><dt>Level</dt><dd>${esc(f.level.value)}</dd><dt>18 or older</dt><dd>Yes</dd><dt>News</dt><dd>${f.news.checked ? 'Yes' : 'No'}</dd></dl>
      <p><button class="btn" type="button" id="again">Clear and start over</button></p>`;
    form.hidden = true;
    done.hidden = false;
    $('h2', done).focus();
    $('#again').addEventListener('click', () => {
      form.reset(); tried = false; done.hidden = true; done.innerHTML = ''; form.hidden = false; f.name.focus();
    });
  });
  document.addEventListener('click', (e) => {
    const side = e.target.closest('[data-side]')?.dataset.side;
    if (side) form.elements.side.value = side;
  });
}

// ---------- Pages: #/, #/schedule, #/leaderboard, #/join, plus #/faq and other home sections ----------

function startRouter() {
  const titles = {
    home: document.title, schedule: 'Game nights | TOTL', leaderboard: 'Leaderboard | TOTL',
    join: 'Join the waitlist | TOTL', missing: 'Page not found | TOTL',
  };
  const sections = ['how', 'ranks', 'app', 'membership', 'faq', 'campaign'];
  const positions = {};
  let entry = null, count = 0, first = true;
  if ('scrollRestoration' in history) history.scrollRestoration = 'manual';

  function show() {
    const path = location.hash.replace(/^#\/?/, '').replace(/\/$/, '');
    const page = path === '' || sections.includes(path) ? 'home' : path in titles ? path : 'missing';
    const back = history.state?.totl; // set when we've been at this entry before
    entry = back ?? `${Date.now()}-${count++}`;
    if (!back) { try { history.replaceState({ totl: entry }, ''); } catch { /* some hosts block it */ } }

    $$('.page').forEach((el) => { el.hidden = el.dataset.page !== page; });
    $$('[data-nav]').forEach((a) => (a.dataset.nav === page ? a.setAttribute('aria-current', 'page') : a.removeAttribute('aria-current')));
    document.title = titles[page];
    if (back && positions[back] !== undefined) scrollTo(0, positions[back]);
    else if (sections.includes(path)) $(`#${path}`).scrollIntoView();
    else scrollTo(0, 0);
    if (!first) $(`.page[data-page="${page}"] h1`).focus({ preventScroll: true });
    first = false;
  }
  addEventListener('scroll', () => { if (entry) positions[entry] = scrollY; }, { passive: true });
  addEventListener('hashchange', show);
  document.addEventListener('click', (e) => {
    if (e.target.closest('[data-skip]')) { e.preventDefault(); $('#main').focus(); $('#main').scrollIntoView(); return; }
    // Set the hash by hand, so links also work when a host shows the page inside a frame whose
    // base address isn't its own.
    const a = e.target.closest('a[href^="#/"]');
    if (!a || e.ctrlKey || e.metaKey || e.shiftKey || e.altKey) return;
    e.preventDefault();
    const href = a.getAttribute('href');
    if (href !== (location.hash || '#/')) { location.hash = href; return; }
    const section = href.slice(2); // already there: just scroll
    if (sections.includes(section)) $(`#${section}`).scrollIntoView(); else scrollTo(0, 0);
  });
  show();
}

start(SAMPLE);
startCalculator();
startJoinForm();
startRouter();
