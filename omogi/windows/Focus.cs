// 집중 모드: 브라우저에서 유튜브나 인스타그램을 열면 펫이 날아가 탭을 닫는다. Mac 판 omogi/focus.swift 를 옮긴 것.
// 기본은 꺼져 있고 메뉴나 설정에서 켠다. 맨 앞에 있는 브라우저 창의 제목만 읽어 판단하며, 제목은 기록하지 않는다.
// 막을 사이트로 보일 때만 탭 막대를 읽어 고른 탭의 자리(Edge 는 이름도)를 알아낸다. 웹 페이지 안은 읽지 않는다.
// 닫을 때는 그 창이 여전히 맨 앞이고 막을 사이트인지 다시 확인한 뒤 Ctrl+W 를 보낸다.

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Threading;
using System.Windows.Automation;
using WinTimer = System.Windows.Forms.Timer;

namespace Omogi
{
    sealed class FocusGuard
    {
        const int MaxNodes = 500;            // 탭 막대에서 살펴볼 요소 수의 한계

        /// 자체 점검용: 이 프로그램의 창도 브라우저로 여긴다.
        public static bool TestSelf;

        /// 마지막으로 펫을 보낸 자리와, 그때 고른 탭을 찾았는지
        public Point? Spot { get; private set; }
        public bool FoundTab { get; private set; }

        sealed class Tab
        {
            public string Name = "";
            public Rectangle Bounds;
        }

        readonly Pet pet;
        readonly WinTimer timer = new WinTimer { Interval = 2000 };
        bool busy;                           // 창을 읽는 중
        bool chasing;                        // 펫이 출동해 있는 중
        DateTime lastClosed = DateTime.MinValue, lastFound = DateTime.MinValue;

        public FocusGuard(Pet pet)
        {
            this.pet = pet;
            timer.Tick += (s, e) => Check();
        }

        public void Start() { timer.Start(); }
        public void Stop() { timer.Stop(); }

        // 막을 브라우저면 프로세스 이름, 아니면 null
        static string Browser(IntPtr hwnd)
        {
            string name = Native.ProcessName(hwnd);
            return FocusRules.IsBrowser(name) || (TestSelf && name == "omogi") ? name : null;
        }

        void Check()
        {
            if (!Settings.FocusOn || busy || chasing || (DateTime.Now - lastClosed).TotalSeconds < 3) return;
            IntPtr hwnd = Native.GetForegroundWindow();
            string browser = Browser(hwnd);
            if (browser == null || FocusRules.Judge(Native.WindowTitle(hwnd), browser == "msedge") == FocusRules.Verdict.No) return;
            busy = true;
            ThreadPool.QueueUserWorkItem(_ =>
            {
                Tab tab = null;
                string title = "";
                bool block = false;
                try
                {
                    tab = SelectedTab(hwnd);
                    title = Native.WindowTitle(hwnd);
                    block = Blocked(title, browser, tab);
                }
                catch (Exception e) { Log.Write("집중 모드: 창을 읽지 못함 (" + e.GetType().Name + ")"); }
                Ui.Post(() =>
                {
                    busy = false;
                    if (block && Settings.FocusOn) Send(hwnd, browser, title, tab);
                });
            });
        }

        // 창 제목과 고른 탭으로 막을 사이트인지 정한다.
        static bool Blocked(string title, string browser, Tab tab)
        {
            switch (FocusRules.Judge(title, browser == "msedge"))
            {
                case FocusRules.Verdict.Yes: return true;
                case FocusRules.Verdict.AskTab: return tab != null && FocusRules.TabAgrees(title, tab.Name);
                default: return false;
            }
        }

