// Is every attack fair? Search the player's options against one attack.
// The player stands still for `react` ticks, then may change buttons only every `grain` ticks.
const F = require('./fight.js');
const ACTS = [{}, {left: 1}, {right: 1}, {jump: 1}, {jump: 1, left: 1}, {jump: 1, right: 1}, {dash: 1, left: 1}, {dash: 1, right: 1}, {atk: 1}];
const clone = w => Object.assign(F.clone(w), {stop: 0, shots: []});
const LAYOUT = {
  spread: w => {}, left: w => w.blocks.forEach((k, n) => { k.x = 24 + n * 14; }), right: w => w.blocks.forEach((k, n) => { k.x = 216 - n * 14; }),
  armored: w => w.blocks.forEach((k, n) => { k.st = 'armor'; k.slot = n; }),
};
function scene(act, bx, px, layout, level = 'normal', ex = 0) {
  const w = F.create({seed: 5, level, intro: false, hp: ex ? F.HALF : F.HP});
  w.b.x = bx; w.p.x = px; w.b.ex = ex; LAYOUT[layout](w);
  w.b.armor = w.blocks.filter(k => k.st === 'armor').length;
  F.begin(w, act);
  return w;
}
const IDLE = new Set(['stalk', 'turn', 'stuck', 'reel', 'parried', 'daze', 'weak']);
const over = w => (IDLE.has(w.b.st) || w.b.st === 'vent') && !w.blocks.some(k => ['lane', 'charge', 'fly', 'slide'].includes(k.st)) && !w.p.held;
function solve(w, {react = 15, grain = 4, width = 260} = {}) {
  const hp = w.p.hp; let live = [w], ticks = 0;
  for (let i = 0; i < react; i++) { F.step(w, {}); if (w.p.hp < hp) return {ok: false, ticks: i, why: 'before anyone could react'}; }
  for (let n = 0; n < 90; n++) {
    const seen = new Map();
    for (const s of live) for (const a of ACTS) {
      const c = clone(s); let bad = false;
      for (let i = 0; i < grain && !bad; i++) { F.step(c, a); bad = c.p.hp < hp; }
      if (bad) continue;
      if (over(c)) return {ok: true, ticks: react + (n + 1) * grain, live: live.length};
      const p = c.p, key = [Math.round(p.x / 5), Math.round(p.y / 6), Math.sign(p.vy), p.lock > 0, p.dash > 0, p.held, c.b.st, p.prev.jump ? 1 : 0].join();
      if (!seen.has(key)) seen.set(key, c);
    }
    if (!seen.size) return {ok: false, ticks: react + n * grain, why: w.b.st};
    live = [...seen.values()];
    if (live.length > width) { const k = live.length / width; live = Array.from({length: width}, (_, i) => live[Math.floor(i * k)]); }
  }
  return {ok: false, why: 'never ends'};
}
module.exports = {solve, scene, LAYOUT};
if (require.main === module) {
  const only = process.argv[2], level = process.argv[3] || 'normal', bad = {}; let all = 0; const t0 = Date.now();
  for (const act of only && only !== 'all' ? [only] : ['bite', 'hook', 'gather', 'flip', 'pincer'])
    for (const layout of act === 'gather' ? ['spread', 'left', 'right'] : act === 'bite' || act === 'hook' ? ['spread'] : ['spread', 'left', 'right', 'armored'])
      for (const bx of [62, 120, 178]) for (let px = 26; px <= 214; px += 13) {
        if (Math.abs(px - bx) < 26) continue;
        for (const ex of act === 'bite' ? [0, 1] : [act === 'pincer' ? 1 : 0]) { all++; const r = solve(scene(act, bx, px, layout, level, ex)); if (!r.ok) (bad[act] = bad[act] || []).push(`${layout}/${bx}/${px}/ex${ex}@${r.ticks} ${r.why}`); }
      }
  for (const k in bad) console.log(k, bad[k].length, bad[k].slice(0, 14).join('  '));
  console.log('cases', all, 'unsolved', Object.values(bad).reduce((a, b) => a + b.length, 0), (Date.now() - t0) / 1000 + ' s');
}
