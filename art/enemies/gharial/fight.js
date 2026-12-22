// Ferric Gharial fight. Pure logic at 60 ticks a second: no DOM, no clock, seeded dice.
// The page, the bot and the checks all run this file. Player numbers follow
// prototype/scripts/feel_tuning.gd and player.gd, converted to pixels per tick.
(root => {
const A = {floor: 136, left: 16, right: 224};                                  // arena, 208 px between the walls
const HP = 80, HALF = 40, BLOCK_HP = 6;
const T = {                                                                     // boss timing in ticks
  intro: 210, turn: 8,
  bite: {wind: 24, speed: 3.75, stuck: 64, yank: 10, rewind: 24},
  hook: {wind: 22, speed: 4.5, back: 5, range: 132, rest: 18, parried: 48, chomp: 16, snap: 14},
  gather: {wind: 20, gap: 9, close: 14},
  flip: {wind: 26, speed: 3, slam: 10, vent: 60},
  pincer: {roar: 34, leap: 34, lock: 32, speed: 3.75, daze: 112},
  weak: 90, half: 40, down: 150,
};
const LEVEL = {story: {rest: [64, 48], gap: 42, hurt: .5}, normal: {rest: [46, 30], gap: 36, hurt: 1}, veteran: {rest: [30, 18], gap: 33, hurt: 1}};
const HURT = {contact: 2, bite: 4, chomp: 5, fly: 2, lane: 3, pincer: 6};
const BOX = {up: {body: [-13, -54, 31, 54], head: [-54, -44, 42, 22]}, low: {body: [-13, -37, 38, 37], head: [-58, -28, 46, 24]}};
const BITE_BOX = [-56, -27, 74, 27], HOOK_Y = -20, SNOUT = 58, TAIL = 44;
const SLOT = {up: [[-29, -28], [-9, -41], [-15, -13]], low: [[-31, -16], [-6, -30], [-9, -11]]};
const CUTS = [[3, 4, 11, 2, 20, 14], [2, 4, 18, 2, 22, 16], [4, 5, 25, 3, 25, 20], [3, 4, 11, 2, 22, 20]];   // the last one is the air slash
const SHOTS = {normal: [4.75, 2, 8, 6], semi: [6, 6, 16, 10], full: [7, 12, 22, 16], flare: [4.5, 4, 18, 22]};
const LOW = new Set(['bite', 'dash', 'stuck', 'yank', 'rewind', 'lock', 'clamp', 'weak', 'daze', 'chomp']);
const OPEN = new Set(['stuck', 'vent', 'daze', 'weak', 'parried']);                // field off: lamps go dark, shots land in full
const SOFT = new Set([...OPEN, 'yank', 'rewind', 'turn', 'reel', 'down', 'intro']);  // touching him does not hurt
const hit = (a, b) => a[0] < b[0] + b[2] && b[0] < a[0] + a[2] && a[1] < b[1] + b[3] && b[1] < a[1] + a[3];
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));

function create({seed = 1, level = 'normal', flare = false, only = null, intro = true, hp = HP} = {}) {
  const w = {
    tick: 0, stop: 0, seed: seed >>> 0, level, flare, only, ev: [], over: null, log: [],
    rnd() { const s = this.seed = this.seed + 0x6D2B79F5 | 0; let t = Math.imul(s ^ s >>> 15, 1 | s); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; },
    p: {x: 48, y: 0, vx: 0, vy: 0, dir: 1, air: false, run: 0, speed: 2, dash: 0, lock: 0, kick: 0, wall: 0, cut: 0, ct: 0, queue: false, landed: null, inv: 0, hurt: 0,
      hp: 16, charge: 0, cool: 0, fcool: 0, held: false, mash: 0, prev: {}, press: {}, shoot: 0, on: -1},
    b: {x: 176, y: 0, dir: -1, hp, st: intro ? 'intro' : 'stalk', t: 0, armor: 0, flash: 0, ex: hp <= HALF ? 1 : 0, last: [], count: {}, since: {gather: 9, pincer: 0}, heat: 0, pole: 'red', vy: 0, vx: 0, again: 0, rest: 30, target: 0},
    blocks: [[104, 0], [136, 1], [84, 2]].map(([x, v]) => ({x, y: 0, vx: 0, vy: 0, st: 'idle', v, hp: BLOCK_HP, t: 0, slot: -1})),
    shots: [], hook: null,
  };
  return w;
}

