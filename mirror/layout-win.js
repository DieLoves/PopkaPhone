// Раскладка Windows для окна (спека C5; docs/STREAM.md, «Буфер обмена и раскладка окна Windows»). EN / RU на панели
// стола — правда о раскладке Windows: Chromium её не знает (navigator.keyboard.getLayoutMap на Windows отвечал «q» и
// при русской), а модуля для user32 в окне нет. Поэтому — PowerShell, что есть в каждой Windows, своим процессом на
// всё время окна: раз в 0,2 с GetKeyboardLayout потока окна (раскладка — у потока, переключают её Win+Пробел,
// Alt+Shift или Ctrl+Shift — как настроено в Windows), смена — строкой RU / EN на выход; строка ru / en на вход —
// сменить раскладку окна (WM_INPUTLANGCHANGEREQUEST — так делает и переключатель языка; щелчок по EN / RU на столе).
// «RU» — любая кириллица (русская, украинская, белорусская, казахская…), остальное — «EN».
const { spawn } = require('child_process');

const SCRIPT = (hwnd) => `
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class NaomiLayout {
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, IntPtr pid);
  [DllImport("user32.dll")] public static extern IntPtr GetKeyboardLayout(uint thread);
  [DllImport("user32.dll")] public static extern int GetKeyboardLayoutList(int n, IntPtr[] list);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
}
'@
$hwnd = [IntPtr]::new(${hwnd})
$cyr = @(0x19, 0x22, 0x23, 0x3F, 0x02, 0x1A, 0x2F, 0x40, 0x44, 0x50, 0x6D, 0x85)
function IsRu([IntPtr]$hkl) { $cyr -contains ([int]($hkl.ToInt64() -band 0x3FF)) }
function Want([bool]$ru) {
  $n = [NaomiLayout]::GetKeyboardLayoutList(0, $null)
  $list = New-Object IntPtr[] $n
  [void][NaomiLayout]::GetKeyboardLayoutList($n, $list)
  $pick = $list | Where-Object { (IsRu $_) -eq $ru } | Select-Object -First 1
  if ($pick) { [void][NaomiLayout]::PostMessage($hwnd, 0x0050, [IntPtr]::Zero, $pick) }
}
# вход — сырым потоком: Console.In.ReadLineAsync в Windows PowerShell 5.1 на деле ждёт строку (окно висло бы)
$in = [Console]::OpenStandardInput()
$bytes = New-Object byte[] 64
$read = $in.ReadAsync($bytes, 0, $bytes.Length)
$text = ''
$last = ''
while ($true) {
  if ($read.IsCompleted) {
    $n = $read.Result
    if ($n -le 0) { break }   # окно закрылось
    $text += [Text.Encoding]::ASCII.GetString($bytes, 0, $n)
    while (($i = $text.IndexOf([char]10)) -ge 0) {
      $cmd = $text.Substring(0, $i).Trim()
      $text = $text.Substring($i + 1)
      if ($cmd -eq 'ru') { Want $true } elseif ($cmd -eq 'en') { Want $false }
    }
    $read = $in.ReadAsync($bytes, 0, $bytes.Length)
  }
  $tid = [NaomiLayout]::GetWindowThreadProcessId($hwnd, [IntPtr]::Zero)
  $now = if (IsRu ([NaomiLayout]::GetKeyboardLayout($tid))) { 'RU' } else { 'EN' }
  if ($now -ne $last) { $last = $now; [Console]::Out.WriteLine($now); [Console]::Out.Flush() }
  Start-Sleep -Milliseconds 200
}
`;

// win — BrowserWindow; onLayout(ru) — раскладка сменилась (и сразу — нынешняя). Итог: set(ru) — сменить; null — не Windows
function watchLayout(win, onLayout) {
  if (process.platform !== 'win32') return null;
  const handle = win.getNativeWindowHandle();
  const hwnd = handle.length >= 8 ? handle.readBigUInt64LE(0) : BigInt(handle.readUInt32LE(0));
  const ps = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
    '-EncodedCommand', Buffer.from(SCRIPT(hwnd.toString()), 'utf16le').toString('base64')],
  { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
  let buf = '';
  ps.stdout.on('data', (d) => {
    buf += d.toString();
    let i;
    while ((i = buf.indexOf('\n')) >= 0) {
      const s = buf.slice(0, i).trim();
      buf = buf.slice(i + 1);
      if (s === 'RU' || s === 'EN') onLayout(s === 'RU');
    }
  });
  ps.stderr.on('data', (d) => {   // «#< CLIXML» и записи хода PowerShell — не ошибки
    const s = d.toString().trim();
    if (s && !s.startsWith('#< CLIXML') && !/<Objs /.test(s)) console.warn('раскладка Windows:', s);
  });
  ps.on('error', (e) => console.warn('раскладка Windows: PowerShell не запустился —', e.message));
  ps.stdin.on('error', () => {});
  win.on('closed', () => ps.kill());
  return { set: (ru) => ps.stdin.write(ru ? 'ru\n' : 'en\n') };
}

module.exports = { watchLayout };
