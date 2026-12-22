// Draws the fight and handles input. All rules live in fight.js.
const F = Fight, A = F.A, $ = i => document.getElementById(i);
const cv = $('stage'), g = cv.getContext('2d'), calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
g.imageSmoothingEnabled = false;
const MOVE = {
  bite: {n: '咬合冲刺', bar: [['wind', 24, '压低张嘴'], ['hit', 28, '最多，冲到墙边'], ['open', 64, '咬住墙，拔不出来']], keys: ['bite2', 'dash0', 'stuck0'], how: '等他冲近再起跳，从背上越过去，然后追到墙边砍。', more: '半血后咬空一次会立刻掉头再冲。'},
  hook: {n: '尾部磁钩', bar: [['wind', 22, '尾巴翻过头顶'], ['hit', 46, '最多，射出磁钩'], ['open', 48, '钩子被打掉，失衡']], keys: ['hook1', 'cast0', 'hurt1'], how: '钩子飞来时挥刀，打掉它。跳过去也行，但没有破绽可打。', more: '被钩住不扣血，连按三下攻击键挣脱，不然会被拖过去咬。'},
  gather: {n: '聚甲', bar: [['wind', 20, '仰头张嘴'], ['hit', 66, '最多，废料贴地飞来'], ['back', 14, '合甲']], keys: ['gather1', 'gather0', 'gather2'], how: '废料贴着地面飞，跳过去。之后绕到背后打，或用蓄力弹一发敲掉一块。', more: '正面的伤害全由装甲吃掉，背后照常受伤。'},
  flip: {n: '极性翻转', bar: [['wind', 26, '双爪高举'], ['hit', 10, '砸地'], ['open', 132, '灯灭，废料按低、高、低飞过']], keys: ['flip2', 'slam0', 'vent0'], how: '第一块跳，第二块站着别动，第三块再跳。', more: '灯一灭就能还手，不必等废料飞完。'},
  pincer: {n: '过载夹击', bar: [['wind', 100, '跃到墙边，废料在对面叠高'], ['hit', 13, '两边对撞'], ['open', 112, '撞晕']], keys: ['lock1', 'dash1', 'daze0'], how: '跑到废料那一侧的墙，蹬墙爬过柱顶，等它离墙后落到后面。', more: '半血时必定出现一次。'},
};
const PLAIN = {intro: '开场', stalk: '走位', turn: '转身', weak: '过热绊倒', down: '身体失能'};
const OWNER = {bite: 'bite', dash: 'bite', stuck: 'bite', yank: 'bite', rewind: 'bite', hook: 'hook', cast: 'hook', reel: 'hook', parried: 'hook', chomp: 'hook', gather: 'gather', flip: 'flip', slam: 'flip', vent: 'flip', roar: 'pincer', leap: 'pincer', lock: 'pincer', clamp: 'pincer', daze: 'pincer'};
const PHASE = {bite: 0, dash: 1, stuck: 2, yank: 2, rewind: 0, hook: 0, cast: 1, reel: 2, parried: 2, chomp: 1, gather: 0, flip: 0, slam: 1, vent: 2, roar: 0, leap: 0, lock: 0, clamp: 1, daze: 2};
const TALK = [['intro', 8, 104, 'Zero', '停线。里面还有醒着的人。'], ['intro', 108, 208, 'Ferric', '出来时他们会一模一样，再没有谁会被挑出来。'],
  ['down', 24, 84, 'Ferric', '……那他们该怎么办？'], ['down', 88, 150, 'Zero', '让他们自己选。']];

