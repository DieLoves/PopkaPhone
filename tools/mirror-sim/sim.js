#!/usr/bin/env node
// Симулятор телефона для NaomiPhone Mirror (docs/local/spes-plan.md, этап W1). Говорит тем же протоколом, что служба
// трансляции оболочки (shell/stream/stream_protocol.h, docs/STREAM.md «Протокол»), но без телефона и без SSH:
//  • слушает два порта — «кабель» и «Wi-Fi» (Route 1 и 2), окно подключается напрямую (NAOMI_MIRROR_DIRECT);
//  • Join, Screens, Want, DeskSize, Mode → Hello; видео — H.264 или HEVC из ffmpeg (libx264 / libx265): картинку
//    рисует сам симулятор — бегущая полоса (плавность), курсор и касания (куда пришёл ввод), полосы прокрутки,
//    поверх — текст: что идёт и последние события ввода (видно и кириллицу);
//  • Ping → Pong, KeyFrame → новый опорный, Want audio → звук (тон 440 Гц, 48 кГц, float, по 10 мс);
//  • команды в консоли: off / on — трансляция выключена / включена (Switch), cable off / cable on — «вынуть» и
//    «вставить» кабель (закрыть порт и его пути), key — опорный кадр, quit.
// Зависимости — Node 18+ и ffmpeg в PATH (с libx264, libx265 и drawtext). Запуск:
//   node tools/mirror-sim/sim.js [--cable 8478] [--wifi 8488] [--codec auto|h264|hevc] [--fps N] [--font путь.ttf]
//                                [--script "сек:команда,сек:команда"]
//   окно: NAOMI_MIRROR_DIRECT=127.0.0.1:8478,127.0.0.1:8488 (см. mirror/renderer.js, «Пути»)
'use strict';
const net = require('net');
const fs = require('fs');
const os = require('os');
const path = require('path');
const readline = require('readline');
const { spawn } = require('child_process');

const T = { HELLO: 1, VIDEO: 2, PONG: 3, ROUTE: 4, AUDIO: 8, SWITCH: 9, PING: 10, TOUCH: 11, SCROLL: 12, KEY: 13,
  KEYFRAME: 14, NAV: 15, VIEWER: 16, MODE: 17, POINTER: 18, JOIN: 19, USE: 20, INPUT: 21, DESKSIZE: 22, WANT: 23,
  TICK: 24, REVEAL: 28, AWAYSHOWN: 29, WAKE: 30, CURSOR: 34, SCREENS: 38 };
const NAMES = Object.fromEntries(Object.entries(T).map(([k, v]) => [v, k]));

// ---------- параметры ----------
const arg = (name, fallback) => {
  const i = process.argv.indexOf(`--${name}`);
  return i > 0 && process.argv[i + 1] !== undefined ? process.argv[i + 1] : fallback;
};
const HOST = arg('host', '127.0.0.1');
const CABLE_PORT = Number(arg('cable', 8478));
const WIFI_PORT = Number(arg('wifi', 8488));
const CODEC = arg('codec', 'auto');           // auto — как просит зритель (Want), иначе всегда этот
const FPS_FORCE = Number(arg('fps', 0));
const FONT = arg('font', process.platform === 'win32' ? 'C:/Windows/Fonts/consola.ttf'
  : '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf');
const FFMPEG = arg('ffmpeg', 'ffmpeg');
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'naomi-sim-'));
const TEXT_FILE = path.join(TMP, 'overlay.txt');

const t0 = process.hrtime.bigint();
const phoneUs = () => Number((process.hrtime.bigint() - t0) / 1000n);   // «часы телефона»
const log = (...a) => console.log(new Date().toISOString().slice(11, 23), ...a);

// ---------- сообщения ----------
function frame(type, body = Buffer.alloc(0)) {
  const head = Buffer.alloc(5);
  head.writeUInt32LE(1 + body.length, 0);
  head[4] = type;
  return Buffer.concat([head, body]);
}
function sendOn(p, type, body) {
  if (p.sock.writable) p.sock.write(frame(type, body));
}
const u64 = (v) => { const b = Buffer.alloc(8); b.writeBigUInt64LE(BigInt(Math.max(0, Math.round(v)))); return b; };

