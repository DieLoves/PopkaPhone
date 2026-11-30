// Сопряжение окна с телефоном (спека B6; телефон — shell/app/mirror_pairing.h; docs/STREAM.md, «Сопряжение»).
// Свой ключ SSH окна — в папке данных приложения (ssh/id_ed25519, делает ssh-keygen системы), known_hosts — там же, из
// ответа телефона. Компьютера на телефоне нет — запрос по кабелю (10.77.0.1:8479): окно шлёт имя и свой ключ, телефон
// — свой ключ хоста; код сверки (6 цифр из SHA-256 ключа окна и ключа хоста) — на обоих экранах; на телефоне решают:
// «только сейчас» (доступ, пока окно открыто: окно продлевает его — Lease — и «забывает», когда его закрыли), «всегда»
// (помним здесь, в ssh/paired.json), «нет».
// Ключ разработчика из private/ssh (как у tools/naomi) — как раньше, без сопряжения; NAOMI_MIRROR_PAIR=1 — не брать его.
const crypto = require('crypto');
const fs = require('fs');
const net = require('net');
const os = require('os');
const path = require('path');
const { execFileSync, spawn } = require('child_process');

const PAIR_PORT = 8479;
// ssh и ssh-keygen: на Windows — системные (OpenSSH Windows), а не из Git, если он раньше в PATH: ключ, сделанный одним,
// другой считает открытым всем (права файла они понимают по-разному) и не берёт
function sshBin(name) {
  if (process.platform !== 'win32') return name;
  const sys = path.join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'OpenSSH', name + '.exe');
  return fs.existsSync(sys) ? sys : name;
}
const ALIAS = 'naomiphone-paired';   // имя ключа хоста телефона в своём known_hosts

function blobOf(line) {   // "ssh-ed25519 BASE64 …" → двоичный ключ
  const parts = String(line).trim().split(/\s+/);
  return parts[0] === 'ssh-ed25519' && parts[1] ? Buffer.from(parts[1], 'base64') : null;
}

// код сверки: как у телефона — первые 4 байта SHA-256 (ключ окна ‖ ключ хоста) по модулю миллиона, «123 456»
function codeOf(clientBlob, hostBlob) {
  const h = crypto.createHash('sha256').update(Buffer.concat([clientBlob, hostBlob])).digest();
  const v = h.readUInt32BE(0) % 1000000;
  return `${String(Math.floor(v / 1000)).padStart(3, '0')} ${String(v % 1000).padStart(3, '0')}`;
}