// ------------------------------------------------------------------ images
const load = s => new Promise(r => { const i = new Image(); i.onload = () => r(i); i.src = 'data:image/png;base64,' + s; });
const sheet = {}, white = {};
function recolour(img, pole) {
  const c = document.createElement('canvas'); c.width = img.width; c.height = img.height;
  const k = c.getContext('2d'); k.drawImage(img, 0, 0); const d = k.getImageData(0, 0, c.width, c.height), v = d.data, [a, b] = [D.base[13], D.base[14]], [x, y] = D.poles[pole];
  for (let i = 0; i < v.length; i += 4) for (const [from, to] of [[a, x], [b, y]]) if (v[i] === from[0] && v[i + 1] === from[1] && v[i + 2] === from[2]) { v[i] = to[0]; v[i + 1] = to[1]; v[i + 2] = to[2]; break; }
  k.putImageData(d, 0, 0); return c;
}
function whiten(img) {                                                              // palette fade: lines stay readable under the flash
  const c = document.createElement('canvas'); c.width = img.width; c.height = img.height; const k = c.getContext('2d'); k.drawImage(img, 0, 0);
  const d = k.getImageData(0, 0, c.width, c.height), v = d.data; for (let i = 0; i < v.length; i++) if (i % 4 < 3) v[i] += (255 - v[i]) * .55; k.putImageData(d, 0, 0); return c;
}
function blit(k, set, n, x, y, flip, pole, img) {
  const s = D[set], [w, h] = s.cell, [ox, oy] = s.origin;
  img = img || (set === 'boss' || set === 'props' ? sheet[set + pole] : sheet[set]); x = Math.round(x); y = Math.round(y);
  k.save(); k.translate(x, y); if (flip) k.scale(-1, 1);
  k.drawImage(img, n % s.columns * w, Math.floor(n / s.columns) * h, w, h, -ox, -oy, w, h); k.restore();
}
const prop = n => D.props.names.indexOf(n), heroAt = n => D.hero.names.indexOf(n), bossAt = n => D.boss.names.indexOf(n);

// ------------------------------------------------------------------ session
let w, brain, fx = [], shake = 0, paused = false, boxes = false, speed = 1, who = 'auto', what = 'full', level = 'normal', flare = false, seed = 5, after = 0, walked = 0, lastX = 0, held = {}, taps = {}, shown = '';
function start(o = {}) {
  ({who = who, what = what, level = level, flare = flare, seed = seed} = o);
  w = F.create({seed, level, flare, only: what === 'full' ? null : what, intro: what === 'full', hp: what === 'pincer' ? F.HALF : F.HP});
  brain = Bot.bot({safe: true, flare}); fx = []; after = 0; walked = 0; lastX = w.b.x; shake = 0; press(); talk();
}
const EV = {dust: 'dust', clang: 'clang', hit: 'hit', spark: 'spark', parry: 'parry', steam: 'steam', blast: 'blast', arc: 'arc', flash: 'spark', bend: 'spark', snap: 'clang', break: 'clang', heat: 'blast', ouch: 'hit'};
const puff = (clip, x, y, dir = -1, wait = 0, vy = 0, ride = null) => fx.push({clip, x, y, dir, t: -wait, vy, ride});
function tick() {
  if (what !== 'full') { w.p.hp = Math.max(w.p.hp, 6); if (w.b.hp < 12) w.b.hp = F.HALF; if (w.over === 'lose') w.over = null; }
  if (w.over) { if (who === 'auto' && ++after > 200) { seed++; start(); } fx.forEach(f => f.t++); fx = fx.filter(alive); return; }
  const was = w.p.cut * 100 + w.p.ct;
  F.step(w, who === 'auto' ? brain(w) : {...held, ...taps}); taps = {};            // a tap shorter than a tick still counts
  const p = w.p, b = w.b, c = p.cut && F.CUTS[p.cut - 1];
  if (c && p.ct === c[0] + 1 && was !== p.cut * 100 + p.ct) puff('cut' + p.cut, 0, 0, p.dir, 0, 0, p);
  walked += (b.x - lastX) * b.dir; lastX = b.x;
  for (const e of w.ev) {
    if (EV[e.k]) puff(EV[e.k], e.x, e.y, 1, 0, e.k === 'steam' ? -.4 : 0);
    if (e.k === 'slam') { shake = 8; puff('dust', e.x - 8, A.floor, -1); puff('dust', e.x + 8, A.floor, 1); }
    if (e.k === 'boom') { shake = 16; for (let i = 0; i < 4; i++) puff('blast', e.x + [0, -14, 12, 2][i], e.y + [0, 8, 4, -14][i], 1, i * 4); }
    if (e.k === 'break') puff('dust', e.x, e.y + 6);
    if (e.k === 'blast') shake = 5;
  }
  if (shake) shake--;
  fx.forEach(f => { f.t++; f.y += f.vy; }); fx = fx.filter(alive); talk();
}
const alive = f => f.t < D.fx.clips[f.clip].reduce((a, c) => a + c[1], 0);
function talk() {
  const b = w.b, l = what === 'full' && TALK.find(l => l[0] === b.st && b.t >= l[1] && b.t < l[2]);
  const s = l ? `${l[3]}：「${l[4]}」` : w.over === 'win' ? '仲裁核心已完整分离，人格数据保留。' : w.over === 'lose' ? '试机素体停机。' : '';
  if ($('say').textContent !== s) $('say').textContent = s;
  $('again').hidden = !(w.over && who !== 'auto');
}

