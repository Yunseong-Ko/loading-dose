// Omogi — 화면에 사는 작은 뱁새 (Windows 트레이 앱). Mac 판 omogi/main.swift 에 해당한다.
// 펫(Pet.cs), O/X 퀴즈(Quiz.cs), 친구와 주고받는 편지(Letters.cs, Server.cs)를 묶고, 트레이 메뉴와 창(Hub.cs) 하나를 만든다.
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
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;
using WinTimer = System.Windows.Forms.Timer;

namespace Omogi
{
    // 켜져 있는 설정 하나 (설정 화면과 메뉴가 같이 쓴다)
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
        public readonly FocusGuard Focus;
        readonly NotifyIcon tray = new NotifyIcon();
        readonly ContextMenuStrip menu = new ContextMenuStrip();
        readonly ToolStripMenuItem statusItem = new ToolStripMenuItem("") { Enabled = false };
        readonly ToolStripMenuItem inboxItem = new ToolStripMenuItem("편지함…");
        readonly ToolStripMenuItem startupItem = new ToolStripMenuItem("Windows 를 켤 때 같이 실행");
        readonly List<KeyValuePair<Toggle, ToolStripMenuItem>> toggleItems = new List<KeyValuePair<Toggle, ToolStripMenuItem>>();
        public readonly List<Toggle> Toggles = new List<Toggle>();
        // 창은 하나(hub)이고, 아래 것들은 그 안에서 갈아 끼우는 화면이다. 처음 열 때 만든다.
        HubForm hub;
        HomePage home;
        SettingsPage settings;
        SubjectsPage subjects;
        WardrobePage wardrobe;
        readonly ToolStripMenuItem wardrobeItem = new ToolStripMenuItem("옷장…");
        readonly ToolStripMenuItem studyItem = new ToolStripMenuItem("공부 시작");
        VillagePage villagePage;
        StatsPage stats;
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
            Focus = new FocusGuard(Pet);
            Letters.OnNewLetter = name => Village.LetterArrived(name);
            LetterWindows.Open = Open;
            Pet.OnMailOpen = () => Open(PageId.Letters);
            Letters.Changed += RefreshWindow;
            // 입은 옷을 펫에 입히고, 옷장이 바뀔 때마다 다시 입힌다.
            Pet.SetWear(Wardrobe.WornRows);
            Wardrobe.Changed += () =>
            {
                if (!Pet.Worn.SequenceEqual(Wardrobe.WornRows)) Pet.SetWear(Wardrobe.WornRows);
                RefreshWindow();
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
                Title = "집중 모드", MenuTitle = "집중 모드 — 유튜브·인스타그램을 열면 오모기가 닫음",
                Note = "브라우저에서 유튜브·인스타그램을 열면 날아가 탭을 닫습니다.",
                Get = () => Settings.FocusOn,
                Flip = () =>
                {
                    Settings.FocusOn = !Settings.FocusOn;
                    Log.Write("집중 모드 " + (Settings.FocusOn ? "켬" : "끔"));
                },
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
            Quiz.OnAnswered = RefreshWindow;
            Study.Changed += () =>
            {
                Pet.Studying = Study.Studying;
                RefreshWindow();
            };
            Pet.Studying = Study.Studying;

            BuildMenu();
            Letters.Start();
            Village.Start();
            Quiz.Start();
            Focus.Start();
            // 새 버전이 나왔는지 알아본다 (알리기만 한다). 자체 점검에서는 네트워크를 쓰지 않는다.
            Updater.Quit = Quit;
            Updater.Changed += RefreshMenu;
            Updater.Changed += RefreshWindow;
            if (!SelfTest.Running) Updater.Start();
            Wardrobe.Progress = () =>
            {
                List<Deck.TopicStat> st = Quiz.Deck.TopicStats;
                return new[] { st.Sum(t => t.Seen), st.Sum(t => t.Total) };
            };
            Log.Write("──── 실행 v" + AppInfo.Version + " 문제=" + Quiz.Deck.BuiltinCount + "+" + Quiz.Deck.OwnCount
                + " server=" + (Server.Shared != null) + " OS=" + Environment.OSVersion.Version);
            Pet.Start();

            // 처음 켰을 때는 창을 보여 준다 (트레이 아이콘이 ^ 안에 숨어 안 보이는 PC 가 많다).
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
            updateItem.Click += (s, e) => { if (Updater.State == UpdateState.Available) { Open(PageId.Home); Updater.Install(); } };
            menu.Items.Add(updateItem);
            menu.Items.Add(new ToolStripSeparator());
            for (int i = 0; i < Toggles.Count; i++)
            {
                Toggle t = Toggles[i];
                var item = new ToolStripMenuItem(t.MenuTitle);
                item.Click += (s, e) => FlipToggle(t);
                toggleItems.Add(new KeyValuePair<Toggle, ToolStripMenuItem>(t, item));
                if (i == 3) menu.Items.Add(new ToolStripSeparator());
                menu.Items.Add(item);
            }
            menu.Items.Add("지금 한 문제 풀기", null, (s, e) => Quiz.SolveOne());
            menu.Items.Add("O/X 과목 고르기…", null, (s, e) => Open(PageId.Subjects));
            menu.Items.Add("내 문제 편집…", null, (s, e) => EditOwn());
            menu.Items.Add("내 문제 다시 읽기", null, (s, e) => { Quiz.Deck.LoadOwn(); Notify("내 문제 " + Quiz.Deck.OwnCount + "개를 읽었습니다."); });
            menu.Items.Add("기록…", null, (s, e) => Open(PageId.Stats));
            wardrobeItem.Click += (s, e) => Open(PageId.Wardrobe);
            menu.Items.Add(wardrobeItem);
            studyItem.Click += (s, e) => ToggleStudy();
            menu.Items.Add(studyItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("편지 쓰기…", null, (s, e) => Open(PageId.Compose));
            inboxItem.Click += (s, e) => Open(PageId.Letters);
            menu.Items.Add(inboxItem);
            menu.Items.Add("친구…", null, (s, e) => Open(PageId.Friends));
            menu.Items.Add("마을…", null, (s, e) => Open(PageId.Village));
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Omogi 창 열기…", null, (s, e) => Open(PageId.Home));
            menu.Items.Add("설정…", null, (s, e) => Open(PageId.Settings));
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
            updateCheckItem.Click += (s, e) => { Open(PageId.Settings); Updater.Check(); };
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
            RefreshWindow();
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

        // ── 창 하나와 그 안의 화면들 ──
        /// 창 (없으면 만든다)
        public HubForm Hub
        {
            get
            {
                if (hub == null || hub.IsDisposed) hub = new HubForm(Page, () => Letters.UnreadCount);
                return hub;
            }
        }

        static bool Alive(Control c) { return c != null && !c.IsDisposed; }

        /// 화면을 내준다 (없으면 만든다).
        PagePanel Page(PageId id)
        {
            switch (id)
            {
                case PageId.Home: return HomePage;
                case PageId.Stats: return StatsPage;
                case PageId.Wardrobe: return WardrobePage;
                case PageId.Village: return VillagePage;
                case PageId.Letters: return LetterWindows.InboxPage;
                case PageId.Compose: return LetterWindows.ComposePage;
                case PageId.Friends: return LetterWindows.FriendsPage;
                case PageId.Subjects: return SubjectsPage;
                default: return SettingsPage;
            }
        }

        /// 창을 앞으로 가져와 이 화면을 보여 준다. 메뉴·펫·버튼이 모두 이것으로 화면을 연다.
        public void Open(PageId id) { Hub.Open(id); }

        /// 켜져 있는 앱을 다시 실행했을 때, 트레이 아이콘을 두 번 눌렀을 때: 홈 화면을 연다.
        public void ShowSettings() { Open(PageId.Home); }

        /// 홈이나 설정 화면이 보이고 있으면 지금 상태로 다시 그리고, 메뉴의 새 편지 수도 고친다.
        void RefreshWindow()
        {
            if (!Alive(hub)) return;
            hub.RefreshNav();
            if (Alive(home) && home.Visible) home.RefreshState();
            if (Alive(settings) && settings.Visible) settings.RefreshState();
        }

        public HomePage HomePage { get { if (!Alive(home)) home = new HomePage(this); return home; } }
        public SettingsPage SettingsPage { get { if (!Alive(settings)) settings = new SettingsPage(this); return settings; } }
        public SubjectsPage SubjectsPage { get { if (!Alive(subjects)) subjects = new SubjectsPage(Quiz.Deck); return subjects; } }
        public WardrobePage WardrobePage { get { if (!Alive(wardrobe)) wardrobe = new WardrobePage(Pet); return wardrobe; } }
        public StatsPage StatsPage { get { if (!Alive(stats)) stats = new StatsPage(Quiz.Deck); return stats; } }
        public VillagePage VillagePage { get { if (!Alive(villagePage)) villagePage = new VillagePage(Village, Pet); return villagePage; } }

        public void ToggleStudy()
        {
            if (Study.Studying) Study.Stop(); else Study.Start();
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

        /// 진단 기록 파일을 메모장으로 연다 (설정 화면의 "진단 기록" 버튼).
        public void OpenLog() { OpenInNotepad(Log.FilePath); }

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
                sb.AppendLine("집중 모드: " + (Settings.FocusOn ? "켬" : "끔"));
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
            try { if (Alive(hub)) hub.Hide(); } catch { }
            try { Study.Stop(); } catch { }      // 공부 중에 끄면 지금까지 센 시간을 적어 둔다
            Quiz.Stop();
            Focus.Stop();
            Pet.Stop();
            ExitThread();
        }
    }

    // ───────────────────────── 화면 배율 ─────────────────────────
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

        [DllImport("user32.dll")]
        static extern uint GetDpiForWindow(IntPtr hwnd);

        /// 이 창이 놓인 모니터의 배율 (Windows 10 1607 이전이면 0).
        public static float WindowK(Control c)
        {
            try { return c != null && c.IsHandleCreated ? GetDpiForWindow(c.Handle) / 96f : 0f; }
            catch { return 0f; }
        }

        /// 진단 기록용 한 줄: 창이 놓인 모니터의 배율과 앱이 쓰는 배율이 다르면 글자와 칸이 어긋날 수 있다.
        public static string Describe(Control c)
        {
            float w = WindowK(c);
            string screens = "";
            try { screens = string.Join(", ", Screen.AllScreens.Select(sc => sc.Bounds.Width + "x" + sc.Bounds.Height + (sc.Primary ? "(주)" : ""))); } catch { }
            return "앱 배율 " + (int)Math.Round(K * 100) + "%, 창이 놓인 모니터 배율 " + (w > 0 ? (int)Math.Round(w * 100) + "%" : "알 수 없음")
                + ", 모니터 " + screens + (w > 0 && Math.Abs(w - K) > 0.01f ? " — 배율이 달라 어긋날 수 있음" : "");
        }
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
            int chrome = TestArea != null || f == null ? S(40) : Math.Max(0, f.Height - f.ClientSize.Height);
            return Math.Max(S(200), WorkArea(f).Height - chrome - S(12));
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

    /// 홈 화면 맨 위의 그림 띠: 언덕 그림(header.png)을 너비에 맞춰 부드럽게 늘여 깔고, 하늘 위에 이름을 쓰고,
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

    // ───────────────────────── 설정 화면 ─────────────────────────
    // 켜고 끄는 것들과 버전·업데이트·진단 기록·종료만 둔다. (자주 쓰는 버튼은 홈 화면에, 다른 화면으로 가는 길은 위쪽 메뉴에 있다.)
    // 위에서부터 쌓아 내려가며 놓는다: 글자마다 실제 글꼴·배율로 재서 그 높이만큼 내려가므로,
    // 글꼴이나 배율이 달라도 글자가 잘리거나 겹치지 않는다. 화면 크기도 그렇게 잰 내용에서 나온다.
    sealed class SettingsPage : PagePanel
    {
        readonly TrayApp app;
        readonly List<PillCheck> boxes = new List<PillCheck>();
        bool refreshing, pending;
        string built = "";

        public Size ContentSize { get { return Size; } }

        public SettingsPage(TrayApp app)
        {
            this.app = app;
            Text = "설정";
            Build();
        }

        public override void WillShow() { Build(); }

        // ── 지금 보여 줄 글자들 ──
        static string CheckTitleFor(UpdateState state)
        {
            switch (state)
            {
                case UpdateState.Checking: return "확인 중…";
                case UpdateState.UpToDate: return "최신 버전";
                case UpdateState.Available: return "업데이트";
                case UpdateState.Downloading: return "받는 중…";
                default: return "업데이트 확인";
            }
        }

        /// 바닥 줄 왼쪽의 글: 보통은 버전, 업데이트에 실패했으면 그 까닭.
        string Status
        {
            get
            {
                if (Updater.State == UpdateState.Failed && !string.IsNullOrEmpty(Updater.Error)) return Updater.Error;
                return "v" + AppInfo.Version + "  ·  @hi20010205";
            }
        }

        string Signature()
        {
            return string.Join("|", new[] { Status, Updater.State.ToString(), Dpi.K.ToString(), Dpi.TestArea.ToString() });
        }

        void Clear()
        {
            foreach (Control c in Controls.Cast<Control>().ToList())
            {
                Controls.Remove(c);
                c.Dispose();
            }
            boxes.Clear();
            CheckButton = null;
        }

        /// 지금 상태에 맞게 화면을 처음부터 다시 놓는다.
        public void Build()
        {
            if (IsDisposed) return;
            SuspendLayout();
            try
            {
                Clear();
                Size = Lay();
                built = Signature();
            }
            finally { ResumeLayout(false); }
            SyncChecks();
            Invalidate();
        }

        T Put<T>(T c, int x, int y) where T : Control { c.Location = new Point(x, y); Controls.Add(c); return c; }

        /// 컨트롤을 만들어 놓고, 내용 전체의 크기를 돌려준다.
        Size Lay()
        {
            int pad = Dpi.S(40), gap = Dpi.S(8);

            // 바닥 줄의 버튼들을 먼저 만들어서 잰다 (너비가 모자라면 화면을 그만큼 넓힌다).
            var check = new PillButton(CheckTitleFor(Updater.State), UpdateTapped) { Small = true, Primary = Updater.State == UpdateState.Available };
            check.Enabled = Updater.State != UpdateState.Checking && Updater.State != UpdateState.Downloading;
            Size checkNeed = new[] { UpdateState.Idle, UpdateState.Checking, UpdateState.UpToDate, UpdateState.Available, UpdateState.Downloading }
                .Select(st => new PillButton(CheckTitleFor(st)) { Small = true }.TextNeed())
                .Aggregate((a, b) => new Size(Math.Max(a.Width, b.Width), Math.Max(a.Height, b.Height)));
            check.Size = new Size(Math.Max(Dpi.S(104), checkNeed.Width), Math.Max(Dpi.S(30), checkNeed.Height));
            CheckButton = check;
            var log = new PillButton("진단 기록", () => app.OpenLog()) { Small = true };
            log.Fit(Dpi.S(96), check.Height);
            var quit = new PillButton("Omogi 종료", () => app.Quit()) { Small = true };
            quit.Fit(Dpi.S(96), check.Height);
            int buttonsW = check.Width + gap + log.Width + gap + quit.Width;
            bool failed = Updater.State == UpdateState.Failed && !string.IsNullOrEmpty(Updater.Error);
            Txt version = Theme.Text(Status, 8.25f, false, Theme.Ink3);

            int inner = Dpi.S(HubForm.BaseW) - pad * 2;
            // 버전 글자는 다 보이게 한다. 실패한 까닭은 길 수 있으니 남는 자리에서 … 으로 줄인다.
            if (!failed) inner = Math.Max(inner, version.Width + Dpi.S(12) + buttonsW);
            else version.Within(Math.Max(Dpi.S(60), inner - Dpi.S(12) - buttonsW));
            int W = inner + pad * 2, y = Dpi.S(20);

            // 켜고 끄기: 제목과 설명을 한 컨트롤이 그리고, 설명은 너비에 맞춰 줄을 바꾼다.
            var tag = Put(new TagLabel("켜고 끄기"), pad, y);
            y += tag.Height + Dpi.S(10);
            foreach (Toggle each in app.Toggles)
            {
                Toggle toggle = each;
                var box = new PillCheck(toggle.Title, toggle.Note);
                box.Fit(inner);
                box.CheckedChanged += (s, e) => { if (!refreshing) app.FlipToggle(toggle); };
                boxes.Add(box);
                Put(box, pad, y);
                y += box.Height + Dpi.S(6);
            }
            y += Dpi.S(8);

            // 바닥: 버전, 업데이트 확인, 진단 기록, 종료
            Controls.Add(Theme.Line(0, y, W));
            y += Dpi.S(2) + Dpi.S(10);
            int barH = Math.Max(version.Height, check.Height);
            Put(version, pad, y + Math.Max(0, (barH - Dpi.S(3) - version.Height) / 2));
            Put(check, pad + inner - buttonsW, y + (barH - check.Height) / 2);
            Put(log, check.Right + gap, y + (barH - log.Height) / 2);
            Put(quit, log.Right + gap, y + (barH - quit.Height) / 2);
            y += barH + Dpi.S(14);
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

        /// 켜고 끈 상태를 맞춘다. 버튼 글자가 바뀌었으면 화면을 다시 놓는다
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

        // 자체 점검용: 글자가 제 칸보다 크거나 칸 밖으로 나간 항목이 있으면 그 이름을 돌려준다.
        public string LayoutProblem() { return Theme.FitProblem(this); }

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

        /// 자체 점검용: 바닥 줄의 업데이트 버튼
        public PillButton CheckButton { get; private set; }
    }

    // ───────────────────────── O/X 과목 고르기 ─────────────────────────
    // 홈 화면의 "과목 고르기" 로 들어온다. 과목 목록은 이 화면 안에서 스크롤한다 (목록 높이는 창에 들어가는 만큼).
    sealed class SubjectsPage : PagePanel
    {
        readonly Deck deck;
        readonly Panel list = new Panel();
        readonly Txt count;
        readonly PillButton allOn, allOff;
        bool loading;

        public SubjectsPage(Deck deck)
        {
            this.deck = deck;
            Text = "O/X 과목 고르기";
            count = Theme.Text("국시 대비 기본 문항 — 켜 둔 문항 0000개", 9f, false, Theme.Ink2);
            allOn = new PillButton("모두 켜기", () => { deck.PackOff.Clear(); deck.SaveState(); Reload(); }) { Small = true };
            allOff = new PillButton("모두 끄기", () => { deck.PackOff = new HashSet<string>(deck.Topics); deck.SaveState(); Reload(); }) { Small = true };
            list.AutoScroll = true;
            list.BackColor = Theme.Panel;
            list.BorderStyle = BorderStyle.None;
            Controls.AddRange(new Control[] { count, list, allOn, allOff });
            Arrange();
        }

        public override void WillShow() { Reload(); }

        // 글자와 버튼을 지금 배율로 다시 재서 놓는다. 목록은 창에 들어가는 만큼만 높게 잡는다.
        void Arrange()
        {
            int pad = Dpi.S(16), W = Dpi.S(380);
            count.Font = Theme.Ui(9f);
            count.Fit();
            count.Location = new Point(pad + Dpi.S(2), Dpi.S(14));
            allOn.Small = true;
            allOff.Small = true;
            allOn.Fit(Dpi.S(100), Dpi.S(30));
            allOff.Fit(Dpi.S(100), Dpi.S(30));
            int top = count.Bottom + Dpi.S(10);
            int listH = Math.Max(Dpi.S(160), Math.Min(Dpi.S(424), HubForm.PageRoom - top - Dpi.S(12) - allOn.Height - Dpi.S(14)));
            list.Bounds = new Rectangle(pad, top, W - pad * 2, listH);
            allOn.Location = new Point(pad, list.Bottom + Dpi.S(12));
            allOff.Location = new Point(allOn.Right + Dpi.S(8), allOn.Top);
            Size = new Size(W, allOn.Bottom + Dpi.S(14));
        }

        void UpdateCount()
        {
            count.Text = "국시 대비 기본 문항 — 켜 둔 문항 " + deck.PackCount + "개";
            count.Fit();
        }

        public void Reload()
        {
            loading = true;
            SuspendLayout();
            Arrange();
            ResumeLayout(false);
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
    }

    // 빌드 서버(Windows)에서 돌리는 자체 점검: 펫·카드·편지 잠금·키 감지·화면 요소 판독을 실제로 실행해 본다.
    // 실제 Claude·ChatGPT 앱과의 연동, 서버와 주고받기, 사람이 집어 던지는 느낌은 여기서 확인되지 않는다.
    static class SelfTest
    {
        /// 자체 점검 중인지 (네트워크를 쓰는 일은 하지 않는다)
        public static bool Running;

        /// 복습 간격·틀린 문제 노트·목표: 이 기능 전의 state.json 을 빈 폴더에 두고, 그대로 읽히는지와 규칙을 본다.
        static void CheckReview(Action<string, bool> check, string dir)
        {
            Func<int[], bool, bool, int[]> next = (prev, right, before) => Deck.NextReview(prev, right, before, 100);
            Func<int[], int, int, bool> same = (r, step, day) => r.Length == 2 && r[0] == step && r[1] == day;
            check("복습 간격: 틀리면 내일, 맞히면 3→7→14→30→60일, 때가 되기 전에는 그대로",
                same(next(null, false, false), 0, 101) && same(next(new[] { 4, 200 }, false, true), 0, 101)
                && same(next(new[] { 0, 100 }, true, true), 1, 103) && same(next(new[] { 1, 100 }, true, true), 2, 107)
                && same(next(new[] { 2, 99 }, true, true), 3, 114) && same(next(new[] { 4, 100 }, true, true), 5, 160)
                && same(next(new[] { 5, 100 }, true, true), 5, 160) && same(next(new[] { 1, 102 }, true, true), 1, 102)
                && same(next(null, true, false), 2, 107) && same(next(null, true, true), 1, 103));
            Func<int, string> ago = n => DateTime.Now.Date.AddDays(-n).ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
            check("연속 기록: 오늘 포함, 오늘 아직이면 어제까지, 거르면 0",
                Deck.StreakOf(new Dictionary<string, int[]> { { ago(0), new[] { 1, 0 } }, { ago(1), new[] { 0, 1 } }, { ago(3), new[] { 1, 1 } } }, DateTime.Now) == 2
                && Deck.StreakOf(new Dictionary<string, int[]> { { ago(1), new[] { 0, 1 } }, { ago(2), new[] { 2, 2 } } }, DateTime.Now) == 2
                && Deck.StreakOf(new Dictionary<string, int[]> { { ago(2), new[] { 1, 0 } } }, DateTime.Now) == 0);

            string real = Config.Dir;
            try
            {
                Config.Dir = Path.Combine(dir, "data-old");
                Directory.CreateDirectory(Config.Dir);
                var blank = new Deck();
                Card first = blank.Pick(), second = blank.Pick();
                string file = Path.Combine(Config.Dir, "state.json");
                // 0.5.0 이 쓰던 칸만 있는 파일
                File.WriteAllText(file, Json.Write(new Dictionary<string, object>
                {
                    { "packOff", new List<string>() },
                    { "day", ago(0) },
                    { "dayDone", 7 },
                    { "streak", 3 },
                    { "stats", new Dictionary<string, int[]> { { first.Q, new[] { 4, 1 } }, { second.Q, new[] { 0, 3 } } } },
                    { "dayLog", new Dictionary<string, int[]> { { ago(0), new[] { 5, 2 } }, { ago(1), new[] { 4, 4 } } } },
                }), new UTF8Encoding(false));
                var old = new Deck();
                List<Deck.WrongItem> note = old.WrongNote;
                check("예전 기록이 그대로 읽힘 (오늘 " + old.TodayCount + ", 연속 정답 " + old.Streak + ", " + old.DayStreak + "일 연속, 목표 " + old.DailyGoal + ")",
                    old.TodayCount == 7 && old.Streak == 3 && old.DayStreak == 2 && old.DailyGoal == 20 && old.TopicStats.Sum(t => t.Right) == 4 && old.TopicStats.Sum(t => t.Wrong) == 4
                    && note.Count == 1 && note[0].Card.Q == second.Q && note[0].InDays == null && note[0].Wrong == 3);
                old.Record(first, false);
                old.DailyGoal = 50;
                var saved = new Deck();
                note = saved.WrongNote;
                bool early = false;
                for (int i = 0; i < 300; i++) if (saved.Pick().Q == first.Q) early = true;
                check("틀리면 노트에 들어가고 내일 다시, 저장했다 읽어도 같고, 때가 되기 전에는 내지 않음",
                    note.Count == 2 && note[0].Card.Q == first.Q && note[0].InDays == 1 && saved.DailyGoal == 50 && saved.TodayCount == 8 && saved.DayLog[ago(1)].SequenceEqual(new[] { 4, 4 }) && !early);

                // 때가 된 문제: 자주 나오고, 맞히면 노트에서 빠진다.
                IDictionary<string, object> j = Json.Parse(File.ReadAllText(file, Encoding.UTF8));
                j["review"] = new Dictionary<string, int[]> { { first.Q, new[] { 1, Deck.DayNumber(DateTime.Now) } } };
                File.WriteAllText(file, Json.Write(j), new UTF8Encoding(false));
                var due = new Deck();
                int hits = 0;
                for (int i = 0; i < 400; i++) if (due.Pick().Q == first.Q) hits++;
                due.Record(first, true);
                check("때가 된 문제는 자주 나오고 (400번 중 " + hits + "), 두 번째로 맞히면 노트에서 빠짐", hits > 80 && hits < 200 && due.WrongNote.All(w => w.Card.Q != first.Q));
            }
            finally { Config.Dir = real; }
        }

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
                Settings.Welcomed = true;        // 첫 실행 때 뜨는 창이 화면을 가리지 않게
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
                int studied = 0, chaseActed = 0, chaseDone = 0;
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
                    app.Pet.Chase(new PointF(screen.Width / 2f, 200), () => chaseActed++, () => chaseDone++);
                });
                // 편지를 문 채로 탭을 닫으러 갔다 와도 편지는 그대로 물고 있다.
                after(5000, () =>
                {
                    note("편지를 문 채로 갔다 온 뒤: " + app.Pet.DebugState);
                    check("편지를 물고 있다가 탭을 닫으러 갔다 와도 편지를 물고 있음 (" + chaseActed + ", " + chaseDone + ")",
                        chaseActed == 1 && chaseDone == 1 && app.Pet.ModeName == "Mail" && app.Pet.IsHoldingMail && app.Pet.DebugState.Contains("bubble=True"));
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
                        // 창 하나: 화면마다 창을 따로 띄우지 않고, 창(hub) 하나 안에서 화면을 갈아 끼운다.
                        // see: 화면을 열고 그림으로 남긴 뒤, 창의 짜임이 어긋났으면 그 까닭을 돌려준다 (괜찮으면 null).
                        HubForm hub = app.Hub;
                        Func<PageId, string, string> see = (id, file) =>
                        {
                            app.Open(id);
                            if (file != null) hub.Snapshot(Path.Combine(dir, file));
                            return hub.Problem();
                        };
                        string hubBad = see(PageId.Home, "window-home.png");
                        HomePage hp = app.HomePage;
                        string homeBad = Theme.FitProblem(hp);
                        check("메뉴 일곱 칸: " + string.Join(" · ", hub.NavTitles), hub.NavTitles.Length == 7
                            && hub.NavTitles.Take(4).SequenceEqual(new[] { "홈", "기록", "옷장", "마을" }) && hub.NavTitles[4].StartsWith("편지")
                            && hub.NavTitles.Skip(5).SequenceEqual(new[] { "친구", "설정" }));
                        check("홈 화면 " + hp.Width + "x" + hp.Height + ", 메뉴 불 \"" + hub.NavLit + "\"" + (hubBad == null ? "" : " — " + hubBad) + (homeBad == null ? "" : " — " + homeBad),
                            hubBad == null && homeBad == null && hub.ShownPage == hp && hub.Current == PageId.Home && hub.NavLit == "홈" && hp.Height > 200
                            && !hp.BannerShown && hp.QuickTitles.Length == 3 && hp.QuickTitles[0] == "문제 풀기" && hp.QuickTitles[1] == "과목 고르기");
                        hubBad = see(PageId.Settings, "window-settings.png");
                        SettingsPage s = app.SettingsPage;
                        string settingsBad = s.LayoutProblem();
                        check("설정 화면 " + s.ContentSize.Width + "x" + s.ContentSize.Height + ", 메뉴 불 \"" + hub.NavLit + "\"" + (hubBad == null ? "" : " — " + hubBad) + (settingsBad == null ? "" : " — " + settingsBad),
                            hubBad == null && settingsBad == null && hub.ShownPage == s && hub.NavLit == "설정" && s.ContentSize.Height > 150
                            && !s.TogglesOverlap && s.ToggleCount == app.Toggles.Count
                            && s.CheckButton != null && s.CheckButton.Text == "업데이트 확인" && s.CheckButton.Enabled && !s.CheckButton.Primary);
                        check("창은 하나: 화면을 바꿔도 같은 창", app.Hub == hub && hub.ShownPage == s && !hp.Visible);
                        string dpiLine = Dpi.Describe(hub);
                        note("배율 진단: " + dpiLine);
                        check("배율 진단 한 줄을 만들 수 있음", dpiLine.StartsWith("앱 배율 ") && Dpi.WindowK(hub) > 0);
                        // 옷장: 사고, 입히고, 화면을 찍는다.
                        check("옷 그림 줄 수: 옷 8 + 배지 " + Wardrobe.Badges.Length + " + 새 옷 5 = " + app.Pet.WearCount,
                            app.Pet.WearCount == 8 + Wardrobe.Badges.Length + 5 && app.Pet.WearCount == Wardrobe.SheetRows);
                        check("새 옷도 줄 번호가 있음", Wardrobe.RowsForNames("mask,bowtie,phones,shades,santa").SequenceEqual(new[] { 33, 34, 35, 36, 37 }));
                        check("옷 12가지, 값은 싼 것부터 (11개 합 5390, 왕관은 살 수 없음)", Wardrobe.Items.Length == 12
                            && Wardrobe.Items.Select(i => i.Price).SequenceEqual(new[] { 50, 100, 150, 220, 300, 400, 520, 650, 800, 1000, 1200, 0 })
                            && Wardrobe.Items.Select(i => i.Id).SequenceEqual(new[] { "scarf", "straw", "glasses", "mask", "scrubcap", "bowtie", "steth", "phones", "shades", "gradcap", "santa", "crown" }));
                        check("모자를 살 만큼 없으면 거절", !Wardrobe.Buy("straw"));
                        Wardrobe.DebugGrant(2000);
                        int coins = Wardrobe.Minis;
                        check("밀짚모자 사기", Wardrobe.Buy("straw") && Wardrobe.Minis == coins - 100 && !Wardrobe.Buy("straw"));
                        Func<int[]> realProgress = Wardrobe.Progress;
                        Wardrobe.Progress = () => new[] { 2819, 2820 };
                        check("왕관은 살 수 없고, 한 문항이라도 남으면 없음", !Wardrobe.Buy("crown") && !Wardrobe.Owns("crown"));
                        Wardrobe.Progress = () => new[] { 2820, 2820 };
                        check("전 문항을 풀면 왕관을 받음", Wardrobe.Owns("crown"));
                        Wardrobe.Progress = realProgress;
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
                        // 기록 파일이 깨져 있으면: 0 에서 다시 시작하더라도, 덮어쓰기 전에 깨진 파일을 옆에 남긴다.
                        {
                            string wpath = Path.Combine(Config.Dir, "wardrobe.json");
                            byte[] good = File.ReadAllBytes(wpath);
                            string kept = SafeFile.KeptName(wpath);
                            if (File.Exists(kept)) File.Delete(kept);
                            File.WriteAllText(wpath, "{\"minis\": 12, \"owned\": [\"scarf\"");      // 쓰다 만 파일
                            Wardrobe.Reload();
                            bool startedEmpty = Wardrobe.Minis == 0;
                            Wardrobe.Earn(1);
                            check("깨진 옷장 파일: 덮어쓰기 전에 옆에 남김 (" + Path.GetFileName(kept) + "), 새 파일은 올바름",
                                startedEmpty && File.Exists(kept) && File.ReadAllText(kept).StartsWith("{\"minis\": 12")
                                && Json.Parse(File.ReadAllText(wpath)) != null && !File.Exists(wpath + ".tmp"));
                            File.WriteAllBytes(wpath, good);
                            File.Delete(kept);
                            Wardrobe.Reload();
                            check("되돌린 옷장 파일 다시 읽기", Wardrobe.Owns("straw") && Wardrobe.WornRows.SequenceEqual(new[] { 0, 2, 5 }));
                        }
                        // 편지 파일도 같은 길로 쓴다: 읽지 못한 편지 파일은 덮어쓰기 전에 옆에 남는다 (서버에서는 이미 지운 편지라 되찾을 곳이 없다).
                        {
                            string lpath = Path.Combine(Config.Dir, "letters-selftest.json");
                            File.WriteAllText(lpath, "{\"inbox\": [{\"id\": \"A\"");
                            SafeFile.Failed(lpath);
                            LetterFiles.WriteJson(lpath, new Dictionary<string, object> { { "inbox", new List<object>() } });
                            string lkept = SafeFile.KeptName(lpath);
                            check("깨진 편지 파일: 덮어쓰기 전에 옆에 남김", File.Exists(lkept) && File.ReadAllText(lkept).StartsWith("{\"inbox\": [{\"id\"")
                                && Json.Parse(File.ReadAllText(lpath)) != null);
                            File.Delete(lpath); File.Delete(lkept);
                        }
                        // 날이 바뀌면: 어제 상한(150)을 다 채웠어도 오늘은 다시 받고, 오늘 맞힌 수도 0 에서 시작한다. 모은 꼬마 뱁새는 그대로.
                        {
                            string wpath = Path.Combine(Config.Dir, "wardrobe.json");
                            byte[] good = File.ReadAllBytes(wpath);
                            File.WriteAllText(wpath, "{\"minis\": 7, \"day\": \"2000-01-01\", \"dayCount\": " + Wardrobe.DailyCap + ", \"cday\": \"2000-01-01\", \"ccount\": 40}");
                            Wardrobe.Reload();
                            bool fresh = Wardrobe.EarnedToday == 0 && Wardrobe.CorrectToday == 0 && Wardrobe.Minis == 7;
                            int got = Wardrobe.Earn(5);
                            check("날이 바뀌면 하루 상한이 다시 참 (어제 " + Wardrobe.DailyCap + "마리 → 오늘 " + got + "마리 받음, 모은 수 " + Wardrobe.Minis + ")",
                                fresh && got == 5 && Wardrobe.EarnedToday == 5 && Wardrobe.Minis == 12);
                            File.WriteAllBytes(wpath, good);
                            Wardrobe.Reload();
                        }
                        check("서버에 올릴 옷 이름 " + Wardrobe.WornNames, Wardrobe.WornNames == "scarf,glasses,gradcap"
                            && Wardrobe.RowsForNames("scarf,xx,badge4,crown").SequenceEqual(new[] { 0, 12, 6 }));
                        Wardrobe.ToggleWear("badge4");
                        check("배지를 달면 목도리는 벗음", Wardrobe.WornRows.SequenceEqual(new[] { 12, 2, 5 }) && app.Pet.Worn.SequenceEqual(new[] { 12, 2, 5 }));
                        Wardrobe.ToggleWear("scarf");
                        app.Pet.SnapshotPoses(Path.Combine(dir, "poses-dressed.png"));
                        WardrobePage wf = app.WardrobePage;
                        wf.SelectTab(0);
                        hubBad = see(PageId.Wardrobe, "window-wardrobe.png");
                        int ownedNow = Wardrobe.Items.Count(i => Wardrobe.Owns(i.Id)), badgesNow = Wardrobe.Badges.Count(i => Wardrobe.Owns(i.Id));
                        check("옷장 화면 " + wf.Width + "x" + wf.Height + ", 메뉴 불 \"" + hub.NavLit + "\", 탭 " + string.Join(" | ", wf.TabTitles) + (hubBad == null ? "" : " — " + hubBad),
                            hubBad == null && hub.ShownPage == wf && hub.NavLit == "옷장" && wf.Height > 300 && wf.Tab == 0 && wf.TabLit == 0
                            && wf.TabTitles.SequenceEqual(new[] { "옷 " + ownedNow + "/" + Wardrobe.Items.Length, "과목 배지 " + badgesNow + "/" + Wardrobe.Badges.Length })
                            && wf.BadgeButtons.Count == 0);
                        note("옷장 화면 글자 점검: " + (Theme.FitProblem(wf) ?? "문제 없음"));
                        // 옷 목록: 12개가 놓이고, 살 수 있는 것의 "사기"만 초록이고, 못 사는 것은 꺼져 있다.
                        List<PillButton> itemButtons = wf.ItemButtons;
                        bool buttonsOk = itemButtons.Count == Wardrobe.Items.Length;
                        for (int i = 0; buttonsOk && i < itemButtons.Count; i++)
                        {
                            WearItem it = Wardrobe.Items[i];
                            bool have = Wardrobe.Owns(it.Id), can = it.Price > 0 && Wardrobe.Minis >= it.Price;
                            buttonsOk = have ? (!itemButtons[i].Primary && itemButtons[i].Enabled && itemButtons[i].Text != "사기")
                                             : it.Price == 0 ? (itemButtons[i].Text == "잠김" && !itemButtons[i].Primary && !itemButtons[i].Enabled)
                                             : (itemButtons[i].Text == "사기" && itemButtons[i].Primary == can && itemButtons[i].Enabled == can);
                        }
                        check("옷장 버튼 " + itemButtons.Count + "개: 살 수 있는 \"사기\"만 초록 (꼬마 뱁새 " + Wardrobe.Minis + ")", buttonsOk);
                        // 과목 배지 탭으로 바꾸면 옷 목록은 사라지고 배지만 보인다 (한 번에 하나만).
                        wf.SelectTab(1);
                        hubBad = hub.Problem();
                        hub.Snapshot(Path.Combine(dir, "window-wardrobe-badges.png"));
                        check("옷장 탭 바꾸기: 과목 배지 " + wf.BadgeButtons.Count + "칸만 보임 (" + wf.Width + "x" + wf.Height + ")" + (hubBad == null ? "" : " — " + hubBad),
                            hubBad == null && wf.Tab == 1 && wf.TabLit == 1 && wf.ItemButtons.Count == 0 && wf.BadgeButtons.Count == Wardrobe.Badges.Length);
                        note("과목 배지 탭 글자 점검: " + (Theme.FitProblem(wf) ?? "문제 없음"));
                        wf.SelectTab(0);
                        check("옷장 탭 되돌리기: 옷 " + wf.ItemButtons.Count + "개만 보임", wf.Tab == 0 && wf.TabLit == 0 && wf.ItemButtons.Count == Wardrobe.Items.Length
                            && wf.BadgeButtons.Count == 0 && hub.Problem() == null);
                        // 마을: 서버 없이 친구 셋을 채워 넣고 화면을 찍는다.
                        VillagePage vf = app.VillagePage;
                        app.Open(PageId.Village);
                        vf.DebugFill(new List<Villager>
                        {
                            new Villager { Id = "a", Name = "지우", Handle = "jiwoo", Wear = "scarf,glasses,straw", Day = Wardrobe.TodayKey, Correct = 42, StudySecs = 4500, Studying = true, SeenSecs = 30 },
                            new Villager { Id = "b", Name = "서연", Wear = "badge5,crown", Day = Wardrobe.TodayKey, StudySecs = 0, Studying = false, SeenSecs = 7200 },
                            new Villager { Id = "c", Name = "민재", Handle = "mj", Wear = "phones,shades,bowtie", Day = "2000-01-01", Correct = 5, StudySecs = 600, Studying = false, SeenSecs = 200000 },
                        });
                        hubBad = hub.Problem();
                        hub.Snapshot(Path.Combine(dir, "window-village.png"));
                        check("마을 화면 " + vf.Width + "x" + vf.Height + ", 메뉴 불 \"" + hub.NavLit + "\"" + (hub.Scrolls ? ", 스크롤" : "") + (hubBad == null ? "" : " — " + hubBad),
                            hubBad == null && hub.ShownPage == vf && hub.NavLit == "마을" && vf.Height > 200);
                        vf.DebugFill(new List<Villager>());
                        check("마을 화면이 낮아지면 창도 따라감 (" + vf.Width + "x" + vf.Height + ")", hub.Problem() == null);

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
                        StatsPage sf = app.StatsPage;
                        sf.SelectTab(0);
                        hubBad = see(PageId.Stats, "window-stats.png");
                        string statsBad = Theme.FitProblem(sf);
                        check("기록 화면 " + sf.ContentSize.Width + "x" + sf.ContentSize.Height + ", 메뉴 불 \"" + hub.NavLit + "\", 탭 " + string.Join(" | ", sf.TabTitles)
                            + (hubBad == null ? "" : " — " + hubBad) + (statsBad == null ? "" : " — " + statsBad),
                            hubBad == null && statsBad == null && hub.ShownPage == sf && hub.NavLit == "기록" && sf.ContentSize.Height > 300
                            && sf.Tab == 0 && sf.TabLit == 0 && sf.TabTitles.SequenceEqual(new[] { "과목별", "날짜별", "틀린 문제" }) && sf.TopicHeatCount == 1 && sf.DayHeatCount == 0);
                        // 날짜별 탭으로 바꾸면 과목별 히트맵은 사라지고 날짜별만 보인다.
                        sf.SelectTab(1);
                        hubBad = hub.Problem();
                        statsBad = Theme.FitProblem(sf);
                        hub.Snapshot(Path.Combine(dir, "window-stats-days.png"));
                        check("기록 탭 바꾸기: 날짜별만 보임 (" + sf.ContentSize.Width + "x" + sf.ContentSize.Height + ")" + (hubBad == null ? "" : " — " + hubBad) + (statsBad == null ? "" : " — " + statsBad),
                            hubBad == null && statsBad == null && sf.Tab == 1 && sf.TabLit == 1 && sf.TopicHeatCount == 0 && sf.DayHeatCount == 1 && sf.ContentSize.Height > 150);
                        // 틀린 문제 탭: 위에서 틀린 문제가 모여 있다.
                        sf.SelectTab(2);
                        hubBad = hub.Problem();
                        statsBad = Theme.FitProblem(sf);
                        hub.Snapshot(Path.Combine(dir, "window-stats-wrong.png"));
                        check("틀린 문제 노트 " + deck.WrongNote.Count + "개, 홈 \"" + deck.GoalLine + "\"" + (hubBad == null ? "" : " — " + hubBad) + (statsBad == null ? "" : " — " + statsBad),
                            hubBad == null && statsBad == null && sf.Tab == 2 && sf.TabLit == 2 && deck.WrongNote.Count >= 1 && deck.DayStreak == 1 && sf.TopicHeatCount == 0 && sf.DayHeatCount == 0);
                        CheckReview(check, dir);
                        sf.SelectTab(0);
                        check("기록 탭 되돌리기: 과목별만 보임", sf.Tab == 0 && sf.TopicHeatCount == 1 && sf.DayHeatCount == 0 && hub.Problem() == null);
                        // 과목 고르기: 홈에 딸린 화면이라 메뉴는 "홈" 에 불이 켜진다.
                        SubjectsPage subj = app.SubjectsPage;
                        hubBad = see(PageId.Subjects, "window-subjects.png");
                        check("과목 고르기 화면 " + subj.Width + "x" + subj.Height + ", 메뉴 불 \"" + hub.NavLit + "\"" + (hubBad == null ? "" : " — " + hubBad),
                            hubBad == null && hub.ShownPage == subj && hub.Current == PageId.Subjects && hub.NavLit == "홈" && subj.Height > 200);
                        // 편지: 편지함, 편지 쓰기(메뉴는 "편지" 에 불), 친구. 편지 쓰기의 "친구 추가…" 는 친구 화면으로, 편지함의 "편지 쓰기" 는 편지 쓰기로 간다.
                        InboxPage inboxPage = app.LetterWindows.InboxPage;
                        ComposePage composePage = app.LetterWindows.ComposePage;
                        FriendsPage friendsPage = app.LetterWindows.FriendsPage;
                        hubBad = see(PageId.Letters, "window-letters.png");
                        check("편지 화면 " + inboxPage.Width + "x" + inboxPage.Height + ", 메뉴 불 \"" + hub.NavLit + "\"" + (hubBad == null ? "" : " — " + hubBad),
                            hubBad == null && hub.ShownPage == inboxPage && hub.NavLit.StartsWith("편지") && inboxPage.Width > 200 && inboxPage.Height > 150
                            && inboxPage.Controls.OfType<PillButton>().Count(b => b.Text == "편지 쓰기" && b.Primary) == 1);
                        inboxPage.Write();
                        hubBad = hub.Problem();
                        hub.Snapshot(Path.Combine(dir, "window-compose.png"));
                        check("편지 쓰기 화면 " + composePage.Width + "x" + composePage.Height + ": 같은 창에서 열리고 메뉴 불은 \"" + hub.NavLit + "\"" + (hubBad == null ? "" : " — " + hubBad),
                            hubBad == null && hub.ShownPage == composePage && hub.Current == PageId.Compose && hub.NavLit.StartsWith("편지") && !inboxPage.Visible
                            && composePage.Width > 200 && composePage.Height > 150);
                        // 편지 쓰기 입력: 실제 키 입력(SendInput)으로 영문·한글·Enter 를 쳐서 입력 칸에 그대로 들어가는지 본다.
                        {
                            TextBox ed = composePage.EditorBox;
                            ed.Text = "";
                            note("편지 쓰기를 연 직후 앞에 있는 창이 이 창인가: " + (Native.GetForegroundWindow() == hub.Handle)
                                + ", 입력 칸 포커스: " + ed.Focused);
                            Native.SetForegroundWindow(hub.Handle);
                            composePage.FocusEditor();
                            TestKeys.Pump(300);
                            bool front = Native.GetForegroundWindow() == hub.Handle;
                            int sent = TestKeys.Type("abc 안녕") + TestKeys.Key(0x0D) + TestKeys.Type("x");
                            TestKeys.Pump(600);
                            string typed = ed.Text.Replace("\r\n", "\\n");
                            note("편지 입력 칸에 들어간 글: \"" + typed + "\", 보낸 입력 " + sent + "개, 앞 창 " + front);
                            check("편지 쓰기: 키보드로 친 영문·한글·줄바꿈이 입력 칸에 들어감",
                                front && ed.Text == "abc 안녕\r\nx" && !composePage.CounterText.StartsWith("0 /"));
                            ed.Text = "";
                        }
                        composePage.AddFriend();
                        hubBad = hub.Problem();
                        hub.Snapshot(Path.Combine(dir, "window-friends.png"));
                        check("친구 화면 " + friendsPage.Width + "x" + friendsPage.Height + ": 편지 쓰기의 \"친구 추가…\" 로 열림, 메뉴 불 \"" + hub.NavLit + "\"" + (hubBad == null ? "" : " — " + hubBad),
                            hubBad == null && hub.ShownPage == friendsPage && hub.Current == PageId.Friends && hub.NavLit == "친구"
                            && friendsPage.Width > 200 && friendsPage.Height > 150);
                        composePage.Sent();
                        check("편지를 맡긴 뒤에는 편지함으로 돌아감", hub.ShownPage == inboxPage && hub.Current == PageId.Letters && hub.Problem() == null);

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

                        // 업데이트 버튼을 끝까지 누르기: 이 컴퓨터 안의 작은 서버(127.0.0.1)가 zip 을 내주고,
                        // 설정 화면의 "업데이트" 버튼을 누르면 받기 → 해시 확인 → 풀기 → 실행 파일 바꾸기 → 다시 열기 신호까지 가는지 본다.
                        // 진짜 실행 파일 대신 점검 폴더의 가짜 Omogi.exe 를 바꾸고, 다시 열지는 않는다.
                        {
                            byte[] newExe = new byte[4096];
                            newExe[0] = (byte)'M'; newExe[1] = (byte)'Z';
                            for (int i = 2; i < newExe.Length; i++) newExe[i] = (byte)(i % 251);
                            byte[] zipBytes;
                            using (var ms = new MemoryStream())
                            {
                                using (var za = new System.IO.Compression.ZipArchive(ms, System.IO.Compression.ZipArchiveMode.Create, true))
                                using (Stream es = za.CreateEntry("Omogi-Windows/Omogi.exe").Open())
                                    es.Write(newExe, 0, newExe.Length);
                                zipBytes = ms.ToArray();
                            }
                            string zipHash;
                            using (var sha2 = System.Security.Cryptography.SHA256.Create())
                                zipHash = string.Concat(sha2.ComputeHash(zipBytes).Select(b => b.ToString("x2")));
                            var listener = new System.Net.Sockets.TcpListener(System.Net.IPAddress.Loopback, 0);
                            listener.Start();
                            int port = ((System.Net.IPEndPoint)listener.LocalEndpoint).Port;
                            var serve = new Thread(() =>
                            {
                                try
                                {
                                    for (int k = 0; k < 4; k++)
                                    {
                                        using (System.Net.Sockets.TcpClient c = listener.AcceptTcpClient())
                                        using (System.Net.Sockets.NetworkStream ns = c.GetStream())
                                        {
                                            var head = new StringBuilder();
                                            var one = new byte[1];
                                            while (!head.ToString().EndsWith("\r\n\r\n") && ns.Read(one, 0, 1) == 1) head.Append((char)one[0]);
                                            byte[] top = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nContent-Type: application/zip\r\nContent-Length: " + zipBytes.Length + "\r\nConnection: close\r\n\r\n");
                                            ns.Write(top, 0, top.Length);
                                            ns.Write(zipBytes, 0, zipBytes.Length);
                                        }
                                    }
                                }
                                catch { }
                            }) { IsBackground = true };
                            serve.Start();
                            string fakeDir = Path.Combine(dir, "update-e2e");
                            Directory.CreateDirectory(fakeDir);
                            string fakeRunning = Path.Combine(fakeDir, "Omogi.exe");
                            File.WriteAllText(fakeRunning, "old app");
                            if (File.Exists(fakeRunning + ".old")) File.Delete(fakeRunning + ".old");
                            string restarted = null;
                            Updater.TestExe = fakeRunning;
                            Updater.TestRestart = e2 => restarted = e2;
                            string url = "http://127.0.0.1:" + port + "/Omogi-Windows.zip";
                            Func<string, UpdateState> press = hash =>
                            {
                                Updater.DebugSet(UpdateState.Available, new UpdateRelease { Version = "9.9.9", Url = url, Sha256 = hash, Notes = "" });
                                app.Open(PageId.Settings);
                                SettingsPage sp = app.SettingsPage;
                                if (sp.CheckButton == null || sp.CheckButton.Text != "업데이트") return UpdateState.Idle;
                                sp.CheckButton.PerformClick();
                                var until = DateTime.Now.AddSeconds(20);
                                while (DateTime.Now < until && (Updater.State == UpdateState.Available || Updater.State == UpdateState.Downloading)) TestKeys.Pump(100);
                                TestKeys.Pump(200);
                                return Updater.State;
                            };
                            UpdateState badState = press(new string('0', 64));
                            check("업데이트 버튼: 해시가 다르면 설치하지 않고 실패 알림 (" + badState + ": " + Updater.Error + ")",
                                badState == UpdateState.Failed && File.ReadAllText(fakeRunning) == "old app" && restarted == null);
                            UpdateState goodState = press(zipHash);
                            bool swapped = File.Exists(fakeRunning) && File.ReadAllBytes(fakeRunning).SequenceEqual(newExe);
                            check("업데이트 버튼: 받고, 확인하고, 실행 파일을 바꾸고, 다시 열기 신호까지 (" + goodState + (Updater.Error == null ? "" : ": " + Updater.Error) + ")",
                                swapped && restarted == fakeRunning && File.Exists(fakeRunning + ".old") && File.ReadAllText(fakeRunning + ".old") == "old app");
                            Updater.TestExe = null;
                            Updater.TestRestart = null;
                            Updater.DebugSet(UpdateState.Idle, null);
                            try { listener.Stop(); } catch { }
                        }

                        // 홈·설정 화면: 배율을 바꿔 가며 다시 놓아, 글자가 제 칸보다 크거나 항목이 겹치거나 칸 밖으로 나가지 않는지 본다.
                        // 넉넉한 화면(1920x1040)에서는 스크롤이 없어야 한다.
                        float real = Dpi.K;
                        Action<string, PageId, float, Rectangle?, Func<bool>, string> pageAt = (label, id, k, area, extra, file) =>
                        {
                            Dpi.Force(k);
                            Dpi.TestArea = area;
                            app.Open(id);
                            PagePanel p = hub.ShownPage;
                            string bad = hub.Problem() ?? Theme.FitProblem(p);
                            check(label + " (내용 " + p.Width + "x" + p.Height + (hub.Scrolls ? ", 스크롤" : "") + ")" + (bad == null ? "" : " — " + bad), bad == null && extra());
                            if (file != null) hub.Snapshot(Path.Combine(dir, file));
                        };
                        Func<bool> noScroll = () => !hub.Scrolls;
                        Func<bool> any = () => true;
                        Func<bool> togglesOk = () => !s.TogglesOverlap && s.ToggleCount == app.Toggles.Count;
                        var roomy = new Rectangle(0, 0, 1920, 1040);
                        var laptop = new Rectangle(0, 0, 1366, 768);
                        pageAt("홈 화면 배치 — 배율 100%", PageId.Home, 1f, roomy, () => !hub.Scrolls && hp.ArtHeight == Dpi.S(176), "window-home-100.png");
                        pageAt("홈 화면 배치 — 배율 125%", PageId.Home, 1.25f, roomy, () => !hub.Scrolls && hp.ArtHeight == Dpi.S(176), "window-home-125.png");
                        pageAt("홈 화면 배치 — 배율 150%", PageId.Home, 1.5f, roomy, noScroll, "window-home-150.png");
                        pageAt("홈 화면 배치 — 배율 175%", PageId.Home, 1.75f, roomy, noScroll, "window-home-175.png");
                        pageAt("설정 화면 배치 — 배율 100%", PageId.Settings, 1f, roomy, () => !hub.Scrolls && togglesOk(), "window-settings-100.png");
                        pageAt("설정 화면 배치 — 배율 125%", PageId.Settings, 1.25f, roomy, () => !hub.Scrolls && togglesOk(), "window-settings-125.png");
                        pageAt("설정 화면 배치 — 배율 150%", PageId.Settings, 1.5f, roomy, () => !hub.Scrolls && togglesOk(), "window-settings-150.png");
                        pageAt("설정 화면 배치 — 배율 175%", PageId.Settings, 1.75f, roomy, () => !hub.Scrolls && togglesOk(), "window-settings-175.png");
                        // 작은 노트북 화면(작업 영역 1366x768): 150% 에서도 스크롤 없이 다 들어가야 한다 (홈은 머리 그림을 낮춰서 맞춘다).
                        pageAt("홈 화면 배치 — 배율 100%, 화면 1366x768", PageId.Home, 1f, laptop, noScroll, null);
                        pageAt("홈 화면 배치 — 배율 125%, 화면 1366x768", PageId.Home, 1.25f, laptop, noScroll, null);
                        pageAt("홈 화면 배치 — 배율 150%, 화면 1366x768: 스크롤 없이 들어감", PageId.Home, 1.5f, laptop,
                            () => !hub.Scrolls && hp.Height + Dpi.S(HubForm.NavH) + Dpi.S(40) <= 768 && hp.Width <= 1366, "window-home-150-768.png");
                        pageAt("홈 화면 배치 — 배율 175%, 화면 1366x768 (스크롤은 허용)", PageId.Home, 1.75f, laptop, any, "window-home-175-768.png");
                        pageAt("설정 화면 배치 — 배율 100%, 화면 1366x768", PageId.Settings, 1f, laptop, () => !hub.Scrolls && togglesOk(), null);
                        pageAt("설정 화면 배치 — 배율 125%, 화면 1366x768", PageId.Settings, 1.25f, laptop, () => !hub.Scrolls && togglesOk(), null);
                        pageAt("설정 화면 배치 — 배율 150%, 화면 1366x768: 스크롤 없이 들어감", PageId.Settings, 1.5f, laptop,
                            () => !hub.Scrolls && togglesOk() && s.ContentSize.Height + Dpi.S(HubForm.NavH) + Dpi.S(40) <= 768 && s.ContentSize.Width <= 1366, "window-settings-150-768.png");
                        pageAt("설정 화면 배치 — 배율 175%, 화면 1366x768 (스크롤은 허용)", PageId.Settings, 1.75f, laptop, togglesOk, "window-settings-175-768.png");
                        // 마우스 휠: 화면이 길어 스크롤할 때, 화면 위 여러 자리에서 휠을 굴리면 내려가고 다시 올라와야 한다.
                        // 낮은 화면(1366x520)과 150% 배율로 설정 화면이 스크롤하게 만든 뒤, 진짜 휠 입력(SendInput)을 보낸다.
                        {
                            Dpi.Force(1.5f);
                            Dpi.TestArea = new Rectangle(0, 0, 1366, 520);
                            app.Open(PageId.Settings);
                            check("휠 점검 준비: 낮은 화면에서 설정 화면이 스크롤함 (" + s.ContentSize + ")", hub.Scrolls);
                            if (!hub.Scrolls) { }
                            else
                            {
                                Native.SetForegroundWindow(hub.Handle);
                                Rectangle st = hub.StageOnScreen;
                                var spots = new[] { new Point(st.Left + st.Width / 2, st.Top + st.Height / 2), new Point(st.Left + Dpi.S(30), st.Top + Dpi.S(30)), new Point(st.Right - Dpi.S(40), st.Bottom - Dpi.S(30)) };
                                foreach (Point spot in spots)
                                {
                                    Cursor.Position = spot;
                                    TestKeys.Pump(150);
                                    int y0 = hub.ScrollY;
                                    TestKeys.Wheel(-3);
                                    TestKeys.Pump(400);
                                    int y1 = hub.ScrollY;
                                    TestKeys.Wheel(3);
                                    TestKeys.Pump(400);
                                    int y2 = hub.ScrollY;
                                    check("휠 스크롤 (" + (spot.X - st.Left) + "," + (spot.Y - st.Top) + "): 내리면 " + y0 + "→" + y1 + ", 올리면 →" + y2,
                                        y1 > y0 && y2 < y1);
                                }
                            }
                            Dpi.TestArea = null;
                            Dpi.Force(real);
                        }
                        // 새 버전 알림 카드가 홈에 뜬 모습 (네트워크 없이 상태만 바꾼다). 설정 화면의 버튼도 "업데이트" 로 바뀐다.
                        Updater.DebugSet(UpdateState.Available, new UpdateRelease { Version = "9.9.9", Url = goodUrl, Sha256 = sha, Notes = "새 옷 다섯 가지와 기록 창" });
                        pageAt("새 버전 알림 (홈, 배율 100%)", PageId.Home, 1f, roomy, () => !hub.Scrolls && hp.BannerShown && hp.BannerAction == "업데이트", "window-home-update.png");
                        pageAt("새 버전 알림 (홈, 배율 150%, 화면 1366x768)", PageId.Home, 1.5f, laptop, () => !hub.Scrolls && hp.BannerShown && hp.BannerAction == "업데이트", "window-home-update-150-768.png");
                        pageAt("새 버전이 있으면 설정의 버튼이 초록 \"업데이트\"", PageId.Settings, 1f, roomy,
                            () => !hub.Scrolls && s.CheckButton != null && s.CheckButton.Text == "업데이트" && s.CheckButton.Primary && s.CheckButton.Enabled, "window-settings-update.png");
                        Updater.DebugSet(UpdateState.Failed, null, "업데이트를 확인하지 못했어요. 인터넷 연결을 확인해 주세요.");
                        pageAt("업데이트 실패 알림 (홈, 배율 125%)", PageId.Home, 1.25f, roomy, () => !hub.Scrolls && hp.BannerShown && hp.BannerAction == "다시 확인", "window-home-update-failed.png");
                        Updater.DebugSet(UpdateState.Downloading, null);
                        pageAt("받는 중 알림 (홈, 배율 100%): 버튼 없는 카드", PageId.Home, 1f, roomy, () => !hub.Scrolls && hp.BannerShown && hp.BannerAction == "", null);
                        pageAt("받는 중에는 설정의 버튼이 꺼진 \"받는 중…\"", PageId.Settings, 1f, roomy,
                            () => s.CheckButton != null && s.CheckButton.Text == "받는 중…" && !s.CheckButton.Enabled, null);
                        Updater.DebugSet(UpdateState.Idle, null);
                        Dpi.TestArea = null;
                        Dpi.Force(real);
                        app.Open(PageId.Home);
                        check("알림이 없으면 홈에 카드가 없음", !hp.BannerShown && hp.BannerAction == null && hub.Problem() == null);
                        hub.Hide();
                        check("창을 닫으면 화면도 보이지 않음", !hub.Visible && !hp.Visible && !hub.IsShowing(PageId.Home));
                    }
                    catch (Exception e) { check("창 그리기 중 오류: " + e, false); }
                    try { Dpi.TestArea = null; if (app.Hub.Visible) app.Hub.Hide(); } catch { }      // 도중에 실패해도 창이 다음 점검을 가리지 않게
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
                // 카드를 끌어서 옮긴다.
                after(300, () =>
                {
                    QuizForm ui = app.Quiz.Ui;
                    Rectangle wa = Screen.PrimaryScreen.WorkingArea;
                    bool right;
                    ui.StartCard(wa);
                    Rectangle was = ui.Bounds;
                    check("카드는 처음에 위 가운데 " + was, Math.Abs(was.Left + was.Width / 2 - (wa.Left + wa.Width / 2)) <= 1);
                    ui.TestDrag(1, 1);
                    check("살짝 누르면 그대로", ui.Bounds == was && Settings.QuizCardSpot == null);
                    ui.TestDrag(-60, 80);
                    check("끈 만큼 옮겨짐 " + ui.Bounds, ui.Left == was.Left - 60 && ui.Top == was.Top + 80 && Settings.QuizCardSpot != null);
                    ui.TestDrag(-9000, 0);
                    ui.Perch(out right);
                    check("화면 밖으로 끌면 안으로 들어오고, 오모기는 오른쪽에 앉음 " + ui.Bounds, wa.Contains(ui.Bounds) && right);
                    ui.TestDrag(0, 9000);
                    ui.Answer(!ui.CurrentAnswer);
                    check("아래 끝에서 해설이 펼쳐져도 화면 안 " + ui.Bounds, wa.Contains(ui.Bounds));
                    ui.TestDrag(40, -100);
                    int mid = ui.Left + ui.Width / 2, top = ui.Top;
                    ui.HideCard();
                    using (var again = new QuizForm(app.Quiz.Deck))      // 설정에서 자리를 읽어 온다
                    {
                        again.StartCard(wa);
                        check("다시 켜도 그 자리 " + again.Bounds, Math.Abs(again.Left + again.Width / 2 - mid) <= 1 && (again.Top == top || again.Bottom == wa.Bottom));
                        again.HideCard();
                    }
                });
                // 집중 모드: 점검용 창을 브라우저로 여기고, 날아가서 Ctrl+W 를 보내고 돌아오기까지 본다.
                after(1500, () => FocusTest.Run(app, check, note));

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
            at = Array.IndexOf(args, "--focustest");
            if (at >= 0) return FocusTest.RunBrowsers(at + 1 < args.Length ? args[at + 1] : "focustest");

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
                    wake.Set();     // 이미 켜져 있으면 그쪽의 창(홈 화면)을 띄우고 끝낸다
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

namespace Omogi
{
    /// 자체 점검용: 진짜 키 입력을 만들어 보낸다 (지금 앞에 있는 창으로 간다).
    static class TestKeys
    {
        [StructLayout(LayoutKind.Sequential)]
        struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
        [StructLayout(LayoutKind.Sequential)]
        struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
        [StructLayout(LayoutKind.Explicit)]
        struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
        [StructLayout(LayoutKind.Sequential)]
        struct INPUT { public uint type; public INPUTUNION u; }
        [DllImport("user32.dll", SetLastError = true)]
        static extern uint SendInput(uint n, INPUT[] inputs, int size);

        static int Send(ushort vk, ushort scan, uint flags)
        {
            var down = new INPUT { type = 1 };
            down.u.ki = new KEYBDINPUT { wVk = vk, wScan = scan, dwFlags = flags };
            var up = down;
            up.u.ki.dwFlags |= 0x0002 /* KEYUP */;
            return (int)SendInput(2, new[] { down, up }, Marshal.SizeOf(typeof(INPUT)));
        }

        /// 글자마다 유니코드 입력으로 보낸다 (한글도 IME 없이 그대로 들어간다).
        public static int Type(string text)
        {
            int n = 0;
            foreach (char c in text) n += Send(0, c, 0x0004 /* UNICODE */);
            return n;
        }

        public static int Key(ushort vk) { return Send(vk, 0, 0); }

        /// 키를 누른 채로 두거나 뗀다.
        public static void Hold(ushort vk, bool down)
        {
            var k = new INPUT { type = 1 };
            k.u.ki = new KEYBDINPUT { wVk = vk, dwFlags = down ? 0u : 0x0002u /* KEYUP */ };
            SendInput(1, new[] { k }, Marshal.SizeOf(typeof(INPUT)));
        }

        /// 휠을 굴린다 (+ 는 위로, - 는 아래로, 한 칸 = 120).
        public static int Wheel(int notches)
        {
            var w = new INPUT { type = 0 };
            w.u.mi = new MOUSEINPUT { mouseData = unchecked((uint)(notches * 120)), dwFlags = 0x0800 /* WHEEL */ };
            return (int)SendInput(1, new[] { w }, Marshal.SizeOf(typeof(INPUT)));
        }

        public static void Pump(int ms)
        {
            var until = DateTime.Now.AddMilliseconds(ms);
            while (DateTime.Now < until) { Application.DoEvents(); System.Threading.Thread.Sleep(15); }
        }
    }
}
