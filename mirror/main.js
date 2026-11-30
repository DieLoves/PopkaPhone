// НаомиФон Mirror — окно с рабочим столом телефона или его экраном (docs/STREAM.md, «Окно на Mac»; docs/DESKTOP.md).
// Electron: то же приложение запускается на Linux. Всё содержательное — в renderer.js (связь по SSH, декодер, ввод);
// здесь — окно и меню «Вид»: ⌘1 — рабочий стол, ⌘2 — экран телефона; на Mac — AWDL выключен, пока окно открыто.
//   tools/mirror        — запустить из репозитория (Electron — mirror/node_modules: npm install)
//   mirror/build.sh     — NaomiPhone Mirror.app со своим значком, в /Applications
// Для проверок: NAOMI_MIRROR_SHOT=файл.png — снимок окна раз в 2 с; NAOMI_MIRROR_HUD=1 — цифры сразу и в журнал
// (ELECTRON_ENABLE_LOGGING=1); NAOMI_MIRROR_INPUT=файл.json — сценарий ввода: окно подаёт в страницу события
// ([{wait: мс, event: {...}}], как webContents.sendInputEvent) каждый раз, когда файл меняется, — тот же путь, что
// у мыши и клавиатуры; ещё — размер окна и полный экран (windowSize, fullscreen: форма стола). NAOMI_MIRROR_TRACE=файл.csv — времена каждого кадра (renderer.js, «Плавность по Wi-Fi»);
// NAOMI_MIRROR_DUMP=файл.h264 — принятый поток (разбор качества: ffmpeg -debug qp, docs/STREAM.md, «Качество»).
// NAOMI_MIRROR_MINIMIZED=1 — окно сразу свёрнутым, не уводя фокус: замеры связи и телефона, пока за компьютером
// работают (показ в свёрнутом окне стоит — «не показано» в HUD растёт, это не потери).
const { app, BrowserWindow, Menu, clipboard, ipcMain, powerMonitor, screen } = require('electron');
const fs = require('fs');
const path = require('path');
const { execFile, execFileSync } = require('child_process');

// AWDL (docs/STREAM.md, «Плавность по Wi-Fi»): радио AirDrop, Handoff, AirPlay раз в полсекунды уводит Wi-Fi Mac с
// канала роутера на 90–190 мс — главная причина рывков трансляции по Wi-Fi. Пока окно открыто, AWDL выключен, и раз
// в 2 с — проверка: macOS включает его сама (просят AirDrop, Handoff…) — снова выключить. Закрыли окно — включить
// обратно: AirDrop и Handoff снова работают. Права — одно разрешение sudo без пароля ровно на эти две команды,
// пользователь ставит его сам (/etc/sudoers.d/naomiphone-awdl, там же в STREAM.md); без него окно работает как раньше.
const awdl = {
  allowed: process.platform === 'darwin',
  set(up, sync) {
    if (!this.allowed) return;
    const args = ['-n', '/sbin/ifconfig', 'awdl0', up ? 'up' : 'down'];
    if (sync) {
      try { execFileSync('/usr/bin/sudo', args); } catch {}
      return;
    }
    execFile('/usr/bin/sudo', args, (e) => {
      if (!e) return;
      this.allowed = false;   // разрешения нет — больше не пробовать
      console.log('AWDL: нет разрешения sudo (docs/STREAM.md) — остаётся как есть');
    });
  },
  check() {
    execFile('/sbin/ifconfig', ['awdl0'], (e, out) => {
      if (!e && /status: active/.test(out)) {
        console.log('AWDL: включился — выключаю');
        this.set(false);
      }
    });
  },
  start() {
    if (!this.allowed) return;
    this.check();
    setInterval(() => this.check(), 2000);
  },
};

// Окно — то, что смотрим: рабочий стол (docs/DESKTOP.md) — 1280 × 720 точек, точка в точку со столом; экран телефона
// 720 × 1560 — 360 × 780 точек (на Retina с двойной плотностью — пиксель в пиксель). Не помещается (у Mac пользователя
// экран «как 1352 × 878», с Dock — 793 точки вместе с заголовком) — меньше, в тех же пропорциях.
const TITLE = process.platform === 'darwin' ? 32 : 31;   // заголовок окна (macOS; Windows 11 — 31 точка при 100 %)
const VIEW = { desktop: { w: 1280, h: 720 }, phone: { w: 360, h: 780 } };

function fitSize(mode) {
  const v = VIEW[mode] || VIEW.desktop;
  const area = screen.getPrimaryDisplay().workAreaSize;
  const k = Math.min(1, (area.width - 16) / v.w, (area.height - TITLE - 8) / v.h);
  return { width: Math.round(v.w * k), height: Math.round(v.h * k) };
}