// ------------------------------------------------------------------ boxes
const place = (b, r) => [b.dir < 0 ? b.x + r[0] : b.x - r[0] - r[2], A.floor + b.y + r[1], r[2], r[3]];
const cls = b => LOW.has(b.st) ? 'low' : 'up';
const playerBox = p => p.dash && !p.air ? [p.x - 13, A.floor + p.y - 22, 26, 22] : [p.x - 7.5, A.floor + p.y - 30, 15, 30];
const blockBox = (k, m = 1) => [k.x - 8 + m, A.floor + k.y - 16 + m, 16 - 2 * m, 16 - 2 * m];
const slashBox = p => { const c = CUTS[p.cut - 1]; return [p.dir > 0 ? p.x + 7.5 : p.x - 7.5 - c[4], A.floor + p.y - 16 - c[5] / 2, c[4], c[5]]; };
const shotBox = q => { const c = SHOTS[q.k]; return [q.x - c[2] / 2, q.y - c[3] / 2, c[2], c[3]]; };
const hookBox = h => [h.x - 7, A.floor + HOOK_Y - 6, 14, 12];
const slotAt = (b, i) => { const o = SLOT[cls(b)][i]; return [b.x + (b.dir < 0 ? o[0] : -o[0]), b.y + o[1] + 8]; };

