// Record preview GIFs from demo.html, two ticks a frame. Needs playwright and ffmpeg.
//   node art/enemies/rivevil/record.js
const {chromium} = require('playwright'), fs = require('fs'), os = require('os'), path = require('path');
const {execFileSync} = require('child_process');
const CLIPS = [['walk', 'walk', 324, 640, '240:64:0:80'], ['rivet', 'rivet', 34, 236, '240:104:0:36'], ['ram', 'ram', 30, 72, '168:72:32:66'], ['duel', 'auto', 0, 470, '240:160:0:0']];
(async () => {
  const b = await chromium.launch(), p = await b.newPage();
  await p.goto('file://' + path.join(__dirname, 'demo.html'));
  await p.waitForFunction(() => self.rivevil);
  fs.mkdirSync(path.join(__dirname, 'preview'), {recursive: true});
  for (const [name, mode, skip, ticks, crop] of CLIPS) {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'rivevil-'));
    const shots = await p.evaluate(([mode, skip, ticks]) => {
      const r = self.rivevil, o = []; r.hold(); r.choose(mode);
      for (let i = 0; i < skip; i++) r.tick();
      for (let i = 0; i < ticks; i += 2) { o.push(document.getElementById('stage').toDataURL()); r.tick(); r.tick(); }
      return o;
    }, [mode, skip, ticks]);
    shots.forEach((s, i) => fs.writeFileSync(path.join(dir, String(i).padStart(4, '0') + '.png'), Buffer.from(s.split(',')[1], 'base64')));
    execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', '30', '-i', path.join(dir, '%04d.png'), '-vf',
      `crop=${crop},scale=iw*3:ih*3:flags=neighbor,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none`, path.join(__dirname, 'preview', name + '.gif')]);
    fs.rmSync(dir, {recursive: true});
  }
  await b.close();
})();