function createWindow() {
  const { width, height } = fitSize('desktop');
  const win = new BrowserWindow({
    width,
    height,
    useContentSize: true,
    show: !process.env.NAOMI_MIRROR_MINIMIZED,
    minWidth: 180,
    minHeight: 180,
    title: 'NaomiPhone',
    backgroundColor: '#000000',
    autoHideMenuBar: false,
    icon: path.join(__dirname, 'icon.png'),
    webPreferences: {
      // страница своя, из репозитория: ей нужен Node (ssh, файлы ключей)
      nodeIntegration: true,
      contextIsolation: false,
      backgroundThrottling: false,
    },
  });
  win.loadFile(path.join(__dirname, 'index.html'));
  if (process.env.NAOMI_MIRROR_MINIMIZED) win.minimize();   // скрытое окно — сразу в панель задач, без фокуса
  // телефон сказал, что теперь идёт (Hello): окно — под него
  // заголовок: что смотрим и по чему идёт (кабель или Wi-Fi — окно переходит само, docs/STREAM.md)
  let shown = 'desktop', way = '';
  const title = () => win.setTitle(`${shown === 'phone' ? 'NaomiPhone' : 'NaomiPhone — рабочий стол'}`
    + (way ? ` · ${way === 'кабель' ? 'по кабелю' : way === 'adb' ? 'через ADB' : 'по Wi-Fi'}` : ''));
  ipcMain.on('fit', (_e, mode) => {
    const { width: w, height: h } = fitSize(mode);
    win.setContentSize(w, h);
    shown = mode;
    title();
  });
  ipcMain.on('via', (_e, v) => {
    way = v;
    title();
  });
  // закрывают окно — сперва странице сказать телефону «забыть» временный доступ (сопряжение «только сейчас»,
  // pairing.js); не ответила за 0,6 с — закрыть всё равно (на телефоне доступ истечёт сам через 10 мин)
  let bye = false;
  win.on('close', (e) => {
    if (bye) return;
    e.preventDefault();
    win.webContents.send('bye');
    setTimeout(() => { bye = true; if (!win.isDestroyed()) win.close(); }, 600);
  });
  ipcMain.on('bye-done', () => { bye = true; if (!win.isDestroyed()) win.close(); });
  return win;
}

// Сеть кабеля (у компьютера адрес 10.77.0.x — кабель вставлен, телефон раздал адрес) — странице (renderer.js,
// cableLink). Опрос адаптеров os.networkInterfaces() синхронный, а на Windows это GetAdaptersAddresses: 4–8 мс за
// вызов. Страница звала его каждые 100 мс в своём потоке — тот же поток рисует кадры, и окно пропускало обновление
// экрана ровно раз в 100 мс, а очередь показа копила лишний кадр (+17 мс; docs/STREAM.md, «Очередь показа»).
// Теперь опрос — в своём потоке, раз в 250 мс, странице — только смена.
const { Worker } = require('worker_threads');
let cableNet = false;
const cableWatch = new Worker(`
  const { parentPort } = require('worker_threads');
  const os = require('os');
  let last = null;
  const check = () => {
    const up = Object.values(os.networkInterfaces()).flat()
      .some((a) => a && a.family === 'IPv4' && a.address.startsWith('10.77.0.'));
    if (up !== last) parentPort.postMessage(last = up);
  };
  check();
  setInterval(check, 250);
`, { eval: true });
cableWatch.on('message', (up) => {
  cableNet = up;
  BrowserWindow.getAllWindows().forEach((w) => w.webContents.send('cable-net', up));
});
ipcMain.on('cable-net', (e) => { e.returnValue = cableNet; });

// раскладка Windows, какая сейчас (null — ещё не знаем или не Windows): странице при загрузке и после Ctrl+Alt+R
let layoutNow = null;
ipcMain.on('layout-now', (e) => { e.returnValue = layoutNow; });

// ⌘V: текст буфера Mac — странице (у неё модуля clipboard нет)
ipcMain.handle('clipboard-text', () => clipboard.readText());
// на столе скопировали текст (Clip, спека C5) — в буфер компьютера; на Windows концы строк — CRLF
ipcMain.on('clipboard-write', (_e, text) =>
  clipboard.writeText(process.platform === 'win32' ? String(text).replace(/\r?\n/g, '\r\n') : String(text)));
// где хранить обои заставки (docs/SCREENS.md) и какая частота у экрана — странице
ipcMain.on('user-data', (e) => { e.returnValue = app.getPath('userData'); });
ipcMain.on('screen-hz', (e) => { e.returnValue = screen.getPrimaryDisplay().displayFrequency || 60; });