// ------------------------------------------------------------------ player
function hurtPlayer(w, n, from, why) {
  const p = w.p;
  if (p.inv || w.over || w.b.st === 'down') return false;
  p.hp = Math.max(0, p.hp - Math.max(1, Math.round(n * LEVEL[w.level].hurt)));
  Object.assign(p, {inv: 90, hurt: 16, vx: Math.sign(p.x - from) || -p.dir, vy: 0, dash: 0, cut: 0, queue: false, charge: 0, held: false});
  w.ev.push({k: 'ouch', x: p.x, y: A.floor + p.y - 16, why}); w.stop = 4;
  if (!p.hp) w.over = 'lose';
  return true;
}
function stepPlayer(w, i) {
  const p = w.p, e = {};
  for (const k of ['jump', 'dash', 'atk', 'shot', 'flare']) { e[k] = !!i[k] && !p.prev[k] || !!p.press[k]; }
  const cutJump = p.prev.jump && !i.jump, freed = p.prev.shot && !i.shot;
  p.prev = {...i}; p.press = {};
  for (const k of ['inv', 'hurt', 'lock', 'cool', 'fcool', 'shoot']) if (p[k]) p[k]--;
  if (p.held) {
    if (e.atk || e.jump || e.dash) { p.mash++; w.ev.push({k: 'spark', x: p.x, y: A.floor + p.y - 18}); }
    if (p.mash >= 3) { p.held = false; p.inv = 26; p.air = true; p.vy = -3; p.vx = 0; if (w.hook) w.hook.held = false; }
    return;
  }
  const axis = p.hurt ? 0 : (i.right ? 1 : 0) - (i.left ? 1 : 0), floor = !p.air, slash = p.cut > 0 && p.cut < 4;
  if (axis && !(p.air && p.lock) && !slash) p.dir = axis;
  if (e.dash && floor && !p.hurt && !slash) { p.dash = 29; w.ev.push({k: 'dust', x: p.x - p.dir * 10, y: A.floor + p.y}); }
  if (p.dash && (!i.dash || p.hurt)) p.dash = 0;
  if (!p.hurt) {
    if (floor) {
      if (slash) { p.vx = 0; p.run = 0; }
      else if (p.dash) p.vx = 3.5 * p.dir;
      else if (!axis) { p.vx = 0; p.run = 0; }
      else { p.run++; p.vx = axis * (p.run <= 5 ? .5 : 2); }
      p.speed = Math.max(2, Math.abs(p.vx));
    } else p.vx = p.lock ? p.kick * p.speed : axis * p.speed;
    if (cutJump && p.vy < 0) p.vy = 0;
    if (e.jump) {
      if (p.air && p.wall && !p.lock) {
        p.kick = -p.wall; p.dir = p.kick; p.speed = i.dash ? 3.5 : 2; p.vx = p.kick * p.speed; p.vy = -4.75; p.lock = 7; p.cut = 0;
        w.ev.push({k: 'dust', x: p.x + p.wall * 8, y: A.floor + p.y - 6});
      } else if (floor) { p.vy = -5; p.air = true; p.speed = p.dash ? 3.5 : 2; if (axis) p.vx = axis * p.speed; p.dash = 0; if (slash) p.cut = 0; p.on = -1; }
    }
    if (e.atk) {
      if (!p.cut) { p.cut = p.air ? 4 : 1; p.ct = 0; p.landed = null; p.dash = 0; if (axis) p.dir = axis; } else p.queue = true;
    }
    if (e.flare && w.flare && !p.fcool) { p.fcool = 90; p.shoot = 14; w.shots.push({k: 'flare', x: p.x + p.dir * 14, y: A.floor + p.y - 18, d: p.dir}); }
    if (e.shot && !p.cool && w.shots.filter(q => q.k !== 'flare').length < 3) fire(w, 'normal');
    if (i.shot) p.charge++;
    if (freed || !i.shot) { if (p.charge >= 120) fire(w, 'full'); else if (p.charge >= 40) fire(w, 'semi'); p.charge = 0; }
  }
  if (p.cut) {
    const c = CUTS[p.cut - 1]; p.ct++;
    if (p.ct >= c[0] + c[1] + c[2]) { const next = p.queue && p.cut < 3; p.cut = next ? p.cut + 1 : 0; p.ct = 0; p.queue = false; p.landed = null; if (next && axis) p.dir = axis; }
  }
  // move, then gravity: the project's order
  p.x += p.vx; const before = p.y;
  if (p.air) p.y += p.vy;
  p.x = clamp(p.x, A.left + 7.5, A.right - 7.5);
  p.wall = p.x <= A.left + 7.5 ? -1 : p.x >= A.right - 7.5 ? 1 : 0;
  const tops = w.blocks.map((k, n) => [n, k.y - 16, k]).filter(([, , k]) => k.st === 'idle' && Math.abs(k.x - p.x) < 14);
  if (p.air) {
    p.vy = Math.min(p.vy + .25, 7);
    if (p.wall && axis === p.wall && p.vy > 1.5) p.vy = 1.5;
    const land = p.vy > 0 && tops.find(([, y]) => before <= y + .01 && p.y >= y);
    if (land) { p.y = land[1]; p.on = land[0]; }
    if (land || p.y >= 0) { if (!land) { p.y = 0; p.on = -1; } p.air = false; p.vy = 0; if (p.cut === 4) p.cut = 0; }
  } else if (p.y < 0 && !tops.some(([, y]) => Math.abs(y - p.y) < 1)) { p.air = true; p.vy = 0; p.on = -1; p.dash = 0; }
  if (p.dash) { p.dash--; if (p.wall) p.dash = 0; }
}
function fire(w, k) {
  const p = w.p; p.cool = 10; p.shoot = 14;
  w.shots.push({k, x: p.x + p.dir * 16, y: A.floor + p.y - 19, d: p.dir}); w.ev.push({k: 'flash', x: p.x + p.dir * 18, y: A.floor + p.y - 19});
}

