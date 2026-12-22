// Rules of the fight, checked by playing it. Run with a section name or with none for all.
//   node check_fight.js [rules|fair|soak|bots]
const F = require('./fight.js'), {bot} = require('./bot.js'), {solve, scene} = require('./solve.js');
const {T, LEVEL} = F, part = process.argv[2]; let fails = 0;
const ok = (n, c, note) => { console.log((c ? 'PASS ' : 'FAIL ') + n + ': ' + note); if (!c) fails++; };
const run = (w, n, f = () => ({})) => { for (let i = 0; i < n && !w.over; i++) F.step(w, f(w, i)); return w; };
const arm = w => { w.blocks.forEach((k, n) => { k.st = 'armor'; k.slot = n; }); w.b.armor = 3; };
const PLACES = act => { const o = []; for (const layout of act === 'gather' ? ['spread', 'left', 'right'] : act === 'bite' || act === 'hook' ? ['spread'] : ['spread', 'left', 'armored'])
  for (const bx of [62, 120, 178]) for (let px = 26; px <= 214; px += 21) if (Math.abs(px - bx) >= 26) for (const ex of act === 'bite' ? [0, 1] : [act === 'pincer' ? 1 : 0]) o.push([act, bx, px, layout, ex]); return o; };

if (!part || part === 'rules') {
  const tell = {bite: T.bite.wind, hook: T.hook.wind, gather: T.gather.wind, flip: T.flip.wind, 'second bite': T.bite.rewind};
  ok('telegraphs', Object.values(tell).every(v => v >= 18 && v <= 30), JSON.stringify(tell) + ', GDD asks 18..30');
  ok('pincer warning', T.pincer.roar + T.pincer.leap + T.pincer.lock >= 90, `${T.pincer.roar + T.pincer.leap} ticks to the wall of scrap, ${T.pincer.lock} more to the clamp`);
  let w = F.create({intro: false}); arm(w); w.p.x = 120; w.b.x = 178; const hp = w.b.hp;
  F.begin(w, 'hook'); run(w, 1); w.shots.push({k: 'semi', x: 132, y: 118, d: 1}); run(w, 3);
  ok('armour front', w.b.hp === hp && w.blocks.filter(k => k.st === 'armor').length === 2, 'a charged shot from the front costs one plate and no health');
  w = F.create({intro: false}); arm(w); w.b.x = 100; w.p.x = 170; w.shots.push({k: 'semi', x: 150, y: 110, d: -1}); w.b.rest = 99; w.b.dir = -1; run(w, 5);
  ok('armour back', w.b.hp < hp, `the same shot from behind takes ${hp - w.b.hp}`);
  w = F.create({intro: false}); w.b.x = 178; w.p.x = 60; F.set(w, 'stuck'); w.b.dir = 1; w.shots.push({k: 'semi', x: 140, y: 118, d: 1}); run(w, 3); const full = hp - w.b.hp;
  w = F.create({intro: false}); w.b.x = 178; w.p.x = 60; w.shots.push({k: 'semi', x: 110, y: 104, d: 1}); run(w, 6);
  ok('field bends shots', full === 6 && hp - w.b.hp === 3, `6 with the lamps dark, ${hp - w.b.hp} with the field on`);
  w = F.create({intro: false, flare: true}); arm(w); w.p.x = 100; w.b.x = 178; w.shots.push({k: 'flare', x: 128, y: 112, d: 1}); run(w, 4); const after = w.b.hp; F.begin(w, 'bite'); run(w, 40);
  ok('Flare Wing', w.b.st === 'weak' && after === hp - F.SHOTS.flare[1] && !w.blocks.some(k => k.st === 'armor'), `heats him for ${hp - after}, then the next bite sheds all plates and trips him for ${T.weak} ticks`);
  w = F.create({intro: false}); w.p.x = 110; w.b.x = 178; F.begin(w, 'hook'); run(w, 60, w => ({atk: w.hook && (w.p.x - w.hook.x) * w.hook.d - 14.5 < 32, left: 0, right: w.tick < 3}));
  ok('hook parry', w.log.some(l => l[1] === 'parried') && w.p.hp === 16, 'one slash at the hook opens him');
  w = F.create({intro: false}); w.p.x = 110; w.b.x = 178; F.begin(w, 'hook'); run(w, 90, (w, i) => ({atk: w.p.held && i % 6 < 3}));
  ok('hook escape', w.p.hp === 16 && !w.p.held, 'three presses break the drag');
  w = F.create({intro: false}); w.p.x = 80; w.b.x = 178; F.begin(w, 'gather'); run(w, 34); const k = w.blocks.find(k => k.st === 'armor' || k.st === 'fly'); Object.assign(k, {st: 'fall', slot: -1, vx: 0, vy: 0}); w.p.inv = 999; run(w, 200);
  ok('gather cannot hang', w.b.st !== 'gather', 'a plate lost on the way is not waited for');
  w = F.create({intro: false, hp: 41}); w.b.x = 178; w.p.x = 100; F.set(w, 'stuck'); w.b.dir = 1; w.shots.push({k: 'semi', x: 150, y: 118, d: 1}); w.p.inv = 9999; run(w, 160);
  ok('half health', w.log.some(l => l[1] === 'roar'), 'the pincer is his first move after half');
}
if (!part || part === 'fair') {
  for (const act of ['bite', 'hook', 'gather', 'flip', 'pincer']) {
    const all = PLACES(act), hurt = all.filter(a => { const w = scene(a[0], a[1], a[2], a[3], 'normal', a[4]); run(w, 260, w => ({})); return w.p.hp < 16; }).length;
    const open = all.filter(a => !solve(scene(a[0], a[1], a[2], a[3], 'normal', a[4]), {width: 160}).ok);
    ok('fair ' + act, !open.length && hurt > 0, `${all.length - open.length}/${all.length} places have a clean answer after 15 idle ticks at one decision per 4 ticks. Standing still is hit in ${hurt}`);
  }
}
if (!part || part === 'soak') {
  let rep = 0, out = 0, slow = 0, seen = {};
  for (let s = 1; s <= 40; s++) {
    const w = F.create({seed: s, level: ['story', 'normal', 'veteran'][s % 3], flare: s % 2 === 0}); let i = {}, same = 0, st = '', r = s * 7919;
    const dice = () => (r = r * 1103515245 + 12345 & 0x7fffffff) / 0x7fffffff;
    for (let n = 0; n < 9000; n++) {
      if (n % 5 === 0) i = {left: dice() < .4, right: dice() < .4, jump: dice() < .4, dash: dice() < .3, atk: dice() < .5, shot: dice() < .5, flare: dice() < .1};
      w.p.hp = 16; w.over = w.over === 'lose' ? null : w.over; if (w.over) break; if (w.b.hp < 10 && n < 8000) w.b.hp = 30;
      F.step(w, i); const b = w.b; seen[b.st] = 1; same = b.st === st ? same + 1 : 0; st = b.st; slow = Math.max(slow, same);
      const L = b.last.slice(-3); if (L.length === 3 && L[0] === L[1] && L[1] === L[2]) rep++;
      if (b.x < 20 || b.x > 220 || w.p.x < 20 || w.p.x > 220 || w.p.y > 0 || w.blocks.some(k => !(k.x >= 0 && k.x <= 240) || k.y > .01 || k.y < -90)) out++;
    }
  }
  ok('never three in a row', !rep, `${rep} repeats`); ok('stays in the room', !out, `${out} ticks outside`);
  ok('no dead state', slow < 260, `longest state ${slow} ticks over 40 random players`); ok('every state seen', Object.keys(seen).length >= 20, Object.keys(seen).length + ' states');
}
if (!part || part === 'bots') {
  for (const [name, o, level] of [['sabre only', {safe: true, shot: false}, 'normal'], ['buster only', {safe: true, saber: false}, 'normal'], ['both', {safe: true}, 'normal'], ['both, veteran', {safe: true}, 'veteran'], ['with Flare Wing', {safe: true, flare: true}, 'normal']]) {
    let win = 0, clean = 0; const t = [];
    for (let s = 1; s <= 24; s++) { const w = F.create({seed: s, level, flare: !!o.flare}), b = bot(o); run(w, 10800, w => b(w)); win += w.over === 'win'; clean += w.over === 'win' && w.p.hp === 16; t.push(w.tick / 60); }
    t.sort((a, b) => a - b); ok('bot ' + name, win === 24 && clean > 0, `${win}/24 wins, ${clean} without a scratch, median ${t[12].toFixed(0)} s (${t[0].toFixed(0)}..${t[23].toFixed(0)})`);
  }
}
console.log(`RESULT failures=${fails}`); process.exit(fails ? 1 : 0);