// Окно — одно: запуск ещё раз (щёлкнули по диску с Mirror трижды, пока первый запуск грузился, — 30.11.2026 вышло три
// окна, три зрителя) показывает уже открытое
const single = app.requestSingleInstanceLock();
if (!single) app.quit();
app.on('second-instance', () => {
  const w = BrowserWindow.getAllWindows()[0];
  if (!w) return;
  if (w.isMinimized()) w.restore();
  w.show();
  w.focus();
});

app.whenReady().then(() => {
  if (!single) return;
  awdl.start();
  // своё меню без «Правка»: ⌘C, ⌘V, ⌘A и прочие клавиши уходят в окно телефона, а не в Electron
  const win = createWindow();
  const show = (mode) => win.webContents.send('mode', mode);
  // блокировка окна (спека C9; renderer.js, «Блокировка окна»): сочетанием, из меню и сама — когда запирается система
  const lock = () => win.webContents.send('lock');
  powerMonitor.on('lock-screen', lock);
  // раскладка Windows (layout-win.js): смена — странице (EN / RU на панели стола), щелчок по ним на столе — сюда
  const layout = require('./layout-win').watchLayout(win, (ru) => {
    layoutNow = ru;
    if (!win.isDestroyed()) win.webContents.send('layout', ru);
  });
  ipcMain.on('layout-set', (_e, ru) => { if (layout) layout.set(!!ru); });
  if (process.platform === 'darwin') {
    Menu.setApplicationMenu(Menu.buildFromTemplate([
      { role: 'appMenu' },
      {
        label: 'Вид',
        submenu: [
          { label: 'Рабочий стол', accelerator: 'Cmd+1', click: () => show('desktop') },
          { label: 'Экран телефона', accelerator: 'Cmd+2', click: () => show('phone') },
          { type: 'separator' },
          { role: 'reload', label: 'Переподключить' },
          { label: 'Заблокировать окно', accelerator: 'Cmd+Ctrl+L', click: lock },
          { role: 'toggleDevTools' },
        ],
      },
      { role: 'windowMenu' },
    ]));
  } else {
    // Windows и Linux: полосы меню нет (Alt её не показывает — Alt нужен столу), сочетания окна — Ctrl+Alt+…: Ctrl+буква
    // и Ctrl+цифра уходят столу. Сочетания и F11 — здесь, до страницы (before-input-event): как сочетания меню они не
    // срабатывали — на Windows меню берёт только клавиши, которых страница не тронула, а страница гасит все (они —
    // столу); Ctrl+Alt+R («Переподключить») и вовсе уходил столу. В меню — только подписи (registerAccelerator: false)
    const keys = {
      Digit1: () => show('desktop'),
      Digit2: () => show('phone'),
      KeyI: () => win.webContents.send('hud'),
      KeyR: () => win.webContents.reload(),
      KeyL: lock,
      ShiftKeyI: () => win.webContents.toggleDevTools(),
    };
    const item = (label, accelerator, code) => ({ label, accelerator, registerAccelerator: false, click: keys[code] });
    Menu.setApplicationMenu(Menu.buildFromTemplate([{
      label: 'Вид',
      submenu: [
        item('Рабочий стол', 'Ctrl+Alt+1', 'Digit1'),
        item('Экран телефона', 'Ctrl+Alt+2', 'Digit2'),
        item('Цифры связи', 'Ctrl+Alt+I', 'KeyI'),
        { type: 'separator' },
        item('Переподключить', 'Ctrl+Alt+R', 'KeyR'),
        item('Заблокировать окно', 'Ctrl+Alt+L', 'KeyL'),
        item('Инструменты разработчика', 'Ctrl+Alt+Shift+I', 'ShiftKeyI'),
      ],
    }]));
    win.setMenuBarVisibility(false);
    win.webContents.on('before-input-event', (e, input) => {
      if (input.type !== 'keyDown' || input.meta) return;
      if (input.key === 'F11' && !input.alt && !input.control && !input.shift) {
        e.preventDefault();
        win.setFullScreen(!win.isFullScreen());
        return;
      }
      const act = input.control && input.alt && keys[(input.shift ? 'Shift' : '') + input.code];
      if (act && !input.isAutoRepeat) {
        e.preventDefault();
        act();
      }
    });
  }
  const shot = process.env.NAOMI_MIRROR_SHOT;
  if (shot)
    setInterval(() => win.webContents.capturePage().then((img) => fs.writeFileSync(shot, img.toPNG())), 2000);
  const script = process.env.NAOMI_MIRROR_INPUT;
  let played = '';
  if (script)
    setInterval(() => {
      let text = '';
      try { text = fs.readFileSync(script, 'utf8'); } catch { return; }
      if (!text || text === played) return;
      played = text;
      let at = 0;
      for (const step of JSON.parse(text)) {
        at += step.wait || 0;
        // {type: 'windowSize', width, height} — размер окна (проверка формы стола), {type: 'fullscreen', on}
        const e = step.event;
        setTimeout(() => e.type === 'windowSize' ? win.setContentSize(e.width, e.height)
          : e.type === 'fullscreen' ? win.setFullScreen(!!e.on) : win.webContents.sendInputEvent(e), at);
      }
    }, 200);
});