// ------------------------------------------------------------------ damage to the boss
function drop(w, k, vx, vy = -2.6) { Object.assign(k, {st: 'fall', vx, vy, slot: -1, hp: BLOCK_HP, t: 0}); }
function strike(w, n, from, x, y, kind) {
  const b = w.b;
  if (b.flash || b.st === 'intro' || b.st === 'down' || b.st === 'half') return false;
  const plates = w.blocks.filter(k => k.st === 'armor');
  if (plates.length && from * b.dir > 0 && kind !== 'flare') {                    // armour only covers the front
    const k = plates.reduce((a, c) => Math.abs(A.floor + c.y - 8 - y) < Math.abs(A.floor + a.y - 8 - y) ? c : a);
    k.hp -= n; b.flash = 8; k.t = 0; w.ev.push({k: 'clang', x, y});
    if (k.hp <= 0) { drop(w, k, b.dir * 1.6); w.ev.push({k: 'break', x: k.x, y: A.floor + k.y - 8}); }
    return true;
  }
  if (kind === 'shot' && !OPEN.has(b.st)) { n = Math.max(1, n >> 1); w.ev.push({k: 'bend', x, y}); }
  if (kind === 'flare') { b.heat = 600; w.ev.push({k: 'heat', x, y}); if (!plates.length && !OPEN.has(b.st) && !['clamp', 'leap', 'roar', 'lock'].includes(b.st)) { cancel(w); set(w, 'parried'); } }
  b.hp = Math.max(0, b.hp - n); b.flash = 8; w.ev.push({k: 'hit', x, y, n});
  if (!b.hp) { cancel(w); for (const k of w.blocks) if (k.st !== 'idle') drop(w, k, (w.rnd() - .5) * 3); set(w, 'down'); b.y = 0; w.p.held = false; }
  return true;
}
function cancel(w) { if (w.hook) { if (w.hook.held) w.p.held = false; w.hook = null; } w.b.again = 0; }