// ------------------------------------------------------------------ frames
function clip(m, t) {
  const [loop, seq] = D.boss.motions[m], all = seq.reduce((a, s) => a + s[1], 0); t = loop ? t % all : Math.min(t, all - 1);
  for (const [f, n] of seq) if ((t -= n) < 0) return f;
}
function bossFrame(b) {
  if (b.st === 'stalk') { if (b.walk) { const n = Math.floor(walked / 4) % 6; return D.boss.motions.walk[1][(n + 6) % 6][0]; } return clip('idle', w.tick); }
  if (b.st === 'gather' && b.done) return clip('seal', b.done);
  return clip(b.st, Math.max(0, b.t - 1));
}
const pole = b => F.OPEN.has(b.st) || b.st === 'down' ? 'dead' : b.heat || b.pole === 'hot' ? 'hot' : b.pole;
function heroFrame(p) {
  if (w.over === 'lose') return 'down'; if (p.held) return 'held'; if (p.hurt) return 'hurt';
  if (p.cut) { const on = p.ct > F.CUTS[p.cut - 1][0]; return p.cut === 4 ? on ? 'air1' : 'air0' : on ? 'cut' + p.cut : 'cut0'; }
  if (p.air) return p.shoot ? 'airshoot' : p.wall && p.dir === p.wall && p.vy > 0 ? 'wall' : p.vy < 0 ? 'jump' : 'fall';
  if (p.dash) return 'dash'; if (p.shoot && !p.run) return 'shoot'; if (p.run) return 'run' + Math.floor(p.run / 5) % 6;
  return 'idle' + (w.tick % 48 < 24 ? 0 : 1);
}

