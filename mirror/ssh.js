// SSH внутри окна (спека C1, план W3): библиотека ssh2 (JS) вместо ssh.exe — окно не зовёт внешних программ.
// tunnel() — то же, что раньше `ssh -W 127.0.0.1:порт phablet@телефон`, и того же вида, что процесс ssh: stdin
// (write, writable), stdout (data), stderr (data — текст отказа, как у ssh: «Permission denied», «administratively
// prohibited», «Host key verification failed»), событие exit (0 — путь закрыл телефон; 255 — не подключились или
// отказ; null — закрыли сами, kill). Ключ хоста проверяется по своему known_hosts (под именем alias, как HostKeyAlias
// у ssh; строки с хэшем имени — тоже). Ключ — файл OpenSSH (ssh-keygen или keygen() ниже), без пароля.
const crypto = require('crypto');
const fs = require('fs');
const { EventEmitter } = require('events');
const { Client, utils } = require('ssh2');

function hostMatches(field, name) {
  return field.split(',').some((h) => {
    if (h.startsWith('|1|')) {   // HashKnownHosts: |1|соль|HMAC-SHA1(соль, имя)
      const [, , salt, hash] = h.split('|');
      return crypto.createHmac('sha1', Buffer.from(salt, 'base64')).update(name).digest('base64') === hash;
    }
    return h === name || h === `[${name}]:22`;
  });
}

function knownHost(file, alias, key) {
  let text = '';
  try { text = fs.readFileSync(file, 'utf8'); } catch { return false; }
  return text.split(/\r?\n/).some((line) => {
    const parts = line.trim().split(/\s+/);
    if (parts.length < 3 || parts[0].startsWith('#') || parts[0].startsWith('@')) return false;
    return hostMatches(parts[0], alias) && Buffer.from(parts[2], 'base64').equals(key);
  });
}

// { host, port, key: путь к ключу, knownHosts, alias, keepaliveMs } → «процесс» пути
function tunnel({ host, port, key, knownHosts, alias, keepaliveMs = 2000 }) {
  const me = new EventEmitter();
  const say = (text) => me.stderr.emit('data', Buffer.from(text));
  let channel = null, pending = [], ended = false, opened = false;
  me.stdout = new EventEmitter();
  me.stderr = new EventEmitter();
  me.stdin = Object.assign(new EventEmitter(), {
    writable: true,
    write(buf) {
      if (!this.writable) return false;
      if (channel) return channel.write(buf);
      pending.push(buf);
      return true;
    },
    end() { if (channel) channel.end(); },
  });
  const c = new Client();
  const finish = (code) => {
    if (ended) return;
    ended = true;
    me.stdin.writable = false;
    c.end();
    setImmediate(() => me.emit('exit', code));
  };
  me.kill = () => {
    finish(null);
    c.destroy();
  };
  c.on('ready', () => c.forwardOut('127.0.0.1', 0, '127.0.0.1', port, (err, stream) => {
    if (err) {
      say(err.reason === 1 ? `channel 0: open failed: administratively prohibited: ${err.message}`
        : `channel 0: open failed: ${err.message}`);
      return finish(255);
    }
    if (ended) return stream.destroy();
    opened = true;
    channel = stream;
    for (const b of pending) stream.write(b);
    pending = [];
    stream.on('data', (d) => me.stdout.emit('data', d));
    // телефон закрыл порт (EOF) — и мы: sshd закрывает канал, только когда конец сказали обе стороны (ssh -W делал
    // это сам; без этого путь после ответа порта 8479 висел открытым)
    stream.on('end', () => stream.end());
    stream.on('close', () => finish(0));
    stream.on('error', () => {});
  }));
  c.on('error', (e) => {
    say(e.level === 'client-authentication' ? 'Permission denied (publickey).' : `ssh: ${e.message}`);
    finish(255);
  });
  c.on('close', () => finish(opened ? 0 : 255));
  let privateKey;
  try { privateKey = fs.readFileSync(key); } catch (e) {
    setImmediate(() => { say(`ssh: ключа нет — ${e.message}`); finish(255); });
    return me;
  }
  c.connect({
    host, port: 22, username: 'phablet', privateKey,
    readyTimeout: 4000, keepaliveInterval: keepaliveMs, keepaliveCountMax: 3,
    // AES-GCM — первым: его считает OpenSSL внутри Node (кадры видео — десятки Мбит/с в потоке страницы); chacha20 у
    // ssh2 в Electron нет («Unsupported algorithm»), а без cpu-features (не собирали) он стоял бы в списке первым
    algorithms: { cipher: ['aes128-gcm@openssh.com', 'aes256-gcm@openssh.com', 'aes128-ctr', 'aes256-ctr'] },
    hostVerifier: (hostKey) => {
      const ok = knownHost(knownHosts, alias, hostKey);
      if (!ok) say('Host key verification failed.');
      return ok;
    },
  });
  return me;
}

// новый ключ ed25519 в формате OpenSSH (как у ssh-keygen): закрытый — с правами только владельца
function keygen(file, comment) {
  const { private: priv, public: pub } = utils.generateKeyPairSync('ed25519', { comment });
  fs.writeFileSync(file, priv, { mode: 0o600 });
  fs.writeFileSync(file + '.pub', pub.trim() + '\n');
}

module.exports = { tunnel, keygen };