// ------------------------------------------------------------------ boss
function set(w, st) { const b = w.b; b.st = st; b.t = 0; w.log.push([w.tick, st]); if (w.log.length > 400) w.log.shift(); }
const loose = w => w.blocks.filter(k => k.st === 'idle' || k.st === 'fall');
function choose(w) {
  const b = w.b, d = Math.abs(w.p.x - b.x), n = b.armor;
  if (w.only) return w.only === 'flip' && !n && b.last[b.last.length - 1] !== 'gather' ? 'gather' : w.only;
  if (b.hp <= HALF && !b.ex) return 'pincer';
  const v = {bite: 3, hook: d > 66 ? 3 : 0, gather: n ? 0 : b.since.gather >= 2 ? 5 : 1, flip: n ? (b.since.gather >= 1 ? 5 : 1) : 1, pincer: b.ex && b.since.pincer >= 4 ? 4 : 0};
  const [x, y] = b.last.slice(-2);
  if (x && x === y) v[x] = 0;                                                     // never three in a row
  let r = w.rnd() * Object.values(v).reduce((a, c) => a + c, 0);
  for (const k in v) if ((r -= v[k]) < 0) return k;
  return 'bite';
}
const START = {bite: 'bite', hook: 'hook', gather: 'gather', flip: 'flip', pincer: 'roar'};
function begin(w, act) {
  const b = w.b; b.last.push(act); b.count[act] = (b.count[act] || 0) + 1;
  for (const k in b.since) b.since[k]++;
  if (act in b.since) b.since[act] = 0;
  if (act === 'pincer') b.ex = 1;
  if (act === 'bite') b.again = b.ex && !w.only ? 1 : 0;
  b.dir = Math.sign(w.p.x - b.x) || b.dir; set(w, START[act]);
}
const rest = w => { const b = w.b; b.rest = LEVEL[w.level].rest[b.ex ? 1 : 0]; set(w, 'stalk'); };
const front = b => b.dir < 0 ? b.x - SNOUT : b.x + SNOUT;
function stepBoss(w) {
  const b = w.b, p = w.p; b.t++;
  if (b.flash) b.flash--;
  if (b.heat) b.heat--;
  b.armor = w.blocks.filter(k => k.st === 'armor').length;
  switch (b.st) {
    case 'intro': if (b.t >= T.intro) rest(w); break;
    case 'stalk': {
      const d = p.x - b.x;
      if (d * b.dir < 0) { set(w, 'turn'); b.rest = Math.max(b.rest, 10); break; }
      const g = Math.abs(d); b.walk = g > 98 ? 1 : g < 72 ? -1 : 0;
      b.x = clamp(b.x + b.dir * b.walk * .5, A.left + TAIL, A.right - TAIL);
      if (--b.rest <= 0) begin(w, choose(w)); break;
    }
    case 'turn': if (b.t >= T.turn) { b.dir *= -1; set(w, 'stalk'); } break;
    // 1. bite: runs until the jaws clamp the wall magnet, and stays there
    case 'bite': case 'rewind': if (b.t >= T.bite[b.st === 'bite' ? 'wind' : 'rewind']) { set(w, 'dash'); w.ev.push({k: 'dust', x: b.x - b.dir * 18, y: A.floor}); } break;
    case 'dash':
      b.x += b.dir * T.bite.speed;
      if (b.heat && b.armor && b.t >= 6) { for (const k of w.blocks) if (k.st === 'armor') drop(w, k, b.dir * (1 + w.rnd() * 2)); b.heat = 0; w.ev.push({k: 'break', x: b.x, y: A.floor - 20}); set(w, 'weak'); break; }
      if (b.t % 5 === 0) w.ev.push({k: 'dust', x: b.x - b.dir * 14, y: A.floor});
      if (front(b) <= A.left || front(b) >= A.right) {
        b.x = b.dir < 0 ? A.left + SNOUT : A.right - SNOUT; w.ev.push({k: 'slam', x: front(b), y: A.floor - 14});
        if (b.again) { b.again = 0; b.dir *= -1; b.x = clamp(b.x, A.left + TAIL, A.right - TAIL); set(w, 'rewind'); } else set(w, 'stuck');
      }
      break;
    case 'stuck': if (b.t >= T.bite.stuck) set(w, 'yank'); break;
    case 'yank': b.x -= b.dir * .8; if (b.t >= T.bite.yank) rest(w); break;
    // 2. hook: a catch is a drag, not a wound. Mash to break it, slash to parry it
    case 'hook': if (b.t >= T.hook.wind) { w.hook = {x: b.x + b.dir * 34, d: b.dir, from: b.x, out: true, held: false, wait: 0}; set(w, 'cast'); } break;
    case 'cast': stepHook(w); break;
    case 'reel': if (b.t >= T.hook.rest) rest(w); break;
    case 'parried': if (b.t >= T.hook.parried) rest(w); break;
    case 'chomp':
      if (b.t === T.hook.chomp) { const r = place(b, [-62, -34, 54, 34]); w.ev.push({k: 'snap', x: b.x + b.dir * 48, y: A.floor - 20}); if (p.held || hit(playerBox(p), r)) { p.held = false; hurtPlayer(w, HURT.chomp, b.x, 'chomp'); } }
      if (b.t >= T.hook.chomp + T.hook.snap) rest(w); break;
    // 3. gather: every plate has to cross the room to reach him
    case 'gather': {
      const at = b.t - T.gather.wind, ks = w.blocks.filter(k => ['idle', 'fall', 'fly', 'armor'].includes(k.st));
      if (b.t === 1) ks.filter(k => k.st !== 'armor').sort((m, n) => Math.abs(m.x - b.x) - Math.abs(n.x - b.x)).forEach((k, n) => { k.slot = [2, 0, 1][n]; k.go = n * T.gather.gap; });
      for (const k of ks) if ((k.st === 'idle' || k.st === 'fall') && k.slot >= 0 && at >= k.go) { k.st = 'fly'; k.t = 0; k.vx = 0; }
      if (at > 0 && ks.every(k => k.st === 'armor' || k.slot < 0))                 // a plate knocked off meanwhile is not waited for
        { b.done = (b.done || 0) + 1; if (b.done >= T.gather.close) { b.done = 0; rest(w); } } else b.done = 0;
      break;
    }
    // 4. flip: the field that throws the scrap is the field that held it
    case 'flip':
      if (b.t === 1) {
        b.pole = b.pole === 'red' ? 'blue' : 'red';
        const wall = b.dir < 0 ? A.left : A.right;
        w.blocks.slice().sort((m, n) => (m.st === 'armor') - (n.st === 'armor') || Math.abs(m.x - wall) - Math.abs(n.x - wall) || m.slot - n.slot)
          .forEach((k, n) => Object.assign(k, {st: 'charge', was: k.st === 'armor' ? 'armor' : 'idle', go: T.flip.wind + n * LEVEL[w.level].gap, high: n === 1, d: b.dir, t: 0, vx: 0, vy: 0, keep: k.slot}));
      }
      if (b.t >= T.flip.wind) { set(w, 'slam'); w.ev.push({k: 'slam', x: b.x + b.dir * 22, y: A.floor - 2}); }
      break;
    case 'slam': if (b.t >= T.flip.slam) set(w, 'vent'); break;
    case 'vent': if (b.t % 8 === 0) w.ev.push({k: 'steam', x: b.x - b.dir * 4, y: A.floor - 48});
      if (b.t >= T.flip.vent + LEVEL[w.level].gap * 2 && !w.blocks.some(k => k.st === 'charge' || k.st === 'lane')) rest(w); break;
    // 5. pincer: half-health EX. He is one jaw, the scrap is the other
    case 'roar':
      if (b.t === 1) { b.pole = 'hot'; b.side = b.x > 120 ? 1 : -1; }
      if (b.t >= T.pincer.roar) {
        const goal = b.side > 0 ? A.right - TAIL : A.left + TAIL; b.vx = (goal - b.x) / T.pincer.leap; b.vy = -.125 * T.pincer.leap; set(w, 'leap');
        w.blocks.forEach((k, n) => Object.assign(k, {st: 'stack', from: [k.x, k.y], to: [b.side > 0 ? A.left + 8 : A.right - 8, -16 * n], t: 0, slot: -1, hp: BLOCK_HP}));
      }
      break;
    case 'leap':
      b.x += b.vx; b.y += b.vy; b.vy += .25;
      if (b.t >= T.pincer.leap) { b.y = 0; b.dir = -b.side; set(w, 'lock'); w.ev.push({k: 'slam', x: b.x, y: A.floor - 2}); } break;
    case 'lock': if (b.t >= T.pincer.lock) { set(w, 'clamp'); for (const k of w.blocks) if (k.st === 'stack') { k.st = 'slide'; k.vx = b.side * T.pincer.speed; } } break;
    case 'clamp': {
      b.x += b.dir * T.pincer.speed;
      const k = w.blocks.find(k => k.st === 'slide');
      if (!k || (front(b) - k.x) * b.dir >= -8) {
        w.ev.push({k: 'boom', x: front(b), y: A.floor - 22}); b.pole = b.pole === 'hot' ? 'red' : b.pole;
        w.blocks.forEach((k, n) => drop(w, k, -b.dir * (n - 1) * 1.7 + b.dir * .8, -3.4 - n * .4)); set(w, 'daze');
      }
      break;
    }
    case 'daze': if (b.t >= T.pincer.daze) rest(w); break;
    case 'weak': if (b.t >= T.weak) rest(w); break;
    case 'down': if (b.t % 9 === 1 && b.t < 100) w.ev.push({k: 'blast', x: b.x + (w.rnd() - .5) * 50, y: A.floor - 6 - w.rnd() * 44}); if (b.t >= T.down) w.over = 'win'; break;
  }
  if (b.pole === 'hot' && !['roar', 'leap', 'lock', 'clamp'].includes(b.st)) b.pole = 'red';
}
function stepHook(w) {
  const h = w.hook, b = w.b, p = w.p;
  if (!h) return set(w, 'reel');
  if (h.wait) h.wait--;
  else if (h.out) {
    h.x += h.d * T.hook.speed;
    if (Math.abs(h.x - h.from) >= T.hook.range || h.x < A.left + 6 || h.x > A.right - 6) { h.out = false; h.wait = 4; }
    else if (!p.inv && !p.held && hit(hookBox(h), playerBox(p))) { h.out = false; h.held = true; h.wait = 3; Object.assign(p, {held: true, mash: 0, dash: 0, cut: 0, vx: 0, vy: 0, charge: 0}); w.ev.push({k: 'clang', x: h.x, y: A.floor + HOOK_Y}); }
  } else {
    h.x -= h.d * T.hook.back;
    if (h.held) { p.x = clamp(h.x, A.left + 8, A.right - 8); p.y = Math.min(0, p.y + 2); p.air = p.y < 0; if ((h.x - b.x) * h.d <= 46) { w.hook = null; set(w, 'chomp'); return; } }
    if ((h.x - b.x) * h.d <= 34) { w.hook = null; set(w, 'reel'); }
  }
}
function stepBlocks(w) {
  const b = w.b, p = w.p;
  for (const k of w.blocks) {
    k.t++; let harm = 0, box = blockBox(k, 2);
    switch (k.st) {
      case 'fall': k.x += k.vx; k.y += k.vy; k.vy += .25; if (k.x < A.left + 8 || k.x > A.right - 8) { k.x = clamp(k.x, A.left + 8, A.right - 8); k.vx *= -.5; }
        if (k.y >= 0) { k.y = 0; if (k.vy > 1.5) { k.vy *= -.35; k.vx *= .6; } else { k.vx = k.vy = 0; k.st = 'idle'; } } break;
      case 'fly': { const [x, top] = slotAt(b, k.slot), y = Math.abs(x - k.x) > 30 ? 0 : top, d = Math.hypot(x - k.x, y - k.y), v = Math.min(4.2, .6 + k.t * .22);
        if (d <= v && y === top || b.st !== 'gather') { if (b.st === 'gather') { k.st = 'armor'; k.hp = BLOCK_HP; w.ev.push({k: 'clang', x, y: A.floor + y - 8}); } else drop(w, k, 0); } else { k.x += (x - k.x) / d * v; k.y += (y - k.y) / d * v; }
        harm = HURT.fly; break; }
      case 'armor': [k.x, k.y] = slotAt(b, k.slot); break;
      case 'charge': {                                                              // waits for its turn, then takes its lane
        if (k.was === 'armor') { [k.x, k.y] = slotAt(b, k.keep); } else k.y = Math.max(k.y - .5, -3 + (k.t % 6 > 2 ? 1 : 0));
        if (k.t > k.go) { k.st = 'lane'; k.t = 0; if (k.was === 'armor') k.x = b.x + b.dir * 26; w.ev.push({k: 'arc', x: k.x, y: A.floor + k.y - 8}); } break; }
      case 'lane': { const y = k.high ? -35 : 0; k.y += clamp(y - k.y, -4, 4); k.x += k.d * T.flip.speed; harm = HURT.lane;
        if (k.x < A.left + 8 || k.x > A.right - 8) { k.x = clamp(k.x, A.left + 8, A.right - 8); w.ev.push({k: 'clang', x: k.x, y: A.floor + k.y - 8}); harm = 0; drop(w, k, -k.d * .7, -1); } break; }
      case 'stack': { const f = Math.min(1, k.t / 26); k.x = k.from[0] + (k.to[0] - k.from[0]) * f; k.y = k.from[1] + (k.to[1] - k.from[1]) * f - Math.sin(f * Math.PI) * 46; harm = b.st === 'lock' ? HURT.pincer : 0; if (k.t === 26) w.ev.push({k: 'clang', x: k.x, y: A.floor + k.y - 8}); break; }
      case 'slide': k.x += k.vx; harm = HURT.pincer; break;
    }
    if (harm && !p.held && hit(playerBox(p), box)) hurtPlayer(w, harm, k.x, k.st);
  }
}