// ------------------------------------------------------------------ painting
function chevrons(x0, x1, y, d, col, gap = 12) {                                     // direction is told by shape, never by colour alone
  const k = calm ? 0 : Math.floor(w.tick / 2) % gap; g.fillStyle = col;
  for (let x = Math.min(x0, x1) + (d > 0 ? k : gap - k); x < Math.max(x0, x1) - 3; x += gap) for (let i = 0; i < 3; i++) { const e = Math.round(x) + (d > 0 ? i : 3 - i); g.fillRect(e, y - 3 + i, 2, 1); g.fillRect(e, y + 2 - i, 2, 1); if (i === 2) g.fillRect(e, y, 2, 1); }
}
const css = c => `rgb(${c})`;
function paint() {
  const b = w.b, p = w.p, pl = pole(b), live = css(D.poles[pl === 'dead' ? 'dead' : pl][1]), s = shake && !calm ? [(shake % 4 < 2 ? 1 : -1) * (shake > 8 ? 2 : 1), shake % 3 ? 0 : 1] : [0, 0];
  g.setTransform(1, 0, 0, 1, 0, 0); g.fillStyle = '#181028'; g.fillRect(0, 0, 240, 160); g.translate(...s); g.drawImage(sheet.arena, 0, 0);
  const ahead = b.dir, both = ['lock', 'clamp', 'leap', 'roar'].includes(b.st), one = ['bite', 'dash', 'stuck', 'rewind', 'flip', 'slam'].includes(b.st);
  for (const d of [-1, 1]) { const on = both || one && d === ahead; blit(g, 'props', prop(on ? 'rail1' : 'rail0'), d < 0 ? 13 : 227, A.floor, d < 0, on ? b.st === 'stuck' ? 'red' : pl : 'dead'); }
  const snout = F.front(b), wall = ahead < 0 ? A.left + 8 : A.right - 8;
  if (b.st === 'bite' || b.st === 'rewind') chevrons(snout, wall, A.floor - 14, ahead, live);
  if (b.st === 'hook') chevrons(b.x + ahead * 50, Math.max(A.left + 8, Math.min(A.right - 8, b.x + ahead * 132)), A.floor + F.HOOK_Y, -ahead, live);
  if (b.st === 'flip' || b.st === 'slam' || b.st === 'vent') { const k = w.blocks.filter(k => k.st === 'charge').sort((m, n) => m.go - n.go)[0]; if (k) chevrons(k.was === 'armor' ? b.x + ahead * 30 : k.x + k.d * 10, k.d < 0 ? A.left + 8 : A.right - 8, A.floor - (k.high ? 43 : 8), k.d, css(D.poles[b.pole][1])); }
  if (b.st === 'lock') { const c = (F.front(b) + (b.side > 0 ? A.left + 16 : A.right - 16)) / 2; chevrons(F.front(b), c, A.floor - 14, ahead, live); chevrons(c, b.side > 0 ? A.left + 18 : A.right - 18, A.floor - 14, -ahead, live); chevrons(c, b.side > 0 ? A.left + 18 : A.right - 18, A.floor - 38, -ahead, live); }
  const crate = k => { const on = !['idle', 'fall'].includes(k.st) || b.st === 'gather' && k.slot >= 0, n = !on ? 'scrap' : k.st === 'armor' && k.hp <= 2 ? 'torn' : k.st === 'armor' && k.hp < F.BLOCK_HP ? 'worn' : 'live', j = ['charge', 'stack'].includes(k.st) && !calm ? w.tick % 4 < 2 ? 0 : 1 : 0;
    blit(g, 'props', prop(n + k.v), k.x + j, A.floor + k.y, false, k.st === 'stack' || k.st === 'slide' ? 'hot' : k.st === 'charge' || k.st === 'lane' ? b.pole : pl); if (k.st === 'armor' && k.t < 6 && b.flash) blit(g, 'props', prop('scrap' + k.v), k.x, A.floor + k.y, false, 'red', white.props); };
  for (const k of w.blocks) if (k.st !== 'armor' && !(k.st === 'charge' && k.was === 'armor')) crate(k);
  const n = bossFrame(b), f = b.dir > 0, lit = b.flash > 5 && !w.blocks.some(k => k.st === 'armor' && k.t < 8);
  blit(g, 'boss', n, b.x, A.floor + b.y, f, pl, lit ? white.boss : null);
  for (const k of w.blocks) if (k.st === 'armor' || k.st === 'charge' && k.was === 'armor') crate(k);
  if (w.hook) {
    const h = w.hook, [tx, ty] = D.boss.tail[n], x0 = b.x + (f ? -tx : tx), y0 = A.floor + b.y + ty, x1 = h.x - h.d * 6, y1 = A.floor + F.HOOK_Y, L = Math.hypot(x1 - x0, y1 - y0), m = Math.max(2, Math.round(L / 4.5));
    for (let i = 0; i <= m; i++) { const t = i / m; blit(g, 'props', prop('link' + i % 2), x0 + (x1 - x0) * t, y0 + (y1 - y0) * t * (2 - t), false, pl); }
    blit(g, 'props', prop('hook'), h.x, y1, h.d > 0, pl);
  }
  if (b.st === 'down' && b.t > 60) { const u = Math.min(1, (b.t - 60) / 60); blit(g, 'fx', D.fx.clips.core[Math.floor(w.tick / 12) % 2][0], b.x + b.dir * 6, A.floor - 24 - u * 34, false); }
  if (!(p.inv && !p.hurt && w.tick % 4 < 2) || p.held) blit(g, 'hero', heroAt(heroFrame(p)), p.x, A.floor + p.y + (p.held ? 3 : 0), p.dir > 0);
  if (p.charge > 40 && w.tick % 6 < 3) { g.fillStyle = p.charge > 120 ? '#fff098' : '#98f8f0'; const r = 12 - w.tick % 12; for (const [x, y] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) g.fillRect(Math.round(p.x + x * r), Math.round(A.floor + p.y - 16 + y * r), 2, 2); }
  for (const q of w.shots) { const c = D.fx.clips[q.k]; blit(g, 'fx', c[Math.floor(w.tick / 3) % c.length][0], q.x, q.y, q.d > 0); }
  for (const e of fx) if (e.t >= 0) { let t = e.t, c = D.fx.clips[e.clip].find(c => (t -= c[1]) < 0); if (c) blit(g, 'fx', c[0], e.x + (e.ride ? e.ride.x : 0), e.y + (e.ride ? A.floor + e.ride.y : 0), e.dir > 0); }
  if (boxes) {
    const r = (q, c) => { g.strokeStyle = c; g.strokeRect(Math.round(q[0]) + .5, Math.round(q[1]) + .5, Math.round(q[2]) - 1, Math.round(q[3]) - 1); };
    r(F.playerBox(p), '#fff'); const B = F.BOX[F.cls(b)]; r(F.place(b, B.body), '#78c890'); r(F.place(b, B.head), '#78c890');
    if (b.st === 'dash' || b.st === 'clamp') r(F.place(b, F.BITE_BOX), '#ff5848'); if (w.hook) r(F.hookBox(w.hook), '#ff5848');
    for (const k of w.blocks) r(F.blockBox(k, 2), ['fly', 'lane', 'slide'].includes(k.st) ? '#ff5848' : '#9098b0');
    if (p.cut && p.ct > F.CUTS[p.cut - 1][0] && p.ct <= F.CUTS[p.cut - 1][0] + F.CUTS[p.cut - 1][1]) r(F.slashBox(p), '#98f8f0');
  }
  g.setTransform(1, 0, 0, 1, 0, 0);                                                  // meters sit on the dark roof
  g.fillStyle = '#101028'; g.fillRect(19, 2, 51, 6); g.fillRect(139, 2, 82, 6);
  for (let i = 0; i < 16; i++) { g.fillStyle = i < p.hp ? p.hp <= 4 ? '#ff5848' : '#98f8f0' : '#283058'; g.fillRect(21 + i * 3, 3, 2, 4); }
  g.fillStyle = '#283058'; g.fillRect(140, 3, 80, 4); g.fillStyle = b.hp > F.HALF ? '#78c890' : '#ffd868'; g.fillRect(220 - Math.round(b.hp / F.HP * 80), 3, Math.round(b.hp / F.HP * 80), 4); g.fillStyle = '#fff'; g.fillRect(180, 2, 1, 6);
  panel();
}
function panel() {
  const b = w.b, own = OWNER[b.st], m = MOVE[own], ph = PHASE[b.st];
  const key = [b.st, own].join();
  if (key === shown) return; shown = key;
  $('move').textContent = m ? m.n : PLAIN[b.st] || ''; $('how').textContent = m ? m.how : b.st === 'weak' ? '装甲过热脱落，把他绊倒了。这段时间他完全不设防。' : b.st === 'down' ? '身体失能，核心弹出。' : b.st === 'intro' ? '按任意操作键可以跳过开场。' : '看他先做什么姿势，再决定跳、砍还是绕后。';
  document.querySelectorAll('#phase b').forEach((e, i) => e.className = m && i === ph ? 'on' : '');
  document.querySelectorAll('.move').forEach(e => e.classList.toggle('on', e.dataset.m === own));
}

