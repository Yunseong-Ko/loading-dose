// Omogi — 화면에 사는 작은 뱁새 (Windows 트레이 앱). Mac 판 omogi/main.swift 에 해당한다.
// 펫(Pet.cs), O/X 퀴즈(Quiz.cs), 친구와 주고받는 편지(Letters.cs, Server.cs)를 묶고, 트레이 메뉴와 설정 창을 만든다.
// 조정: %APPDATA%\Omogi\config.json   기록: 같은 폴더의 debug.log

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;
using WinTimer = System.Windows.Forms.Timer;

namespace Omogi
{
    // 켜져 있는 설정 하나 (설정 창과 메뉴가 같이 쓴다)
    sealed class Toggle
    {
        public string Title, MenuTitle, Note;
        public Func<bool> Get;
        public Action Flip;
    }

    sealed class TrayApp : ApplicationContext
    {
        public readonly Pet Pet = new Pet();
        public readonly QuizWatcher Quiz;
        public readonly LetterBox Letters;
        public readonly LetterWindows LetterWindows;
        public readonly Village Village;
        readonly NotifyIcon tray = new NotifyIcon();
        readonly ContextMenuStrip menu = new ContextMenuStrip();
        readonly ToolStripMenuItem statusItem = new ToolStripMenuItem("") { Enabled = false };
        readonly ToolStripMenuItem inboxItem = new ToolStripMenuItem("편지함…");
        readonly ToolStripMenuItem startupItem = new ToolStripMenuItem("Windows 를 켤 때 같이 실행");
        readonly List<KeyValuePair<Toggle, ToolStripMenuItem>> toggleItems = new List<KeyValuePair<Toggle, ToolStripMenuItem>>();
        public readonly List<Toggle> Toggles = new List<Toggle>();
        SettingsForm settings;
        SubjectsForm subjects;
        WardrobeForm wardrobe;
        readonly ToolStripMenuItem wardrobeItem = new ToolStripMenuItem("옷장…");
        readonly ToolStripMenuItem studyItem = new ToolStripMenuItem("공부 시작");
        VillageForm villageForm;
        StatsForm stats;
        readonly ToolStripMenuItem updateItem = new ToolStripMenuItem("업데이트…") { Visible = false };
        readonly ToolStripMenuItem updateCheckItem = new ToolStripMenuItem("업데이트 확인");
        Icon trayIcon;

        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

        public TrayApp()
        {
            Log.Start();
            Config.Load();
            Quiz = new QuizWatcher(Pet);
            Letters = new LetterBox(Pet);
            LetterWindows = new LetterWindows(Letters);
            Village = new Village(Letters, Pet);
            Letters.OnNewLetter = name => Village.LetterArrived(name);
            Pet.OnMailOpen = () => LetterWindows.ShowInbox();
            Letters.Changed += () => { if (settings != null && settings.Visible) settings.RefreshState(); };
            // 입은 옷을 펫에 입히고, 옷장이 바뀔 때마다 다시 입힌다.
            Pet.SetWear(Wardrobe.WornRows);
            Wardrobe.Changed += () =>
            {
                if (!Pet.Worn.SequenceEqual(Wardrobe.WornRows)) Pet.SetWear(Wardrobe.WornRows);
                if (settings != null && !settings.IsDisposed && settings.Visible) settings.RefreshState();
            };

            Toggles.Add(new Toggle
            {
                Title = "오모기 보이기", MenuTitle = "오모기 보이기",
                Note = "작업 표시줄 위에서 돌아다닙니다. 집어서 옮기거나 던질 수 있어요.",
                Get = () => Settings.PetOn, Flip = () => Pet.SetEnabled(!Settings.PetOn),
            });
            Toggles.Add(new Toggle
            {
                Title = "습관 알림", MenuTitle = "습관 알림 — 물·눈 쉬기·스트레칭",
                Note = "물 마시기, 눈 쉬기, 스트레칭을 때맞춰 알려 줍니다.",
                Get = () => Settings.HabitsOn, Flip = () => Settings.HabitsOn = !Settings.HabitsOn,
            });
            Toggles.Add(new Toggle
            {
                Title = "O/X — AI 답변을 기다리는 동안", MenuTitle = "O/X — AI 답변을 기다리는 동안 문제 띄우기",
                Note = "Claude·ChatGPT 앱에서 Enter 누르고 기다릴 때 뜹니다.",
                Get = () => Settings.QuizEnterOn,
                Flip = () =>
                {
                    Settings.QuizEnterOn = !Settings.QuizEnterOn;
                    Log.Write("퀴즈 Enter 감지 " + (Settings.QuizEnterOn ? "켬" : "끔"));
                    Quiz.UpdateHook();
                },
            });
            Toggles.Add(new Toggle
            {
                Title = "O/X — 가끔 물어 오기", MenuTitle = "O/X — 가끔 오모기가 문제 물어 오기",
                Note = "오모기가 가끔 문제를 물고 옵니다. 누르면 펼쳐져요.",
                Get = () => Settings.QuizBringOn, Flip = () => Settings.QuizBringOn = !Settings.QuizBringOn,
            });

            // 공부 중에는 오모기가 책을 본다.
            Study.Changed += () =>
            {
                Pet.Studying = Study.Studying;
                if (settings != null && !settings.IsDisposed && settings.Visible) settings.RefreshState();
            };
            Pet.Studying = Study.Studying;

            BuildMenu();
            Letters.Start();
            Village.Start();
            Quiz.Start();
            // 새 버전이 나왔는지 알아본다 (알리기만 한다). 자체 점검에서는 네트워크를 쓰지 않는다.
            Updater.Quit = Quit;
            Updater.Changed += RefreshMenu;
            if (!SelfTest.Running) Updater.Start();
            Log.Write("──── 실행 v" + AppInfo.Version + " 문제=" + Quiz.Deck.BuiltinCount + "+" + Quiz.Deck.OwnCount
                + " server=" + (Server.Shared != null) + " OS=" + Environment.OSVersion.Version);
            Pet.Start();

            // 처음 켰을 때는 설정 창을 보여 준다 (트레이 아이콘이 ^ 안에 숨어 안 보이는 PC 가 많다).
            if (!Settings.Welcomed)
            {
                Settings.Welcomed = true;
                var once = new WinTimer { Interval = 600 };
                once.Tick += (s, e) => { once.Stop(); once.Dispose(); ShowSettings(); };
                once.Start();
            }
        }