// Окно с диска телефона (спека C10, «Следов на чужом компьютере не оставлять»): запускатель (mirror/disc/Launcher.cs)
// копирует его в %LOCALAPPDATA%\NaomiPhone Mirror\app-<версия>, данные — в %APPDATA%\NaomiPhone Mirror (ключ окна,
// known_hosts, кэши Chromium). Сопряжение «всегда» (pairing.js, ssh/paired.json) — всё остаётся; иначе («только
// сейчас», «нет», без сопряжения, «забыли» на телефоне) — при выходе обе папки прочь. Себя работающее окно не удалит:
// снимает метку .complete копии (запустят снова, пока не удалено, — запускатель скопирует заново) и запускает скрытый
// PowerShell, тот ждёт конца процессов окна и удаляет копию, затем данные, затем пустую папку NaomiPhone Mirror.
// Новая копия (снова метка) или снова запущенное окно из app-* — не трогает. Окно из репозитория и portable .exe — нет.
function discCopy() {
  if (process.platform !== 'win32' || !process.env.LOCALAPPDATA) return null;
  const dir = path.dirname(process.execPath);
  const root = path.join(process.env.LOCALAPPDATA, 'NaomiPhone Mirror');
  return /^app-/i.test(path.basename(dir)) && path.dirname(dir).toLowerCase() === root.toLowerCase()
    ? { dir, root } : null;
}

function pairedAlways() {
  try {
    const f = path.join(app.getPath('userData'), 'ssh', 'paired.json');
    return JSON.parse(fs.readFileSync(f, 'utf8')).access === 'always';
  } catch { return false; }
}

function leaveNoTrace() {
  const copy = discCopy();
  if (!copy || pairedAlways()) return;
  try { fs.unlinkSync(path.join(copy.dir, '.complete')); } catch {}
  const q = (s) => `'${String(s).replace(/'/g, "''")}'`;
  const script = `
$ErrorActionPreference = 'SilentlyContinue'
$app = ${q(copy.dir)}; $root = ${q(copy.root)}; $data = ${q(app.getPath('userData'))}
function Mine($dir) { @(Get-Process | Where-Object { $_.Path -and $_.Path.StartsWith($dir + '\\', 'OrdinalIgnoreCase') }) }
Wait-Process -Id ${process.pid} -Timeout 60
for ($i = 0; $i -lt 30 -and (Mine $app).Count; $i++) { Start-Sleep -Milliseconds 500 }
function Gone($p) {
  for ($i = 0; $i -lt 20; $i++) {
    if ((Mine $root).Count -or (Test-Path -LiteralPath (Join-Path $app '.complete'))) { return $false }
    Remove-Item -LiteralPath $p -Recurse -Force
    if (-not (Test-Path -LiteralPath $p)) { return $true }
    Start-Sleep -Milliseconds 500
  }
  $false
}
if ((Gone $app) -and (Gone $data) -and -not (Get-ChildItem -LiteralPath $root -Force)) {
  Remove-Item -LiteralPath $root -Force
}
`;
  // Через cmd «start»: PowerShell, запущенный прямо с detached (DETACHED_PROCESS — без консоли), не стартует вовсе, а
  // без detached Node кладёт его в своё задание Windows, и он умирает с окном (проверено 01.12). start даёт ему свою
  // консоль — свёрнутую, PowerShell сразу её прячет; длина строки — до 8191 (у cmd), текст команды ~2,5 тыс.
  try {
    require('child_process').spawn('cmd.exe', ['/d', '/c', 'start', '""', '/min', 'powershell.exe', '-NoProfile',
      '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
      '-EncodedCommand', Buffer.from(script, 'utf16le').toString('base64')],
    // текущая папка — не своя: запускатель ставит окну папку копии, а занятую так папку Windows не удаляет
    { detached: true, stdio: 'ignore', windowsHide: true, cwd: process.env.SystemRoot || require('os').tmpdir() })
      .unref();
  } catch (e) { console.log('не удалить копию окна:', e.message); }
}

app.on('window-all-closed', () => app.quit());
app.on('will-quit', () => {
  awdl.set(true, true);
  if (single) leaveNoTrace();   // второй запуск (окно уже открыто) — не трогать
});
