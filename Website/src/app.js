/* Shared by both builds: helpers, phone, ranking example, waitlist form and page switching. */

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

// ---------- Phone: the app's result reveal (ResultRevealView.swift) over its Home tab ----------

function startPhone({ seasonName, placeFor, players, nights: [night, later] }) {
  // An invented game, scored with the real rules.
  const game = { stats: [13, 8, 7, 2, 4], score: '21–17', before: 430 };
  const gain = rpChange({ stats: game.stats, tier: tierFor(game.before), won: true, best: true });
  const after = game.before + gain;
  const tier = tierFor(after);
  const nextTier = (t) => TIERS[t.index + 1];
  const progress = (rp) => { const t = tierFor(rp), n = nextTier(t); return n ? (rp - t.min) / (n.min - t.min) : 1; };
  const toGo = (rp) => { const n = nextTier(tierFor(rp)); return n ? `${n.min - rp} RP to ${n.name}` : 'Top tier'; };
  const place = placeFor(after);
  const played = new Date(Date.now() - 864e5).toISOString();

  const icon = (d) => `<svg viewBox="0 0 24 24"><path fill-rule="evenodd" d="${d}"/></svg>`;
  const status = '<div class="ph-status"><span>9:41</span><svg viewBox="0 0 26 12" width="26"><rect x=".5" y=".5" width="22" height="11" rx="3" fill="none" stroke="currentColor"/><rect x="2" y="2" width="19" height="8" rx="1.5" fill="currentColor"/><rect x="24" y="4" width="1.5" height="4" fill="currentColor"/></svg></div>';
  const nightCard = night ? `<div class="ph-card ph-next"><p class="ph-between"><span class="ph-eye">Next game night</span><span class="ph-in">You’re in</span></p>
      <p class="ph-day">${fmt(night.startsAt, { weekday: 'short', month: 'short', day: 'numeric' })}</p>
      <p class="ph-time">${clock(night.startsAt)} – ${clock(night.endsAt)}</p>
      <p class="ph-where">${esc(night.venue.name)} · ${esc(night.venue.address)}<br>${night.spots}</p>
      <p class="ph-btns"><span class="ph-btn ph-main">Directions</span><span class="ph-btn">Details</span></p></div>`
    : '<div class="ph-card"><p class="ph-where">No game nights scheduled yet. Check back soon. New nights show up here with the time and place.</p></div>';

  $('#phone').innerHTML = `<div class="screen" role="img" aria-label="The app’s Home screen with sample data: ${tier.name}, ${after} RP, place ${place}">
      ${status}
      <div class="ph-mark">${$('.home-link svg').outerHTML}</div>
      <p class="ph-eye">${esc(seasonName)} · Competitive member</p>
      <p class="ph-hello">Welcome, demo_user!</p>
      <div class="ph-card"><p class="ph-between"><span class="ph-eye">Your standing</span>${badge(tier)}</p>
        <p class="ph-between ph-stand"><span><b>#${place}</b> of ${players}</span><span><b class="sm">${after}</b> RP</span></p>
        <div class="ph-bar t-${tier.metal}"><i style="width:${progress(after) * 100}%"></i></div>
        <p class="ph-go">${toGo(after)}</p></div>
      <p class="ph-between ph-up"><span>Upcoming game nights</span><em>See all</em></p>
      ${nightCard}
      ${later ? `<div class="ph-card ph-later"><p class="ph-time">${dayShort(later.startsAt)} · ${clock(later.startsAt)}</p><p class="ph-where">${esc(later.venue.name)}</p></div>` : ''}
      <div class="ph-tabs"><span class="on">${icon('M12 3 2 12h3v8h5v-5h4v5h5v-8h3z')}Home</span><span>${icon('M5 4h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zm0 5v9h14V9zm2 2h2v2H7zm4 0h2v2h-2zm4 0h2v2h-2zm-8 3h2v2H7zm4 0h2v2h-2z')}Nights</span><span>${icon('M7 3v2H3v3a4 4 0 0 0 4.500 4A5 5 0 0 0 11 14.900V18H8v3h8v-3h-3v-3.100A5 5 0 0 0 16.500 12 4 4 0 0 0 21 8V5h-4V3zM5 7h2v3a2 2 0 0 1-2-2zm12 0h2v1a2 2 0 0 1-2 2z')}Ranks</span><span>${icon('M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20m0 4a3.500 3.500 0 1 1 0 7 3.500 3.500 0 0 1 0-7m0 9c3 0 5 1.200 6 2.800a8 8 0 0 1-12 0C7 16.200 9 15 12 15')}Profile</span></div>
    </div>
    <div class="reveal" id="reveal" role="group" aria-label="The app’s result screen, sample game">
      <div class="confetti" aria-hidden="true"></div>
      <div aria-hidden="true">${status}</div>
      <p class="ph-eye">Ranked game · ${fmt(played, { month: 'short', day: 'numeric' })}</p>
      <p class="rv-out">Win <span class="rv-score">${game.score}</span> <span class="rv-mvp">MVP</span></p>
      <p class="sr">${signed(gain)} RP. Ranked up to ${tier.name}, ${after} RP.</p>
      <div class="rv-meter" aria-hidden="true"><p class="rv-rp"></p><p class="rv-tier"></p><div class="ph-bar"><i></i></div><p class="ph-between rv-foot"><span></span><span></span></p><p class="rv-up">Ranked up to ${tier.name}</p></div>
      <dl class="ph-card rv-stats">${STATS.map((s, i) => `<div><dd>${game.stats[i]}</dd><dt>${s.short}</dt></div>`).join('')}</dl>
      <button type="button" class="ph-btn ph-main" id="ph-continue">Continue</button>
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

// ---------- Waitlist form ----------
//
// mode 'prototype': checks the answers and sends nothing. 'closed': the build has no
// waitlistEndpoint, so the whole form is switched off. 'open': posts the answers as JSON to the
// endpoint and claims success only after a 2xx reply. No mode stores anything in the browser.

function startJoinForm({ mode, endpoint }) {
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
  async function send(f) {
    const button = $('[type=submit]', form);
    const problem = $('#send-err');
    problem.textContent = '';
    button.disabled = true;
    try {
      const reply = await fetch(endpoint, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name: f.name.value.trim(), email: f.email.value.trim(), side: f.side.value, level: f.level.value,
          adult: f.adult.checked, news: f.news.checked, source: 'website',
        }),
      });
      if (!reply.ok) throw new Error(`status ${reply.status}`);
      form.reset();
      tried = false;
      form.hidden = true;
      done.innerHTML = '<h2 tabindex="-1">You’re on the waitlist</h2><p>When the first dates and gyms are booked, we’ll email you the day, the time and the address.</p>';
      done.hidden = false;
      $('h2', done).focus();
    } catch {
      problem.textContent = 'That didn’t go through, so you’re not on the waitlist yet. Check your connection and try again.';
    } finally { button.disabled = false; }
  }
  form.addEventListener('input', (e) => { if (tried && rules[e.target.name]) check(e.target.name); });
  form.addEventListener('submit', (e) => {
    e.preventDefault();
    tried = true;
    const bad = Object.keys(rules).filter((key) => !check(key));
    if (bad.length) { fields(bad[0])[0].focus(); return; }
    const f = form.elements;
    if (mode === 'closed') return;
    if (mode === 'open') { send(f); return; }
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

// ---------- Pages: #/, #/schedule, #/leaderboard, #/join, plus sections such as #/faq ----------

function startRouter(aliases = {}) {
  const titles = {
    home: document.title, schedule: 'Game nights | TOTL', leaderboard: 'Leaderboard | TOTL',
    join: 'Join the waitlist | TOTL', missing: 'Page not found | TOTL',
  };
  const pages = $$('.page').map((el) => el.dataset.page);
  // #/faq and the like: a <section> with that id, on whichever page holds it.
  const sectionFor = (path) => (/^[a-z]+$/.test(path) ? $(`.page section#${aliases[path] && !pages.includes(path) ? aliases[path] : path}`) : null);
  const positions = {};
  let entry = null, count = 0, first = true;
  if ('scrollRestoration' in history) history.scrollRestoration = 'manual';

  function show() {
    const path = location.hash.replace(/^#\/?/, '').replace(/\/$/, '');
    const section = sectionFor(path);
    const page = path === '' ? 'home' : pages.includes(path) ? path : section ? section.closest('.page').dataset.page : 'missing';
    const back = history.state?.totl; // set when we've been at this entry before
    entry = back ?? `${Date.now()}-${count++}`;
    if (!back) { try { history.replaceState({ totl: entry }, ''); } catch { /* some hosts block it */ } }

    $$('.page').forEach((el) => { el.hidden = el.dataset.page !== page; });
    $$('[data-nav]').forEach((a) => (a.dataset.nav === page ? a.setAttribute('aria-current', 'page') : a.removeAttribute('aria-current')));
    document.title = titles[page];
    if (back && positions[back] !== undefined) scrollTo(0, positions[back]);
    else if (section && !pages.includes(path)) section.scrollIntoView();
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
    const section = sectionFor(href.slice(2)); // already there: just scroll
    if (section && !pages.includes(href.slice(2))) section.scrollIntoView(); else scrollTo(0, 0);
  });
  show();
}
