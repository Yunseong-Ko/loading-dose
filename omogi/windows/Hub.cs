// 창 하나. 위쪽 메뉴로 화면(홈·기록·옷장·마을·편지·친구·설정)을 오간다. Mac 판 omogi/hub.swift 에 해당한다.
// 화면마다 따로 창을 띄우지 않고, 화면의 내용(PagePanel)을 이 창 안에 갈아 끼운다. 창 높이는 화면에 맞춰 바뀐다.

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;

namespace Omogi
{
    enum PageId { Home, Stats, Wardrobe, Village, Letters, Friends, Settings, Subjects, Compose }

    sealed class HubForm : ThemedForm
    {
        /// 96dpi 기준 창 너비와 위쪽 메뉴 높이
        public const int BaseW = 600, NavH = 60;

        static readonly PageId[] NavIds = { PageId.Home, PageId.Stats, PageId.Wardrobe, PageId.Village, PageId.Letters, PageId.Friends, PageId.Settings };
        static readonly string[] NavNames = { "홈", "기록", "옷장", "마을", "편지", "친구", "설정" };

        /// 지금 떠 있는 창 (화면들이 쓸 수 있는 높이를 물을 때 쓴다)
        static HubForm current;

        readonly Func<PageId, PagePanel> provider;
        readonly Func<int> unread;
        // root 안에 메뉴(nav)와 화면 자리(stage)를 둔다. 화면이 너무 길면 stage 만 스크롤하고 메뉴는 제자리에 있다.
        readonly PaperPanel root = new PaperPanel(), nav = new PaperPanel(), stage = new PaperPanel();
        readonly PillButton[] navButtons = new PillButton[NavIds.Length];
        readonly Control navLine;
        PagePanel shown;
        PageId page = PageId.Home;
        bool laying, placed;

        public HubForm(Func<PageId, PagePanel> provider, Func<int> unread)
        {
            this.provider = provider;
            this.unread = unread;
            Text = "Omogi";
            AutoScaleMode = AutoScaleMode.None;         // 자동 배율은 쓰지 않는다. 크기는 Dpi.S() 와 잰 글자 크기로 직접 정한다.
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.Manual;
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            for (int i = 0; i < NavIds.Length; i++)
            {
                PageId id = NavIds[i];
                navButtons[i] = new PillButton(NavNames[i], () => Open(id));
                nav.Controls.Add(navButtons[i]);
            }
            navLine = Theme.Line(0, 0, 1);
            nav.Controls.Add(navLine);
            root.Controls.Add(nav);
            root.Controls.Add(stage);
            Controls.Add(root);
            ClientSize = new Size(Dpi.S(BaseW), Dpi.S(NavH + 300));
            current = this;
        }

        /// 위쪽 메뉴에서 불이 켜질 칸 (과목 고르기는 홈, 편지 쓰기는 편지에 딸린 화면이다).
        public static PageId NavOf(PageId id)
        {
            return id == PageId.Subjects ? PageId.Home : id == PageId.Compose ? PageId.Letters : id;
        }

        /// 화면 하나가 쓸 수 있는 가장 큰 높이 (메뉴를 뺀 곳). 이보다 길면 창이 스크롤한다.
        public static int PageRoom
        {
            get
            {
                HubForm h = current != null && !current.IsDisposed ? current : null;
                return Math.Max(Dpi.S(120), Dpi.RoomHeight(h) - Dpi.S(NavH));
            }
        }

        public PageId Current { get { return page; } }
        public PagePanel ShownPage { get { return shown; } }
        /// 화면이 너무 길어 스크롤하고 있는지
        public bool Scrolls { get { return stage.AutoScroll; } }
        public bool IsShowing(PageId id) { return Visible && page == id; }