// ---------- сеанс ----------
// Один зритель — один билет (Join); его пути — подключения с тем же билетом. Ввод приходит по всем путям с номером
// (Input), выполняется один раз.
const sessions = new Map();   // билет (hex) → сеанс
let off = false;              // трансляция выключена (команда off)

function newSession(token) {
  const s = { token, paths: new Set(), mode: 'desktop', desk: { h: 720, w: 1280, scale: 1500 }, want: {},
    viewer: '?', gen: Math.floor(phoneUs() / 1e6) * 16 + 1, stream: null, maxSeq: 0, events: [],
    input: { x: 0.5, y: 0.5, buttons: 0, touch: null, trail: [], scrollY: 0, scrollX: 0 }, dropTimer: null };
  sessions.set(token, s);
  return s;
}

function event(s, text) {
  s.events.push(text);
  if (s.events.length > 9) s.events.shift();
  log(`[${s.viewer}]`, text);
  overlayDirty = true;
}

function livePaths(s) { return [...s.paths].filter((p) => !p.quiet); }

// Поток: размер, частота, кодек — из Mode, DeskSize, Want. Сменилось — новый Hello (gen + 1) и кодер заново.
let restartLater = null;
function scheduleStream(s) {
  clearTimeout(restartLater);
  restartLater = setTimeout(() => startStream(s), 30);
}

function streamShape(s) {
  let w, h;
  if (s.mode === 'phone') { w = 720; h = 1560; }
  else { w = Math.round(s.desk.w * s.desk.scale / 1000); h = Math.round(s.desk.h * s.desk.scale / 1000); }
  w -= w % 16; h -= h % 4;
  const fps = FPS_FORCE || Math.min(120, Math.max(30, s.want.fps || 60));
  const codec = CODEC !== 'auto' ? CODEC : (s.want.codec === 'hevc' ? 'hevc' : 'h264');
  return { w, h, fps, codec };
}

function startStream(s) {
  if (off || !livePaths(s).length) return;
  stopStream(s);
  const shape = streamShape(s);
  s.gen += 1;
  const hello = { width: shape.w, height: shape.h, fps: shape.fps, name: 'simulator', mode: s.mode, gen: s.gen,
    codec: shape.codec === 'hevc' ? 'hvc1.1.6.L156.B0' : 'avc1.42E033', bitrate: 8000 };
  livePaths(s).forEach((p) => sendOn(p, T.HELLO, Buffer.from(JSON.stringify(hello))));
  event(s, `Hello: ${s.mode} ${shape.w}x${shape.h} ${shape.codec} ${shape.fps} fps (gen ${s.gen})`);
  s.stream = new Encoder(s, shape);
}

function stopStream(s) {
  if (s.stream) s.stream.stop();
  s.stream = null;
}

// ---------- кодер: ffmpeg ----------
// Картинку рисуем сами в малом размере (1/4 по каждой стороне, RGBA), ffmpeg растягивает, пишет текст (drawtext,
// файл перечитывается каждый кадр) и сжимает. Кадры — по одному на такт, без B-кадров: кадр i из ffmpeg — это
// кадр i, который мы ему дали (метка захвата — из очереди). Разделитель кадров — AUD (aud=1).
class Encoder {
  constructor(s, shape) {
    this.s = s;
    Object.assign(this, shape);
    this.lw = Math.max(16, Math.round(shape.w / 4));
    this.lh = Math.max(16, Math.round(shape.h / 4));
    this.pix = Buffer.alloc(this.lw * this.lh * 4);
    this.captures = [];
    this.n = 0;
    this.out = Buffer.alloc(0);
    this.keyWanted = false;
    this.start();
    this.timer = setInterval(() => this.tick(), 1000 / this.fps);
    this.nextAt = performance.now();
  }