        // ── 트레이 메뉴 (오모기를 오른쪽 클릭해도 같은 메뉴가 뜬다) ──
        void BuildMenu()
        {
            try
            {
                using (Bitmap face = Pet.FaceImage(32))
                {
                    if (face != null)
                    {
                        using (var square = new Bitmap(32, 32, PixelFormat.Format32bppArgb))
                        {
                            using (Graphics g = Graphics.FromImage(square)) g.DrawImage(face, (32 - face.Width) / 2, 0, face.Width, face.Height);
                            trayIcon = Icon.FromHandle(square.GetHicon());
                        }
                    }
                }
            }
            catch { }
            if (trayIcon == null)
            {
                try { trayIcon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            }
            tray.Icon = trayIcon ?? SystemIcons.Application;
            tray.Text = "Omogi";

            menu.Items.Add(statusItem);
            updateItem.Click += (s, e) => { if (Updater.State == UpdateState.Available) { ShowSettings(); Updater.Install(); } };
            menu.Items.Add(updateItem);
            menu.Items.Add(new ToolStripSeparator());
            for (int i = 0; i < Toggles.Count; i++)
            {
                Toggle t = Toggles[i];
                var item = new ToolStripMenuItem(t.MenuTitle);
                item.Click += (s, e) => FlipToggle(t);
                toggleItems.Add(new KeyValuePair<Toggle, ToolStripMenuItem>(t, item));
                if (i == 2) menu.Items.Add(new ToolStripSeparator());
                menu.Items.Add(item);
            }
            menu.Items.Add("지금 한 문제 풀기", null, (s, e) => Quiz.SolveOne());
            menu.Items.Add("O/X 과목 고르기…", null, (s, e) => ShowSubjects());
            menu.Items.Add("내 문제 편집…", null, (s, e) => EditOwn());
            menu.Items.Add("내 문제 다시 읽기", null, (s, e) => { Quiz.Deck.LoadOwn(); Notify("내 문제 " + Quiz.Deck.OwnCount + "개를 읽었습니다."); });
            menu.Items.Add("기록…", null, (s, e) => ShowStats());
            wardrobeItem.Click += (s, e) => ShowWardrobe();
            menu.Items.Add(wardrobeItem);
            studyItem.Click += (s, e) => ToggleStudy();
            menu.Items.Add(studyItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("편지 쓰기…", null, (s, e) => LetterWindows.ShowCompose());
            inboxItem.Click += (s, e) => LetterWindows.ShowInbox();
            menu.Items.Add(inboxItem);
            menu.Items.Add("친구…", null, (s, e) => LetterWindows.ShowFriends());
            menu.Items.Add("마을…", null, (s, e) => ShowVillage());
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("설정 창 열기…", null, (s, e) => ShowSettings());
            var preview = new ToolStripMenuItem("동작 보기");
            foreach (var p in new[]
            {
                new[] { "물 마시기", "drink" }, new[] { "둥지 짓고 자기", "nest" }, new[] { "꾸벅꾸벅 졸기", "nod" },
                new[] { "졸다가 구르기", "roll" }, new[] { "날아서 옮겨 가기", "fly" }, new[] { "앞 보고 기우뚱", "tilt" },
                new[] { "눈 쉬기", "eyes" }, new[] { "기지개 켜기", "stretch" }, new[] { "문제 물어 오기 (예시)", "quizIn" },
                new[] { "편지 물고 나가기", "mailOut" }, new[] { "편지 받아 오기 (예시)", "mailIn" }, new[] { "편지 잃어버림 (예시)", "lost" },
            })
            {
                string key = p[1];
                preview.DropDownItems.Add(p[0], null, (s, e) => Pet.Preview(key));
            }
            menu.Items.Add(preview);
            startupItem.Click += (s, e) => { SetStartup(!StartupOn); RefreshMenu(); };
            menu.Items.Add(startupItem);
            updateCheckItem.Click += (s, e) => { ShowSettings(); Updater.Check(); };
            menu.Items.Add(updateCheckItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("진단 정보 복사", null, (s, e) => CopyDiagnostics());
            menu.Items.Add("진단 기록 파일 열기", null, (s, e) => OpenInNotepad(Log.FilePath));
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Omogi 종료", null, (s, e) => Quit());
            menu.Opening += (s, e) => RefreshMenu();
            tray.ContextMenuStrip = menu;
            tray.DoubleClick += (s, e) => ShowSettings();
            tray.Visible = true;
            Pet.Menu = menu;
            RefreshMenu();
        }

        public void FlipToggle(Toggle t)
        {
            try { t.Flip(); } catch (Exception e) { Log.Write("설정을 바꾸지 못함: " + e.Message); }
            RefreshMenu();
            if (settings != null && settings.Visible) settings.RefreshState();
        }

        void RefreshMenu()
        {
            foreach (var kv in toggleItems) kv.Value.Checked = kv.Key.Get();
            int unread = Letters.UnreadCount;
            inboxItem.Text = unread > 0 ? "편지함… (새 편지 " + unread + "통)" : "편지함…";
            wardrobeItem.Text = "옷장… (꼬마 뱁새 " + Wardrobe.Minis + "마리)";
            studyItem.Text = Study.Studying ? "공부 끝 (오늘 " + Study.Clock(Study.SecondsToday) + ")" : "공부 시작";
            startupItem.Checked = StartupOn;
            UpdateRelease fresh = Updater.Release;
            updateItem.Visible = Updater.State == UpdateState.Available && fresh != null;
            if (updateItem.Visible) updateItem.Text = "새 버전 " + fresh.Version + " 으로 업데이트…";
            updateCheckItem.Enabled = Updater.State != UpdateState.Checking && Updater.State != UpdateState.Downloading;
            updateCheckItem.Text = Updater.State == UpdateState.Checking ? "업데이트 확인 중…" : "업데이트 확인";
            if (Settings.QuizEnterOn && Quiz.HookFailed) statusItem.Text = "키 감지를 켜지 못했어요 — Enter 를 눌러도 문제가 안 뜹니다";
            else if (!Settings.PetOn) statusItem.Text = "오모기가 숨어 있어요";
            else statusItem.Text = "오모기가 작업 표시줄 위에 있어요 — 집어서 옮길 수 있어요";
        }

        public int UnreadLetters { get { return Letters.UnreadCount; } }

        public void ShowSettings()
        {
            if (settings == null || settings.IsDisposed) settings = new SettingsForm(this);
            settings.RefreshState();
            settings.Show();
            if (settings.WindowState == FormWindowState.Minimized) settings.WindowState = FormWindowState.Normal;
            settings.Activate();
        }

        public SettingsForm SettingsWindow
        {
            get
            {
                if (settings == null || settings.IsDisposed) settings = new SettingsForm(this);
                return settings;
            }
        }

        public void ShowSubjects()
        {
            if (subjects == null || subjects.IsDisposed) subjects = new SubjectsForm(Quiz.Deck);
            subjects.Reload();
            subjects.Show();
            subjects.Activate();
        }

        public void ShowWardrobe()
        {
            if (wardrobe == null || wardrobe.IsDisposed) wardrobe = new WardrobeForm(Pet);
            wardrobe.Render();
            wardrobe.Show();
            wardrobe.Activate();
        }

        public WardrobeForm WardrobeWindow
        {
            get
            {
                if (wardrobe == null || wardrobe.IsDisposed) wardrobe = new WardrobeForm(Pet);
                return wardrobe;
            }
        }

        public void ShowStats() { StatsWindow.Open(); }

        public StatsForm StatsWindow
        {
            get
            {
                if (stats == null || stats.IsDisposed) stats = new StatsForm(Quiz.Deck);
                return stats;
            }
        }

        public SubjectsForm SubjectsWindow
        {
            get
            {
                if (subjects == null || subjects.IsDisposed) subjects = new SubjectsForm(Quiz.Deck);
                return subjects;
            }
        }

        public void ToggleStudy()
        {
            if (Study.Studying) Study.Stop(); else Study.Start();
        }

        public void ShowVillage() { VillageWindow.Open(); }

        public VillageForm VillageWindow
        {
            get
            {
                if (villageForm == null || villageForm.IsDisposed) villageForm = new VillageForm(Village, Pet);
                return villageForm;
            }
        }

        public void Notify(string text)
        {
            try { tray.ShowBalloonTip(4000, "Omogi", text, ToolTipIcon.Info); } catch { }
        }

        void EditOwn()
        {
            try
            {
                Quiz.Deck.EnsureOwnFile();
                Process.Start("notepad.exe", "\"" + Deck.OwnFile + "\"");
            }
            catch (Exception e) { Notify("파일을 열지 못했습니다: " + e.Message); }
        }

        static void OpenInNotepad(string path)
        {
            try
            {
                if (!File.Exists(path)) File.WriteAllText(path, "");
                Process.Start("notepad.exe", "\"" + path + "\"");
            }
            catch { }
        }

        // ── Windows 를 켤 때 같이 실행 (현재 사용자의 시작 프로그램 목록에 넣는다) ──
        static bool StartupOn
        {
            get
            {
                try
                {
                    using (RegistryKey k = Registry.CurrentUser.OpenSubKey(RunKey))
                        return k != null && k.GetValue("Omogi") != null;
                }
                catch { return false; }
            }
        }

        static void SetStartup(bool on)
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.OpenSubKey(RunKey, true))
                {
                    if (k == null) return;
                    if (on) k.SetValue("Omogi", "\"" + Application.ExecutablePath + "\"");
                    else k.DeleteValue("Omogi", false);
                }
                Log.Write("시작할 때 같이 실행 " + (on ? "켬" : "끔"));
            }
            catch (Exception e) { Log.Write("시작 프로그램 설정을 바꾸지 못함: " + e.Message); }
        }

        // ── 진단 ──
        void CopyDiagnostics()
        {
            IntPtr hwnd;
            string line = Quiz.Diagnostics(out hwnd);
            string petState = Pet.DebugState;
            ThreadPool.QueueUserWorkItem(_ =>
            {
                var sb = new StringBuilder();
                sb.AppendLine("Omogi 진단 정보 (보내기 전에 내용을 한 번 확인하세요. 버튼 이름에 대화 제목이 섞일 수 있습니다.)");
                sb.AppendLine("버전 " + AppInfo.Version + " / Windows " + Environment.OSVersion.Version + " / 64비트 프로세스 " + Environment.Is64BitProcess);
                sb.AppendLine("펫: " + petState);
                sb.AppendLine("퀴즈: Enter 감지 " + (Settings.QuizEnterOn ? "켬" : "끔") + " / 물어 오기 " + (Settings.QuizBringOn ? "켬" : "끔") + " / " + line);
                sb.AppendLine("편지 서버 설정: " + (Server.Shared != null ? "있음" : "없음"));
                if (Settings.QuizEnterOn)
                {
                    if (hwnd == IntPtr.Zero || !Native.IsWindow(hwnd))
                        sb.AppendLine("대상 앱 창을 아직 보지 못했습니다. Claude나 ChatGPT 앱 창을 한 번 앞으로 가져온 뒤 다시 눌러 주세요.");
                    else sb.AppendLine(Scanner.Dump(hwnd));
                }
                string text = sb.ToString();
                Ui.Post(() =>
                {
                    try { Clipboard.SetText(text); Notify("진단 정보를 복사했습니다. 붙여넣어 보내 주세요."); }
                    catch (Exception e) { Notify("복사하지 못했습니다: " + e.Message); }
                });
            });
        }

        public void Quit()
        {
            tray.Visible = false;
            try { Study.Stop(); } catch { }      // 공부 중에 끄면 지금까지 센 시간을 적어 둔다
            Quiz.Stop();
            Pet.Stop();
            ExitThread();
        }
    }

    // ───────────────────────── 설정 창 ─────────────────────────
    // 트레이 메뉴와 같은 일을 하는 창. 앱을 처음 켰을 때와, 켜져 있는 앱을 다시 실행했을 때 뜬다.
    // 화면 배율(100%, 125%, 150%…)에 맞춰 96dpi 기준 좌표를 늘린다.
    // WinForms 의 자동 배율은 컨트롤을 넣는 순서에 따라 일부만 늘어나는 일이 있어 쓰지 않는다
    // (글자만 커지고 창과 칸은 그대로여서 설정 항목이 잘려 보였다).
    static class Dpi
    {
        static float k;
        public static float K
        {
            get
            {
                if (k <= 0f)
                {
                    k = 1f;
                    try { using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) k = Math.Max(1f, g.DpiX / 96f); }
                    catch { }
                }
                return k;
            }
        }
        public static void Force(float value) { k = value; }      // 자체 점검용: 다른 배율을 흉내 낸다
        /// 자체 점검용: 화면의 작업 영역을 이 크기인 것으로 친다 (작은 노트북 화면을 흉내 낸다).
        public static Rectangle? TestArea;
        public static int S(int v) { return (int)Math.Round(v * K); }
        public static Rectangle R(int x, int y, int w, int h) { return new Rectangle(S(x), S(y), S(w), S(h)); }

        /// 이 창이 뜰(또는 떠 있는) 화면의 작업 영역
        public static Rectangle WorkArea(Form f)
        {
            if (TestArea != null) return TestArea.Value;
            try
            {
                if (f != null && f.IsHandleCreated && f.Visible) return Screen.FromControl(f).WorkingArea;
                return Screen.FromPoint(Cursor.Position).WorkingArea;       // 아직 안 뜬 창은 마우스가 있는 화면에 띄운다
            }
            catch { return Screen.PrimaryScreen.WorkingArea; }
        }

        /// 창 안쪽(제목 줄과 테두리를 뺀 곳)에 쓸 수 있는 가장 큰 높이
        public static int RoomHeight(Form f)
        {
            int chrome = TestArea != null ? S(40) : Math.Max(0, f.Height - f.ClientSize.Height);
            return Math.Max(S(200), WorkArea(f).Height - chrome - S(12));
        }

        // 창이 화면보다 길면 화면 높이에 맞추고 세로로 스크롤할 수 있게 한다 (컨트롤을 창에 바로 올리는 창에서 쓴다).
        public static void FitToScreen(Form f)
        {
            try
            {
                int room = RoomHeight(f);
                if (f.ClientSize.Height <= room) return;
                f.AutoScrollMinSize = new Size(0, f.ClientSize.Height);
                f.AutoScroll = true;
                f.ClientSize = new Size(f.ClientSize.Width + SystemInformation.VerticalScrollBarWidth, room);
            }
            catch { }
        }

        /// 창 안쪽을 내용 크기에 맞춘다. 화면보다 길 때만 화면 높이에 맞추고 세로 스크롤을 켠다.
        /// (내용은 창 안의 판 하나에 올려 둔다. 그 판이 창보다 크면 창이 알아서 스크롤한다.)
        public static void SizeToContent(Form f, Size content)
        {
            if (f.AutoScroll) f.AutoScrollPosition = Point.Empty;
            int room = RoomHeight(f);
            bool scroll = content.Height > room;
            f.AutoScroll = scroll;
            Size want = scroll ? new Size(content.Width + SystemInformation.VerticalScrollBarWidth, room) : content;
            if (f.ClientSize != want) f.ClientSize = want;
        }

