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

## Окна на столе

Запущенное во вкладке «Терминала» открывается **окном на столе** (1 декабря 2026):

- **Чьё окно.** Стол узнаёт свои окна по `AppLauncher::deskApp` (`shell/app/app_launcher.cpp`): pid, запущенный
  самим столом, метка `NAOMI_DESK_APP` в окружении — теперь и у предков процесса — или группа службы «Терминала»
  (`naomi-term.service`) у процесса или предка: метка «app». У службы терминала метки нет (её запускает
  `systemd-run --user`), а Electron (VS Code) метку у себя затирает и уходит в свою группу systemd — но его родитель,
  оболочка во вкладке, остаётся. Раньше такое окно ушло бы на экран телефона.
- **Какое окно.** `Desktop.qml`: в браузер — только окна с меткой `web` (раньше туда шло всё незнакомое); прочие —
  `appArrived`, окно программы Linux, как у Claude (`GameWindow`, система «app»: размер задаёт стол, «всегда
  развёрнуто» для самой программы — без её тени, русские буквы по text-input-v3), на панели — строкой с именем окна.
- **Всплывающие окна** (`xdg_popup`: меню, выпадающие списки, подсказки) — `autoCreatePopupItems` у поверхности окна
  (`GameWindow.qml`): Qt Wayland заводит им элементы поверх окна-родителя, щелчок мимо закрывает.
- **Wayland во вкладке.** У службы терминала не было `WAYLAND_DISPLAY` — программы с окном не находили стол
  («Failed to open display»). Теперь служба получает его при запуске (`TermLink::launchService`, `--setenv`), а для
  уже запущенной службы — блок в `~/.bashrc` (только при `TERM_PROGRAM=naomi-term`): `WAYLAND_DISPLAY=wayland-naomi`,
  `QT_QPA_PLATFORM=wayland`, `SAL_USE_VCLPLUGIN=gtk3` (LibreOffice — GTK3, X11 нет).

Проверено 1 декабря (окно Mirror по кабелю, снимки `tools/naomi shot desk`, проверочная мышь стола): Writer —
окном на столе с именем на панели, русский интерфейс; «Файл» — меню открылось на своём месте, щелчок мимо закрыл его.
VS Code — окном на столе (у главного процесса метки в окружении нет — узнан по родителю), заголовок и меню внутри
окна. Запущены были со своей меткой из SSH, не из вкладки — путь через группу службы терминала проверен только
кодом.

## Что не так или не проверено

- Запуск из самой вкладки «Терминала» (группа `naomi-term.service`, блок `~/.bashrc` в новой вкладке) — с
  пользователем.
- У LibreOffice над своей строкой меню — его же заголовок GTK (полоса окна стола и полоса GTK): сервер оформления
  окон (`xdg-decoration`) стол не объявляет.
- Предупреждения LibreOffice в консоли (пользователь, 01.12) убраны поправками `naomi-apt` (`tweaks`): `javaldx` —
  заглушка (Java не ставится; без неё oosplash предупреждал на каждый запуск); заставка — `--nologo` в скрипте
  `soffice` (она только X11 и открывает дисплей раньше, чем читает `Logo` — «Failed to open display») и `Logo=0`;
  `liblangtag` — путь к данным зашит в библиотеку, переменной нет: в её копии в `/home` строка `/usr/share/liblangtag`
  заменена на `/userdata/naomi/lt` той же длины (с нулями), там — ссылка на данные в `/home`; AT-SPI — во вкладках
  «Терминала» `NO_AT_BRIDGE=1` (шины специальных возможностей нет). Проверено: `lowriter` из `bash -i` с
  `TERM_PROGRAM=naomi-term` — 0 строк в консоли, окно создано.
- Рисуют процессором (VS Code — как Claude, docs/CLAUDE.md, «Скорость»).
- `apt upgrade` для поставленного в `/home` нет — `sudo apt install ПАКЕТ` заново ставит новые версии зависимостей
  не всегда; обновлять devtools — `tools/naomi devtools install`.