  start() {
    // пути с «C:» в фильтре ffmpeg надо экранировать в два слоя — проще короткие имена в рабочей папке ffmpeg
    const size = Math.round(this.h / 36);
    const vf = `scale=${this.w}:${this.h}:flags=bilinear,drawtext=fontfile=font.ttf:textfile=overlay.txt:reload=1:`
      + `fontsize=${size}:fontcolor=white:line_spacing=${Math.round(size / 3)}:x=${size}:y=${size}:`
      + `box=1:boxcolor=black@0.55:boxborderw=${Math.round(size / 2)},format=yuv420p`;
    const gop = this.fps;   // опорный раз в секунду: новый путь и сбой декодера ждут не дольше
    const enc = this.codec === 'hevc'
      ? ['-c:v', 'libx265', '-preset', 'ultrafast', '-tune', 'zerolatency',
        '-x265-params', `aud=1:repeat-headers=1:keyint=${gop}:min-keyint=${gop}:bframes=0:log-level=error`, '-f', 'hevc']
      : ['-c:v', 'libx264', '-preset', 'ultrafast', '-tune', 'zerolatency', '-profile:v', 'baseline', '-level', '5.1',
        '-g', String(gop), '-bf', '0', '-x264-params', 'aud=1:repeat-headers=1', '-f', 'h264'];
    this.ff = spawn(FFMPEG, ['-hide_banner', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgba',
      '-s', `${this.lw}x${this.lh}`, '-framerate', String(this.fps), '-i', 'pipe:0', '-vf', vf,
      '-b:v', '8M', '-maxrate', '12M', '-bufsize', '2M', ...enc, '-flush_packets', '1', 'pipe:1'],
    { stdio: ['pipe', 'pipe', 'pipe'], cwd: TMP });
    this.ff.stdin.on('error', () => {});
    this.ff.stdout.on('data', (d) => this.onData(d));
    this.ff.stderr.on('data', (d) => log('ffmpeg:', d.toString().trim()));
    const ff = this.ff;
    ff.on('exit', (code) => {
      if (this.stopped || this.ff !== ff) return;
      log(`ffmpeg вышел с кодом ${code} — запускаю заново`);
      this.captures = [];
      this.out = Buffer.alloc(0);
      setTimeout(() => { if (!this.stopped && this.ff === ff) this.start(); }, 200);
    });
  }

  stop() {
    this.stopped = true;
    clearInterval(this.timer);
    try { this.ff.stdin.end(); } catch {}
    setTimeout(() => { try { this.ff.kill(); } catch {} }, 500);
  }

  // опорный по просьбе: кодер заново (его первый кадр — опорный), поток и Hello те же
  keyframe() {
    if (this.keyWanted) return;
    this.keyWanted = true;
    const old = this.ff;
    this.stoppedOld = old;
    old.stdout.removeAllListeners('data');
    try { old.stdin.end(); old.kill(); } catch {}
    this.captures = [];
    this.out = Buffer.alloc(0);
    this.start();
    this.keyWanted = false;
  }

  tick() {
    // таймеры Windows шагают по ~15,6 мс: догоняем по часам, не больше 3 кадров за раз
    const now = performance.now();
    let k = 0;
    while (this.nextAt <= now && k < 3) {
      // кодер не успевает (у него уже 3 кадра: один всегда ждёт AUD следующего) — этот кадр мимо, как у телефона:
      // задержка не копится
      if (this.captures.length < 3) {
        this.draw(this.n / this.fps);
        this.captures.push(phoneUs());
        if (this.ff.stdin.writable) this.ff.stdin.write(Buffer.from(this.pix));
      } else this.dropped = (this.dropped || 0) + 1;
      this.n += 1;
      this.nextAt += 1000 / this.fps;
      k += 1;
    }
    if (now - this.nextAt > 200) this.nextAt = now;   // отстали надолго — не догонять
    if (overlayDirty || this.n % this.fps === 0) writeOverlay(this.s, this);
  }

