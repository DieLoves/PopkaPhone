// NaomiPhone Mirror для Windows (спека C1, план W8): portable .exe (один файл, без установки и прав администратора) и
// zip с распакованным каталогом — в mirror/dist. Без репозитория: ключа разработчика и адреса из private/ нет — окно
// входит своим ключом через сопряжение (B6), адрес Wi-Fi телефона узнаёт от него (Address). adb.exe для запасного пути
// (C2) — в комплекте, рядом с окном (mirror/adb): из NAOMI_MIRROR_ADB (путь к adb.exe), ANDROID_HOME,
// ANDROID_SDK_ROOT или %LOCALAPPDATA%\Android\Sdk.
//
//   cd mirror && npm install && node build-win.js
//
// Electron — уже скачанный (node_modules/electron/dist), не качается заново; NSIS для portable electron-builder скачивает
// сам при первой сборке.
const fs = require('fs');
const path = require('path');
const builder = require('electron-builder');

const HERE = __dirname;
const ADB_FILES = ['adb.exe', 'AdbWinApi.dll', 'AdbWinUsbApi.dll'];

function adbDir() {
  const cands = [
    process.env.NAOMI_MIRROR_ADB && path.dirname(process.env.NAOMI_MIRROR_ADB),
    process.env.ANDROID_HOME && path.join(process.env.ANDROID_HOME, 'platform-tools'),
    process.env.ANDROID_SDK_ROOT && path.join(process.env.ANDROID_SDK_ROOT, 'platform-tools'),
    process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Android', 'Sdk', 'platform-tools'),
  ].filter(Boolean);
  return cands.find((d) => ADB_FILES.every((f) => fs.existsSync(path.join(d, f))));
}

async function main() {
  const src = adbDir();
  if (!src) {
    console.error('adb.exe не найден: укажите NAOMI_MIRROR_ADB=путь\\к\\adb.exe (или ANDROID_HOME)');
    process.exit(1);
  }
  const adb = path.join(HERE, 'adb');
  fs.mkdirSync(adb, { recursive: true });
  for (const f of ADB_FILES) fs.copyFileSync(path.join(src, f), path.join(adb, f));
  console.log(`adb — из ${src}`);

  const electronVersion = require('electron/package.json').version;
  const out = await builder.build({
    projectDir: HERE,
    targets: builder.Platform.WINDOWS.createTarget(['portable', 'zip'], builder.Arch.x64),
    config: {
      appId: 'com.popka.naomiphone.mirror',
      productName: 'NaomiPhone Mirror',
      electronDist: path.join(HERE, 'node_modules', 'electron', 'dist'),
      electronVersion,
      npmRebuild: false,   // родных модулей нет (ssh2 — на JS; cpu-features не нужен)
      asar: false,         // adb.exe и PowerShell запускаются из каталога окна — не из архива asar
      directories: { output: 'dist' },
      files: ['**/*', '!dist/**', '!build.sh', '!build-win.js', '!make_icon.py', '!icon.icns', '!home.json'],
      win: { icon: 'icon.png', artifactName: 'NaomiPhone-Mirror-${version}-win-${arch}.${ext}' },
      portable: { artifactName: 'NaomiPhone-Mirror-${version}-portable.exe' },
    },
  });
  for (const f of out) if (/\.(exe|zip)$/.test(f)) console.log(`${f} — ${(fs.statSync(f).size / 1048576).toFixed(0)} МБ`);
}

main().catch((e) => { console.error(e.stack || e); process.exit(1); });
