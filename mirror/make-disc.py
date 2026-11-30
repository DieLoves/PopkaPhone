#!/usr/bin/env python3
r"""Диск с NaomiPhone Mirror для CD-привода телефона (спека C10; телефон отдаёт его по USB, port/xiaomi-spes/.../spes-usbnet).

На диске (ISO 9660 + Joliet):
  autorun.inf           Windows 7+ с носителей сама не запускает, но для CD-привода предлагает «Запустить NaomiPhone
                        Mirror» (окно автозапуска, правая кнопка по диску) и рисует диску значок и имя
  NaomiPhoneMirror.exe  запускатель (mirror/disc/Launcher.cs, ~10 КБ; собирается csc.exe самой Windows): копирует окно
                        в папку пользователя один раз (полоса «копирую с телефона»), дальше запускает сразу; окно не
                        зависит от диска — кабель вынули, оно на Wi-Fi
  app\                  окно — распакованный Electron (mirror/dist/win-unpacked из build-win.js), version.txt —
                        версия и отпечаток содержимого: новая сборка — новая копия у пользователя
  naomi.ico

Сначала был один portable .exe: он сам распаковывает ~300 МБ (LZMA) при каждом запуске — почти минута без единого
окна; пользователь щёлкал ещё и ещё, вышло три окна (30.11.2026). Имя запускателя — без пробела: open= в autorun.inf
— командная строка («NaomiPhone Mirror.exe» Windows запускала как «NaomiPhone» — «Нет приложения, сопоставленного…»).

  python mirror/make-disc.py            → mirror/dist/NaomiPhone-Mirror.iso  (потом tools/naomi mirror-disc)
  (нужны pycdlib и Pillow: python -m pip install --user pycdlib pillow; Windows — для csc.exe)
"""
import hashlib
import io
import json
import os
import subprocess
import sys

import pycdlib
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
DIST = os.path.join(HERE, "dist")
APP = os.path.join(DIST, "win-unpacked")
WORK = os.path.join(DIST, "disc")
LAUNCHER = "NaomiPhoneMirror.exe"
CSC = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), r"Microsoft.NET\Framework64\v4.0.30319\csc.exe")

if not os.path.isfile(os.path.join(APP, "NaomiPhone Mirror.exe")):
    sys.exit("нет mirror/dist/win-unpacked: сначала node mirror/build-win.js")
os.makedirs(WORK, exist_ok=True)

# версия: package.json и отпечаток кода окна (resources/app) — чтобы новая сборка той же версии не взяла старую копию
version = json.load(open(os.path.join(HERE, "package.json"), encoding="utf-8"))["version"]
h = hashlib.sha256()
code = os.path.join(APP, "resources", "app")
for base, dirs, files in sorted(os.walk(code)):
    dirs.sort()
    for f in sorted(files):
        p = os.path.join(base, f)
        h.update(os.path.relpath(p, code).replace("\\", "/").encode())
        h.update(open(p, "rb").read())
version = f"{version}-{h.hexdigest()[:10]}"

ico_path = os.path.join(WORK, "naomi.ico")
Image.open(os.path.join(HERE, "icon.png")).convert("RGBA").save(
    ico_path, format="ICO", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])

launcher = os.path.join(WORK, LAUNCHER)
subprocess.run([CSC, "/nologo", "/target:winexe", "/optimize+", f"/win32icon:{ico_path}", f"/out:{launcher}",
                "/r:System.Windows.Forms.dll", "/r:System.Drawing.dll", os.path.join(HERE, "disc", "Launcher.cs")],
               check=True)

# autorun.inf — UTF-16 с BOM: так Windows читает русский текст кнопки
autorun = "\r\n".join([
    "[AutoRun]",
    f"open={LAUNCHER}",
    "icon=naomi.ico",
    "label=NaomiPhone Mirror",
    "action=Запустить NaomiPhone Mirror",
    "",
]).encode("utf-16")

# ISO 9660 уровня 3 + Joliet: имена в ISO 9660 — служебные, Windows читает Joliet
iso = pycdlib.PyCdlib()
iso.new(interchange_level=3, joliet=3, vol_ident="NAOMIPHONE", app_ident_str="NaomiPhone Mirror")
counter = [0]


def iso_name(prefix):
    counter[0] += 1
    return f"{prefix}{counter[0]:06d}"


def add_bytes(data, iso_path, joliet_path):
    iso.add_fp(io.BytesIO(data), len(data), iso_path=iso_path, joliet_path=joliet_path)


add_bytes(autorun, "/AUTORUN.INF;1", "/autorun.inf")
iso.add_file(ico_path, iso_path="/NAOMI.ICO;1", joliet_path="/naomi.ico")
iso.add_file(launcher, iso_path="/NAOMIPHO.EXE;1", joliet_path=f"/{LAUNCHER}")
# Папки окна — только в Joliet (его читает Windows): в ISO 9660 уровня 3 глубже 8 нельзя, а node_modules глубже;
# файлы окна в ISO 9660 лежат плоско в /APP под служебными именами. Уровень 4 (ISO 9660:1999) глубину снимает, но
# Windows с ним Joliet не читала — показывала служебные имена (NAOMIPHO.EXE)
iso.add_directory(iso_path="/APP", joliet_path="/app")
add_bytes(f"{version}\n".encode(), "/APP/VERSION.TXT;1", "/app/version.txt")
dirs = {APP: "/app"}
total = 0
for base, subdirs, files in os.walk(APP):
    subdirs.sort()
    jp = dirs[base]
    for d in subdirs:
        dirs[os.path.join(base, d)] = f"{jp}/{d}"
        iso.add_directory(joliet_path=f"{jp}/{d}")
    for f in sorted(files):
        p = os.path.join(base, f)
        iso.add_file(p, iso_path=f"/APP/{iso_name('F')}.;1", joliet_path=f"{jp}/{f}")
        total += os.path.getsize(p)
out = os.path.join(DIST, "NaomiPhone-Mirror.iso")
iso.write(out)
iso.close()
print(f"{out} — {os.path.getsize(out) / 1048576:.0f} МБ (окно {total / 1048576:.0f} МБ, версия {version})")