  draw(t) {
    const { lw, lh, pix } = this;
    const inp = this.s.input;
    const scroll = inp.scrollY * lh, scrollX = inp.scrollX * lw;
    const bar = Math.floor(((t * 0.5) % 1) * lw);   // полоса проходит кадр за 2 с
    for (let y = 0; y < lh; y++) {
      for (let x = 0; x < lw; x++) {
        const i = (y * lw + x) * 4;
        // фон: мягкий градиент; полосы прокрутки — сдвигаются, как содержимое
        const band = Math.floor((y + scroll) / 12) & 1, col = Math.floor((x + scrollX) / 12) & 1;
        let r = 30 + (x * 60) / lw, g = 24 + (y * 50) / lh, b = 52 + 20 * band + 10 * col;
        if (Math.abs(x - bar) < 2) { r = 255; g = 200; b = 60; }
        pix[i] = r; pix[i + 1] = g; pix[i + 2] = b; pix[i + 3] = 255;
      }
    }
    const dot = (fx, fy, rad, c) => {
      const cx = fx * lw, cy = fy * lh;
      for (let y = Math.floor(cy - rad); y <= cy + rad; y++) {
        for (let x = Math.floor(cx - rad); x <= cx + rad; x++) {
          if (x < 0 || y < 0 || x >= lw || y >= lh || (x - cx) ** 2 + (y - cy) ** 2 > rad * rad) continue;
          const i = (y * lw + x) * 4;
          pix[i] = c[0]; pix[i + 1] = c[1]; pix[i + 2] = c[2];
        }
      }
    };
    inp.trail.forEach(([x, y], i) => dot(x, y, 1 + i / 12, [90, 200, 255]));
    if (inp.touch) dot(inp.touch[0], inp.touch[1], 6, [90, 200, 255]);
    // курсор стола: белый; левая — красный, правая — синий, средняя — зелёный
    const b = inp.buttons;
    const c = b & 1 ? [255, 70, 70] : b & 2 ? [80, 120, 255] : b & 4 ? [80, 230, 120] : [255, 255, 255];
    dot(inp.x, inp.y, b ? 4 : 2.5, c);
  }

  onData(d) {
    this.out = this.out.length ? Buffer.concat([this.out, d]) : d;
    // разрезать на кадры по AUD: начало следующего кадра — конец этого
    const aud = this.codec === 'hevc' ? (h) => ((h >> 1) & 0x3f) === 35 : (h) => (h & 0x1f) === 9;
    let start = -1, i = 0;
    const units = [];
    while (i + 3 < this.out.length) {
      const sc3 = this.out[i] === 0 && this.out[i + 1] === 0 && this.out[i + 2] === 1;
      if (sc3 && aud(this.out[i + 3])) {
        const at = i > 0 && this.out[i - 1] === 0 ? i - 1 : i;   // 4-байтный стартовый код
        if (start >= 0) units.push(this.out.subarray(start, at));
        start = at;
        i += 4;
      } else i += 1;
    }
    if (start > 0) this.out = this.out.subarray(start);
    else if (start < 0) this.out = Buffer.alloc(0);
    units.forEach((u) => this.emit(Buffer.from(u)));
  }

  emit(au) {
    const capture = this.captures.shift() ?? phoneUs();
    const key = this.isKey(au);
    const head = Buffer.alloc(17);
    head.writeBigUInt64LE(BigInt(capture), 0);
    head.writeBigUInt64LE(BigInt(phoneUs()), 8);
    head[16] = key ? 1 : 0;
    const msg = frame(T.VIDEO, Buffer.concat([head, au]));
    livePaths(this.s).forEach((p) => {
      // путь не успевает (как у телефона: > 8 кадров в очереди) — кадры мимо до опорного
      if (p.sock.writableLength > 4 * 1024 * 1024 && !key) { p.lagging = true; return; }
      if (p.lagging && !key) return;
      p.lagging = false;
      if (p.sock.writable) p.sock.write(msg);
    });
    this.frames = (this.frames || 0) + 1;
    this.bytes = (this.bytes || 0) + au.length;
  }

  isKey(au) {
    for (let i = 0; i + 3 < au.length; i++) {
      if (au[i] === 0 && au[i + 1] === 0 && au[i + 2] === 1) {
        const h = au[i + 3];
        if (this.codec === 'hevc') { const t = (h >> 1) & 0x3f; if (t >= 16 && t <= 21) return true; }
        else if ((h & 0x1f) === 5) return true;
      }
    }
    return false;
  }
}