        // 펫을 보낸다. title 은 판단할 때 본 제목이다 (닫기 직전에 견주려고 들고만 있고, 기록하지 않는다).
        void Send(IntPtr hwnd, string browser, string title, Tab tab)
        {
            if ((DateTime.Now - lastFound).TotalSeconds > 10) Log.Write("집중 모드: 막을 창을 발견 (" + browser + ")");
            lastFound = DateTime.Now;
            if (!pet.IsShown) { Close(hwnd, browser, title); return; }       // 펫을 꺼 둔 경우에는 바로 닫는다

            Rectangle win = Native.WindowRect(hwnd);
            var spot = new Point(win.Left + Math.Min(pet.Points(260), win.Width / 3), win.Top + pet.Points(22));    // 못 찾으면 탭 막대 왼쪽쯤
            FoundTab = tab != null && tab.Bounds.Width > pet.Points(30) && tab.Bounds.Height < pet.Points(80)
                && Rectangle.Inflate(win, 8, 8).Contains(tab.Bounds);
            if (FoundTab) spot = new Point(tab.Bounds.Right - pet.Points(16), tab.Bounds.Top + tab.Bounds.Height / 2);
            Spot = spot;
            chasing = true;
            Log.Write("집중 모드: 펫 출동 (탭 자리를 " + (FoundTab ? "찾음" : "못 찾음") + ")");
            // 부리가 닫기 버튼에 닿도록 발 위치를 잡는다 (오른쪽을 볼 때 부리는 발에서 오른쪽 27pt, 위 33pt).
            pet.Chase(new PointF(spot.X - pet.Points(30), spot.Y + pet.Points(33)),
                () => Close(hwnd, browser, title), () => chasing = false);
        }

        // 그 창이 아직 맨 앞이고 막을 사이트를 보여 주고 있으면 Ctrl+W 로 탭을 닫는다.
        void Close(IntPtr hwnd, string browser, string seen)
        {
            if (!Settings.FocusOn || Native.GetForegroundWindow() != hwnd)
            {
                Log.Write("집중 모드: 닫지 않음 (다른 창으로 넘어감)");
                return;
            }
            // 제목만으로 알 수 없는 창(Edge 의 프로필 이름)은 출동할 때와 제목이 같아야 한다.
            string title = Native.WindowTitle(hwnd);
            FocusRules.Verdict v = FocusRules.Judge(title, browser == "msedge");
            if (v == FocusRules.Verdict.No || (v == FocusRules.Verdict.AskTab && title != seen))
            {
                Log.Write("집중 모드: 닫지 않음 (다른 페이지로 넘어감)");
                return;
            }
            // Shift 가 눌려 있으면 Ctrl+Shift+W 가 되어 창이 통째로 닫힌다. 손을 뗀 뒤에 다시 온다.
            if (Native.ModifierDown())
            {
                Log.Write("집중 모드: 닫지 않음 (Shift·Ctrl·Alt·Windows 키가 눌려 있음)");
                return;
            }
            bool sent = Native.SendCtrlW();
            lastClosed = DateTime.Now;
            Log.Write(sent ? "집중 모드: 탭을 닫음 (" + browser + ")" : "집중 모드: 키를 보내지 못함 (" + browser + ")");
        }

        // 창 위쪽 막대에서 고른 탭을 찾는다. 웹 페이지(Document) 안은 보지 않는다. 못 찾으면 null.
        static Tab SelectedTab(IntPtr hwnd)
        {
            try
            {
                var request = new CacheRequest { TreeScope = TreeScope.Element | TreeScope.Children };
                request.Add(AutomationElement.ControlTypeProperty);
                request.Add(AutomationElement.NameProperty);
                request.Add(AutomationElement.BoundingRectangleProperty);
                request.Add(SelectionItemPattern.IsSelectedProperty);
                var nodes = new Queue<AutomationElement>();
                nodes.Enqueue(AutomationElement.FromHandle(hwnd));
                for (int seen = 0; nodes.Count > 0 && seen < MaxNodes; )
                {
                    foreach (AutomationElement e in nodes.Dequeue().GetUpdatedCache(request).CachedChildren)
                    {
                        seen++;
                        ControlType type = e.Cached.ControlType;
                        if (type == ControlType.TabItem)
                        {
                            object on = e.GetCachedPropertyValue(SelectionItemPattern.IsSelectedProperty);
                            if (!(on is bool) || !(bool)on) continue;
                            System.Windows.Rect r = e.Cached.BoundingRectangle;
                            return new Tab
                            {
                                Name = e.Cached.Name ?? "",
                                Bounds = r.IsEmpty ? Rectangle.Empty : new Rectangle((int)r.X, (int)r.Y, (int)r.Width, (int)r.Height),
                            };
                        }
                        if (type != ControlType.Document && type != ControlType.Text && type != ControlType.Image && type != ControlType.Button)
                            nodes.Enqueue(e);
                    }
                }
            }
            catch (Exception e) { Log.Write("집중 모드: 탭 막대를 읽지 못함 (" + e.GetType().Name + ")"); }
            return null;
        }
    }
}
