#!/usr/bin/env python3
"""Заявка на разблокировку загрузчика Xiaomi точно в 00:00 по Пекину.

Режимы:
  sync   — только часы (NTP) и задержки, ничего не отправляет
  api    — POST apply/bl-auth веером вокруг полуночи (нужен токен)
  tap    — касания кнопки в приложении через ADB (/dev/input или input tap)
  locate — найти кнопку на экране телефона

Подробности — SPEC.md рядом.
"""
import argparse
import datetime as dt
import hashlib
import http.client
import json
import os
import re
import socket
import ssl
import statistics
import struct
import subprocess
import sys
import threading
import time

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
LOGS = os.path.join(HERE, "logs")
DEFAULT_TOKEN_FILE = os.path.join(REPO, "private", "mi_token.txt")

HOST = "sgp-api.buy.mi.com"
STATE_PATH = "/bbs/api/global/user/bl-switch/state"
APPLY_PATH = "/bbs/api/global/apply/bl-auth"
BJ = dt.timezone(dt.timedelta(hours=8))
NTP_SERVERS = ["time.google.com", "time.cloudflare.com", "ntp.aliyun.com",
               "time.windows.com", "pool.ntp.org"]
NTP_EPOCH = 2208988800

# Ночь 25→26.11: запрос «−150 мс» сервер отнёс ещё к старым суткам, «−110 мс» —
# уже к новым (квота кончилась). Граница ≈ −130 мс по нашей шкале, поэтому
# плотный веер сразу за ней. 17-й запрос подряд получил 100003/fail — похоже на
# лимит частоты, так что запросов не больше 13.
API_OFFSETS = "-140,-132,-126,-121,-117,-113,-109,-105,-100,-94,-85,-70,-40"
TAP_OFFSETS = "-40,40,150,300,500,800,1200"


def log(msg=""):
    print(msg, flush=True)


# ---------------------------------------------------------------- часы

class Clock:
    """Время = системные часы на старте + perf_counter + смещение от NTP."""

    def __init__(self):
        self.base_wall = time.time()
        self.base_perf = time.perf_counter()
        self.offset = 0.0

    def local(self, p=None):
        p = time.perf_counter() if p is None else p
        return self.base_wall + (p - self.base_perf)

    def now(self):
        return self.local() + self.offset

    def perf_at(self, true_ts):
        return self.base_perf + (true_ts - self.offset - self.base_wall)

    def wait_until(self, true_ts):
        target = self.perf_at(true_ts)
        while True:
            d = target - time.perf_counter()
            if d <= 0:
                return
            if d > 0.025:
                time.sleep(d - 0.02)
            else:
                time.sleep(0)


def sntp(clock, server, timeout=1.5):
    addr = socket.getaddrinfo(server, 123, socket.AF_INET, socket.SOCK_DGRAM)[0][4]
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.settimeout(timeout)
        t0 = clock.local()
        s.sendto(b"\x23" + b"\0" * 47, addr)
        data, _ = s.recvfrom(512)
        t3 = clock.local()
    if len(data) < 48 or data[1] == 0:
        raise OSError("плохой ответ")

    def ts(off):
        sec, frac = struct.unpack("!II", data[off:off + 8])
        return sec - NTP_EPOCH + frac / 2 ** 32

    t1, t2 = ts(32), ts(40)
    return ((t1 - t0) + (t2 - t3)) / 2, (t3 - t0) - (t2 - t1)


def sync_clock(clock, quiet=False, keep_on_fail=False):
    results = []
    for srv in NTP_SERVERS:
        best = None
        for _ in range(4):
            try:
                off, delay = sntp(clock, srv)
            except Exception:
                continue
            if best is None or delay < best[1]:
                best = (off, delay)
            time.sleep(0.05)
        if best:
            results.append((srv, *best))
            if not quiet:
                log(f"  NTP {srv:22s} смещение {best[0]*1000:+8.1f} мс  задержка {best[1]*1000:6.1f} мс")
        elif not quiet:
            log(f"  NTP {srv:22s} не ответил")
    if not results:
        if keep_on_fail:
            log("  ! NTP не ответил — оставляю прошлое смещение")
            return None
        raise SystemExit("Ни один NTP-сервер не ответил — проверь интернет.")
    # точность замера ≈ задержка/2, поэтому верим трём самым быстрым серверам
    best = sorted(results, key=lambda r: r[2])[:3]
    offs = sorted(r[1] for r in best)
    clock.offset = statistics.median(offs)
    spread = (offs[-1] - offs[0]) * 1000
    if not quiet:
        log(f"  => системные часы Windows {'спешат' if clock.offset < 0 else 'отстают'} на "
            f"{abs(clock.offset)*1000:.1f} мс; разброс 3 лучших серверов {spread:.1f} мс")
    return spread


