// A rule-following player. It reads the same tells a person sees, `react` ticks late.
(root => {
const F = typeof module !== 'undefined' ? require('./fight.js') : root.Fight, {A} = F;
const WINDOW = {stuck: F.T.bite.stuck, daze: F.T.pincer.daze, weak: F.T.weak, parried: F.T.hook.parried, vent: 999};
const ACTS = [{}, {left: 1}, {right: 1}, {jump: 1}, {jump: 1, left: 1}, {jump: 1, right: 1}, {dash: 1, left: 1}, {dash: 1, right: 1}];
// `safe` rehearses the next 40 ticks with other dice and swaps a move that would get it hit.
// It never learns what the boss will pick next.
function bot(opt = {}) {
  if (!opt.safe) return rules(opt);
  const plan = rules(opt); let force = null, left = 0;
  const survives = (w, first, n) => {
    const c = F.clone(w), hp = c.p.hp; c.seed = 7;
    for (let i = 0; i < 40; i++) { F.step(c, i < n ? first : first.jump && c.p.vy < 0 ? {jump: 1, left: first.left, right: first.right} : {}); if (c.p.hp < hp) return i; }
    return 99;
  };
  return w => {
    const want = plan(w);
    if (left > 0) { left--; return {...force, shot: want.shot}; }
    if (w.stop || w.p.hurt || w.p.held || w.b.st === 'intro') return want;
    const s = survives(w, want, 6);
    if (s > 26) return want;
    let best = want, top = s;
    for (const a of ACTS) for (const n of [4, 14]) { const t = survives(w, a, n); if (t > top) { top = t; best = a; left = n - 1; if (t === 99) { force = best; return {...best, shot: want.shot}; } } }
    force = best; return best === want ? (left = 0, want) : {...best, shot: want.shot};
  };
}
function rules({react = 15, saber = true, shot = true, flare = false} = {}) {
  let seen = 'intro', hold = 0, tap = 0, last = {};
  return w => {
    const p = w.p, b = w.b, o = {}, d = p.x - b.x, side = Math.sign(d) || 1, behind = d * b.dir < 0;
    if (b.t >= react || ['dash', 'cast', 'clamp', 'lock'].includes(b.st)) seen = b.st;
    const go = s => { o[s > 0 ? 'right' : 'left'] = true; }, jump = () => { if (!last.jump) hold = 18; }, hit = k => { if (!last[k]) o[k] = true; };
    const run = s => { go(s); if (!p.air && !p.cut) o.dash = p.dash ? true : !last.dash; };
    const gap = (F.front(b) - p.x) * -b.dir - 7.5;                               // snout to player, positive when he is coming
    if (p.held) { tap++; if (tap % 5 === 0) hit('atk'); last = o; return o; }
    // things in flight
    let busy = false;
    for (const k of w.blocks) {
      const dx = p.x - k.x;
      if (k.st === 'lane') {
        const g = dx * k.d - 15.5;
        if (g > -24 && g < 120) busy = true;
        if (!k.high && g > 2 && g < 42 && !p.air) jump();
        if (k.high && g < 96 && g > -20) hold = 0;
      } else if (k.st === 'charge') { busy = true; if (k.was === 'idle' && Math.abs(dx) < 34 && k.go - k.t < 6 && k.go - k.t > 0 && !p.air && !k.high) jump(); }
      else if ((k.st === 'fly' || b.st === 'gather' && k.st === 'idle' && k.slot >= 0 && F.T.gather.wind + k.go - b.t < 5) && k.y > -30) { const v = Math.sign(b.x - k.x), g = dx * v - 15.5; if (g > -31 && g < 34 && !p.air) jump(); if (g > -30 && g < 60) busy = true; }
    }
    if (w.hook && w.hook.out) {
      const g = (p.x - w.hook.x) * w.hook.d - 14.5; busy = true;
      if (g > 0) { if (saber) { if (g < 34 && !p.air && !p.cut) { go(-side); if (p.dir === -side) hit('atk'); } } else if (g < 44 && !p.air) jump(); }
    }
    if (['bite', 'dash', 'rewind'].includes(seen) && ['bite', 'dash', 'rewind'].includes(b.st)) {
      const late = b.st !== 'dash' && b.t >= F.T.bite[b.st === 'bite' ? 'wind' : 'rewind'] - 5;
      if (b.st === 'rewind' && gap < 14) go(-b.dir);                                // slip past him to the wall side
      else if (!behind) {
        if (!p.air && (b.st === 'dash' && gap < 46 || late && gap < 26)) jump();
        if (p.air) go(-side);
        else if (b.st === 'bite' && gap < 40 && Math.abs(p.x - (side > 0 ? A.right : A.left)) > 14) go(side);
      } else if (b.st === 'dash' && !b.again && !p.air) run(-side);
      else if (b.again && !p.air && b.st === 'dash' && Math.abs(d) < 110) run(side);
    } else if (['roar', 'leap', 'lock', 'clamp'].includes(b.st)) {
      if (b.st !== 'roar' || seen === 'roar') {
        const s = b.x > 120 === (b.st === 'roar' || true) && (b.side || 1) > 0 ? -1 : 1, wall = s < 0 ? A.left : A.right, far = Math.abs(p.x - wall) - 7.5;
        const stack = w.blocks.find(k => k.st === 'slide');
        if (b.st === 'clamp' && stack && Math.abs(stack.x - wall) > 26) { /* the stack has left: drop in behind it */ }
        else if (far > 34 && !p.air) run(s);
        else { go(s); if (!p.air) jump(); else if (p.wall === s && !p.lock && p.y > -66) { hold = 0; if (!last.jump) hold = 14; } }
      }
    } else if (seen in WINDOW && seen === b.st && !busy) {
      const left = WINDOW[seen] - b.t, plated = b.armor > 0 && !behind, reach = F.cls(b) === 'low' ? (behind ? 38 : 60) : (behind ? 36 : 56);
      if (left > 8 && !plated) {
        if (saber) { if (Math.abs(d) > reach) run(-side); else if (p.dir !== -side && !p.cut) go(-side); else { tap++; if (tap % 3 === 0) hit('atk'); } }
        else { if (p.dir !== -side) go(-side); else if (Math.abs(d) < reach + 6) go(side); }
      }
    } else if (!busy && !p.cut) {
      const want = 84, e = Math.abs(d) - want, room = side > 0 ? A.right - p.x : p.x - A.left;
      if (e > 14) go(-side); else if (e < -14 && room > 24) go(side); else if (p.dir !== -side) go(-side);
    }
    if (flare && !p.fcool && p.dir === -side && ['stalk', 'gather', 'reel'].includes(b.st)) hit('flare');
    if (shot && !(saber && p.cut)) {                                              // hold a charge while dodging, let go at a clear target
      const clear = p.dir === -side && (!b.armor || behind) && b.st !== 'intro' && !(w.hook && w.hook.out);
      o.shot = !(p.charge >= 40 && clear && !p.air) && w.tick > 100;
    }
    if (hold > 0) { o.jump = true; hold--; }
    last = o; return o;
  };
}
if (typeof module !== 'undefined') module.exports = {bot}; else root.Bot = {bot};
})(typeof self !== 'undefined' ? self : this);