// ---------- текст поверх кадра ----------
let overlayDirty = true;
function writeOverlay(s, e) {
  overlayDirty = false;
  const routes = [...s.paths].map((p) => `${p.route === 1 ? 'кабель' : 'wi-fi'}${p === s.main ? '*' : ''}${p.quiet ? '(тихий)' : ''}`);
  const lines = [
    `СИМУЛЯТОР НаомиФона · ${s.mode === 'phone' ? 'экран телефона' : 'рабочий стол'} ${e.w}x${e.h} ${e.codec} ${e.fps} к/с`,
    `кадр ${e.n} · зритель ${s.viewer} · пути: ${routes.join(', ') || '—'} · звук ${s.want.audio ? 'да' : 'нет'}`,
    '',
    ...s.events,
  ];
  // целиком и сразу: ffmpeg перечитывает файл каждый кадр, пустой (между усечением и записью) роняет его фильтр
  try {
    // drawtext сам разбирает «\» и «%» (экранирование и %{…}) — удвоить, чтобы показать как есть
    fs.writeFileSync(TEXT_FILE + '.next', lines.join('\n').replace(/\\/g, '\\\\').replace(/%/g, '%%'));
    fs.renameSync(TEXT_FILE + '.next', TEXT_FILE);
  } catch { overlayDirty = true; }   // Windows: файл как раз читают — в следующий такт
}
fs.writeFileSync(TEXT_FILE, 'СИМУЛЯТОР НаомиФона');
try { fs.copyFileSync(FONT, path.join(TMP, 'font.ttf')); } catch (e) {
  console.error(`нет шрифта ${FONT} (--font путь.ttf): ${e.message}`);
  process.exit(1);
}

// ---------- звук ----------
// Тон 440 Гц: 0,3 с звучит, 0,7 с тишина (тишину телефон не шлёт — и мы). Куски по 10 мс встык, метки по счётчику.
const RATE = 48000, CHUNK = 480;
setInterval(() => {
  for (const s of sessions.values()) {
    if (!s.want.audio || off || !s.stream || !livePaths(s).length) { s.audioStart = 0; continue; }
    if (!s.audioStart) { s.audioStart = phoneUs(); s.audioSamples = 0; }
    const audioStart = s.audioStart;
    let audioSamples = s.audioSamples;
    const due = Math.floor(((phoneUs() - audioStart) / 1e6) * RATE);
    while (audioSamples + CHUNK <= due) {
      const t = audioSamples / RATE;
      if (t % 1 < 0.3) {
        const head = Buffer.alloc(14);
        head.writeBigUInt64LE(BigInt(Math.round(audioStart + (audioSamples / RATE) * 1e6)), 0);
        head.writeUInt32LE(RATE, 8);
        head[12] = 2; head[13] = 2;   // 2 канала, float32
        const pcm = Buffer.alloc(CHUNK * 2 * 4);
        for (let k = 0; k < CHUNK; k++) {
          const v = 0.08 * Math.sin(2 * Math.PI * 440 * ((audioSamples + k) / RATE));
          pcm.writeFloatLE(v, k * 8);
          pcm.writeFloatLE(v, k * 8 + 4);
        }
        livePaths(s).forEach((p) => sendOn(p, T.AUDIO, Buffer.concat([head, pcm])));
      }
      audioSamples += CHUNK;
    }
    s.audioSamples = audioSamples;
  }
}, 5);

// ---------- ввод ----------
const QT = { 0x01000000: 'Esc', 0x01000001: 'Tab', 0x01000003: 'Backspace', 0x01000004: 'Enter', 0x01000007: 'Delete',
  0x01000010: 'Home', 0x01000011: 'End', 0x01000012: '←', 0x01000013: '↑', 0x01000014: '→', 0x01000015: '↓',
  0x01000016: 'PgUp', 0x01000017: 'PgDn' };
function modsText(m) {
  return [m & 0x04000000 && 'Ctrl', m & 0x02000000 && 'Shift', m & 0x08000000 && 'Alt', m & 0x10000000 && 'Meta']
    .filter(Boolean).join('+');
}
const f = (v) => v.toFixed(3);

