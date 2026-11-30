// NaomiPhoneMirror.exe на диске телефона (спека C10; mirror/make-disc.py): запускатель окна NaomiPhone Mirror.
// Окно (распакованный Electron, app\ рядом на диске, ~370 МБ) копируется в папку пользователя
// (%LOCALAPPDATA%\NaomiPhone Mirror\app-<версия>) один раз — с полосой «копирую с телефона», ~15 с по кабелю, — и
// запускается оттуда: второй запуск — сразу, а окно не зависит от диска (кабель вынули — окно живо, путь — Wi-Fi).
// Прежние копии других версий удаляются. Без установки и прав администратора. Собирается компилятором C# самой
// Windows (.NET Framework 4: csc.exe), C# 5.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("NaomiPhone Mirror")]
[assembly: AssemblyProduct("NaomiPhone Mirror")]

static class Launcher
{
    const string AppExe = "NaomiPhone Mirror.exe";

    [STAThread]
    static int Main()
    {
        string src = Path.Combine(Path.GetDirectoryName(Application.ExecutablePath), "app");
        try {
            string ver = File.ReadAllText(Path.Combine(src, "version.txt")).Trim();
            string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                                       "NaomiPhone Mirror");
            string dst = Path.Combine(root, "app-" + ver);
            if (!File.Exists(Path.Combine(dst, ".complete"))) {
                Application.EnableVisualStyles();
                var form = new CopyForm(src, dst);
                Application.Run(form);
                if (form.Error != null)
                    throw form.Error;
                if (!form.Done)
                    return 1;   // закрыли, не дождавшись
            }
            var psi = new ProcessStartInfo(Path.Combine(dst, AppExe));
            psi.UseShellExecute = false;
            psi.WorkingDirectory = dst;
            Process.Start(psi);
            Cleanup(root, dst);
            return 0;
        } catch (Exception e) {
            MessageBox.Show("Не запустить NaomiPhone Mirror:\n" + e.Message, "NaomiPhone Mirror",
                            MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    // прежние версии — прочь (запущенную Windows удалить не даст — останется до следующего раза)
    static void Cleanup(string root, string keep)
    {
        foreach (string d in Directory.GetDirectories(root, "app-*")) {
            if (string.Equals(d, keep, StringComparison.OrdinalIgnoreCase))
                continue;
            try { Directory.Delete(d, true); } catch { }
        }
    }
}

class CopyForm : Form
{
    readonly string src, dst;
    readonly ProgressBar bar = new ProgressBar();
    readonly Label text = new Label();
    public Exception Error;
    public bool Done;

    public CopyForm(string src, string dst)
    {
        this.src = src;
        this.dst = dst;
        Text = "NaomiPhone Mirror";
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(420, 96);
        text.SetBounds(16, 14, 388, 36);
        text.Text = "Первый запуск: копирую окно с телефона…";
        bar.SetBounds(16, 56, 388, 20);
        Controls.Add(text);
        Controls.Add(bar);
        Shown += (s, e) => new Thread(Copy) { IsBackground = true }.Start();
    }

    void Copy()
    {
        try {
            string part = dst + ".part";
            if (Directory.Exists(part))
                Directory.Delete(part, true);
            if (Directory.Exists(dst))
                Directory.Delete(dst, true);
            var files = new List<string>(Directory.GetFiles(src, "*", SearchOption.AllDirectories));
            long total = 0, done = 0;
            foreach (string f in files)
                total += new FileInfo(f).Length;
            var buf = new byte[1 << 20];
            int lastPct = -1;
            foreach (string f in files) {
                string to = Path.Combine(part, f.Substring(src.Length).TrimStart('\\'));
                Directory.CreateDirectory(Path.GetDirectoryName(to));
                using (var i = File.OpenRead(f))
                using (var o = File.Create(to)) {
                    int n;
                    while ((n = i.Read(buf, 0, buf.Length)) > 0) {
                        o.Write(buf, 0, n);
                        done += n;
                        int pct = total > 0 ? (int)(done * 100 / total) : 100;
                        if (pct != lastPct) {
                            lastPct = pct;
                            long mb = done >> 20, all = total >> 20;
                            BeginInvoke((Action)(() => {
                                bar.Value = pct;
                                text.Text = string.Format("Первый запуск: копирую окно с телефона — {0} из {1} МБ.\n" +
                                                          "Дальше оно запускается сразу.", mb, all);
                            }));
                        }
                    }
                }
            }
            File.WriteAllText(Path.Combine(part, ".complete"), "");
            Directory.Move(part, dst);
            Done = true;
        } catch (Exception e) {
            Error = e;
        }
        BeginInvoke((Action)Close);
    }
}
