"""Download exact noble arm64 .debs (versions as installed on the phone) into a directory.
usage: python3 -I fetchdebs.py OUTDIR pkg=version ..."""
import lzma
import os
import sys
import urllib.request

BASE = "http://ports.ubuntu.com/ubuntu-ports/"
SUITES = ["noble-updates", "noble-security", "noble"]
COMPS = ["main", "universe"]

out = sys.argv[1]
want = dict(a.split("=", 1) for a in sys.argv[2:])
os.makedirs(out, exist_ok=True)
found = {}
for suite in SUITES:
    for comp in COMPS:
        if len(found) == len(want):
            break
        url = f"{BASE}dists/{suite}/{comp}/binary-arm64/Packages.xz"
        data = lzma.decompress(urllib.request.urlopen(url, timeout=120).read()).decode("utf-8", "replace")
        for stanza in data.split("\n\n"):
            f = {}
            for line in stanza.splitlines():
                if ": " in line and not line.startswith(" "):
                    k, v = line.split(": ", 1)
                    f[k] = v
            p = f.get("Package")
            if p in want and p not in found and want[p] in ("*", f.get("Version")):
                found[p] = f["Filename"]
for p, fn in found.items():
    dst = os.path.join(out, os.path.basename(fn))
    if not os.path.exists(dst):
        urllib.request.urlretrieve(BASE + fn, dst)
    print("ok", p, os.path.basename(fn), os.path.getsize(dst))
for p in want:
    if p not in found:
        print("MISSING", p, want[p])