function onInput(s, type, b) {
  const inp = s.input;
  switch (type) {
    case T.POINTER: {
      // одно сообщение на каждое изменение кнопок: щелчок — это «нажата» и «отпущена» (телефону нужны оба — тащить окна)
      const was = inp.buttons, now = b[0] & 7;
      inp.buttons = now;
      inp.x = b.readFloatLE(1); inp.y = b.readFloatLE(5);
      if (now !== was) {
        const names = { 1: 'левая', 2: 'правая', 4: 'средняя' };
        const changed = now ^ was;
        const which = [1, 2, 4].filter((m) => changed & m).map((m) => names[m]).join(' и ');
        const mods = [b[0] & 32 && 'Ctrl', b[0] & 16 && 'Shift', b[0] & 64 && 'Alt'].filter(Boolean).join('+');
        event(s, `мышь: ${which} ${now & changed ? 'нажата' : 'отпущена'}${mods ? ` (${mods})` : ''} в ${f(inp.x)}, ${f(inp.y)}`);
      }
      break;
    }
    case T.TOUCH: {
      const phase = b[0], x = b.readFloatLE(2), y = b.readFloatLE(6);
      inp.trail.push([x, y]);
      if (inp.trail.length > 40) inp.trail.shift();
      inp.touch = phase <= 1 ? [x, y] : null;
      if (phase !== 1) event(s, `касание: ${['нажал', 'ведёт', 'отпустил', 'отмена'][phase]} ${f(x)}, ${f(y)}`);
      if (phase >= 2) setTimeout(() => { inp.trail = []; }, 800);
      break;
    }
    case T.SCROLL: {
      const dx = b.readFloatLE(8), dy = b.readFloatLE(12), phase = b[16];
      inp.scrollY += dy; inp.scrollX += dx;
      if (phase === 2) event(s, `прокрутка: итого ${f(inp.scrollX)}, ${f(inp.scrollY)}`);
      break;
    }
    case T.KEY: {
      const down = b[0], qt = b.readUInt32LE(1), mods = b.readUInt32LE(5), text = b.subarray(9).toString('utf8');
      if (!down) break;
      const name = QT[qt] || (qt ? `0x${qt.toString(16)}${qt < 0x7f ? ` '${String.fromCharCode(qt)}'` : ''}` : '');
      const shown = text === '\r' ? '' : text === '\t' ? '' : text;
      event(s, `клавиша: ${[modsText(mods), name].filter(Boolean).join('+') || '—'}${shown ? ` текст «${shown}»` : ''}`);
      break;
    }
    case T.NAV: event(s, `навигация: ${['', 'назад', 'домой', 'шторка'][b[0]] || b[0]}`); break;
    case T.MODE: {
      const m = b[0] === 1 ? 'desktop' : 'phone';
      if (m !== s.mode || !s.stream) { s.mode = m; scheduleStream(s); }
      break;
    }
    case T.DESKSIZE: {
      const h = b.readUInt16LE(0);
      const w = b.length >= 4 ? b.readUInt16LE(2) : 1280, scale = b.length >= 6 ? b.readUInt16LE(4) : 1500;
      if (h !== s.desk.h || w !== s.desk.w || scale !== s.desk.scale) {
        s.desk = { h, w, scale };
        event(s, `форма стола: ${w}x${h} точек, масштаб ${scale / 1000}`);
        if (s.mode === 'desktop' && s.stream) scheduleStream(s);
      }
      break;
    }
    case T.WANT: {
      try {
        const w = JSON.parse(b.toString());
        const changed = JSON.stringify(w) !== JSON.stringify(s.want);
        s.want = w;
        if (changed) event(s, `Want: ${b.toString()}`);
        if (changed && s.stream) scheduleStream(s);
      } catch {}
      break;
    }
    case T.KEYFRAME: if (s.stream) { event(s, 'просьба: опорный кадр'); s.stream.keyframe(); } break;
    case T.VIEWER: s.viewer = b.toString(); break;
    case T.REVEAL: event(s, 'Reveal (первый кадр на экране)'); break;
    case T.AWAYSHOWN: event(s, 'AwayShown'); break;
    case T.WAKE: wakeUp(s); break;
    default: event(s, `ввод: тип ${NAMES[type] || type}, ${b.length} байт`);
  }
}