// ------------------------------------------------------------------ still pictures for the lower sections
function still(c, names, o = {}) {
  const k = c.getContext('2d'), n = names.length; k.imageSmoothingEnabled = false; k.clearRect(0, 0, c.width, c.height);
  names.forEach((nm, i) => blit(k, 'boss', bossAt(nm), (i + .5) * c.width / n + (o.dx ?? 2), c.height - 6, false, (o.poles || ['red', 'red', 'red'])[i]));
  if (o.armor) F.SLOT.up.forEach(([x, y], i) => blit(k, 'props', prop('live' + i), c.width / 2 + (o.dx ?? 2) + x, c.height - 6 + y + 8, false, o.poles[0]));
}

// ------------------------------------------------------------------ input
const KEY = {ArrowLeft: 'left', KeyA: 'left', ArrowRight: 'right', KeyD: 'right', KeyK: 'jump', KeyX: 'jump', Space: 'jump', KeyL: 'dash', KeyC: 'dash', KeyJ: 'atk', KeyZ: 'atk', KeyI: 'shot', KeyV: 'shot', KeyU: 'flare', KeyB: 'flare'};
function use(k, on) {
  if (on && who === 'auto') start({who: 'me'});
  if (on && w.b.st === 'intro' && w.b.t > 6) w.b.t = F.T.intro;
  if (on && w.over) return; held[k] = on; if (on) taps[k] = true;
}
addEventListener('keydown', e => { const k = KEY[e.code]; if (!k || e.ctrlKey || e.metaKey || e.altKey || e.target.closest('button') && e.code === 'Space' || !seen) return; if (who === 'auto' && e.code === 'Space') return; e.preventDefault(); if (!e.repeat) use(k, true); });
addEventListener('keyup', e => { const k = KEY[e.code]; if (k) held[k] = false; });
addEventListener('blur', () => held = {});
document.querySelectorAll('#pad button').forEach(e => {
  const k = e.dataset.k; e.addEventListener('pointerdown', v => { v.preventDefault(); e.classList.add('on'); use(k, true); });
  for (const t of ['pointerup', 'pointercancel', 'pointerleave']) e.addEventListener(t, () => { e.classList.remove('on'); held[k] = false; });
  e.addEventListener('contextmenu', v => v.preventDefault());
});
const pick = (id, list, get, set) => { $(id).innerHTML = list.map(([v, n]) => `<button type="button" data-v="${v}">${n}</button>`).join(''); $(id).addEventListener('click', e => { const t = e.target.closest('button'); if (t) { set(t.dataset.v); t.blur(); press(); } }); picks.push([id, get]); };
const picks = [];
function press() { for (const [id, get] of picks) $(id).querySelectorAll('button').forEach(e => e.setAttribute('aria-pressed', String(get()) === e.dataset.v)); $('wing').setAttribute('aria-pressed', flare); $('box').setAttribute('aria-pressed', boxes); $('pause').textContent = paused ? '继续' : '暂停'; $('wingkey').hidden = !flare; }
pick('who', [['auto', '看演示'], ['me', '我来打']], () => who, v => start({who: v}));
pick('what', [['full', '完整一战'], ...Object.entries(MOVE).map(([k, m]) => [k, m.n])], () => what, v => start({what: v}));
pick('level', [['story', '故事'], ['normal', '普通'], ['veteran', '老兵']], () => level, v => start({level: v}));
pick('speed', [['1', '原速'], ['0.5', '半速'], ['0.25', '四分之一']], () => speed, v => { speed = +v; });
$('wing').addEventListener('click', e => { start({flare: !flare}); e.target.blur(); });
$('box').addEventListener('click', e => { boxes = !boxes; press(); e.target.blur(); });
$('pause').addEventListener('click', e => { paused = !paused; press(); e.target.blur(); });
$('again').addEventListener('click', e => { seed++; start(); e.target.blur(); });

