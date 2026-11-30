# Программы на столе: apt и средства разработки

Корень системы НаомиФона (`/dev/mapper/system_a`, 4,9 ГБ, свободно ~1,4 ГБ) смонтирован **только для чтения** —
так устроена Ubuntu Touch: система обновляется образом целиком. Программы ставятся в `/home` (свободно ~95 ГБ) и
переживают перепрошивку. Решение пользователя 1 декабря 2026 (спека spes, A5).

## apt

`sudo apt update` падал: «Каталог списков /var/lib/apt/lists/partial отсутствует — Read-only file system». Сеть,
источники (ports.ubuntu.com noble, repo.ubports.com 24.04-2.x) и подписи были в порядке — мешал только корень.

- **Списки и кэш** — в `/userdata/naomi/apt` (`/etc/apt/apt.conf.d/60naomi`), без переводов описаний и без
  пользователя `_apt` (его в образе нет). `apt update`, `search`, `show`, `policy` — настоящий apt.
- **`sudo apt install X`** — запускалка `/usr/local/bin/apt` отдаёт install/remove `naomi-apt`
  (`/usr/local/bin/naomi-apt`; sudo ищет программы сначала в `/usr/local/bin`):
  - что ставить, решает сам apt — по общему списку «система (`/var/lib/dpkg/status`) + поставленное в `/home`»,
    `--no-install-recommends`: качается только недостающее, библиотеки системы общие;
  - пакеты распаковываются в `~/naomi/sys` без документации, man, справки и чужих языков (остаются ru, en); список
    поставленного — `~/naomi/sys/var/lib/naomi-apt` (формат dpkg);
  - скрипты пакетов не выполняются — вместо них доводка: абсолютные ссылки внутри пакета — на `/home`; системные пути
    (`/usr/lib/libreoffice/…`, `file:///etc/…`) в скриптах, конфигах (`*rc`, `.ini`, `.conf`) и `.py` — на `/home`,
    если в системе такого нет; конфиги через `ucf` из `postinst` (у LibreOffice — `.xcd` в
    `/etc/libreoffice/registry`); схемы GSettings, шрифты (fontconfig), модули Python (`.pth` в пользовательском
    `site-packages`);
  - программы — запускалками в `~/.local/bin`: `LD_LIBRARY_PATH` с каталогами пакета **первыми** (он ищется раньше
    `RUNPATH`; иначе библиотека LibreOffice из общего каталога по ссылке получала чужой `$ORIGIN` и не находила
    `libreglo.so` и `unorc`), `XDG_DATA_DIRS`, `PATH`;
  - `apt remove X` — убрать своё; `apt list --home` — что стоит в `/home`; `apt upgrade` — объясняет, что система
    обновляется образом. Пакеты системы не трогаются.
- **PATH.** «Терминал» стола запускает bash не входом (`shell/term`) — `~/.profile` он не читает; `~/.local/bin` в
  `PATH` даёт блок «naomi: программы из /home» в `~/.bashrc` (пишет `naomi-apt`).
- Поставить или обновить на телефоне: `tools/naomi apt` (корень на запись на миг — только если файлы другие, как у
  `xdg-open` Claude); `tools/naomi apt install -y ПАКЕТ` — apt на телефоне. В образе порта — overlay
  `port/xiaomi-spes/overlay/system/{usr/local/bin/{apt,naomi-apt},etc/apt/apt.conf.d/60naomi}`.

## Что стоит (1 декабря 2026)

| Программа | Откуда | Где | Размер |
| --- | --- | --- | --- |
| LibreOffice 24.2.7 — Writer, Calc, Impress, GTK3, русский интерфейс | apt (noble), 59 пакетов, 107 МБ | `~/naomi/sys` | 371 МБ |
| VS Code 1.148.0 | update.code.visualstudio.com, SHA-256 сервера | `~/naomi/opt/vscode` | 822 МБ |
| Node.js v26.13.1 (LTS), npm 11.20 | nodejs.org, SHASUMS256.txt | `~/naomi/opt/node` | 162 МБ |
| Dart 3.14.1 | storage.googleapis.com/dart-archive, `.sha256sum` | `~/naomi/opt/dart-sdk` | 718 МБ |
| fastfetch 2.72.0 | GitHub, поле `digest` выпуска | `~/naomi/opt/fastfetch` | 4 МБ |
| Python 3.12 (система) + venv, pip 24.0 | apt, 7 пакетов | `~/naomi/sys` | 12 МБ |

- **LibreOffice** — только аналоги Word, Excel, PowerPoint (пользователь: «другую устанавливать не надо»); Draw —
  обязательная зависимость Impress. Проверено: `lowriter --version`, текст → PDF за 1,9 с, CSV → XLSX
  (`soffice --headless --convert-to`).
- **VS Code, Node.js, Dart, fastfetch** — `tools/naomi devtools install [node|dart|code|fastfetch]`
  (`device/devtools.sh`): официальные сборки arm64 (у Ubuntu Node 18, Dart и VS Code нет, fastfetch в noble нет).
  Облегчено: у Node — без заголовков C++ и man, у VS Code — строки Chromium только ru/en-US и **без встроенного
  Copilot** (пользователь: «Копилот нам не нужен»; 975 → 822 МБ), в настройках — `chat.disableAIFeatures`. VS Code
  — окно Wayland, как Claude (`naomi-code`: text-input-v3, «меньше движения»); заголовок, меню и диалоги — внутри
  окна (`window.titleBarStyle`/`menuStyle`/`dialogStyle: custom`), без самообновления. Node просит `libatomic.so.1` —
  её нет в образе: пакет `libatomic1` через apt в `/home`, `node` — запускалкой с путём к ней.
- **Python.** `pip3` и `pip install --user` работают. `python3 -m venv X` — нет: venv при вызове `ensurepip`
  убирает `PYTHONPATH`, а `ensurepip` (пакет `python3.12-venv`) — в `/home`, не в системной библиотеке. Пока так:
  `python3 -m venv --without-pip X && X/bin/python -m ensurepip` (pip ставится из колёс `/home`).

## Что не так или не проверено

- **На столе окна не проверены.** Стол не показывает всплывающие окна Wayland (`xdg_popup`) — у LibreOffice (GTK3)
  не откроются меню и списки (план 17). VS Code (Electron) затирает метку `NAOMI_DESK_APP` в окружении процесса, как
  Claude: запущенный из «Терминала», его окно может уйти на экран телефона, а не на стол.
- Рисуют процессором (VS Code — как Claude, docs/CLAUDE.md, «Скорость»).
- `apt upgrade` для поставленного в `/home` нет — `sudo apt install ПАКЕТ` заново ставит новые версии зависимостей
  не всегда; обновлять devtools — `tools/naomi devtools install`.
