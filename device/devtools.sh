#!/bin/sh
# НаомиФон — средства разработки на столе (спека A5; docs/APPS.md): официальные сборки arm64 — не из архива Ubuntu (там
# Node 18, а Dart и VS Code нет) и не apt-ом (корень только для чтения): в ~/naomi/opt, запуск — из ~/.local/bin.
#
#   sh devtools.sh install [node|dart|code]…   поставить или обновить до новейшей (без имён — все три)
#   sh devtools.sh status                      что стоит и что новейшее
#
# Node.js — новейшая LTS (nodejs.org/dist/index.json), SHA-256 — по SHASUMS256.txt; без заголовков C++ и man (для
# npm не нужны; node-gyp скачает заголовки сам). Dart — stable (storage.googleapis.com/dart-archive), SHA-256 — по
# .sha256sum рядом с архивом. VS Code — stable (update.code.visualstudio.com), SHA-256 — из ответа сервера обновлений;
# окно — Wayland, как Claude (device/naomi-claude), меню и диалоги — внутри окна (стол не показывает всплывающие окна).
# Всё — по HTTPS с сайтов самих проектов.
set -eu
OPT=/home/phablet/naomi/opt
BIN=/home/phablet/.local/bin
DL=/home/phablet/Downloads/devtools
mkdir -p "$OPT" "$BIN" "$DL"

json() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

fetch() {   # url файл sha256
    if ! echo "$3  $2" | sha256sum -c --status 2>/dev/null; then
        echo "  качаю $(basename "$2")…"
        wget -q -O "$2.part" "$1"
        mv "$2.part" "$2"
        echo "$3  $2" | sha256sum -c --status || { rm -f "$2"; echo "SHA-256 не сошлась: $2" >&2; exit 1; }
    fi
}

swap() {    # новая папка → на место старой
    rm -rf "$2.old"
    [ -d "$2" ] && mv "$2" "$2.old"
    mv "$1" "$2"
    rm -rf "$2.old"
}