function wakeUp(s) {
  event(s, 'Wake: зритель просит стол — включаю');
  setOff(false);
}

// ---------- пути ----------
function onMessage(p, type, body) {
  if (type === T.JOIN) {
    const token = body.subarray(0, 8).toString('hex');
    const s = sessions.get(token) || newSession(token);
    clearTimeout(s.dropTimer);
    p.session = s;
    s.paths.add(p);
    sendOn(p, T.ROUTE, Buffer.from([p.route]));
    if (off) {
      p.quiet = true;
      sendOn(p, T.SWITCH, Buffer.from([0]));
      log(`путь ${p.name}: трансляция выключена — тихий`);
      return;
    }
    if (body[8] & 1 || !s.main) s.main = p;
    sendOn(p, T.CURSOR, Buffer.from([0]));
    log(`путь ${p.name}: Join ${token}${body[8] & 1 ? ' (основной)' : ''}, путей ${s.paths.size}`);
    if (s.stream) {   // ещё один путь к живому сеансу: Hello (тот же gen — копия) и опорный
      const sh = s.stream;
      sendOn(p, T.HELLO, Buffer.from(JSON.stringify({ width: sh.w, height: sh.h, fps: sh.fps, name: 'simulator',
        mode: s.mode, gen: s.gen, codec: sh.codec === 'hevc' ? 'hvc1.1.6.L156.B0' : 'avc1.42E033' })));
      sh.keyframe();
    }
    overlayDirty = true;
    return;
  }
  const s = p.session;
  if (!s) { log(`путь ${p.name}: ${NAMES[type] || type} до Join — закрываю`); p.sock.destroy(); return; }
  switch (type) {
    case T.PING: {
      const b = Buffer.alloc(16);
      body.copy(b, 0, 0, 8);
      b.writeBigUInt64LE(BigInt(phoneUs()), 8);
      sendOn(p, T.PONG, b);
      break;
    }
    case T.SCREENS: {
      try {
        const j = JSON.parse(body.toString());
        s.viewer = j.viewer || s.viewer;
        const sc = (j.screens || []).map((x) => `${x.id} ${x.kind} ${x.w}x${x.h}`).join(', ');
        event(s, `Screens: зритель ${j.viewer}, экраны: ${sc}`);
      } catch { event(s, 'Screens: не JSON'); }
      break;
    }
    case T.USE:
      s.main = p;
      event(s, `основной путь: ${p.name}`);
      break;
    case T.INPUT: {
      const seq = body.readUInt32LE(0);
      if (seq <= s.maxSeq && s.maxSeq - seq < 1e6) break;   // копия по другому пути
      s.maxSeq = seq;
      onInput(s, body[4], body.subarray(5));
      break;
    }
    case T.WAKE: wakeUp(s); break;
    case T.KEYFRAME: if (s.stream) s.stream.keyframe(); break;
    default: onInput(s, type, body);
  }
}

function onClose(p) {
  const s = p.session;
  log(`путь ${p.name}: закрыт`);
  if (!s) return;
  s.paths.delete(p);
  if (s.main === p) s.main = [...s.paths][0] || null;
  overlayDirty = true;
  if (!livePaths(s).length) {
    // все пути оборвались — сеанс ждёт того же зрителя 5 с (как телефон), потом кодер прочь
    s.dropTimer = setTimeout(() => {
      if (livePaths(s).length) return;
      stopStream(s);
      if (!s.paths.size) sessions.delete(s.token);
      log(`сеанс ${s.token}: зрителя нет 5 с — кодер остановлен`);
    }, 5000);
  }
}

