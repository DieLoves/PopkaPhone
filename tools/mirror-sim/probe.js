#!/usr/bin/env node
// Проверка симулятора без окна: подключиться как зритель, попросить стол, принять Hello, кадры и звук, послать ввод.
//   node tools/mirror-sim/probe.js [host:port] [секунд] [h264|hevc]
// Печатает, что пришло; код выхода 0 — Hello, опорный кадр и Pong были, кадры шли.
'use strict';
const net = require('net');
const crypto = require('crypto');

const [host, port] = (process.argv[2] || '127.0.0.1:8478').split(':');
const seconds = Number(process.argv[3] || 3);
const codec = process.argv[4] || 'h264';
const T = { HELLO: 1, VIDEO: 2, PONG: 3, ROUTE: 4, AUDIO: 8, PING: 10, KEY: 13, POINTER: 18, JOIN: 19, INPUT: 21,
  DESKSIZE: 22, WANT: 23, MODE: 17, SCREENS: 38 };

const sock = net.connect(Number(port), host);
const msg = (type, body = Buffer.alloc(0)) => {
  const h = Buffer.alloc(5);
  h.writeUInt32LE(1 + body.length, 0);
  h[4] = type;
  sock.write(Buffer.concat([h, body]));
};
let seq = 0;
const input = (type, body) => {
  const b = Buffer.alloc(5 + body.length);
  b.writeUInt32LE(++seq, 0);
  b[4] = type;
  body.copy(b, 5);
  msg(T.INPUT, b);
};
const got = { hello: null, frames: 0, keys: 0, bytes: 0, pong: 0, audio: 0, route: -1 };
let buf = Buffer.alloc(0);
sock.on('connect', () => {
  const join = Buffer.alloc(9);
  crypto.randomBytes(8).copy(join);
  join[8] = 1;
  msg(T.JOIN, join);
  msg(T.SCREENS, Buffer.from(JSON.stringify({ viewer: 'probe', screens: [{ id: 'probe', kind: 'window', w: 1280, h: 720 }] })));
  input(T.WANT, Buffer.from(JSON.stringify({ codec, fps: 60, audio: true })));
  const d = Buffer.alloc(2); d.writeUInt16LE(720); input(T.DESKSIZE, d);
  input(T.MODE, Buffer.from([1]));
  const ping = Buffer.alloc(8); ping.writeBigUInt64LE(1234n); msg(T.PING, ping);
  setTimeout(() => {
    const p = Buffer.alloc(9); p[0] = 1; p.writeFloatLE(0.25, 1); p.writeFloatLE(0.75, 5); input(T.POINTER, p);
    const text = Buffer.from('ж', 'utf8'); const k = Buffer.alloc(9 + text.length); k[0] = 1; text.copy(k, 9); input(T.KEY, k);
  }, 500);
});
sock.on('data', (d) => {
  buf = Buffer.concat([buf, d]);
  while (buf.length >= 5) {
    const len = buf.readUInt32LE(0);
    if (buf.length < 4 + len) break;
    const type = buf[4], body = buf.subarray(5, 4 + len);
    if (type === T.HELLO) got.hello = JSON.parse(body.toString());
    else if (type === T.VIDEO) { got.frames++; got.bytes += body.length - 17; if (body[16] & 1) got.keys++; }
    else if (type === T.PONG) got.pong = Number(body.readBigUInt64LE(0));
    else if (type === T.AUDIO) got.audio++;
    else if (type === T.ROUTE) got.route = body[0];
    buf = buf.subarray(4 + len);
  }
});
sock.on('error', (e) => { console.error('ошибка:', e.message); process.exit(2); });
setTimeout(() => {
  console.log(JSON.stringify(got));
  sock.destroy();
  process.exit(got.hello && got.keys && got.frames > seconds * 20 && got.pong === 1234 ? 0 : 1);
}, seconds * 1000);