node_newest() { wget -q -O - https://nodejs.org/dist/index.json | json "next(r['version'] for r in d if r['lts'])"; }
dart_newest() {
    wget -q -O - https://storage.googleapis.com/dart-archive/channels/stable/release/latest/VERSION | json "d['version']"
}
code_info() { wget -q -O - https://update.code.visualstudio.com/api/update/linux-arm64/stable/latest; }

# node просит libatomic.so.1 — в образе её нет: пакет libatomic1 через apt стола в /home (naomi-apt), node —
# запускалкой с путём к ней; npm, npx, corepack (#!/usr/bin/env node) берут эту запускалку из PATH
node_links() {
    [ -e /usr/lib/aarch64-linux-gnu/libatomic.so.1 ] \
        || [ -e /home/phablet/naomi/sys/usr/lib/aarch64-linux-gnu/libatomic.so.1 ] \
        || sudo -n apt install -y libatomic1
    rm -f "$BIN/node"
    printf '%s\n' '#!/bin/sh' '# devtools.sh: node с libatomic из /home (docs/APPS.md)' \
        'export LD_LIBRARY_PATH="/home/phablet/naomi/sys/usr/lib/aarch64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"' \
        'exec /home/phablet/naomi/opt/node/bin/node "$@"' > "$BIN/node"
    chmod 755 "$BIN/node"
    for b in npm npx corepack; do ln -sfn "$OPT/node/bin/$b" "$BIN/$b"; done
}

install_node() {
    v=$(node_newest)
    [ "$(cat "$OPT/node/.version" 2>/dev/null)" = "$v" ] && { node_links; echo "node $v — новейшая LTS, стоит"; return; }
    f="node-$v-linux-arm64.tar.xz"
    sum=$(wget -q -O - "https://nodejs.org/dist/$v/SHASUMS256.txt" | awk -v f="$f" '$2 == f { print $1 }')
    [ -n "$sum" ] || { echo "нет SHA-256 для $f" >&2; exit 1; }
    fetch "https://nodejs.org/dist/$v/$f" "$DL/$f" "$sum"
    rm -rf "$OPT/node.new" && mkdir -p "$OPT/node.new"
    tar -xJf "$DL/$f" -C "$OPT/node.new" --strip-components=1
    rm -rf "$OPT/node.new/include" "$OPT/node.new/share/doc" "$OPT/node.new/share/man" \
        "$OPT/node.new/CHANGELOG.md" "$OPT/node.new/README.md"
    echo "$v" > "$OPT/node.new/.version"
    swap "$OPT/node.new" "$OPT/node"
    node_links
    rm -f "$DL/$f"
    echo "node $v: $OPT/node ($(du -sh "$OPT/node" | cut -f1))"
}

install_dart() {
    v=$(dart_newest)
    [ "$(cat "$OPT/dart-sdk/.version" 2>/dev/null)" = "$v" ] && { echo "dart $v — новейшая, стоит"; return; }
    base="https://storage.googleapis.com/dart-archive/channels/stable/release/$v/sdk"
    f=dartsdk-linux-arm64-release.zip
    sum=$(wget -q -O - "$base/$f.sha256sum" | awk '{ print $1 }')
    [ -n "$sum" ] || { echo "нет SHA-256 для $f" >&2; exit 1; }
    fetch "$base/$f" "$DL/$f" "$sum"
    rm -rf "$OPT/dart.new" && mkdir -p "$OPT/dart.new"
    unzip -q "$DL/$f" -d "$OPT/dart.new"
    echo "$v" > "$OPT/dart.new/dart-sdk/.version"
    swap "$OPT/dart.new/dart-sdk" "$OPT/dart-sdk"
    rmdir "$OPT/dart.new"
    ln -sfn "$OPT/dart-sdk/bin/dart" "$BIN/dart"
    rm -f "$DL/$f"
    echo "dart $v: $OPT/dart-sdk ($(du -sh "$OPT/dart-sdk" | cut -f1))"
}

# fastfetch (пользователь 01.12) — в архиве Ubuntu 24.04 его нет: выпуск с GitHub, SHA-256 — поле digest сведений о
# выпуске (api.github.com)
ff_info() { wget -q -O - https://api.github.com/repos/fastfetch-cli/fastfetch/releases/latest; }

install_fastfetch() {
    info=$(ff_info)
    v=$(printf '%s' "$info" | json "d['tag_name']")
    [ "$(cat "$OPT/fastfetch/.version" 2>/dev/null)" = "$v" ] && { echo "fastfetch $v — новейший, стоит"; return; }
    f=fastfetch-linux-aarch64.tar.gz
    url=$(printf '%s' "$info" | json "next(a['browser_download_url'] for a in d['assets'] if a['name'] == '$f')")
    sum=$(printf '%s' "$info" | json "next(a.get('digest') or '' for a in d['assets'] if a['name'] == '$f').split(':')[-1]")
    [ -n "$sum" ] || { echo "нет SHA-256 для $f" >&2; exit 1; }
    fetch "$url" "$DL/$f" "$sum"
    rm -rf "$OPT/fastfetch.new" && mkdir -p "$OPT/fastfetch.new"
    tar -xzf "$DL/$f" -C "$OPT/fastfetch.new" --strip-components=1
    rm -rf "$OPT/fastfetch.new/usr/share/man" "$OPT/fastfetch.new/usr/share/licenses"
    echo "$v" > "$OPT/fastfetch.new/.version"
    swap "$OPT/fastfetch.new" "$OPT/fastfetch"
    ln -sfn "$OPT/fastfetch/usr/bin/fastfetch" "$BIN/fastfetch"
    rm -f "$DL/$f"
    echo "fastfetch $v: $OPT/fastfetch ($(du -sh "$OPT/fastfetch" | cut -f1))"
}

code_running() { pgrep -f "^$OPT/vscode/code" >/dev/null; }

install_code() {
    info=$(code_info)
    v=$(printf '%s' "$info" | json "d['productVersion']")
    url=$(printf '%s' "$info" | json "d['url']")
    sum=$(printf '%s' "$info" | json "d['sha256hash']")
    if [ "$(cat "$OPT/vscode/.version" 2>/dev/null)" != "$v" ]; then
        code_running && { echo "VS Code запущен — сначала закрыть его" >&2; exit 1; }
        f="vscode-$v-linux-arm64.tar.gz"
        fetch "$url" "$DL/$f" "$sum"
        rm -rf "$OPT/vscode.new" && mkdir -p "$OPT/vscode.new"
        tar -xzf "$DL/$f" -C "$OPT/vscode.new" --strip-components=1
        # облегчить: строки Chromium только русские и английские (окно VS Code переводится своими расширениями);
        # встроенный Copilot (153 МБ) — прочь (пользователь 01.12: «Копилот нам не нужен»)
        find "$OPT/vscode.new/locales" -name '*.pak' ! -name ru.pak ! -name en-US.pak -delete
        rm -rf "$OPT/vscode.new/resources/app/extensions/copilot"
        echo "$v" > "$OPT/vscode.new/.version"
        swap "$OPT/vscode.new" "$OPT/vscode"
        rm -f "$DL/$f"
        echo "VS Code $v: $OPT/vscode ($(du -sh "$OPT/vscode" | cut -f1))"
    else
        echo "VS Code $v — новейший, стоит"
    fi
    # запуск: окно Wayland, русские буквы по text-input-v3, «меньше движения» (рисует процессором — docs/CLAUDE.md)
    cat > "$OPT/vscode/naomi-code" <<'EOF'
#!/bin/sh
# НаомиФон — VS Code на столе (devtools.sh; docs/APPS.md): Wayland, как Claude (device/naomi-claude)
D=$(dirname "$(readlink -f "$0")")   # запускают по ссылке ~/.local/bin/code
exec "$D/code" --ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3 \
    --force-prefers-reduced-motion "$@"
EOF
    chmod 755 "$OPT/vscode/naomi-code"
    ln -sfn "$OPT/vscode/naomi-code" "$BIN/code"
    # меню, заголовок и диалоги — внутри окна (стол не показывает всплывающие окна Wayland), без самообновления и без
    # ИИ-функций чата (Copilot убран); в настройки пользователя — только эти ключи, прочее не трогается
    python3 - <<'PY'
import json, os
p = "/home/phablet/.config/Code/User/settings.json"
try:
    d = json.load(open(p))
except (FileNotFoundError, ValueError):
    d = None if os.path.exists(p) else {}
if d is None:
    print("settings.json VS Code с комментариями — не трогаю")
else:
    d.update({"window.titleBarStyle": "custom", "window.menuStyle": "custom", "window.dialogStyle": "custom",
              "update.mode": "none", "chat.disableAIFeatures": True})
    os.makedirs(os.path.dirname(p), exist_ok=True)
    json.dump(d, open(p, "w"), indent=4, ensure_ascii=False)
PY
}

case "${1:-status}" in
install)
    shift
    [ $# -eq 0 ] && set -- node dart code fastfetch
    for t in "$@"; do
        case "$t" in
        node) install_node ;;
        dart) install_dart ;;
        code) install_code ;;
        fastfetch) install_fastfetch ;;
        *) echo "не знаю «$t»: node, dart, code, fastfetch" >&2; exit 1 ;;
        esac
    done
    # ~/.local/bin в PATH «Терминала» стола (он читает только ~/.bashrc) — блок пишет naomi-apt (apt стола)
    sudo -n /usr/local/bin/naomi-apt paths || echo "нет apt стола (tools/naomi apt) — ~/.local/bin добавить в PATH самому"
    ;;
status)
    echo "node: $(cat "$OPT/node/.version" 2>/dev/null || echo нет), новейшая LTS $(node_newest)"
    echo "dart: $(cat "$OPT/dart-sdk/.version" 2>/dev/null || echo нет), новейшая $(dart_newest)"
    echo "code: $(cat "$OPT/vscode/.version" 2>/dev/null || echo нет), новейший $(code_info | json "d['productVersion']")"
    echo "fastfetch: $(cat "$OPT/fastfetch/.version" 2>/dev/null || echo нет), новейший $(ff_info | json "d['tag_name']")"
    ;;
*)
    echo "sh devtools.sh install [node|dart|code]… | status" >&2
    exit 1
    ;;
esac
