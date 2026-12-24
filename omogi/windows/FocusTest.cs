// 자체 점검: 집중 모드. Run 은 점검용 창으로 오모기의 출동과 Ctrl+W 를, RunBrowsers 는 이 PC 에 깔린 진짜 브라우저로 탭이 닫히는지를 본다.
// 네트워크는 쓰지 않는다. 브라우저에는 제목만 "점검 - YouTube" 인 파일을 새 프로필로 열어 준다.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;
using Microsoft.Win32;

namespace Omogi
{
    static class FocusTest
    {
        const string Blocked = "오모기 점검 - YouTube - Google Chrome", Other = "다른 탭 - Google Chrome";

        // 받은 Ctrl+W 를 세는 가짜 브라우저 창
        sealed class Probe : Form
        {
            public int Shut, OtherKeys;
            public string PetMode = "";
            public PointF PetFeet;
            readonly Pet pet;

            public Probe(Pet pet)
            {
                this.pet = pet;
                KeyPreview = true;
                Text = Other;
                StartPosition = FormStartPosition.Manual;
                Bounds = new Rectangle(200, 200, 600, 300);
            }

            protected override void OnKeyDown(KeyEventArgs e)
            {
                base.OnKeyDown(e);
                if (e.KeyCode != Keys.W) return;
                if (e.KeyData != (Keys.Control | Keys.W)) { OtherKeys++; return; }
                Shut++;
                PetMode = pet.ModeName;
                PetFeet = pet.Feet;
                Text = Other;                    // 탭이 닫히면 제목이 바뀐다
            }
        }

        static bool Until(Func<bool> done, int ms)
        {
            var sw = Stopwatch.StartNew();
            while (sw.ElapsedMilliseconds < ms)
            {
                if (done()) return true;
                TestKeys.Pump(30);
            }
            return done();
        }

        public static void Run(TrayApp app, Action<string, bool> check, Action<string> note)
        {
            FocusRulesTest.Run(check);
            Pet pet = app.Pet;
            Func<bool> home = () => pet.ModeName == "Sit" || pet.ModeName == "Hop";
            Func<bool> flying = () => pet.ModeName == "Chase" || pet.ModeName == "Peck";
            Toggle toggle = app.Toggles.FirstOrDefault(t => t.Title == "집중 모드");
            check("집중 모드: 설정에 있고 처음에는 꺼져 있음", toggle != null && !toggle.Get() && !Settings.FocusOn);

            // 출동 중에 오모기를 끄면 하던 일을 하지 않고 끝낸다.
            Until(home, 6000);
            int acted = 0, done = 0;
            pet.Chase(new PointF(400, 300), () => acted++, () => done++);
            TestKeys.Pump(200);
            pet.SetEnabled(false);
            check("출동 중에 오모기를 끄면 닫지 않고 끝남 (" + acted + ", " + done + ")", acted == 0 && done == 1);
            pet.SetEnabled(true);

            using (var probe = new Probe(pet))
            {
                FocusGuard.TestSelf = true;
                try
                {
                    probe.Show();
                    Native.SetForegroundWindow(probe.Handle);
                    probe.Activate();
                    TestKeys.Pump(300);
                    check("점검용 창이 맨 앞에 있음", Native.GetForegroundWindow() == probe.Handle);

                    probe.Text = Blocked;
                    check("꺼져 있으면 아무 일도 하지 않음", !Until(() => flying() || probe.Shut > 0, 3000));

                    if (toggle != null) toggle.Flip();
                    bool went = Until(flying, 4000);
                    bool shut = Until(() => probe.Shut > 0, 4000);
                    note("집중 모드: " + pet.DebugState + ", 닫힌 때 " + probe.PetMode + " 발 " + probe.PetFeet + ", 창 " + probe.Bounds);
                    check("켜면 오모기가 날아감", went);
                    check("콕콕 쫀 뒤 Ctrl+W 를 보냄 (" + probe.PetMode + ")", shut && probe.PetMode == "Peck");
                    var near = new Rectangle(probe.Left - 60, probe.Top - 20, probe.Width / 2 + 60, 140);
                    check("창 위쪽 탭 자리에서 쪼음", near.Contains(Point.Round(probe.PetFeet)));
                    check("일을 마치면 바닥으로 돌아옴", Until(home, 5000)
                        && Math.Abs(pet.Feet.Y - Screen.PrimaryScreen.WorkingArea.Bottom) <= 4);
                    check("한 번만 닫음 (" + probe.Shut + ")", probe.Shut == 1 && probe.OtherKeys == 0);

                    // 날아가는 사이에 다른 페이지로 옮겼으면 그 탭은 닫지 않는다.
                    probe.Text = Blocked;
                    went = Until(flying, 7000);
                    probe.Text = Other;
                    Until(home, 6000);
                    check("날아가는 사이에 다른 페이지로 옮겼으면 닫지 않음", went && home() && probe.Shut == 1);

                    // Shift 가 눌린 채로 Ctrl+W 를 보내면 창이 통째로 닫힌다. 그때는 보내지 않고, 손을 떼면 다시 간다.
                    TestKeys.Hold(0x10, true);
                    try
                    {
                        probe.Text = Blocked;
                        went = Until(flying, 7000);
                        Until(home, 6000);
                        check("Shift 를 누르고 있으면 키를 보내지 않음", went && probe.Shut == 1 && probe.OtherKeys == 0);
                    }
                    finally { TestKeys.Hold(0x10, false); }
                    check("손을 떼면 다시 가서 닫음", Until(() => probe.Shut == 2, 9000) && probe.OtherKeys == 0);
                    Until(home, 5000);

                    // 오모기를 숨겨 두었으면 날아가지 않고 바로 닫는다.
                    pet.SetEnabled(false);
                    probe.Text = Blocked;
                    check("오모기를 숨겨 두어도 닫음", Until(() => probe.Shut == 3, 7000));
                    pet.SetEnabled(true);

                    if (toggle != null) toggle.Flip();
                    probe.Text = Blocked;
                    check("다시 끄면 닫지 않음", !Settings.FocusOn && !Until(() => flying() || probe.Shut > 3, 5500));
                }
                finally
                {
                    FocusGuard.TestSelf = false;
                    Settings.FocusOn = false;
                    probe.Close();
                }
            }
        }