// ------------------------------------------------------------------ page
$('moves').innerHTML = Object.entries(MOVE).map(([k, m]) => `<article class="move" data-m="${k}"><canvas width="432" height="92" aria-hidden="true"></canvas><div class="bar">${m.bar.map(([c, n, t]) => `<i class="${c}" style="flex:${Math.max(n, 24)}"><b>${n}</b>${t}</i>`).join('')}</div><div class="txt"><h3>${m.n}</h3><p>${m.how}</p><p class="more">${m.more}</p><button type="button" data-m="${k}">单独练这招</button></div></article>`).join('');
$('moves').addEventListener('click', e => { const t = e.target.closest('button'); if (t) { start({what: t.dataset.m}); $('stage').scrollIntoView({block: 'center', behavior: calm ? 'auto' : 'smooth'}); } });
let seen = true, before = 0, acc = 0, manual = false;
const watch = new IntersectionObserver(l => { seen = l[0].isIntersecting; }); watch.observe(cv);
function frame(t) {
  if (!manual) requestAnimationFrame(frame);
  const dt = Math.min(100, t - before); before = t;
  if (paused || manual || !seen && who === 'auto') return;
  acc += dt * .06 * speed; let n = 0; while (acc >= 1 && n++ < 6) { tick(); acc--; } if (n) paint();
}
(async () => {
  const raw = {}; for (const k in IMG) raw[k] = await load(IMG[k]);
  for (const k in D.poles) { sheet['boss' + k] = recolour(raw.boss, k); sheet['props' + k] = recolour(raw.props, k); }
  Object.assign(sheet, {hero: raw.hero, fx: raw.fx, arena: raw.arena}); white.boss = whiten(raw.boss); white.props = whiten(raw.props); $('parts').src = raw.parts.src;
  document.querySelectorAll('#moves canvas').forEach((c, i) => { const m = Object.values(MOVE)[i], k = Object.keys(MOVE)[i], a = {flip: 'blue', pincer: 'hot'}[k] || 'red'; still(c, m.keys, {poles: [a, a, k === 'gather' ? a : 'dead']}); });
  still($('s1'), ['idle0'], {poles: ['red'], armor: true, dx: 14}); still($('s2'), ['flip2'], {poles: ['blue'], dx: 8}); still($('s3'), ['vent0'], {poles: ['dead'], dx: 0});
  start(); requestAnimationFrame(frame);
  self.gharial = {tick, start, paint, w: () => w, hold: () => { manual = true; }, set: o => { if ('boxes' in o) boxes = o.boxes; }, held};
})();