        /// 창을 작업 영역 가운데에 둔다 (StartPosition 은 Manual 로 둔다).
        public static void Center(Form f)
        {
            try
            {
                Rectangle wa = TestArea != null ? Screen.PrimaryScreen.WorkingArea : WorkArea(f);
                int x = wa.Left + (wa.Width - f.Width) / 2, y = wa.Top + (wa.Height - f.Height) / 2;
                f.Location = new Point(Math.Max(wa.Left, x), Math.Max(wa.Top, y));
            }
            catch { }
        }

        /// 자체 점검용: 컨트롤 하나(와 그 안의 것)를 PNG 로 남긴다.
        public static void Snapshot(Control c, string path)
        {
            using (var bmp = new Bitmap(Math.Max(1, c.Width), Math.Max(1, c.Height)))
            {
                c.DrawToBitmap(bmp, new Rectangle(0, 0, bmp.Width, bmp.Height));
                bmp.Save(path, ImageFormat.Png);
            }
        }
    }

    /// 설정 창 맨 위의 그림 띠: 언덕 그림(header.png)을 너비에 맞춰 부드럽게 늘여 깔고, 하늘 위에 이름을 쓰고,
    /// 앞 언덕 왼쪽에 지금 옷을 입은 오모기를 세운다. 그림 아래쪽은 바탕색으로 스며든다. 그림을 못 읽으면 종이 바탕만 깐다.
    sealed class HeaderBand : Control, IFitText
    {
        Bitmap bird, scaled;
        const string Title = "Omogi", Tagline = "화면에 사는 작은 뱁새";

        public HeaderBand(Bitmap bird)
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            this.bird = bird;
            Text = Title;
            AccessibleRole = AccessibleRole.Graphic;
            AccessibleName = Title + " — " + Tagline;
        }

        static Font TitleFont { get { return Theme.Ui(19.5f, true); } }
        static Font TagFont { get { return Theme.Ui(9f); } }

        public Size TextNeed()
        {
            Size a = Theme.Measure(Title, TitleFont), b = Theme.Measure(Tagline, TagFont);
            return new Size(Dpi.S(28) + Math.Max(a.Width, b.Width), Dpi.S(12) + a.Height + b.Height);
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            Theme.PaintBehind(g, this);
            Bitmap art = Theme.Picture("header");
            if (art != null && Width > 0 && Height > 0)
            {
                try
                {
                    if (scaled == null || scaled.Width != Width || scaled.Height != Height)
                    {
                        if (scaled != null) scaled.Dispose();
                        scaled = new Bitmap(Width, Height, PixelFormat.Format32bppPArgb);
                        using (Graphics sg = Graphics.FromImage(scaled))
                        {
                            // 너비에 맞추고, 높이가 남으면 위(하늘)를 잘라 아래(언덕과 스며드는 끝)를 지킨다.
                            float shown = Math.Min(art.Height, art.Width * (float)Height / Width);
                            Theme.DrawSmooth(sg, art, new Rectangle(0, 0, Width, Height), new RectangleF(0, art.Height - shown, art.Width, shown));
                        }
                    }
                    g.DrawImageUnscaled(scaled, 0, 0);
                }
                catch (Exception ex) { Log.Write("머리 그림을 그리지 못함: " + ex.Message); }
            }
            if (bird != null)
            {
                g.InterpolationMode = InterpolationMode.NearestNeighbor;
                g.DrawImageUnscaled(bird, Dpi.S(30), Height - Dpi.S(6) - bird.Height);
            }
            Size t = Theme.Measure(Title, TitleFont);
            int top = Math.Max(Dpi.S(4), Math.Min(Dpi.S(16), (Height - Dpi.S(62) - t.Height) / 2 + Dpi.S(4)));
            // 띠가 낮으면(넓은 배치) 글자가 새와 겹치므로 새 오른쪽으로 옮긴다.
            int left = Height < Dpi.S(140) && bird != null ? Dpi.S(30) + bird.Width + Dpi.S(6) : Dpi.S(26);
            DrawOver(g, Title, TitleFont, left, top, Theme.Ink);
            DrawOver(g, Tagline, TagFont, left + Dpi.S(2), top + t.Height + Dpi.S(1), Theme.Ink2);
        }

        // 그림 위의 글자는 GDI+ 로 부드럽게 그린다 (바탕이 한 가지 색이 아니라서).
        static void DrawOver(Graphics g, string text, Font font, int x, int y, Color color)
        {
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            using (var b = new SolidBrush(color))
            using (var sf = new StringFormat(StringFormat.GenericTypographic) { FormatFlags = StringFormatFlags.NoWrap | StringFormatFlags.NoClip })
                g.DrawString(text, font, b, x, y, sf);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (bird != null) { bird.Dispose(); bird = null; }
                if (scaled != null) { scaled.Dispose(); scaled = null; }
            }
            base.Dispose(disposing);
        }
    }

    // 설정 창. 위에서부터 쌓아 내려가며 놓는다: 글자마다 실제 글꼴·배율로 재서 그 높이만큼 내려가므로,
    // 글꼴이나 배율이 달라도 글자가 잘리거나 겹치지 않는다. 창 크기도 그렇게 잰 내용에서 나온다.
    // 화면이 낮아 다 들어가지 않으면 먼저 옆으로 넓은 배치로 바꾸고, 그래도 안 되면 그때만 스크롤을 켠다.
    sealed class SettingsForm : ThemedForm
    {
        readonly TrayApp app;
        readonly PaperPanel body = new PaperPanel();
        readonly List<PillCheck> boxes = new List<PillCheck>();
        bool refreshing, pending;
        string built = "";

        /// 옆으로 넓은 배치를 쓰고 있는지 (화면이 낮을 때)
        public bool Compact { get; private set; }
        /// 스크롤이 필요한지 (넓은 배치로도 화면에 다 들어가지 않을 때만)
        public bool Scrolls { get { return AutoScroll; } }
        public Size ContentSize { get { return body.Size; } }

        public SettingsForm(TrayApp app)
        {
            this.app = app;
            Text = "Omogi";
            AutoScaleMode = AutoScaleMode.None;         // 자동 배율은 쓰지 않는다. 크기는 Dpi.S() 와 잰 글자 크기로 직접 정한다.
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            MinimizeBox = false;
            StartPosition = FormStartPosition.Manual;
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            Controls.Add(body);
            Updater.Changed += OnUpdateChanged;
            Build();
            Dpi.Center(this);
        }

        void OnUpdateChanged() { if (!IsDisposed && Visible) RefreshState(); }

        // ── 지금 보여 줄 글자들 ──
        string InboxTitle { get { int unread = app.UnreadLetters; return unread > 0 ? "편지함 (" + unread + ")" : "편지함"; } }
        string ClosetTitle { get { return "옷장 · " + Wardrobe.Minis; } }
        string StudyTitle { get { return Study.Studying ? "공부 끝" : "공부 시작"; } }

        string CheckTitle
        {
            get { return Updater.State == UpdateState.Checking ? "확인 중…" : Updater.State == UpdateState.UpToDate ? "최신 버전" : "업데이트 확인"; }
        }

        /// 새 버전 알림 카드에 쓸 글과 버튼 이름. 알릴 것이 없으면 둘 다 null.
        void Banner(out string text, out string action)
        {
            text = action = null;
            UpdateRelease r = Updater.Release;
            switch (Updater.State)
            {
                case UpdateState.Available:
                    text = "새 버전 " + (r != null ? r.Version : "") + "이 나왔어요" + (r == null || string.IsNullOrEmpty(r.Notes) ? "" : " — " + r.Notes);
                    action = "업데이트";
                    break;
                case UpdateState.Downloading:
                    text = "새 버전을 받는 중이에요… 끝나면 Omogi 가 다시 열립니다.";
                    break;
                case UpdateState.Failed:
                    text = Updater.Error ?? "";
                    action = r == null ? "다시 확인" : "다시 시도";
                    break;
            }
        }

        string Signature()
        {
            string text, action;
            Banner(out text, out action);
            return string.Join("|", new[] { text, action, InboxTitle, ClosetTitle, StudyTitle, CheckTitle, Updater.State.ToString(), Dpi.K.ToString(),
                Dpi.TestArea.ToString(), Wardrobe.WornNames });
        }

        void Clear()
        {
            foreach (Control c in body.Controls.Cast<Control>().ToList())
            {
                body.Controls.Remove(c);
                c.Dispose();
            }
            boxes.Clear();
        }

        /// 지금 상태에 맞게 창을 처음부터 다시 놓는다.
        public void Build()
        {
            if (IsDisposed) return;
            SuspendLayout();
            body.SuspendLayout();
            try
            {
                if (AutoScroll) AutoScrollPosition = Point.Empty;
                int room = Dpi.RoomHeight(this);
                Clear();
                Compact = false;
                Size size = Lay(false);
                if (size.Height > room)
                {
                    Clear();
                    Compact = true;
                    size = Lay(true);
                    if (size.Height > room)        // 그래도 넘치면(새 버전 알림이 떠 있을 때) 안내 문단을 뺀다
                    {
                        Clear();
                        size = Lay(true, true);
                    }
                }
                body.Bounds = new Rectangle(0, 0, size.Width, size.Height);
                Dpi.SizeToContent(this, size);
                built = Signature();
            }
            finally
            {
                body.ResumeLayout(false);
                ResumeLayout(false);
            }
            SyncChecks();
        }

        T Put<T>(T c, int x, int y) where T : Control { c.Location = new Point(x, y); body.Controls.Add(c); return c; }

        /// 컨트롤을 만들어 body 에 놓고, 내용 전체의 크기를 돌려준다. compact: 옆으로 넓고 낮은 배치.
        Size Lay(bool compact, bool tight = false)
        {
            int pad = Dpi.S(24), gap = Dpi.S(8);

            // 먼저 만들어서 잰다 (놓는 것은 아래에서).
            var study = new PillButton(StudyTitle, () => app.ToggleStudy()) { Primary = !Study.Studying };
            Size studyNeed = new[] { "공부 시작", "공부 끝" }.Select(t => new PillButton(t).TextNeed()).Aggregate((a, b) => new Size(Math.Max(a.Width, b.Width), Math.Max(a.Height, b.Height)));
            study.Size = new Size(Math.Max(Dpi.S(112), studyNeed.Width), Math.Max(Dpi.S(34), studyNeed.Height));

            var friends = new[]
            {
                new PillButton("편지 쓰기", () => app.LetterWindows.ShowCompose()),
                new PillButton(InboxTitle, () => app.LetterWindows.ShowInbox()),
                new PillButton("친구", () => app.LetterWindows.ShowFriends()),
                new PillButton("마을", () => app.ShowVillage()),
            };
            var problems = new[]
            {
                new PillButton("문제 풀기", () => app.Quiz.SolveOne()),
                new PillButton("과목", () => app.ShowSubjects()),
                new PillButton("기록", () => app.ShowStats()),
                new PillButton(ClosetTitle, () => app.ShowWardrobe()),
            };
            int btnW = 0, btnH = Dpi.S(34);
            foreach (PillButton b in friends.Concat(problems))
            {
                Size need = b.TextNeed();
                btnW = Math.Max(btnW, need.Width);
                btnH = Math.Max(btnH, need.Height);
            }
            var tagToggles = new TagLabel("켜고 끄기");
            var tagFriends = new TagLabel("친구");
            var tagProblems = new TagLabel("문제");
            int tagW = Math.Max(tagFriends.Width, tagProblems.Width);

            Txt version = Theme.Text("v" + AppInfo.Version + " (Windows)  ·  @hi20010205", 8.25f, false, Theme.Ink3);
            var check = new PillButton(CheckTitle, () => Updater.Check()) { Small = true };
            check.Enabled = Updater.State != UpdateState.Checking && Updater.State != UpdateState.Downloading;
            Size checkNeed = new[] { "확인 중…", "최신 버전", "업데이트 확인" }.Select(t => new PillButton(t) { Small = true }.TextNeed())
                .Aggregate((a, b) => new Size(Math.Max(a.Width, b.Width), Math.Max(a.Height, b.Height)));
            check.Size = new Size(Math.Max(Dpi.S(104), checkNeed.Width), Math.Max(Dpi.S(30), checkNeed.Height));
            var quit = new PillButton("Omogi 종료", () => app.Quit()) { Small = true };
            quit.Fit(Dpi.S(96), check.Height);

            // 너비: 기준 너비에서 시작해, 한 줄에 놓이는 것들이 들어갈 만큼만 넓힌다.
            int inner = Dpi.S(compact ? 660 : 440) - pad * 2;
            inner = Math.Max(inner, tagToggles.Width + Dpi.S(12) + study.Width);
            inner = Math.Max(inner, (compact ? tagW + Dpi.S(10) : 0) + btnW * 4 + gap * 3);
            inner = Math.Max(inner, version.Width + Dpi.S(12) + check.Width + gap + quit.Width);
            int W = inner + pad * 2;

            // 머리: 동화책풍 언덕 그림 위에 이름, 언덕에 선 오모기. 기준 너비에서 440x150 이고, 창이 넓어지면 같은 비율로 커진다.
            // 낮은 화면용 넓은 배치에서는 하늘 쪽을 잘라 낮게 쓴다.
            int bandH = compact ? Dpi.S(84) : (int)Math.Round(W * 150.0 / 440.0);
            var band = new HeaderBand(app.Pet.PreviewImage(Wardrobe.WornRows, Dpi.S(2))) { Bounds = new Rectangle(0, 0, W, bandH) };
            body.Controls.Add(band);
            int y = bandH + Dpi.S(8);

            // 새 버전 알림
            string bannerText, bannerAction;
            Banner(out bannerText, out bannerAction);
            if (bannerText != null)
            {
                var card = new CardPanel().Tinted(Theme.AccentWash, Theme.Accent);
                PillButton act = null;
                int textW = inner - Dpi.S(28);
                if (bannerAction != null)
                {
                    act = new PillButton(bannerAction, UpdateTapped) { Primary = true };
                    act.Fit(Dpi.S(94), Dpi.S(32));
                    textW -= act.Width + Dpi.S(10);
                }
                Txt msg = Theme.Text(bannerText, 9f, true, Theme.Ink, textW);
                int cardH = Math.Max(msg.Height, act != null ? act.Height : 0) + Dpi.S(20);
                msg.Location = new Point(Dpi.S(14), (cardH - msg.Height) / 2);
                card.Controls.Add(msg);
                if (act != null)
                {
                    act.Location = new Point(inner - Dpi.S(14) - act.Width, (cardH - act.Height) / 2 + Dpi.S(1));
                    card.Controls.Add(act);
                }
                card.Bounds = new Rectangle(pad, y, inner, cardH);
                body.Controls.Add(card);
                y += cardH + Dpi.S(12);
            }

            // 켜고 끄기: 제목과 설명을 한 컨트롤이 그리고, 설명은 너비에 맞춰 줄을 바꾼다.
            // "켜고 끄기" 머리띠와 같은 줄 오른쪽에 공부 시작 버튼
            int tagRow = Math.Max(tagToggles.Height, study.Height);
            Put(tagToggles, pad, y + (tagRow - tagToggles.Height) / 2);
            Put(study, pad + inner - study.Width, y + (tagRow - study.Height) / 2);
            y += tagRow + Dpi.S(8);
            int colGap = Dpi.S(16), colW = compact ? (inner - colGap) / 2 : inner;
            var row = new List<PillCheck>();
            for (int i = 0; i < app.Toggles.Count; i++)
            {
                Toggle toggle = app.Toggles[i];
                var box = new PillCheck(toggle.Title, toggle.Note);
                box.Fit(colW);
                box.CheckedChanged += (s, e) => { if (!refreshing) app.FlipToggle(toggle); };
                boxes.Add(box);
                row.Add(box);
                if (row.Count == (compact ? 2 : 1) || i == app.Toggles.Count - 1)
                {
                    int rowH = row.Max(b => b.Height);
                    for (int c = 0; c < row.Count; c++) Put(row[c], pad + c * (colW + colGap), y);
                    y += rowH + Dpi.S(compact ? 4 : 6);
                    row.Clear();
                }
            }
            y += Dpi.S(compact ? 6 : 10);

            // 친구, 문제: 버튼 네 개씩. 넓은 배치에서는 머리띠를 버튼 줄 왼쪽에 둔다.
            var groups = new[] { new KeyValuePair<TagLabel, PillButton[]>(tagFriends, friends), new KeyValuePair<TagLabel, PillButton[]>(tagProblems, problems) };
            foreach (var group in groups)
            {
                int left = pad, width = inner;
                if (compact)
                {
                    Put(group.Key, pad, y + Math.Max(0, (btnH - Dpi.S(3) - group.Key.Height) / 2));
                    left = pad + tagW + Dpi.S(10);
                    width = inner - tagW - Dpi.S(10);
                }
                else
                {
                    Put(group.Key, pad, y);
                    y += group.Key.Height + Dpi.S(8);
                }
                int each = (width - gap * 3) / 4;
                for (int i = 0; i < group.Value.Length; i++)
                {
                    group.Value[i].Size = new Size(each, btnH);
                    Put(group.Value[i], left + i * (each + gap), y);
                }
                y += btnH + Dpi.S(compact ? 8 : 14);
            }

            Txt hint = Theme.Text("이 창은 Omogi 를 다시 실행하면 언제든 뜹니다. 화면의 오모기를 오른쪽 클릭하거나, 작업 표시줄 오른쪽(시계 옆, 안 보이면 ^ 안)의 새 얼굴 아이콘을 오른쪽 클릭해도 같은 메뉴가 나와요.",
                8.25f, false, Theme.Ink3, inner);
            if (!tight)
            {
                Put(hint, pad, y);
                y += hint.Height + Dpi.S(compact ? 8 : 12);
            }

            // 바닥: 버전, 업데이트 확인, 종료
            body.Controls.Add(Theme.Line(0, y, W));
            y += Dpi.S(2) + Dpi.S(compact ? 8 : 10);
            int barH = Math.Max(version.Height, Math.Max(check.Height, quit.Height));
            Put(version, pad, y + Math.Max(0, (barH - Dpi.S(3) - version.Height) / 2));
            Put(check, pad + inner - quit.Width - gap - check.Width, y + (barH - check.Height) / 2);
            Put(quit, pad + inner - quit.Width, y + (barH - quit.Height) / 2);
            y += barH + Dpi.S(compact ? 8 : 12);
            return new Size(W, y);
        }

        void UpdateTapped()
        {
            if (Updater.State == UpdateState.Available) Updater.Install(); else Updater.Check();
        }

        void SyncChecks()
        {
            refreshing = true;
            for (int i = 0; i < boxes.Count && i < app.Toggles.Count; i++) boxes[i].Checked = app.Toggles[i].Get();
            refreshing = false;
        }

        /// 켜고 끈 상태를 맞춘다. 버튼 글자나 알림이 바뀌었으면 창을 다시 놓는다
        /// (누르고 있던 버튼이 그 자리에서 사라지지 않게, 누름 처리가 끝난 뒤에 한다).
        public void RefreshState()
        {
            if (IsDisposed) return;
            if (Signature() != built)
            {
                if (IsHandleCreated && Visible)
                {
                    if (pending) return;
                    pending = true;
                    BeginInvoke((Action)(() => { pending = false; if (!IsDisposed && Signature() != built) Build(); }));
                    return;
                }
                Build();
                return;
            }
            SyncChecks();
        }

        // 닫으면 숨기기만 한다 (앱은 계속 돈다).
        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); return; }
            Updater.Changed -= OnUpdateChanged;
            base.OnFormClosing(e);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) Updater.Changed -= OnUpdateChanged;
            base.Dispose(disposing);
        }

        // 자체 점검용: 글자가 제 칸보다 크거나 칸 밖으로 나간 항목이 있으면 그 이름을 돌려준다.
        public string LayoutProblem() { return Theme.FitProblem(body); }

        /// 자체 점검용: 켜고 끄는 항목들이 서로 겹쳤는지
        public bool TogglesOverlap
        {
            get
            {
                for (int i = 0; i < boxes.Count; i++)
                    for (int j = i + 1; j < boxes.Count; j++)
                        if (boxes[i].Bounds.IntersectsWith(boxes[j].Bounds)) return true;
                return false;
            }
        }

        public int ToggleCount { get { return boxes.Count; } }

        /// 자체 점검용: 창 안쪽을 통째로 PNG 로 남긴다 (흉내 낸 배율에서 창이 실제 화면보다 커도 잘리지 않는다).
        public void Snapshot(string path) { Dpi.Snapshot(body, path); }
    }

    // ───────────────────────── O/X 과목 고르기 ─────────────────────────
    sealed class SubjectsForm : ThemedForm
    {
        readonly Deck deck;
        readonly Panel list = new Panel();
        readonly Txt count;
        bool loading;

        public SubjectsForm(Deck deck)
        {
            this.deck = deck;
            Text = "O/X 과목 고르기";
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            MinimizeBox = false;
            StartPosition = FormStartPosition.Manual;
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            int pad = Dpi.S(16), W = Dpi.S(380);
            count = Theme.Text("국시 대비 기본 문항 — 켜 둔 문항 0000개", 9f, false, Theme.Ink2);
            count.Location = new Point(pad + Dpi.S(2), Dpi.S(14));
            var allOn = new PillButton("모두 켜기", () => { deck.PackOff.Clear(); deck.SaveState(); Reload(); }) { Small = true };
            var allOff = new PillButton("모두 끄기", () => { deck.PackOff = new HashSet<string>(deck.Topics); deck.SaveState(); Reload(); }) { Small = true };
            allOn.Fit(Dpi.S(100), Dpi.S(30));
            allOff.Fit(Dpi.S(100), Dpi.S(30));
            int top = count.Bottom + Dpi.S(10);
            int room = Dpi.RoomHeight(this);
            int listH = Math.Max(Dpi.S(160), Math.Min(Dpi.S(424), room - top - Dpi.S(12) - allOn.Height - Dpi.S(14)));
            list.Bounds = new Rectangle(pad, top, W - pad * 2, listH);
            list.AutoScroll = true;
            list.BackColor = Theme.Panel;
            list.BorderStyle = BorderStyle.None;
            allOn.Location = new Point(pad, list.Bottom + Dpi.S(12));
            allOff.Location = new Point(allOn.Right + Dpi.S(8), allOn.Top);
            Controls.AddRange(new Control[] { count, list, allOn, allOff });
            ClientSize = new Size(W, allOn.Bottom + Dpi.S(14));
            Dpi.Center(this);
        }

        void UpdateCount()
        {
            count.Text = "국시 대비 기본 문항 — 켜 둔 문항 " + deck.PackCount + "개";
            count.Fit();
        }

        public void Reload()
        {
            loading = true;
            list.SuspendLayout();
            list.AutoScrollPosition = Point.Empty;
            foreach (Control c in list.Controls.Cast<Control>().ToList()) { list.Controls.Remove(c); c.Dispose(); }
            int width = list.ClientSize.Width - SystemInformation.VerticalScrollBarWidth - Dpi.S(20), y = Dpi.S(8);
            foreach (string topic in deck.Topics)
            {
                string t = topic;
                var box = new PillCheck(t + "  (" + deck.CountOf(t) + ")") { Font = Theme.Ui(9f), Checked = !deck.PackOff.Contains(t) };
                box.Fit(width);
                box.Location = new Point(Dpi.S(12), y);
                box.CheckedChanged += (s, e) =>
                {
                    if (loading) return;
                    if (box.Checked) deck.PackOff.Remove(t); else deck.PackOff.Add(t);
                    deck.SaveState();
                    UpdateCount();
                };
                list.Controls.Add(box);
                y += box.Height + Dpi.S(2);
            }
            list.Controls.Add(new Panel { Bounds = new Rectangle(0, y, 1, Dpi.S(6)), BackColor = Theme.Panel, TabStop = false });      // 맨 아래 여백
            list.ResumeLayout(true);
            loading = false;
            UpdateCount();
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); return; }
            base.OnFormClosing(e);
        }

        public void Snapshot(string path)
        {
            using (var bmp = new Bitmap(Width, Height))
            {
                DrawToBitmap(bmp, new Rectangle(0, 0, Width, Height));
                bmp.Save(path, ImageFormat.Png);
            }
        }
    }

    // 빌드 서버(Windows)에서 돌리는 자체 점검: 펫·카드·편지 잠금·키 감지·화면 요소 판독을 실제로 실행해 본다.
    // 실제 Claude·ChatGPT 앱과의 연동, 서버와 주고받기, 사람이 집어 던지는 느낌은 여기서 확인되지 않는다.
    static class SelfTest
    {
        /// 자체 점검 중인지 (네트워크를 쓰는 일은 하지 않는다)
        public static bool Running;

        public static int Run(string dir)
        {
            Running = true;
            dir = Path.GetFullPath(dir);
            Directory.CreateDirectory(dir);
            Config.Dir = Path.Combine(dir, "data");          // 실제 사용자 폴더를 건드리지 않는다
            var report = new StringBuilder();
            bool ok = true;
            Action<string, bool> check = (name, pass) =>
            {
                report.AppendLine((pass ? "PASS " : "FAIL ") + name);
                if (!pass) ok = false;
            };
            Action<string> note = text => report.AppendLine("     " + text);
            Action<string> shot = name =>
            {
                // 화면 전체를 찍는다. 화면이 없는 빌드 서버에서는 실패할 수 있고, 그것은 결과에 넣지 않는다.
                try
                {
                    Rectangle b = Screen.PrimaryScreen.Bounds;
                    using (var bmp = new Bitmap(b.Width, b.Height))
                    {
                        using (Graphics g = Graphics.FromImage(bmp)) g.CopyFromScreen(b.Location, Point.Empty, b.Size);
                        bmp.Save(Path.Combine(dir, name), ImageFormat.Png);
                    }
                }
                catch (Exception e) { note("화면 캡처 실패 (" + name + "): " + e.GetType().Name); }
            };

            try
            {
                Ui.Init();
                Settings.PetOn = true;
                Settings.Welcomed = true;        // 첫 실행 설정 창이 화면을 가리지 않게
                Settings.HabitsOn = false;       // 점검 도중 습관 알림이 끼어들지 않게
                Config.NestMinutes = 1e7;        // 빌드 서버는 입력이 없어서 그냥 두면 바로 둥지를 짓는다
                note("애니메이션 줄이기 설정: " + Native.ReduceMotion() + ", 입력 없이 지난 시간 " + (int)Native.IdleSeconds() + "초");
                Native.ForceMotion = true;
                TrayApp app = null;
                var steps = new List<KeyValuePair<int, Action>>();
                Action<int, Action> after = (ms, act) => steps.Add(new KeyValuePair<int, Action>(ms, act));
                Rectangle screen = Screen.PrimaryScreen.Bounds;
                note("화면 " + screen.Width + "x" + screen.Height + " 작업 영역 " + Screen.PrimaryScreen.WorkingArea);
                bool mailOpened = false;
                float before = 0;
                int studied = 0;
                string scan = null, dump = null;
                Form probe = null;

                after(100, () =>
                {
                    app = new TrayApp();
                    app.Pet.Calm = true;
                    check("펫 그림 " + app.Pet.FrameCount + "프레임", app.Pet.FrameCount == 39);
                    app.Pet.SnapshotPoses(Path.Combine(dir, "poses.png"));
                    Deck deck = app.Quiz.Deck;
                    check("기본 제공 문제 " + deck.BuiltinCount + "개, 과목 " + deck.Topics.Count + "개", deck.BuiltinCount > 100 && deck.Topics.Count > 5);
                    check("서버 설정 읽기", Server.Shared != null);
                });
                after(900, () =>
                {
                    Rectangle r = app.Pet.WindowRect;
                    note(app.Pet.DebugState);
                    check("펫이 화면 안에 앉아 있음", app.Pet.IsShown && app.Pet.ModeName == "Sit" && screen.Contains(r) && r.Width > 60);
                    check("발이 작업 영역 아래 끝에 있음", Math.Abs(app.Pet.Feet.Y - Screen.PrimaryScreen.WorkingArea.Bottom) <= 4);
                    shot("desk-1-sit.png");
                    app.Pet.Preview("drink");
                });
                after(1500, () =>
                {
                    note(app.Pet.DebugState);
                    check("물 마시기 동작과 말풍선", app.Pet.ModeName == "Drink" && app.Pet.DebugState.Contains("bubble=True"));
                    shot("desk-2-drink.png");
                    app.Pet.Preview("tilt");
                });
                after(500, () =>
                {
                    var hook = new KeyHook();
                    check("키 감지 설치", hook.Install());
                    hook.Dispose();
                    app.Quiz.SolveOne();
                });
                after(1900, () =>
                {
                    QuizForm ui = app.Quiz.Ui;
                    note(app.Pet.DebugState);
                    check("혼자 푸는 카드 표시", ui.CanAnswer && ui.Standalone);
                    check("오모기가 카드 옆에 앉음", app.Pet.ModeName == "Perch");
                    ui.Snapshot(Path.Combine(dir, "card-1-ask.png"));
                    shot("desk-3-card.png");
                    before = app.Pet.Growth;
                    ui.Answer(!ui.CurrentAnswer);
                });
                after(1300, () =>
                {
                    QuizForm ui = app.Quiz.Ui;
                    check("오답 뒤 답 입력 잠김, 몸 크기 그대로", !ui.CanAnswer && Math.Abs(app.Pet.Growth - 1) < 0.01);
                    ui.Snapshot(Path.Combine(dir, "card-2-wrong.png"));
                    ui.NextNow();
                });
                for (int i = 1; i <= 5; i++)
                {
                    int n = i;
                    after(500, () =>
                    {
                        QuizForm ui = app.Quiz.Ui;
                        before = app.Pet.Growth;
                        ui.Answer(ui.CurrentAnswer);
                    });
                    if (n < 5)
                    {
                        after(900, () =>
                        {
                            note("연속 " + n + ": " + app.Pet.DebugState);
                            check("연속 정답 " + n + "번째에 몸이 커짐 (" + before.ToString("0.00") + " → " + app.Pet.Growth.ToString("0.00") + ")", app.Pet.Growth > before * 1.2);
                            if (n == 1) app.Quiz.Ui.Snapshot(Path.Combine(dir, "card-3-right.png"));
                            if (n == 4) shot("desk-4-grown.png");
                            app.Quiz.Ui.NextNow();
                        });
                    }
                }
                after(700, () =>
                {
                    note("연속 5 (터지기 직전): " + app.Pet.DebugState);
                    Rectangle r = app.Pet.WindowRect;
                    check("다섯 번째에 화면 높이의 3분의 1 넘게 부풂 (창 높이 " + r.Height + ")", r.Height * 17 / 28 > screen.Height / 3);
                    shot("desk-5-giant.png");
                });
                after(700, () =>
                {
                    note("펑: " + app.Pet.DebugState);
                    check("펑 터져 작은 새 여러 마리", app.Pet.MiniCount >= 10);
                    check("정답 다섯 번 → 꼬마 뱁새 5마리 (" + Wardrobe.Minis + ")", Wardrobe.Minis == 5);
                    int had = app.Pet.MiniCount;
                    check("꼬마를 잡으면 +1 (" + Wardrobe.Minis + ")", app.Pet.TestCatchMini() && Wardrobe.Minis + 0 == 6 && app.Pet.MiniCount == had - 1);
                    check("본래 크기로 돌아옴", app.Pet.Growth < 1.3);
                    shot("desk-6-pop.png");
                });
                after(700, () => shot("desk-7-pop-later.png"));
                after(300, () => app.Quiz.Ui.HideCard());
                after(9800, () =>                    // 잡을 수 있게 꼬마들이 전보다 오래 머문다
                {
                    note("카드가 닫힌 뒤: " + app.Pet.DebugState);
                    check("작은 새들이 모두 날아감", app.Pet.MiniCount == 0);
                    check("카드가 닫히면 바닥으로 돌아와 앉음", app.Pet.ModeName == "Sit" && !app.Quiz.Ui.Visible);
                    before = app.Pet.Feet.X;
                    app.Pet.TestThrow(-900, -300);
                });
                after(700, () => { note("던진 뒤 0.7초: " + app.Pet.DebugState); shot("desk-8-thrown.png"); });
                after(3800, () =>
                {
                    note("던진 뒤: " + app.Pet.DebugState);
                    check("던지면 굴러가서 멈춤 (" + (int)before + " → " + (int)app.Pet.Feet.X + ")",
                        app.Pet.ModeName == "Sit" && Math.Abs(app.Pet.Feet.X - before) > 80 && screen.Contains(app.Pet.WindowRect));
                    app.Pet.OnMailOpen = () => mailOpened = true;
                    check("편지 받아 오기 시작", app.Pet.BringMail("편지가 왔어요 — 눌러서 열기"));
                });
                after(1000, () => { note("나가는 중: " + app.Pet.DebugState); shot("desk-9-depart.png"); });
                after(5200, () =>
                {
                    note("편지를 물고: " + app.Pet.DebugState);
                    check("편지를 물고 돌아와 기다림", app.Pet.ModeName == "Mail" && app.Pet.IsHoldingMail && app.Pet.DebugState.Contains("bubble=True"));
                    shot("desk-10-mail.png");
                    check("누르면 편지함 열기 신호", app.Pet.TestOpenHeld() && mailOpened);
                });
                // 공부: 켜면 책을 보고, 끄면 그만둔다. 이어서 친구의 새가 놀러 온다.
                after(300, () =>
                {
                    studied = Study.SecondsToday;
                    Study.Start();
                    check("공부 시작 → 공부 중, 오모기가 책을 봄", Study.Studying && app.Pet.Studying);
                });
                after(1200, () =>
                {
                    note("공부 중: " + app.Pet.DebugState);
                    shot("desk-12-reading.png");
                    Study.Stop();
                    check("공부 끝", !Study.Studying && !app.Pet.Studying && Study.SecondsToday >= studied);
                    app.Pet.Visit(new[] { 1, 2 }, "지우가 콕 찔렀어요");
                    check("친구의 새가 놀러 옴", app.Pet.VisitorCount == 1);
                });
                after(2500, () => { note("손님: " + app.Pet.DebugState); shot("desk-11-visitor.png"); });
                after(5500, () => check("손님이 돌아감 (" + app.Pet.VisitorCount + ")", app.Pet.VisitorCount == 0));
                // 놀러 오기: 접속해 있는 친구(지우)의 새가 와서 인사한 뒤 바닥을 뛰어다닌다.
                after(300, () =>
                {
                    check("조사: 지우가 / 서연이 / 민재를", Village.Josa("지우", "이", "가") == "지우가" && Village.Josa("서연", "이", "가") == "서연이"
                        && Village.Josa("민재", "을", "를") == "민재를" && Village.Josa("Kim", "이", "가") == "Kim가");
                    app.Village.DebugSet(new List<Villager>
                    {
                        new Villager { Id = "a", Name = "지우", Handle = "jiwoo", Wear = "scarf,glasses,straw", Day = Wardrobe.TodayKey, Correct = 42, StudySecs = 4500, Studying = true, SeenSecs = 30 },
                        new Villager { Id = "b", Name = "서연", Wear = "badge5,crown", Day = Wardrobe.TodayKey, StudySecs = 0, Studying = false, SeenSecs = 7200 },
                        new Villager { Id = "c", Name = "민재", Handle = "mj", Wear = "", Day = "2000-01-01", Correct = 5, StudySecs = 600, Studying = false, SeenSecs = 200000 },
                    });
                    bool came = app.Village.PlayVisit(true);
                    check("접속 중인 친구만 놀러 옴 (손님 " + app.Pet.VisitorCount + ")", came && app.Pet.VisitorCount == 1);
                    check("손님이 있으면 또 오지 않음", !app.Village.PlayVisit(true) && app.Pet.VisitorCount == 1);
                });
                after(6000, () =>
                {
                    note("놀러 온 손님: " + app.Pet.DebugState);
                    check("놀다 가는 손님은 인사 뒤에도 남아 있음 (" + app.Pet.VisitorCount + ")", app.Pet.VisitorCount == 1);
                    shot("desk-13-play.png");
                    app.Pet.TestClearVisitors();
                    app.Village.DebugSet(new List<Villager>());
                    check("손님을 돌려보냄 (" + app.Pet.VisitorCount + ")", app.Pet.VisitorCount == 0);
                    // 놀러 가기: 편지 심부름처럼 화면을 떠났다가 (점검에서는 1.5초 뒤에) 돌아와 앉는다.
                    note("놀러 가기 전: " + app.Pet.DebugState);
                    bool left = app.Pet.GoPlay(1.5, "지우네 다녀왔어요");
                    check("놀러 가면 화면을 떠남", left && app.Pet.IsOut && !app.Pet.GoPlay(1.5, ""));
                });
                after(6000, () =>                    // 나가기 1.4초 + 밖에서 1.5초 + 돌아오기 1.4초보다 넉넉하게
                {
                    note("놀러 갔다 온 뒤: " + app.Pet.DebugState);
                    check("놀러 갔다가 돌아옴", !app.Pet.IsOut && app.Pet.IsShown && app.Pet.ModeName == "Sit" && screen.Contains(app.Pet.WindowRect));
                });
                after(300, () =>
                {
                    try { LetterSelfTest.Run(check); }
                    catch (Exception e) { check("편지 점검 중 오류: " + e, false); }
                });
                after(300, () =>
                {
                    try
                    {
check("창 그림 읽기: 종이 결(paper.png)과 언덕 그림(header.png)", Theme.HasPaper && Theme.Picture("header") != null);
                        SettingsForm s = app.SettingsWindow;
                        s.RefreshState();
                        s.Show();
                        s.Snapshot(Path.Combine(dir, "window-settings.png"));
                        check("설정 창 " + s.Width + "x" + s.Height + " (내용 " + s.ContentSize.Width + "x" + s.ContentSize.Height + ")", s.ContentSize.Height > 300);
                        s.Hide();
                        // 옷장: 사고, 입히고, 창을 찍는다.
                        check("옷 그림 줄 수: 옷 8 + 배지 " + Wardrobe.Badges.Length + " + 새 옷 5 = " + app.Pet.WearCount,
                            app.Pet.WearCount == 8 + Wardrobe.Badges.Length + 5 && app.Pet.WearCount == Wardrobe.SheetRows);
                        check("새 옷도 줄 번호가 있음", Wardrobe.RowsForNames("mask,bowtie,phones,shades,santa").SequenceEqual(new[] { 33, 34, 35, 36, 37 }));
                        check("옷 12가지, 값은 싼 것부터", Wardrobe.Items.Length == 12
                            && Wardrobe.Items.Select(i => i.Price).SequenceEqual(new[] { 50, 80, 100, 120, 150, 180, 250, 300, 400, 500, 600, 1000 })
                            && Wardrobe.Items.Select(i => i.Id).SequenceEqual(new[] { "scarf", "straw", "glasses", "mask", "scrubcap", "bowtie", "steth", "phones", "shades", "gradcap", "santa", "crown" }));
                        check("모자를 살 만큼 없으면 거절", !Wardrobe.Buy("straw"));
                        Wardrobe.DebugGrant(1000);
                        int coins = Wardrobe.Minis;
                        check("밀짚모자 사기", Wardrobe.Buy("straw") && Wardrobe.Minis == coins - 80 && !Wardrobe.Buy("straw"));
                        Wardrobe.ToggleWear("straw");
                        Wardrobe.ToggleWear("crown");
                        check("산 것만 입고, 펫이 따라 입음", Wardrobe.WornRows.SequenceEqual(new[] { 1 }) && app.Pet.Worn.SequenceEqual(new[] { 1 }));
                        Wardrobe.Buy("scarf"); Wardrobe.ToggleWear("scarf"); Wardrobe.Buy("glasses"); Wardrobe.ToggleWear("glasses");
                        Wardrobe.Buy("gradcap"); Wardrobe.ToggleWear("gradcap");
                        check("자리마다 하나, 목 → 얼굴 → 머리 순서", Wardrobe.WornRows.SequenceEqual(new[] { 0, 2, 5 }));
                        check("배지는 살 수 없고, 조건을 채우기 전에는 못 닮", !Wardrobe.Buy("badge4") && !Wardrobe.Owns("badge4"));
                        int capLeft = Wardrobe.DailyCap - Wardrobe.EarnedToday;
                        check("하루 상한 " + Wardrobe.DailyCap, Wardrobe.Earn(1000) == capLeft && Wardrobe.Earn(1) == 0);
                        // 과목 배지: 하루 상한은 꼬마 뱁새에만 걸리고, 맞힌 수는 계속 센다.
                        int correctBefore = Wardrobe.CorrectToday, minisBefore = Wardrobe.Minis;
                        for (int i = 0; i < Wardrobe.MedalGoal; i++) Wardrobe.Answered(true, "약리학", true);
                        check("약리학 100문제 → 약리학 배지만 받음", Wardrobe.Owns("badge4") && !Wardrobe.Owns("badge0") && Wardrobe.Minis == minisBefore);
                        check("오늘 맞힌 수 " + Wardrobe.CorrectToday, Wardrobe.CorrectToday == correctBefore + Wardrobe.MedalGoal);
                        Wardrobe.Reload();
                        check("다시 읽어도 그대로", Wardrobe.WornRows.SequenceEqual(new[] { 0, 2, 5 }) && Wardrobe.Owns("straw") && Wardrobe.Owns("badge4")
                            && Wardrobe.CorrectToday == correctBefore + Wardrobe.MedalGoal);
                        check("서버에 올릴 옷 이름 " + Wardrobe.WornNames, Wardrobe.WornNames == "scarf,glasses,gradcap"
                            && Wardrobe.RowsForNames("scarf,xx,badge4,crown").SequenceEqual(new[] { 0, 12, 6 }));
                        Wardrobe.ToggleWear("badge4");
                        check("배지를 달면 목도리는 벗음", Wardrobe.WornRows.SequenceEqual(new[] { 12, 2, 5 }) && app.Pet.Worn.SequenceEqual(new[] { 12, 2, 5 }));
                        Wardrobe.ToggleWear("scarf");
                        app.Pet.SnapshotPoses(Path.Combine(dir, "poses-dressed.png"));
                        WardrobeForm wf = app.WardrobeWindow;
                        wf.Render();
                        wf.Show();
                        wf.Snapshot(Path.Combine(dir, "window-wardrobe.png"));
                        check("옷장 창 " + wf.Width + "x" + wf.Height, wf.Height > 300);
                        // 옷 목록: 12개가 놓이고, 살 수 있는 것의 "사기"만 초록이고, 못 사는 것은 꺼져 있다.
                        List<PillButton> itemButtons = wf.ItemButtons;
                        bool buttonsOk = itemButtons.Count == Wardrobe.Items.Length;
                        for (int i = 0; buttonsOk && i < itemButtons.Count; i++)
                        {
                            WearItem it = Wardrobe.Items[i];
                            bool have = Wardrobe.Owns(it.Id), can = Wardrobe.Minis >= it.Price;
                            buttonsOk = have ? (!itemButtons[i].Primary && itemButtons[i].Enabled && itemButtons[i].Text != "사기")
                                             : (itemButtons[i].Text == "사기" && itemButtons[i].Primary == can && itemButtons[i].Enabled == can);
                        }
                        check("옷장 버튼 " + itemButtons.Count + "개: 살 수 있는 \"사기\"만 초록 (꼬마 뱁새 " + Wardrobe.Minis + ")", buttonsOk);
                        wf.Hide();
                        // 마을: 서버 없이 친구 셋을 채워 넣고 창을 찍는다.
                        VillageForm vf = app.VillageWindow;
                        vf.Show();
                        vf.DebugFill(new List<Villager>
                        {
                            new Villager { Id = "a", Name = "지우", Handle = "jiwoo", Wear = "scarf,glasses,straw", Day = Wardrobe.TodayKey, Correct = 42, StudySecs = 4500, Studying = true, SeenSecs = 30 },
                            new Villager { Id = "b", Name = "서연", Wear = "badge5,crown", Day = Wardrobe.TodayKey, StudySecs = 0, Studying = false, SeenSecs = 7200 },
                            new Villager { Id = "c", Name = "민재", Handle = "mj", Wear = "phones,shades,bowtie", Day = "2000-01-01", Correct = 5, StudySecs = 600, Studying = false, SeenSecs = 200000 },
                        });
                        vf.Snapshot(Path.Combine(dir, "window-village.png"));
                        check("마을 창 " + vf.Width + "x" + vf.Height, vf.Height > 200);
                        vf.Hide();
                        vf.DebugFill(new List<Villager>());

                        // 기록: 과목별·날짜별 숫자가 지금까지 푼 것과 맞는지, 저장했다 다시 읽어도 같은지.
                        Deck deck = app.Quiz.Deck;
                        List<Deck.TopicStat> ts = deck.TopicStats;
                        int[] todayLog;
                        deck.DayLog.TryGetValue(Wardrobe.TodayKey, out todayLog);
                        check("과목별 기록: 과목 " + ts.Count + "개, 문항 " + ts.Sum(t => t.Total) + "개, 풀어 본 문항 " + ts.Sum(t => t.Seen) + "개",
                            ts.Count == deck.Topics.Count && ts.Sum(t => t.Total) == deck.BuiltinCount && ts.Sum(t => t.Seen) >= 1
                            && ts.All(t => t.Seen <= t.Total && t.Seen <= t.Right + t.Wrong) && ts.Sum(t => t.Right + t.Wrong) == deck.TodayCount);
                        check("날짜별 기록: 오늘 " + (todayLog == null ? "없음" : todayLog[0] + "번 맞힘, " + todayLog[1] + "번 틀림"),
                            todayLog != null && todayLog[0] + todayLog[1] == deck.TodayCount && todayLog[1] >= 1 && todayLog[0] >= 5);
                        var again = new Deck();
                        int[] againLog;
                        check("기록을 다시 읽어도 그대로", again.DayLog.TryGetValue(Wardrobe.TodayKey, out againLog) && againLog.SequenceEqual(todayLog ?? new int[0])
                            && again.TopicStats.Sum(t => t.Seen) == ts.Sum(t => t.Seen));
                        var manyDays = new Dictionary<string, int[]>();
                        for (int i = 0; i < Deck.DayLogCap + 30; i++) manyDays[new DateTime(2020, 1, 1).AddDays(i).ToString("yyyy-MM-dd")] = new[] { 1, 0 };
                        Deck.TrimDayLog(manyDays);
                        check("날짜별 기록은 " + Deck.DayLogCap + "일까지 (오래된 날부터 버림)", manyDays.Count == Deck.DayLogCap && !manyDays.ContainsKey("2020-01-30") && manyDays.ContainsKey("2020-01-31"));
                        check("히트맵 색 단계", Heat.Level(0, 10) == 0 && Heat.Level(2, 10) == 1 && Heat.Level(3, 10) == 2 && Heat.Level(6, 10) == 3 && Heat.Level(9, 10) == 4
                            && Heat.Level(5, 0) == 0 && Heat.DayLevel(0) == 0 && Heat.DayLevel(9) == 1 && Heat.DayLevel(10) == 2 && Heat.DayLevel(30) == 3 && Heat.DayLevel(60) == 4
                            && Heat.ShortTopic("소아청소년과 총론") == "소아 총론");
                        StatsForm sf = app.StatsWindow;
                        sf.Render();
                        sf.Show();
                        sf.Snapshot(Path.Combine(dir, "window-stats.png"));
                        string statsBad = Theme.FitProblem(sf);
                        check("기록 창 " + sf.ContentSize.Width + "x" + sf.ContentSize.Height + (statsBad == null ? "" : " — " + statsBad), sf.ContentSize.Height > 300 && statsBad == null);
                        sf.Hide();
                        SubjectsForm subj = app.SubjectsWindow;
                        subj.Reload();
                        subj.Show();
                        subj.Snapshot(Path.Combine(dir, "window-subjects.png"));
                        check("과목 창 " + subj.Width + "x" + subj.Height, subj.Height > 200);
                        subj.Hide();

                        // 업데이트: 버전 견주기, 안내 파일 읽기, 받은 zip 다루기, 실행 파일 바꾸기 (네트워크는 쓰지 않는다).
                        check("버전 견주기", Updater.IsNewer("0.10.0", "0.9.9") && !Updater.IsNewer("0.4.0", "0.4.0") && !Updater.IsNewer("0.3.9", "0.4")
                            && Updater.IsNewer("0.4.1", "0.4") && !Updater.IsNewer("", "0.1") && Updater.IsNewer("1", "0.99.99"));
                        string sha = new string('a', 64);
                        Func<string, string, string> manifest = (url, hash) =>
                            "{\"mac\":{\"version\":\"1\",\"url\":\"https://github.com/Yunseong-Ko/loading-dose/releases/download/x/Omogi-Mac.zip\",\"sha256\":\"" + sha + "\"},"
                            + "\"windows\":{\"version\":\"9.1\",\"url\":\"" + url + "\",\"sha256\":\"" + hash + "\",\"notes\":\"새 옷\"}}";
                        string goodUrl = "https://github.com/Yunseong-Ko/loading-dose/releases/download/omogi-v0.5.0/Omogi-Windows.zip";
                        UpdateRelease parsed = Updater.Parse(manifest(goodUrl, sha.ToUpperInvariant()));
                        check("업데이트 안내 파일: 올바른 것은 읽음", parsed != null && parsed.Version == "9.1" && parsed.Url == goodUrl && parsed.Sha256 == sha && parsed.Notes == "새 옷");
                        check("업데이트 안내 파일: 엉뚱한 주소·형식은 버림", Updater.Parse(manifest("https://example.com/a.zip", sha)) == null
                            && Updater.Parse(manifest("https://github.com/Someone-Else/x/releases/download/a/Omogi-Windows.zip", sha)) == null
                            && Updater.Parse(manifest("https://github.com/Yunseong-Ko/../Someone-Else/x.zip", sha)) == null
                            && Updater.Parse(manifest("http://github.com/Yunseong-Ko/loading-dose/a.zip", sha)) == null
                            && Updater.Parse(manifest(goodUrl, "abc")) == null && Updater.Parse(manifest(goodUrl, new string('z', 64))) == null
                            && Updater.Parse("{\"mac\":{}}") == null && Updater.Parse("[1,2]") == null && Updater.Parse("") == null);
                        string updir = Path.Combine(dir, "update-test");
                        Directory.CreateDirectory(updir);
                        var fakeExe = new byte[4096];
                        fakeExe[0] = (byte)'M'; fakeExe[1] = (byte)'Z'; fakeExe[100] = 7;
                        Action<string, string[], byte[]> makeZip = (path, names, bytes) =>
                        {
                            using (FileStream f = File.Create(path))
                            using (var zip = new System.IO.Compression.ZipArchive(f, System.IO.Compression.ZipArchiveMode.Create))
                                foreach (string n in names)
                                    using (Stream w = zip.CreateEntry(n).Open()) w.Write(bytes, 0, bytes.Length);
                        };
                        string zipOk = Path.Combine(updir, "ok.zip"), zipNone = Path.Combine(updir, "none.zip"), zipEvil = Path.Combine(updir, "evil.zip"), zipText = Path.Combine(updir, "text.zip");
                        makeZip(zipOk, new[] { "읽어 주세요.txt", "Omogi.exe" }, fakeExe);
                        makeZip(zipNone, new[] { "Other.exe" }, fakeExe);
                        makeZip(zipEvil, new[] { "../Omogi.exe", "Omogi.exe" }, fakeExe);
                        makeZip(zipText, new[] { "Omogi.exe" }, new byte[4096]);
                        string outExe = Path.Combine(updir, "fresh.exe");
                        check("받은 zip 에서 Omogi.exe 꺼내기", Updater.ExtractExe(zipOk, outExe) == null && File.ReadAllBytes(outExe).SequenceEqual(fakeExe));
                        check("Omogi.exe 가 없거나, 폴더 밖을 가리키거나, 실행 파일이 아니면 버림", Updater.ExtractExe(zipNone, Path.Combine(updir, "a.exe")) != null
                            && Updater.ExtractExe(zipEvil, Path.Combine(updir, "b.exe")) != null && Updater.ExtractExe(zipText, Path.Combine(updir, "c.exe")) != null
                            && Updater.ExtractExe(Path.Combine(updir, "missing.zip"), Path.Combine(updir, "d.exe")) != null);
                        string hashFile = Path.Combine(updir, "abc.txt");
                        File.WriteAllBytes(hashFile, Encoding.ASCII.GetBytes("abc"));
                        check("SHA-256 계산", Updater.Sha256Hex(hashFile) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
                        string running = Path.Combine(updir, "Running.exe");
                        File.WriteAllText(running, "old");
                        File.WriteAllText(running + ".old", "older");
                        string swapProblem = Updater.Swap(running, outExe);
                        check("실행 파일 바꾸기: 예전 것은 .old 로, 새 것은 제자리에" + (swapProblem == null ? "" : " — " + swapProblem), swapProblem == null
                            && File.ReadAllBytes(running).SequenceEqual(fakeExe) && File.ReadAllText(running + ".old") == "old" && !File.Exists(running + ".new"));
                        check("바꿀 새 파일이 없으면 지금 파일은 그대로", Updater.Swap(running, Path.Combine(updir, "nope.exe")) != null && File.ReadAllBytes(running).SequenceEqual(fakeExe));

                        // 설정 창: 배율을 바꿔 가며 새로 만들어, 글자가 제 칸보다 크거나 항목이 겹치거나 칸 밖으로 나가지 않는지 본다.
                        // 넉넉한 화면(1920x1040)에서는 기본 배치여야 하고 스크롤이 없어야 한다.
                        float real = Dpi.K;
                        Action<string, float, Rectangle?, Func<SettingsForm, bool>, string> settingsAt = (label, k, area, extra, file) =>
                        {
                            Dpi.Force(k);
                            Dpi.TestArea = area;
                            using (var t = new SettingsForm(app))
                            {
                                string bad = t.LayoutProblem();
                                check("설정 창 배치 — " + label + " (내용 " + t.ContentSize.Width + "x" + t.ContentSize.Height + (t.Compact ? ", 넓은 배치" : "") + (t.Scrolls ? ", 스크롤" : "") + ")"
                                    + (bad == null ? "" : " — " + bad), bad == null && !t.TogglesOverlap && t.ToggleCount == app.Toggles.Count && extra(t));
                                if (file != null) { t.Show(); t.Snapshot(Path.Combine(dir, file)); t.Hide(); }
                            }
                        };
                        var roomy = new Rectangle(0, 0, 1920, 1040);
                        var laptop = new Rectangle(0, 0, 1366, 768);
                        settingsAt("배율 100%", 1f, roomy, t => !t.Scrolls && !t.Compact, "window-settings-100.png");
                        settingsAt("배율 125%", 1.25f, roomy, t => !t.Scrolls && !t.Compact, "window-settings-125.png");
                        settingsAt("배율 150%", 1.5f, roomy, t => !t.Scrolls, "window-settings-150.png");
                        settingsAt("배율 175%", 1.75f, roomy, t => !t.Scrolls, "window-settings-175.png");
                        // 작은 노트북 화면(작업 영역 1366x768): 150% 에서도 스크롤 없이 다 들어가야 한다.
                        settingsAt("배율 100%, 화면 1366x768", 1f, laptop, t => !t.Scrolls, null);
                        settingsAt("배율 125%, 화면 1366x768", 1.25f, laptop, t => !t.Scrolls, null);
                        settingsAt("배율 150%, 화면 1366x768: 스크롤 없이 들어감", 1.5f, laptop,
                            t => !t.Scrolls && t.ContentSize.Height + Dpi.S(40) <= 768 && t.ContentSize.Width <= 1366, "window-settings-150-768.png");
                        settingsAt("배율 175%, 화면 1366x768 (스크롤은 허용)", 1.75f, laptop, t => true, "window-settings-175-768.png");
                        // 새 버전 알림 카드가 뜬 모습 (네트워크 없이 상태만 바꾼다).
                        Updater.DebugSet(UpdateState.Available, new UpdateRelease { Version = "9.9.9", Url = goodUrl, Sha256 = sha, Notes = "새 옷 다섯 가지와 기록 창" });
                        settingsAt("새 버전 알림 (배율 100%)", 1f, roomy, t => !t.Scrolls, "window-settings-update.png");
                        settingsAt("새 버전 알림 (배율 150%, 화면 1366x768)", 1.5f, laptop, t => !t.Scrolls, "window-settings-update-150-768.png");
                        Updater.DebugSet(UpdateState.Failed, null, "업데이트를 확인하지 못했어요. 인터넷 연결을 확인해 주세요.");
                        settingsAt("업데이트 실패 알림 (배율 125%)", 1.25f, roomy, t => !t.Scrolls, "window-settings-update-failed.png");
                        Updater.DebugSet(UpdateState.Idle, null);
                        Dpi.TestArea = null;
                        Dpi.Force(real);
                        var forms = new[]
                        {
                            new KeyValuePair<string, Form>("window-compose.png", app.LetterWindows.ComposeForm),
                            new KeyValuePair<string, Form>("window-inbox.png", app.LetterWindows.InboxForm),
                            new KeyValuePair<string, Form>("window-friends.png", app.LetterWindows.FriendsForm),
                        };
                        foreach (var kv in forms)
                        {
                            Form f = kv.Value;
                            f.Show();
                            using (var bmp = new Bitmap(f.Width, f.Height))
                            {
                                f.DrawToBitmap(bmp, new Rectangle(0, 0, f.Width, f.Height));
                                bmp.Save(Path.Combine(dir, kv.Key), ImageFormat.Png);
                            }
                            check("창 그리기 " + kv.Key + " " + f.Width + "x" + f.Height, f.Width > 200 && f.Height > 150);
                            f.Hide();
                        }
                    }
                    catch (Exception e) { check("창 그리기 중 오류: " + e, false); }
                    probe = new Form { Text = "probe", StartPosition = FormStartPosition.Manual, Bounds = new Rectangle(60, 420, 360, 160) };
                    probe.Controls.Add(new Button { Text = "보내기", Bounds = new Rectangle(20, 20, 140, 40) });
                    probe.Controls.Add(new Button { Text = "응답 중지", Bounds = new Rectangle(180, 20, 140, 40) });
                    probe.Show();
                });
                after(700, () =>
                {
                    IntPtr h = probe.Handle;
                    Scanner.FindStop(h, (found, label, count, ms) =>
                    {
                        scan = "found=" + found + " label=\"" + label + "\" 버튼 " + count + "개 ms=" + ms;
                        dump = Scanner.Dump(h);
                    });
                });
                after(4000, () =>
                {
                    check("화면 요소 판독: " + (scan ?? "응답 없음"), scan != null && scan.StartsWith("found=True"));
                    report.AppendLine("판독 목록:");
                    report.AppendLine(dump ?? "(없음)");
                });
                // 마지막 문제: 답변이 도착해도 풀던 문제는 닫히지 않고 남는다. 답하면 해설을 읽을 시간을 두고 접힌다.
                after(300, () =>
                {
                    try { if (probe != null) probe.Close(); } catch { }
                    QuizForm ui = app.Quiz.Ui;
                    ui.StartCard(Screen.PrimaryScreen.WorkingArea);
                    check("답변을 기다리는 카드 표시", ui.CanAnswer && !ui.Standalone && ui.HeadText.StartsWith("답변 생성 중"));
                    ui.MarkDone(12);
                    double left = ui.DebugCloseIn;
                    check("답변이 와도 풀던 문제는 남음 (" + left.ToString("0.0") + "초 뒤에 닫힘): " + ui.HeadText,
                        ui.CanAnswer && left > QuizForm.LastQuestionGrace - 5 && left <= QuizForm.LastQuestionGrace
                        && ui.HeadText == "답변 도착 · 12초 — 이 문제까지 풀고 닫혀요");
                    ui.Snapshot(Path.Combine(dir, "card-4-last.png"));
                    ui.Answer(!ui.CurrentAnswer);
                    left = ui.DebugCloseIn;
                    check("마지막 문제에 답하면 해설을 읽을 시간 (" + left.ToString("0.0") + "초)을 두고 접힘",
                        !ui.CanAnswer && ui.IsOpen && left > QuizForm.LastAnswerLinger - 2 && left <= QuizForm.LastAnswerLinger && ui.HeadText == "답변 도착 · 12초");
                    ui.Snapshot(Path.Combine(dir, "card-5-last-answered.png"));
                    // 이미 답한 뒤에 답변이 도착한 경우도 같은 시간을 둔다.
                    ui.StartCard(Screen.PrimaryScreen.WorkingArea);
                    ui.Answer(!ui.CurrentAnswer);
                    ui.MarkDone(20);
                    left = ui.DebugCloseIn;
                    check("답한 뒤에 답변이 오면 " + QuizForm.LastAnswerLinger + "초 뒤에 접힘 (" + left.ToString("0.0") + "초)",
                        ui.IsOpen && left > QuizForm.LastAnswerLinger - 2 && left <= QuizForm.LastAnswerLinger);
                    ui.HideCard();
                });

                int at = 0;
                var timer = new WinTimer { Interval = steps[0].Key };
                timer.Tick += (s, e) =>
                {
                    timer.Stop();
                    try { steps[at].Value(); }
                    catch (Exception ex) { check("단계 " + (at + 1) + " 실행 중 오류: " + ex, false); }
                    at++;
                    if (at >= steps.Count)
                    {
                        try { if (app != null) app.Quit(); } catch { }
                        Application.ExitThread();
                        return;
                    }
                    timer.Interval = steps[at].Key;
                    timer.Start();
                };
                Application.ThreadException += (s, e) => check("처리되지 않은 오류: " + e.Exception, false);
                timer.Start();
                Application.Run();
            }
            catch (Exception ex)
            {
                check("오류: " + ex, false);
            }
            report.AppendLine(ok ? "결과: 통과" : "결과: 실패");
            File.WriteAllText(Path.Combine(dir, "result.txt"), report.ToString(), new UTF8Encoding(false));
            return ok ? 0 : 1;
        }
    }

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            int at = Array.IndexOf(args, "--selftest");
            if (at >= 0) return SelfTest.Run(at + 1 < args.Length ? args[at + 1] : "selftest");

            // 업데이트로 방금 바뀐 실행 파일이면, 예전 앱이 꺼질 때까지 잠깐 기다린다 (안 그러면 "이미 켜져 있음"으로 보고 끝나 버린다).
            if (Array.IndexOf(args, "--after-update") >= 0)
            {
                for (int i = 0; i < 75; i++)
                {
                    bool free;
                    using (var probe = new Mutex(false, "Omogi.SingleInstance", out free))
                    {
                        if (free) break;
                    }
                    Thread.Sleep(200);
                }
            }
            bool created;
            using (var mutex = new Mutex(true, "Omogi.SingleInstance", out created))
            using (var wake = new EventWaitHandle(false, EventResetMode.AutoReset, "Omogi.ShowSettings"))
            {
                if (!created)
                {
                    wake.Set();     // 이미 켜져 있으면 그쪽의 설정 창을 띄우고 끝낸다
                    return 0;
                }
                Ui.Init();
                Application.ThreadException += (s, e) => Log.Write("오류: " + e.Exception);
                AppDomain.CurrentDomain.UnhandledException += (s, e) => Log.Write("치명적 오류: " + e.ExceptionObject);
                var app = new TrayApp();
                var listener = new Thread(() =>
                {
                    while (true)
                    {
                        try { wake.WaitOne(); } catch { return; }
                        Ui.Post(() => app.ShowSettings());
                    }
                }) { IsBackground = true };
                listener.Start();
                Application.Run(app);
                GC.KeepAlive(mutex);
            }
            return 0;
        }
    }
}
