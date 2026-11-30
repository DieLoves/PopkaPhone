#!/usr/bin/env python3
"""Диск с NaomiPhone Mirror для CD-привода телефона (спека C10; телефон отдаёт его по USB, port/xiaomi-spes/.../spes-usbnet).

ISO 9660 + Joliet (имена Windows) с portable .exe окна (mirror/build-win.js), значком и autorun.inf: Windows 7+ с носителей
сама не запускает, но для CD-привода показывает окно автозапуска с кнопкой «Запустить NaomiPhone Mirror» и рисует
диску значок и имя в «Проводнике».

  python mirror/make-disc.py            → mirror/dist/NaomiPhone-Mirror.iso
  (нужны pycdlib и Pillow: python -m pip install --user pycdlib pillow)
"""
import glob
import io
import os
import sys

import pycdlib
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
DIST = os.path.join(HERE, "dist")
# Имя на диске (Joliet) — без пробела: open= в autorun.inf — командная строка, и с «NaomiPhone Mirror.exe» Windows
# запускала «NaomiPhone» с аргументом «Mirror.exe» — «Нет приложения, сопоставленного с этим файлом», а в окне
# автозапуска пункта «Запустить» не было вовсе (пользователь, 30.11.2026). В ISO 9660 — 8.3
EXE = "NaomiPhoneMirror.exe"

exes = sorted(glob.glob(os.path.join(DIST, "NaomiPhone-Mirror-*-portable.exe")), key=os.path.getmtime)
if not exes:
    sys.exit("нет portable .exe: сначала node mirror/build-win.js")
exe = exes[-1]

ico = io.BytesIO()
Image.open(os.path.join(HERE, "icon.png")).convert("RGBA").save(
    ico, format="ICO", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])

# autorun.inf — UTF-16 с BOM: так Windows читает русский текст кнопки
autorun = "\r\n".join([
    "[AutoRun]",
    f"open={EXE}",
    "icon=naomi.ico",
    "label=NaomiPhone Mirror",
    "action=Запустить NaomiPhone Mirror",
    "",
]).encode("utf-16")

iso = pycdlib.PyCdlib()
iso.new(interchange_level=3, joliet=3, vol_ident="NAOMIPHONE", app_ident_str="NaomiPhone Mirror")


def add(data_or_path, iso_name, joliet_name):
    if isinstance(data_or_path, bytes):
        iso.add_fp(io.BytesIO(data_or_path), len(data_or_path), iso_path=f"/{iso_name};1", joliet_path=f"/{joliet_name}")
    else:
        iso.add_file(data_or_path, iso_path=f"/{iso_name};1", joliet_path=f"/{joliet_name}")


add(autorun, "AUTORUN.INF", "autorun.inf")
add(ico.getvalue(), "NAOMI.ICO", "naomi.ico")
add(exe, "NAOMIPHO.EXE", EXE)
out = os.path.join(DIST, "NaomiPhone-Mirror.iso")
iso.write(out)
iso.close()
print(f"{out} — {os.path.getsize(out) / 1048576:.0f} МБ ({os.path.basename(exe)})")