// ------------------------------------------------------------------ one tick
function step(w, input = {}) {
  w.ev = []; w.tick++;
  if (w.over) return w;
  if (w.stop) { w.stop--; for (const k of ['jump', 'dash', 'atk', 'shot', 'flare']) if (input[k] && !w.p.prev[k]) w.p.press[k] = true; w.p.prev = {...w.p.prev, ...input}; return w; }
  const b = w.b, p = w.p;
  if (b.st === 'intro') input = {};
  stepPlayer(w, input); stepBoss(w); stepBlocks(w);
  if (p.cut) {                                                                     // sabre
    const c = CUTS[p.cut - 1];
    if (p.ct > c[0] && p.ct <= c[0] + c[1] && !p.landed) {
      const r = slashBox(p), cx = r[0] + r[2] / 2, cy = r[1] + r[3] / 2;
      if (w.hook && w.hook.out && !w.hook.held && hit(r, hookBox(w.hook))) { p.landed = true; w.ev.push({k: 'parry', x: w.hook.x, y: A.floor + HOOK_Y}); w.stop = 6; w.hook = null; b.hp = Math.max(1, b.hp - 1); set(w, 'parried'); }
      else { const B = BOX[cls(b)], part = ['head', 'body'].find(n => hit(r, place(b, B[n])));
        if (part && strike(w, c[3], p.x - b.x, clamp(cx, place(b, B[part])[0], place(b, B[part])[0] + B[part][2]), cy, 'saber')) { p.landed = true; w.stop = p.cut === 1 || p.cut === 4 ? 3 : 4; } }
    }
  }
  for (const q of w.shots) {
    q.x += q.d * SHOTS[q.k][0];
    const r = shotBox(q), B = BOX[cls(b)];
    if (w.hook && w.hook.out && q.k !== 'flare' && hit(r, hookBox(w.hook))) { q.dead = q.k === 'normal'; if (!q.dead) { w.ev.push({k: 'parry', x: w.hook.x, y: A.floor + HOOK_Y}); w.hook = null; set(w, 'parried'); q.dead = true; } w.ev.push({k: 'spark', x: q.x, y: q.y}); continue; }
    if (b.st !== 'down' && ['head', 'body'].some(n => hit(r, place(b, B[n]))) && strike(w, SHOTS[q.k][1], -q.d, q.x, q.y, q.k === 'flare' ? 'flare' : 'shot')) q.dead = true;
    if (q.x < A.left || q.x > A.right) { q.dead = true; w.ev.push({k: 'spark', x: clamp(q.x, A.left, A.right), y: q.y}); }
  }
  w.shots = w.shots.filter(q => !q.dead);
  if (!p.held) {
    const me = playerBox(p);
    if (b.st === 'dash' || b.st === 'clamp') { if (hit(me, place(b, BITE_BOX))) hurtPlayer(w, b.st === 'dash' ? HURT.bite : HURT.pincer, b.x, b.st); }
    else if (!SOFT.has(b.st)) { const r = BOX[cls(b)].body; if (hit(me, place(b, [r[0] + 5, r[1] + 6, r[2] - 10, r[3] - 6]))) hurtPlayer(w, HURT.contact, b.x, 'contact'); }
  }
  return w;
}
const clone = w => ({...w, ev: [], log: [], p: {...w.p, prev: {...w.p.prev}, press: {}}, b: {...w.b, last: w.b.last.slice(), since: {...w.b.since}, count: {}},
  blocks: w.blocks.map(k => ({...k})), shots: w.shots.map(q => ({...q})), hook: w.hook && {...w.hook}});
const api = {create, clone, step, A, T, HP, HALF, LEVEL, HURT, BOX, BITE_BOX, HOOK_Y, SNOUT, TAIL, SLOT, CUTS, SHOTS, OPEN, SOFT, LOW, BLOCK_HP, begin, set, playerBox, slashBox, hookBox, blockBox, place, cls, front, hit};
if (typeof module !== 'undefined') module.exports = api; else root.Fight = api;
})(typeof self !== 'undefined' ? self : this);