        /// 이 화면으로 바꾸고 창을 앞으로 가져온다.
        public void Open(PageId id)
        {
            if (IsDisposed) return;
            PagePanel next = provider(id);
            if (next == null || next.IsDisposed) return;
            page = id;
            bool switched = shown != next;
            if (switched)
            {
                if (shown != null)
                {
                    shown.SizeChanged -= OnPageResized;
                    shown.Visible = false;
                }
                shown = next;
                if (next.Parent != stage) stage.Controls.Add(next);
                next.SizeChanged += OnPageResized;
            }
            try { next.WillShow(); }
            catch (Exception e) { Log.Write("화면을 그리지 못함 (" + id + "): " + e.Message); }
            Relayout(switched);
            next.Visible = true;
            if (!placed)
            {
                placed = true;
                Dpi.Center(this);
            }
            if (!Visible) Show();
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            KeepOnScreen();
            LogDpi("창 열기");
            Activate();
            try { next.DidShow(); }
            catch (Exception e) { Log.Write("화면을 연 뒤 처리 실패 (" + id + "): " + e.Message); }
        }

        string lastDpi;
        // 창이 놓인 모니터의 배율이 앱 배율과 다르면 진단 기록에 남긴다 (같은 내용은 한 번만).
        void LogDpi(string why)
        {
            string line = Dpi.Describe(this);
            if (line == lastDpi) return;
            lastDpi = line;
            Log.Write("창 배율 (" + why + "): " + line);
        }

        protected override void WndProc(ref Message m)
        {
            base.WndProc(ref m);
            if (m.Msg == 0x02E0 /* WM_DPICHANGED */) { lastDpi = null; LogDpi("모니터 배율 바뀜"); }
        }

        // 보이는 화면이 제 높이를 바꾸면(탭을 바꿨을 때, 친구가 늘었을 때…) 창도 따라간다.
        void OnPageResized(object sender, EventArgs e)
        {
            if (sender != shown) return;
            Relayout(false);
            KeepOnScreen();
        }

        /// 지금 화면의 크기에 창을 맞추고 메뉴를 다시 놓는다.
        public void Relayout(bool resetScroll = false)
        {
            if (laying || shown == null || IsDisposed) return;
            laying = true;
            SuspendLayout();
            root.SuspendLayout();
            try
            {
                int navH = Dpi.S(NavH), room = PageRoom;
                Size ps = shown.Size;
                bool scroll = ps.Height > room;
                int pageW = Math.Max(Dpi.S(BaseW), ps.Width);
                int W = pageW + (scroll ? SystemInformation.VerticalScrollBarWidth : 0);
                int stageH = scroll ? room : ps.Height;
                if (stage.AutoScroll && (!scroll || resetScroll)) stage.AutoScrollPosition = Point.Empty;
                if (stage.AutoScroll != scroll) stage.AutoScroll = scroll;
                root.Bounds = new Rectangle(0, 0, W, navH + stageH);
                nav.Bounds = new Rectangle(0, 0, W, navH);
                stage.Bounds = new Rectangle(0, navH, W, stageH);
                // 좁은 화면(편지 쓰기, 과목 고르기)은 가운데에 둔다. 스크롤된 채면 그만큼 밀린 자리에 둔다.
                Point at = scroll ? stage.AutoScrollPosition : Point.Empty;
                shown.Location = new Point((pageW - ps.Width) / 2 + at.X, at.Y);
                if (ClientSize != root.Size) ClientSize = root.Size;
                LayNav(W);
            }
            finally
            {
                root.ResumeLayout(true);
                ResumeLayout(true);
                laying = false;
            }
        }