RESYNC_BEFORE = (600, 120, 45)  # секунд до цели


def resync_until(clock, target, last_point):
    """Ждать до target-last_point, пересинхронизируя часы в точках RESYNC_BEFORE."""
    for pt in RESYNC_BEFORE:
        if pt < last_point or target - pt <= clock.now():
            continue
        wait_with_countdown(clock, target - pt, f"пересинхронизации (T−{pt} с)")
        old = clock.offset
        if sync_clock(clock, quiet=True, keep_on_fail=True) is not None:
            log(f"  NTP T−{pt} с: смещение {clock.offset*1000:+.1f} мс "
                f"(сдвиг {(clock.offset-old)*1000:+.1f} мс)")
    wait_with_countdown(clock, target - last_point, "старта")


def fmt_ts(ts):
    u = dt.datetime.fromtimestamp(ts, dt.timezone.utc)
    loc = u.astimezone()
    return f"{loc:%H:%M:%S}.{loc.microsecond//1000:03d} местное / {u.astimezone(BJ):%H:%M:%S} Пекин"


def resolve_target(args, clock):
    if args.in_seconds is not None:
        return clock.now() + args.in_seconds
    if args.target:
        t = dt.datetime.fromisoformat(args.target.replace("Z", "+00:00"))
        if t.tzinfo is None:
            t = t.replace(tzinfo=BJ)
        return t.timestamp()
    now_bj = dt.datetime.fromtimestamp(clock.now(), BJ)
    nxt = (now_bj + dt.timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
    return nxt.timestamp()


def wait_with_countdown(clock, until_ts, label):
    while True:
        left = until_ts - clock.now()
        if left <= 0:
            return
        if left > 120:
            log(f"  … до «{label}» {int(left//60)} мин {int(left%60)} с")
            time.sleep(min(60, left - 110))
        elif left > 15:
            log(f"  … до «{label}» {left:.0f} с")
            time.sleep(min(10, left - 10))
        else:
            time.sleep(max(0, left - 0.01))


def tcp_rtt(host=HOST, port=443, n=5):
    vals = []
    ip = socket.getaddrinfo(host, port, socket.AF_INET, socket.SOCK_STREAM)[0][4]
    for _ in range(n):
        t0 = time.perf_counter()
        try:
            with socket.create_connection(ip, timeout=3):
                vals.append(time.perf_counter() - t0)
        except OSError:
            pass
        time.sleep(0.05)
    if not vals:
        raise SystemExit(f"Не удалось подключиться к {host}:{port}")
    return min(vals), statistics.median(vals)


def parse_offsets(s):
    return [int(x) / 1000 for x in s.split(",") if x.strip()]


# ---------------------------------------------------------------- API

def load_token(args):
    tok = os.environ.get("MI_TOKEN")
    if not tok:
        path = args.token_file
        if not os.path.exists(path):
            raise SystemExit(f"Нет токена: положи new_bbs_serviceToken в {path} (или переменную MI_TOKEN).")
        tok = open(path, encoding="utf-8").read().strip()
    tok = tok.strip().strip('"')
    if tok.startswith("new_bbs_serviceToken="):
        tok = tok.split("=", 1)[1]
    if not tok:
        raise SystemExit("Токен пустой.")
    return tok


class Api:
    def __init__(self, token, device_id):
        self.headers = {
            "Cookie": f"new_bbs_serviceToken={token};versionCode=500411;versionName=5.4.11;deviceId={device_id};",
            "User-Agent": "okhttp/4.12.0",
            "Content-Type": "application/json; charset=utf-8",
            "Accept-Encoding": "identity",
            "Connection": "keep-alive",
        }
        self.ctx = ssl.create_default_context()
        self.conn = None

    def connect(self):
        self.conn = http.client.HTTPSConnection(HOST, 443, timeout=10, context=self.ctx)
        self.conn.connect()

    def call(self, method, path, body=None, retry=True):
        if self.conn is None:
            self.connect()
        data = json.dumps(body).encode() if body is not None else None
        t0 = time.perf_counter()
        try:
            self.conn.request(method, path, body=data, headers=self.headers)
            r = self.conn.getresponse()
            raw = r.read()
        except (http.client.HTTPException, OSError):
            if not retry:
                raise
            self.connect()
            return self.call(method, path, body, retry=False)
        el = time.perf_counter() - t0
        try:
            js = json.loads(raw)
        except Exception:
            js = {"_raw": raw[:300].decode("utf-8", "replace"), "_http": r.status}
        return js, el, t0


def describe_state(js):
    if js.get("code") == 100004:
        return "ТОКЕН ПРОТУХ (100004) — перелогинься на c.mi.com и возьми новый", False
    if js.get("code") != 0:
        return f"странный ответ: {js}", False
    d = js.get("data") or {}
    ip, bs, dl = d.get("is_pass"), d.get("button_state"), d.get("deadline_format", "")
    if ip == 1:
        return f"УЖЕ ОДОБРЕНО — разблокировка доступна до {dl}", False
    if ip == 4 and bs == 1:
        return "можно подавать заявку", True
    if ip == 4 and bs == 2:
        return f"кнопка заблокирована до {dl} (бан/ожидание)", False
    if ip == 4 and bs == 3:
        return "аккаунту меньше 30 дней", False
    return f"is_pass={ip} button_state={bs} deadline={dl}", True


def describe_apply(js):
    c = js.get("code")
    d = js.get("data") or {}
    ar, dl = d.get("apply_result"), d.get("deadline_format", "")
    if c == 0 and ar == 1:
        return "ОДОБРЕНО!"
    if c == 0 and ar == 3:
        return f"квота кончилась (след. попытка {dl})"
    if c == 0 and ar == 4:
        return f"заблокировано до {dl}"
    if c == 100003:
        return "100003/fail — отказ (похоже на лимит частоты), см. статус ниже"
    if c == 100004:
        return "токен протух"
    return f"code={c} {js.get('msg', '')} {d}"


def cmd_api(args):
    clock = Clock()
    log("Синхронизация часов…")
    sync_clock(clock)
    target = resolve_target(args, clock)
    log(f"Цель (приход запроса на сервер): {fmt_ts(target)}")

    token = load_token(args)
    device_id = hashlib.sha1(os.urandom(16)).hexdigest()
    probe = Api(token, device_id)
    js, el, _ = probe.call("GET", STATE_PATH)
    msg, ok = describe_state(js)
    log(f"Статус аккаунта: {msg}  (ответ за {el*1000:.0f} мс)")
    if not ok and not args.force:
        raise SystemExit("Останавливаюсь (добавь --force, если уверен).")

    offsets = parse_offsets(args.offsets)
    log(f"Запросов: {len(offsets)}, смещения прихода (мс): {args.offsets}"
        + ("   [РЕПЕТИЦИЯ: вместо POST будет GET статуса]" if args.dry_run else ""))

    resync_until(clock, target, 15)
    workers = [Api(token, device_id) for _ in offsets]
    rtts = []
    lock = threading.Lock()

    def warm(w):
        best = None
        for _ in range(2):
            try:
                _, e, _ = w.call("GET", STATE_PATH)
                best = e if best is None else min(best, e)
            except Exception:
                pass
        if best is not None:
            with lock:
                rtts.append(best)

    ths = [threading.Thread(target=warm, args=(w,)) for w in workers]
    [t.start() for t in ths]
    [t.join() for t in ths]
    if not rtts:
        raise SystemExit("Прогрев не удался — сервер недоступен?")
    rtt = statistics.median(rtts)
    # HTTP RTT включает обработку на сервере; до сервера летит только сеть —
    # её меряем чистым TCP-рукопожатием.
    net_min, net_med = tcp_rtt(n=7)
    one_way = net_med / 2 + args.extra_ms / 1000
    log(f"Прогрето {len(rtts)}/{len(workers)} соединений; HTTP-ответ ≈ {rtt*1000:.0f} мс, "
        f"сеть RTT {net_med*1000:.0f} мс (мин {net_min*1000:.0f}) → отправка за {one_way*1000:.0f} мс до прихода")

    results = [None] * len(offsets)

    def fire(i, w, off):
        send_at = target + off - one_way
        clock.wait_until(send_at)
        sent = clock.now()
        try:
            if args.dry_run:
                js, el, _ = w.call("GET", STATE_PATH, retry=False)
            else:
                js, el, _ = w.call("POST", APPLY_PATH, {"is_retry": True}, retry=False)
        except Exception as e:
            js, el = {"_error": repr(e)}, 0.0
        results[i] = (off, sent - send_at, el, js)

    ths = [threading.Thread(target=fire, args=(i, w, off)) for i, (w, off) in enumerate(zip(workers, offsets))]
    [t.start() for t in ths]
    [t.join() for t in ths]

    log("\n  приход   точность отправки   ответ за   результат")
    any_hit = False
    for off, err, el, js in results:
        if "_error" in js:
            res = "ошибка: " + js["_error"]
        elif args.dry_run:
            res = "(репетиция) " + describe_state(js)[0]
        else:
            res = describe_apply(js)
            d = js.get("data") or {}
            if js.get("code") == 0 and d.get("apply_result") == 1:
                any_hit = True
        srv = js.get("ts")
        srv_s = f"  [сервер {dt.datetime.fromtimestamp(srv, BJ):%H:%M:%S}]" if isinstance(srv, int) else ""
        log(f"  {off*1000:+6.0f} мс   {err*1000:+7.2f} мс        {el*1000:5.0f} мс   {res}{srv_s}")

    os.makedirs(LOGS, exist_ok=True)
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    with open(os.path.join(LOGS, f"api-{stamp}.json"), "w", encoding="utf-8") as f:
        json.dump([{"offset_ms": o * 1000, "send_err_ms": e * 1000, "elapsed_ms": l * 1000, "resp": j}
                   for o, e, l, j in results], f, ensure_ascii=False, indent=1)

    time.sleep(1.5)
    js, _, _ = probe.call("GET", STATE_PATH)
    log(f"\nСтатус после: {describe_state(js)[0]}")
    if any_hit:
        log("Похоже на одобрение — проверь «Для разработчиков → Статус Mi Unlock».")


# ---------------------------------------------------------------- ADB

def find_adb(path):
    cands = [path] if path else []
    cands += [os.path.join(os.environ.get("LOCALAPPDATA", ""), "Android", "Sdk", "platform-tools", "adb.exe"),
              r"D:\Programs\Android\Sdk\platform-tools\adb.exe", "adb"]
    for c in cands:
        if c and (c == "adb" or os.path.exists(c)):
            return c
    raise SystemExit("adb не найден (--adb путь)")


def adb_out(adb, *cmd, binary=False):
    r = subprocess.run([adb, *cmd], capture_output=True)
    return r.stdout if binary else r.stdout.decode("utf-8", "replace")


def ui_texts(adb):
    adb_out(adb, "shell", "uiautomator dump /sdcard/mi_ui.xml")
    xml = adb_out(adb, "shell", "cat /sdcard/mi_ui.xml")
    nodes = []
    for m in re.finditer(r"<node [^>]*>", xml):
        n = m.group(0)
        t = re.search(r' text="([^"]*)"', n)
        c = re.search(r' content-desc="([^"]*)"', n)
        b = re.search(r' bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
        txt = (t.group(1) if t else "") or (c.group(1) if c else "")
        if txt and b:
            nodes.append((txt, tuple(map(int, b.groups()))))
    return nodes


def locate(adb, text):
    for txt, (x1, y1, x2, y2) in ui_texts(adb):
        if text.lower() in txt.lower():
            return (x1 + x2) // 2, (y1 + y2) // 2, txt
    return None


def cmd_locate(args):
    adb = find_adb(args.adb)
    r = locate(adb, args.text)
    if r:
        log(f"Кнопка «{r[2]}» → x={r[0]} y={r[1]}")
    else:
        log("Кнопка не найдена. Текст на экране:")
        for txt, b in ui_texts(adb):
            log(f"  {b}  {txt[:70]}")


class Tapper:
    """Касание через `input tap` в постоянном adb shell.

    Прямая запись в /dev/input на HyperOS режет SELinux, поэтому нужен
    тумблер «Отладка по USB (настройки безопасности)».
    """

    def __init__(self, adb, x, y):
        self.adb = adb
        self.cmd = f"input tap {x} {y} &\n".encode()
        self.sh = subprocess.Popen([adb, "shell"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, bufsize=0)

    def _timed(self, cmd, tag):
        t0 = time.perf_counter()
        self.sh.stdin.write(f"{cmd}; echo {tag}=$?\n".encode())
        extra = []
        while True:
            line = self.sh.stdout.readline()
            if not line:
                raise SystemExit("adb shell закрылся")
            if f"{tag}=".encode() in line:
                rc = line.decode().strip().split("=", 1)[1]
                break
            extra.append(line.decode("utf-8", "replace").strip())
        return time.perf_counter() - t0, rc, extra

    def usb_rtt(self, n=10):
        return statistics.median(self._timed("true", f"p{i}")[0] for i in range(n))

    def calibrate(self, n=8):
        """Сколько `input` идёт до инъекции: меряем на пустой клавише KEYCODE_UNKNOWN."""
        vals = []
        for i in range(n):
            el, rc, extra = self._timed("input keyevent 0", f"k{i}")
            if rc != "0" or any("Exception" in e for e in extra):
                raise SystemExit("input не может нажимать — включи «Отладка по USB (настройки безопасности)».\n"
                                 + "\n".join(extra[:3]))
            if i:  # первый вызов холодный
                vals.append(el)
        return statistics.median(vals), min(vals), max(vals)

    def tap(self):
        self.sh.stdin.write(self.cmd)

    def close(self):
        try:
            self.sh.stdin.write(b"exit\n")
            self.sh.wait(3)
        except Exception:
            self.sh.kill()


def snapshot(adb, tag):
    os.makedirs(LOGS, exist_ok=True)
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    png = os.path.join(LOGS, f"{tag}-{stamp}.png")
    open(png, "wb").write(adb_out(adb, "exec-out", "screencap -p", binary=True))
    log(f"Снимок экрана: {png}")
    pat = re.compile(r"заяв|лимит|одобр|успеш|попробуйте|approved|quota|limit", re.I)
    for txt, _ in ui_texts(adb):
        if pat.search(txt):
            log(f"  на экране: {txt}")


def tap_preflight(adb, text):
    """None, если экран включён и открыта страница заявки; иначе — что не так."""
    power = adb_out(adb, "shell", "dumpsys power | grep -m1 mWakefulness=")
    if "Awake" not in power:
        return f"экран не включён ({power.strip()})"
    act = adb_out(adb, "shell", "dumpsys activity activities | grep -m1 topResumedActivity")
    if "BootloaderActivity" not in act:
        return f"открыта не страница заявки ({act.strip()[-80:]})"
    if not locate(adb, text):
        return "кнопка не найдена на экране"
    return None


def cmd_tap(args):
    adb = find_adb(args.adb)
    if args.xy:
        x, y = map(int, args.xy.split(","))
    else:
        r = locate(adb, args.text)
        if not r:
            raise SystemExit("Кнопка не найдена — открой страницу «Разблокировать загрузчик» или укажи --xy X,Y")
        x, y, txt = r
        log(f"Кнопка «{txt}» → ({x},{y})")
    tapper = Tapper(adb, x, y)

    if args.test:
        log("Тестовое касание сейчас…")
        tapper.tap()
        time.sleep(1.5)
        tapper.close()
        snapshot(adb, "test")
        return

    clock = Clock()
    log("Синхронизация часов…")
    sync_clock(clock)
    target = resolve_target(args, clock)
    log(f"Цель (приход запроса на сервер): {fmt_ts(target)}")
    offsets = parse_offsets(args.offsets)

    resync_until(clock, target, 40)
    ready = False
    while clock.now() < target - 8:
        problem = tap_preflight(adb, args.text)
        if not problem:
            ready = True
            break
        log(f"  ! {problem} — проверю ещё раз через 5 с")
        time.sleep(5)
    if not ready:
        log("Касания ОТМЕНЕНЫ: страница заявки не открыта или экран выключен.")
        tapper.close()
        return
    r = locate(adb, args.text)
    if r and (r[0], r[1]) != (x, y) and not args.xy:
        x, y = r[0], r[1]
        tapper.close()
        tapper = Tapper(adb, x, y)
        log(f"  кнопка переехала → ({x},{y})")
    net_min, net_med = tcp_rtt()
    usb = tapper.usb_rtt()
    inp, inp_min, inp_max = tapper.calibrate()
    tap_lag = usb / 2 + max(0.0, inp - usb)
    lead = tap_lag + args.app_ms / 1000 + net_med / 2
    log(f"Смещение часов {clock.offset*1000:+.1f} мс; USB туда-обратно {usb*1000:.1f} мс; "
        f"input {inp*1000:.0f} мс ({inp_min*1000:.0f}–{inp_max*1000:.0f}); "
        f"сеть RTT {net_med*1000:.0f} мс → команда за {lead*1000:.0f} мс до прихода"
        + ("   [РЕПЕТИЦИЯ: касаний не будет]" if args.dry_run else ""))

    errs = []
    for off in offsets:
        at = target + off - lead
        clock.wait_until(at)
        errs.append(clock.now() - at)
        if not args.dry_run:
            tapper.tap()
    log("Точность касаний (мс): " + ", ".join(f"{e*1000:+.1f}" for e in errs))
    time.sleep(2.5)
    tapper.close()
    snapshot(adb, "tap")


def cmd_sync(args):
    clock = Clock()
    sync_clock(clock)
    target = resolve_target(args, clock)
    net_min, net_med = tcp_rtt()
    log(f"RTT до {HOST}: мин {net_min*1000:.0f} мс, медиана {net_med*1000:.0f} мс")
    log(f"Ближайшая цель: {fmt_ts(target)}, осталось {(target - clock.now())/60:.1f} мин")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    def common(p):
        p.add_argument("--target", help="момент прихода, ISO (без зоны = Пекин); по умолчанию ближайшая полночь Пекина")
        p.add_argument("--in", dest="in_seconds", type=float, help="цель через N секунд (репетиция)")
        p.add_argument("--dry-run", action="store_true", help="ничего не подавать, только проверить тайминги")

    p = sub.add_parser("sync")
    common(p)
    p.set_defaults(fn=cmd_sync)

    p = sub.add_parser("api")
    common(p)
    p.add_argument("--token-file", default=DEFAULT_TOKEN_FILE)
    p.add_argument("--offsets", default=API_OFFSETS, help="смещения прихода, мс")
    p.add_argument("--extra-ms", type=float, default=0, help="доп. упреждение отправки, мс")
    p.add_argument("--force", action="store_true")
    p.set_defaults(fn=cmd_api)

    p = sub.add_parser("tap")
    common(p)
    p.add_argument("--adb")
    p.add_argument("--xy", help="координаты кнопки X,Y (иначе ищется по тексту)")
    p.add_argument("--text", default="Подать заявку")
    p.add_argument("--offsets", default=TAP_OFFSETS, help="смещения прихода, мс")
    p.add_argument("--app-ms", type=float, default=40, help="оценка обработки касания приложением, мс")
    p.add_argument("--test", action="store_true", help="одно касание прямо сейчас + снимок экрана")
    p.set_defaults(fn=cmd_tap)

    p = sub.add_parser("locate")
    p.add_argument("--adb")
    p.add_argument("--text", default="Подать заявку")
    p.set_defaults(fn=cmd_locate)

    args = ap.parse_args()
    args.fn(args)


if __name__ == "__main__":
    main()