function createPairing({ userData, dev }) {
  const dir = path.join(userData, 'ssh');
  const key = path.join(dir, 'id_ed25519');
  const knownHosts = path.join(dir, 'known_hosts');
  const stateFile = path.join(dir, 'paired.json');
  const useDev = !process.env.NAOMI_MIRROR_PAIR && dev && fs.existsSync(dev.key);
  // «только сейчас» — на этот запуск окна: sessionStorage живёт и после «Переподключить» (перезагрузки страницы),
  // но не после перезапуска программы
  const once = () => sessionStorage.getItem('naomiPairOnce') === '1';
  let refused = '';      // телефон сказал «нет» (или не ответил) — не спрашивать снова до «Переподключить»

  function ensureKey() {
    if (fs.existsSync(key) && fs.existsSync(key + '.pub')) return;
    fs.mkdirSync(dir, { recursive: true });
    execFileSync(sshBin('ssh-keygen'), ['-q', '-t', 'ed25519', '-N', '', '-C', `naomi-mirror ${os.hostname()}`, '-f', key]);
  }
  const publicKey = () => fs.readFileSync(key + '.pub', 'utf8').trim().split(/\s+/).slice(0, 2).join(' ');
  const always = () => { try { return JSON.parse(fs.readFileSync(stateFile, 'utf8')).access === 'always'; } catch { return false; } };

  return {
    dev: useDev,
    // чем входить по SSH: { key, knownHosts, alias } — или null, если компьютер ещё не пущен (нужно сопряжение)
    auth() {
      if (useDev) return dev;
      return once() || always() ? { key, knownHosts, alias: ALIAS } : null;
    },
    get once() { return once(); },
    get refused() { return refused; },
    fingerprint() {
      const blob = blobOf(publicKey());
      return 'SHA256:' + crypto.createHash('sha256').update(blob).digest('base64').replace(/=+$/, '');
    },
    // телефон не пускает по ключу (забыли на телефоне, временный истёк) — спросить снова
    lost() {
      if (useDev) return;
      sessionStorage.removeItem('naomiPairOnce');
      try { fs.unlinkSync(stateFile); } catch {}
    },
    retry() { refused = ''; },
    // ключ, которым входим, — строкой, как в запросе сопряжения (у ключа разработчика — его .pub; нет — пусто)
    keyLine() {
      try {
        return (useDev ? fs.readFileSync(dev.key + '.pub', 'utf8') : fs.readFileSync(key + '.pub', 'utf8'))
          .trim().split(/\s+/).slice(0, 2).join(' ');
      } catch { return ''; }
    },
    // ssh -W к порту телефона (127.0.0.1:port) тем же ключом, что и трансляция: процесс ssh, stdin/stdout — сам порт
    tunnel(host, port) {
      const auth = this.auth();
      if (!auth) return null;
      return spawn(sshBin('ssh'), [
        '-i', auth.key, '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=4',
        '-o', `UserKnownHostsFile="${auth.knownHosts.replace(/\\/g, '/')}"`, '-o', `HostKeyAlias=${auth.alias}`,
        '-W', `127.0.0.1:${port}`, `phablet@${host}`,
      ], { windowsHide: true });
    },
    // Блокировка окна (спека C9): строка JSON порту 8479 через ssh -W (запертый ключ телефон пускает только туда) и
    // ответ одной строкой. Итог — объект ответа, или { fail: 'prohibited' } (ключ не заперт: к 8479 не пускают),
    // { fail: 'nolink' } (нет связи, нечем войти), { fail: 'sent' } (ответа не ждали: lease)
    ask(host, msg, waitMs = 8000) {
      return new Promise((done) => {
        const s = this.tunnel(host, PAIR_PORT);
        if (!s) return done({ fail: 'nolink' });
        let buf = '', err = '', result = null;
        const finish = (r) => { if (!result) { result = r; clearTimeout(timer); s.kill(); done(r); } };
        const timer = setTimeout(() => finish({ fail: 'nolink' }), waitMs);
        s.stdin.on('error', () => {});
        s.stdin.write(JSON.stringify(msg) + '\n');
        if (msg.lease !== undefined) setTimeout(() => finish({ fail: 'sent' }), 3000);
        s.stderr.on('data', (d) => { err += d.toString(); });
        s.stdout.on('data', (d) => {
          buf += d.toString('utf8');
          const i = buf.indexOf('\n');
          if (i < 0) return;
          try { finish(JSON.parse(buf.slice(0, i))); } catch { finish({ fail: 'nolink' }); }
        });
        s.on('exit', () => finish({ fail: /administratively prohibited/.test(err) ? 'prohibited' : msg.lease !== undefined ? 'sent' : 'nolink' }));
      });
    },
    // запрос по кабелю; onCode(код) — показать его, пока на телефоне решают. Итог: once, always, denied, timeout, busy,
    // nolink (телефон не ответил на порт сопряжения)
    pair(host, onCode) {
      ensureKey();
      const mine = publicKey();
      return new Promise((done) => {
        const s = net.connect({ host, port: PAIR_PORT });
        let buf = '', result = '';
        const finish = (r) => { if (!result) { result = r; s.destroy(); done(r); } };
        s.setTimeout(4000);   // до ответа телефона; потом ждём решения на телефоне (2 мин у него)
        s.on('connect', () => s.write(JSON.stringify({ pair: 1, name: os.hostname(), key: mine }) + '\n'));
        s.on('timeout', () => finish('nolink'));
        s.on('error', () => finish('nolink'));
        s.on('close', () => finish('nolink'));
        s.on('data', (d) => {
          buf += d.toString('utf8');
          let i;
          while ((i = buf.indexOf('\n')) >= 0) {
            const line = buf.slice(0, i);
            buf = buf.slice(i + 1);
            let m = {};
            try { m = JSON.parse(line); } catch {}
            if (m.host) {
              const hostBlob = blobOf(m.host);
              if (!hostBlob) return finish('nolink');
              fs.mkdirSync(dir, { recursive: true });
              fs.writeFileSync(knownHosts, `${ALIAS} ${m.host}\n`);
              s.setTimeout(150000);
              onCode(codeOf(blobOf(mine), hostBlob));
            } else if (m.access) {
              if (m.access === 'once') sessionStorage.setItem('naomiPairOnce', '1');
              if (m.access === 'always') fs.writeFileSync(stateFile, JSON.stringify({ access: 'always', at: new Date().toISOString() }));
              if (m.access === 'denied' || m.access === 'timeout') refused = m.access;
              finish(m.access);
            }
          }
        });
      });
    },
  };
}

module.exports = { createPairing, sshBin };