        // 메뉴 버튼은 없애지 않고 자리·글자·색만 바꾼다 (누르고 있는 버튼이 그 자리에서 사라지지 않게).
        void LayNav(int W)
        {
            int n = unread != null ? unread() : 0;
            int gap = Dpi.S(6), pad = Dpi.S(20), navH = Dpi.S(NavH);
            int bw = (W - pad * 2 - gap * (navButtons.Length - 1)) / navButtons.Length;
            PageId lit = NavOf(page);
            for (int i = 0; i < navButtons.Length; i++)
            {
                PillButton b = navButtons[i];
                b.Font = Theme.Ui(9f, true);
                string title = NavIds[i] == PageId.Letters && n > 0 ? NavNames[i] + " " + n : NavNames[i];
                if (b.Text != title) b.Text = title;
                int bh = Math.Max(Dpi.S(34), b.TextNeed().Height);
                b.Bounds = new Rectangle(pad + i * (bw + gap), Math.Max(0, (navH - Dpi.S(2) - bh) / 2), bw, bh);
                b.Primary = NavIds[i] == lit;
            }
            int lineH = Math.Max(1, Dpi.S(2));
            navLine.Bounds = new Rectangle(0, navH - lineH, W, lineH);
        }

        /// 새 편지 수가 바뀌었을 때 메뉴의 "편지 N" 을 고친다.
        public void RefreshNav()
        {
            if (IsDisposed || shown == null) return;
            LayNav(nav.Width);
        }

        // 화면이 길어져 창 아래쪽이 화면 밖으로 나가면 위로 올린다.
        void KeepOnScreen()
        {
            try
            {
                if (!Visible || Dpi.TestArea != null || WindowState != FormWindowState.Normal) return;
                Rectangle wa = Dpi.WorkArea(this);
                if (Bottom > wa.Bottom) Top = Math.Max(wa.Top, wa.Bottom - Height);
            }
            catch { }
        }

