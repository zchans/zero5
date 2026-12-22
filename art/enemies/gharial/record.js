// Record preview GIFs from demo.html, two ticks a frame. Needs playwright and ffmpeg.
//   node art/enemies/gharial/record.js [name]
const {chromium} = require('playwright'), fs = require('fs'), os = require('os'), path = require('path');
const {execFileSync} = require('child_process');
// name, part of the fight, first tick, ticks, zoom
const CLIPS = [['bite', 'bite', 30, 260, 3], ['hook', 'hook', 30, 240, 3], ['gather', 'gather', 30, 250, 3], ['flip', 'flip', 170, 330, 3], ['pincer', 'pincer', 20, 330, 3], ['fight', 'full', 100, 9000, 2]];
(async () => {
  const b = await chromium.launch(), only = process.argv[2];
  fs.mkdirSync(path.join(__dirname, 'preview'), {recursive: true});
  await Promise.all(CLIPS.filter(c => !only || c[0] === only).map(async ([name, what, skip, ticks, zoom]) => {
    const p = await b.newPage(); await p.goto('file://' + path.join(__dirname, 'demo.html')); await p.waitForFunction(() => self.gharial);
    const shots = await p.evaluate(([what, skip, ticks]) => {
      const r = self.gharial, o = []; r.hold(); r.start({who: 'auto', what, seed: 5});
      for (let i = 0; i < skip; i++) r.tick();
      for (let i = 0; i < ticks; i += 2) { r.paint(); o.push(document.getElementById('stage').toDataURL()); r.tick(); r.tick(); if (r.w().over) break; }
      return o;
    }, [what, skip, ticks]);
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gharial-'));
    shots.forEach((s, i) => fs.writeFileSync(path.join(dir, String(i).padStart(4, '0') + '.png'), Buffer.from(s.split(',')[1], 'base64')));
    execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', '30', '-i', path.join(dir, '%04d.png'), '-vf',
      `scale=iw*${zoom}:ih*${zoom}:flags=neighbor,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none`, path.join(__dirname, 'preview', name + '.gif')]);
    fs.rmSync(dir, {recursive: true}); console.log(name, shots.length, 'frames');
  }));
  await b.close();
})();