        // ── 진짜 브라우저 ──
        delegate bool EnumProc(IntPtr hwnd, IntPtr p);
        [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr p);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder s, int max);
        [DllImport("user32.dll")] static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);

        static string Title(IntPtr hwnd)
        {
            var s = new StringBuilder(512);
            GetWindowText(hwnd, s, s.Capacity);
            return s.ToString();
        }

        static IntPtr Find(string part)
        {
            IntPtr found = IntPtr.Zero;
            EnumWindows((h, p) =>
            {
                if (IsWindowVisible(h) && Title(h).Contains(part)) { found = h; return false; }
                return true;
            }, IntPtr.Zero);
            return found;
        }

        static string ExePath(string exe)
        {
            foreach (RegistryKey root in new[] { Registry.LocalMachine, Registry.CurrentUser })
                using (RegistryKey k = root.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\" + exe))
                {
                    string path = k == null ? null : (k.GetValue(null) as string ?? "").Trim('"');
                    if (!string.IsNullOrEmpty(path) && File.Exists(path)) return path;
                }
            return null;
        }

        public static int RunBrowsers(string dir)
        {
            SelfTest.Running = true;
            dir = Path.GetFullPath(dir);
            Directory.CreateDirectory(dir);
            Config.Dir = Path.Combine(dir, "data");
            var report = new StringBuilder();
            bool ok = true;
            int tried = 0;
            Action<string, bool> check = (name, pass) => { report.AppendLine((pass ? "PASS " : "FAIL ") + name); ok &= pass; };
            Action<string> note = text => report.AppendLine("     " + text);
            try
            {
                Ui.Init();
                Settings.PetOn = true;
                Settings.HabitsOn = false;
                Config.NestMinutes = 1e7;
                Native.ForceMotion = true;
                var pet = new Pet { Calm = true };
                pet.Start();
                var guard = new FocusGuard(pet);
                guard.Start();
                Func<string, string, string> page = (file, title) =>
                {
                    string path = Path.Combine(dir, file);
                    File.WriteAllText(path, "<!doctype html><meta charset=\"utf-8\"><title>" + title + "</title><h1>" + title + "</h1>", new UTF8Encoding(false));
                    return new Uri(path).AbsoluteUri;
                };
                string keep = page("keep.html", "남을 탭"), wiki = page("wiki.html", "YouTube - 점검 백과"), tube = page("tube.html", "점검 영상 - YouTube");

                foreach (string name in new[] { "chrome", "msedge", "firefox" })
                {
                    string exe = ExePath(name + ".exe");
                    if (exe == null) { note(name + ": 깔려 있지 않아 건너뜀"); continue; }
                    tried++;
                    Settings.FocusOn = false;
                    string profile = Path.Combine(dir, "profile-" + name);
                    Directory.CreateDirectory(profile);
                    string args = "--user-data-dir=\"" + profile + "\" --no-first-run --no-default-browser-check --lang=ko ";
                    if (name == "firefox")
                    {
                        args = "-profile \"" + profile + "\" ";
                        File.WriteAllText(Path.Combine(profile, "user.js"),
                            "user_pref(\"browser.startup.homepage_override.mstone\", \"ignore\");\nuser_pref(\"browser.aboutwelcome.enabled\", false);\n"
                            + "user_pref(\"datareporting.policy.dataSubmissionEnabled\", false);\nuser_pref(\"browser.shell.checkDefaultBrowser\", false);\n"
                            + "user_pref(\"termsofuse.bypassNotification\", true);\nuser_pref(\"trailhead.firstrun.didSeeAboutWelcome\", true);\n");
                    }
                    Func<string, string, IntPtr> open = (url, title) =>
                    {
                        Process.Start(new ProcessStartInfo(exe, args + "\"" + url + "\"") { UseShellExecute = false });
                        IntPtr h = IntPtr.Zero;
                        Until(() => (h = Find(title)) != IntPtr.Zero, 40000);
                        if (h != IntPtr.Zero && !Until(() => { Native.SetForegroundWindow(h); return Native.GetForegroundWindow() == h; }, 3000))
                            note(name + ": 창을 앞으로 가져오지 못함");
                        return h;
                    };

                    IntPtr win = open(keep, "남을 탭");
                    check(name + ": 창이 열림", win != IntPtr.Zero);
                    if (win == IntPtr.Zero) continue;
                    Settings.FocusOn = true;
                    IntPtr w = open(wiki, "점검 백과");
                    note(name + " 창 제목: " + Title(w));
                    TestKeys.Pump(5500);
                    check(name + ": 제목에 YouTube 가 있을 뿐인 페이지는 그대로 둠", w == win && Title(win).Contains("점검 백과"));

                    Settings.FocusOn = false;
                    w = open(tube, "점검 영상");
                    note(name + " 창 제목: " + Title(w) + " (프로세스 " + Native.ProcessName(w) + ")");
                    Settings.FocusOn = true;
                    var sw = Stopwatch.StartNew();
                    bool shut = Until(() => !Title(win).Contains("점검 영상"), 15000);
                    note(name + " 닫은 뒤 창 제목: " + Title(win) + ", " + sw.ElapsedMilliseconds + "ms, 탭을 찾음 " + guard.FoundTab
                        + ", 쫀 자리 " + guard.Spot + ", 오모기 " + pet.DebugState);
                    check(name + ": 유튜브 탭만 닫히고 창과 다른 탭은 남음", shut && Native.IsWindow(win) && Title(win).Contains("점검 백과"));
                    TestKeys.Pump(3500);
                    check(name + ": 남은 탭은 더 닫지 않음", Title(win).Contains("점검 백과"));
                    Settings.FocusOn = false;
                    PostMessage(win, 0x0010 /* CLOSE */, IntPtr.Zero, IntPtr.Zero);      // 이 점검이 연 창만 닫는다
                    Until(() => !Native.IsWindow(win), 5000);
                }
                check("브라우저 " + tried + "개로 점검", tried > 0);
                guard.Stop();
                pet.Stop();
            }
            catch (Exception e) { check("오류: " + e, false); }
            report.AppendLine(ok ? "결과: 통과" : "결과: 실패");
            try { report.AppendLine("기록:").AppendLine(File.ReadAllText(Log.FilePath, Encoding.UTF8)); } catch { }
            File.WriteAllText(Path.Combine(dir, "result.txt"), report.ToString(), new UTF8Encoding(false));
            return ok ? 0 : 1;
        }
    }
}