const servers = {};
function listen(route, port) {
  if (!port) return;
  const name = route === 1 ? 'кабель' : 'wi-fi';
  const srv = net.createServer((sock) => {
    sock.setNoDelay(true);
    const p = { sock, route, name, inbuf: Buffer.alloc(0), session: null, quiet: false };
    sock.on('data', (d) => {
      p.inbuf = p.inbuf.length ? Buffer.concat([p.inbuf, d]) : d;
      let at = 0;
      while (p.inbuf.length - at >= 5) {
        const len = p.inbuf.readUInt32LE(at);
        if (len < 1 || len > 16 * 1024 * 1024) { log(`путь ${name}: длина ${len} — закрываю`); sock.destroy(); return; }
        if (p.inbuf.length - at - 4 < len) break;
        onMessage(p, p.inbuf[at + 4], p.inbuf.subarray(at + 5, at + 4 + len));
        at += 4 + len;
      }
      p.inbuf = p.inbuf.subarray(at);
    });
    sock.on('error', () => {});
    sock.on('close', () => onClose(p));
    srv.conns.add(sock);
    sock.on('close', () => srv.conns.delete(sock));
  });
  srv.conns = new Set();
  srv.listen(port, HOST, () => log(`слушаю «${name}»: ${HOST}:${port}`));
  srv.on('error', (e) => log(`порт ${port}: ${e.message}`));
  servers[route] = srv;
}

// ---------- выключатель и кабель ----------
function setOff(on) {
  if (on === off) return;
  off = on;
  log(on ? 'трансляция ВЫКЛЮЧЕНА (Switch 0)' : 'трансляция ВКЛЮЧЕНА (Switch 1)');
  for (const s of sessions.values()) {
    if (on) {
      stopStream(s);
      s.paths.forEach((p) => { p.quiet = true; sendOn(p, T.SWITCH, Buffer.from([0])); });
    } else {
      s.paths.forEach((p) => {
        sendOn(p, T.SWITCH, Buffer.from([1]));
        setTimeout(() => p.sock.destroy(), 3000);   // тихий путь телефон закрывает сам через 3 с
      });
    }
  }
}

function cable(on) {
  if (on && !servers[1]) listen(1, CABLE_PORT);
  if (!on && servers[1]) {
    const srv = servers[1];
    delete servers[1];
    srv.close();
    srv.conns.forEach((c) => c.destroy());
    log('кабель «вынут»: порт закрыт, пути по нему оборваны');
  }
}

listen(1, CABLE_PORT);
listen(2, WIFI_PORT);

function runCommand(line) {
  const cmd = line.trim().toLowerCase();
  if (cmd) log(`команда: ${cmd}`);
  if (cmd === 'off') setOff(true);
  else if (cmd === 'on') setOff(false);
  else if (cmd === 'cable off') cable(false);
  else if (cmd === 'cable on') cable(true);
  else if (cmd === 'key') sessions.forEach((s) => s.stream && s.stream.keyframe());
  else if (cmd === 'quit' || cmd === 'exit') process.exit(0);
  else if (cmd) log('команды: off | on | cable off | cable on | key | quit');
}
readline.createInterface({ input: process.stdin }).on('line', runCommand);
// --script "5:cable off,9:cable on" — команды по расписанию (секунды от запуска): проверки без человека
for (const item of String(arg('script', '')).split(',').filter(Boolean)) {
  const i = item.indexOf(':');
  setTimeout(() => runCommand(item.slice(i + 1)), Number(item.slice(0, i)) * 1000);
}

// раз в 5 с — сводка: кадры и битрейт
setInterval(() => {
  for (const s of sessions.values()) {
    const e = s.stream;
    if (!e) continue;
    log(`сводка: ${e.frames || 0} кадров за 5 с (${((e.frames || 0) / 5).toFixed(1)} к/с), ${(((e.bytes || 0) * 8) / 5 / 1e6).toFixed(2)} Мбит/с, кодер не успел ${e.dropped || 0}, путей ${livePaths(s).length}`);
    e.frames = 0; e.bytes = 0; e.dropped = 0;
  }
}, 5000);

process.on('exit', () => {
  sessions.forEach((s) => stopStream(s));
  try { fs.rmSync(TMP, { recursive: true, force: true }); } catch {}
});
process.on('SIGINT', () => process.exit(0));