        // 닫으면 숨기기만 한다 (앱은 계속 돈다).
        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); return; }
            base.OnFormClosing(e);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && current == this) current = null;
            base.Dispose(disposing);
        }

        /// 화면 안에서 고르는 작은 탭 (옷 | 과목 배지 같은 것). 고른 칸이 초록이다. 누르면 pick(칸 번호) 이 불린다.
        /// (x, y) 는 픽셀 자리이고, 버튼들은 왼쪽부터 나란히 놓인다. 높이는 모두 같다.
        public static List<PillButton> Tabs(string[] titles, int selected, int x, int y, Action<int> pick)
        {
            var list = new List<PillButton>();
            int h = Dpi.S(30);
            for (int i = 0; i < titles.Length; i++)
            {
                int index = i;
                var b = new PillButton(titles[i], () => pick(index)) { Small = true, Primary = i == selected };
                h = Math.Max(h, b.TextNeed().Height);
                list.Add(b);
            }
            foreach (PillButton b in list)
            {
                b.Bounds = new Rectangle(x, y, Math.Max(Dpi.S(64), b.TextNeed().Width + Dpi.S(6)), h);
                x = b.Right + Dpi.S(6);
            }
            return list;
        }

        // ── 자체 점검용 ──
        /// 스크롤하는 자리(stage)의 화면 좌표와, 지금 얼마나 내려갔는지
        public Rectangle StageOnScreen { get { return stage.RectangleToScreen(stage.ClientRectangle); } }
        public int ScrollY { get { return -stage.AutoScrollPosition.Y; } }

        /// 메뉴 칸의 글자들 (왼쪽부터)
        public string[] NavTitles { get { return navButtons.Select(b => b.Text).ToArray(); } }

        /// 불이 켜진 메뉴 칸의 글자들을 이어 붙인 것 (하나만 켜져 있어야 한다)
        public string NavLit { get { return string.Join(",", navButtons.Where(b => b.Primary).Select(b => b.Text)); } }

        /// 창의 짜임이 어긋났으면 그 까닭을, 괜찮으면 null 을 돌려준다:
        /// 메뉴가 일곱 칸이고 지금 화면의 칸 하나만 켜져 있는지, 화면이 잘리지 않고 다 들어갔는지(안 들어가면 스크롤하는지).
        public string Problem()
        {
            if (shown == null) return "보이는 화면이 없음";
            if (shown.Parent != stage) return "화면이 창 안에 놓이지 않음";
            if (navButtons.Length != 7) return "메뉴가 " + navButtons.Length + "칸";
            PageId lit = NavOf(page);
            for (int i = 0; i < navButtons.Length; i++)
                if (navButtons[i].Primary != (NavIds[i] == lit)) return "메뉴 불이 잘못 켜짐: " + NavLit + " (화면 " + page + ")";
            int navH = Dpi.S(NavH), room = PageRoom, pageW = Math.Max(Dpi.S(BaseW), shown.Width);
            if (nav.Bounds != new Rectangle(0, 0, stage.Width, navH)) return "메뉴 자리 " + nav.Bounds;
            string navBad = Theme.FitProblem(nav);
            if (navBad != null) return "메뉴 — " + navBad;
            if (stage.AutoScroll)
            {
                if (shown.Height <= room) return "들어가는데도 스크롤함 (화면 " + shown.Height + ", 자리 " + room + ")";
                if (stage.Height != room) return "스크롤하는 자리의 높이 " + stage.Height + " (자리 " + room + ")";
                if (stage.Width < shown.Width + SystemInformation.VerticalScrollBarWidth) return "스크롤 막대 자리가 없음";
            }
            else
            {
                if (shown.Height > room) return "화면이 긴데 스크롤하지 않음 (화면 " + shown.Height + ", 자리 " + room + ")";
                if (stage.Size != new Size(pageW, shown.Height)) return "화면 자리 " + stage.Size + " 가 화면 " + shown.Size + " 과 다름";
                if (shown.Left < 0 || shown.Top != 0 || shown.Right > stage.Width) return "화면이 잘림: " + shown.Bounds + " (자리 " + stage.Size + ")";
            }
            if (stage.Top != navH || root.Size != new Size(stage.Width, navH + stage.Height)) return "창 안쪽 크기 " + root.Size;
            return null;
        }

        /// 창 안쪽(메뉴와 화면)을 통째로 PNG 로 남긴다 (흉내 낸 배율에서 창이 실제 화면보다 커도 잘리지 않는다).
        public void Snapshot(string path) { Dpi.Snapshot(root, path); }
    }

    // ───────────────────────── 홈 ─────────────────────────
    // 창을 열면 처음 보이는 화면. 오늘 한 것과 자주 쓰는 버튼 몇 개만 둔다.
    // 위에서부터 쌓아 내려가며 놓는다: 글자마다 실제 글꼴·배율로 재서 그 높이만큼 내려간다.
    // 화면이 낮아 다 들어가지 않으면 머리 그림의 하늘 쪽을 잘라 낮춘다.
    sealed class HomePage : PagePanel
    {
        readonly TrayApp app;
        bool pending;
        string built = "";

        public HomePage(TrayApp app)
        {
            this.app = app;
            Text = "홈";
            Build();
        }

        public override void WillShow() { Build(); }

        /// 새 버전 알림 카드에 쓸 글과 버튼 이름. 알릴 것이 없으면 둘 다 null.
        public static void Banner(out string text, out string action)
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

        string StudyTitle { get { return Study.Studying ? "공부 끝" : "공부 시작"; } }
        string LetterTitle { get { int n = app.UnreadLetters; return n > 0 ? "새 편지 " + n + "통" : "편지 쓰기"; } }
        string TodayLine { get { return "공부 " + Study.Clock(Study.SecondsToday) + "  ·  꼬마 뱁새 " + Wardrobe.Minis + "마리"; } }

        string Signature()
        {
            string text, action;
            Banner(out text, out action);
            return string.Join("|", new[] { text, action, StudyTitle, LetterTitle, TodayLine, app.Quiz.Deck.GoalLine, Wardrobe.CorrectToday.ToString(), Dpi.K.ToString(),
                Dpi.TestArea.ToString(), HubForm.PageRoom.ToString(), Wardrobe.WornNames });
        }

        // ── 자체 점검용 ──
        /// 새 버전 알림 카드의 버튼 이름 (카드가 없으면 null, 버튼 없는 카드면 "")
        public string BannerAction { get; private set; }
        public bool BannerShown { get; private set; }
        /// 자주 쓰는 버튼 셋의 글자
        public string[] QuickTitles { get; private set; }
        public int ArtHeight { get; private set; }

        /// 지금 상태에 맞게 화면을 처음부터 다시 놓는다.
        public void Build()
        {
            if (IsDisposed) return;
            SuspendLayout();
            try
            {
                foreach (Control c in Controls.Cast<Control>().ToList())
                {
                    Controls.Remove(c);
                    c.Dispose();
                }
                Size = Lay();
                built = Signature();
            }
            finally { ResumeLayout(false); }
            Invalidate();
        }

        Size Lay()
        {
            int W = Dpi.S(HubForm.BaseW), pad = Dpi.S(24), inner = W - pad * 2, gap = Dpi.S(8);

            // 먼저 머리 그림 아래에 올 것들을 만들어서 잰다 (그림 높이는 남는 자리에 맞춘다).
            // 새 버전 알림
            string bannerText, bannerAction;
            Banner(out bannerText, out bannerAction);
            BannerShown = bannerText != null;
            BannerAction = bannerText == null ? null : bannerAction ?? "";
            CardPanel banner = null;
            if (bannerText != null)
            {
                banner = new CardPanel().Tinted(Theme.AccentWash, Theme.Accent);
                PillButton act = null;
                int textW = inner - Dpi.S(28);
                if (bannerAction != null)
                {
                    act = new PillButton(bannerAction, UpdateTapped) { Primary = true };
                    act.Fit(Dpi.S(94), Dpi.S(32));
                    textW -= act.Width + Dpi.S(10);
                }
                Txt msg = Theme.Text(bannerText, 9f, true, Theme.Ink, textW);
                int bannerH = Math.Max(msg.Height, act != null ? act.Height : 0) + Dpi.S(20);
                msg.Location = new Point(Dpi.S(14), (bannerH - msg.Height) / 2);
                banner.Controls.Add(msg);
                if (act != null)
                {
                    act.Location = new Point(inner - Dpi.S(14) - act.Width, (bannerH - act.Height) / 2 + Dpi.S(1));
                    banner.Controls.Add(act);
                }
                banner.Size = new Size(inner, bannerH);
            }

            // 오늘: 맞힌 문제 수를 크게, 그 옆에 공부 시간과 꼬마 뱁새 수, 오른쪽에 공부 시작 버튼
            var card = new CardPanel();
            var study = new PillButton(StudyTitle, () => app.ToggleStudy()) { Primary = !Study.Studying };
            Size studyNeed = new[] { "공부 시작", "공부 끝" }.Select(t => new PillButton(t).TextNeed()).Aggregate((a, b) => new Size(Math.Max(a.Width, b.Width), Math.Max(a.Height, b.Height)));
            study.Size = new Size(Math.Max(Dpi.S(116), studyNeed.Width), Math.Max(Dpi.S(36), studyNeed.Height));
            Txt small = Theme.Text((Study.Studying ? "공부 중" : "오늘") + " · " + app.Quiz.Deck.GoalLine, 8.25f, true, Study.Studying ? Theme.Good : Theme.Ink2)
                .Within(Math.Max(1, inner - Dpi.S(18) * 2 - study.Width - Dpi.S(10)));
            Txt big = Theme.Text(Wardrobe.CorrectToday + "문제", 18f, true);
            small.Location = new Point(Dpi.S(18), Dpi.S(11));
            big.Location = new Point(Dpi.S(18), small.Bottom + Dpi.S(2));
            int cardH = Math.Max(Dpi.S(78), Math.Max(big.Bottom + Dpi.S(11), study.Height + Dpi.S(20)));
            study.Location = new Point(inner - Dpi.S(18) - study.Width, (cardH - study.Height) / 2 + Dpi.S(1));
            int restX = big.Right + Dpi.S(12);
            Txt rest = Theme.Text(TodayLine, 9f, false, Theme.Ink2).Within(Math.Max(1, study.Left - Dpi.S(10) - restX));
            rest.Location = new Point(restX, big.Bottom - rest.Height - Dpi.S(5));
            card.Controls.AddRange(new Control[] { small, big, rest, study });
            card.Size = new Size(inner, cardH);

            // 자주 쓰는 것 셋. 새 편지가 와 있으면 "편지 쓰기" 자리가 편지함으로 가는 버튼이 된다.
            bool mail = app.UnreadLetters > 0;
            var quick = new[]
            {
                new PillButton("문제 풀기", () => app.Quiz.SolveOne()),
                new PillButton("과목 고르기", () => app.Open(PageId.Subjects)),
                new PillButton(LetterTitle, () => app.Open(mail ? PageId.Letters : PageId.Compose)),
            };
            QuickTitles = quick.Select(b => b.Text).ToArray();
            int bw = (inner - gap * 2) / 3, bh = Dpi.S(36);
            foreach (PillButton b in quick) bh = Math.Max(bh, b.TextNeed().Height);

            Txt hint = Theme.Text("화면의 오모기를 오른쪽 클릭하거나, 작업 표시줄 오른쪽(시계 옆, 안 보이면 ^ 안)의 새 얼굴 아이콘을 오른쪽 클릭해도 메뉴가 나와요.",
                8.25f, false, Theme.Ink3, inner);

            int below = (banner != null ? Dpi.S(8) + banner.Height : 0) + Dpi.S(10) + cardH + Dpi.S(14) + bh + Dpi.S(14) + hint.Height + Dpi.S(16);

            // 머리: 동화책풍 언덕 그림 위에 이름, 언덕에 앉은 오모기. 넉넉하면 176 높이, 화면이 낮으면 남는 만큼만 (하늘 쪽이 잘린다).
            int minArt = Dpi.S(84), fullArt = Dpi.S(176);
            int artH = Math.Max(minArt, Math.Min(fullArt, HubForm.PageRoom - below));
            ArtHeight = artH;
            // 띠가 낮으면 새를 작게 그린다 (크게 그리면 머리가 잘린다).
            var band = new HeaderBand(app.Pet.PreviewImage(Wardrobe.WornRows, Dpi.S(artH >= Dpi.S(140) ? 3 : 2))) { Bounds = new Rectangle(0, 0, W, artH) };
            Controls.Add(band);
            int y = artH;
            if (banner != null)
            {
                y += Dpi.S(8);
                banner.Location = new Point(pad, y);
                Controls.Add(banner);
                y += banner.Height;
            }
            y += Dpi.S(10);
            card.Location = new Point(pad, y);
            Controls.Add(card);
            y += cardH + Dpi.S(14);
            for (int i = 0; i < quick.Length; i++)
            {
                quick[i].Bounds = new Rectangle(pad + i * (bw + gap), y, bw, bh);
                Controls.Add(quick[i]);
            }
            y += bh + Dpi.S(14);
            hint.Location = new Point(pad, y);
            Controls.Add(hint);
            y += hint.Height + Dpi.S(16);
            return new Size(W, y);
        }

        void UpdateTapped()
        {
            if (Updater.State == UpdateState.Available) Updater.Install(); else Updater.Check();
        }

        /// 보여 줄 것이 바뀌었으면 화면을 다시 놓는다
        /// (누르고 있던 버튼이 그 자리에서 사라지지 않게, 누름 처리가 끝난 뒤에 한다).
        public void RefreshState()
        {
            if (IsDisposed || Signature() == built) return;
            if (IsHandleCreated && Visible)
            {
                if (pending) return;
                pending = true;
                BeginInvoke((Action)(() => { pending = false; if (!IsDisposed && Signature() != built) Build(); }));
                return;
            }
            Build();
        }
    }
}
