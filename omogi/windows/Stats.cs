// 기록 화면: 과목별로 얼마나 풀었는지(히트맵)와 날짜별로 푼 수. 전부 이 PC 에 있는 기록으로 그린다.
// Mac 판 omogi/stats.swift 에 해당한다.

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Linq;
using System.Windows.Forms;

namespace Omogi
{
    static class Heat
    {
        /// 색 단계 0~4. 비어 있으면 0, 다 차면 4.
        public static int Level(int part, int whole)
        {
            if (whole <= 0 || part <= 0) return 0;
            double r = (double)part / whole;
            return r >= 0.9 ? 4 : r >= 0.6 ? 3 : r >= 0.3 ? 2 : 1;
        }

        /// 하루에 푼 문제 수의 색 단계
        public static int DayLevel(int n)
        {
            return n <= 0 ? 0 : n >= 60 ? 4 : n >= 30 ? 3 : n >= 10 ? 2 : 1;
        }

        public static string ShortTopic(string t)
        {
            return (t ?? "").Replace("소아청소년과", "소아").Replace("정신건강의학과", "정신건강");
        }

        public static int Percent(int part, int whole)
        {
            return whole > 0 ? (int)Math.Round(part * 100.0 / whole, MidpointRounding.AwayFromZero) : 0;
        }

        public static string DayKey(int offset)
        {
            return DateTime.Now.Date.AddDays(offset).ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
        }
    }

    /// 과목 25칸. 색은 그 과목 문항 중 한 번이라도 풀어 본 비율이다.
    sealed class TopicHeatControl : Control
    {
        List<Deck.TopicStat> stats = new List<Deck.TopicStat>();
        readonly ToolTip tips = new ToolTip();
        int tipAt = -1;
        const int Cols = 5;

        public TopicHeatControl()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
        }

        public void Set(List<Deck.TopicStat> list)
        {
            stats = list ?? new List<Deck.TopicStat>();
            tipAt = -1;
            tips.SetToolTip(this, "");
            Invalidate();
        }

        Rectangle Cell(int i)
        {
            int gap = Dpi.S(6);
            int rows = Math.Max(1, (stats.Count + Cols - 1) / Cols);
            float w = (Width - gap * (Cols - 1)) / (float)Cols, h = (Height - gap * (rows - 1)) / (float)rows;
            return Rectangle.Round(new RectangleF((i % Cols) * (w + gap), (i / Cols) * (h + gap), w, h));
        }

        public static string TipFor(Deck.TopicStat s)
        {
            int n = s.Right + s.Wrong;
            string acc = n > 0 ? "정답률 " + Heat.Percent(s.Right, n) + "% (" + s.Right + "번 맞힘, " + s.Wrong + "번 틀림)" : "아직 안 풀었어요";
            return s.Name + ": " + s.Total + "문항 중 " + s.Seen + "문항 풀어 봄 · " + acc;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            int at = -1;
            for (int i = 0; i < stats.Count; i++) if (Cell(i).Contains(e.Location)) { at = i; break; }
            if (at == tipAt) return;
            tipAt = at;
            tips.SetToolTip(this, at < 0 ? "" : TipFor(stats[at]));
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            Theme.PaintBehind(g, this);
            float k = Dpi.K;
            Font nameFont = Theme.Ui(8.25f, true), numFont = Theme.Ui(8f), pctFont = Theme.Ui(8f, true);
            int pad = Dpi.S(7);
            for (int i = 0; i < stats.Count; i++)
            {
                Deck.TopicStat s = stats[i];
                Rectangle r = Cell(i);
                int lv = Heat.Level(s.Seen, s.Total);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                var box = new RectangleF(r.Left + k, r.Top + k, r.Width - 2 * k, r.Height - 2 * k);
                Theme.FillRound(g, box, 10 * k, Theme.Heat[lv]);
                if (lv == 0) Theme.StrokeRound(g, box, 10 * k, Theme.Rule, 2 * k);
                Color ink = lv >= 4 ? Theme.OnAccent : Theme.Ink, sub = lv >= 4 ? Theme.OnAccent : Theme.Ink2;
                int room = r.Width - pad * 2;
                Theme.Draw(g, Heat.ShortTopic(s.Name), nameFont, new Rectangle(r.Left + pad, r.Top + Dpi.S(6), room, nameFont.Height), ink, 0, TextFormatFlags.EndEllipsis);
                int by = r.Bottom - Dpi.S(6) - numFont.Height;
                Theme.Draw(g, s.Seen + "/" + s.Total, numFont, new Rectangle(r.Left + pad, by, room, numFont.Height), sub);
                int n = s.Right + s.Wrong;
                if (n > 0)
                    Theme.Draw(g, Heat.Percent(s.Right, n) + "%", pctFont, new Rectangle(r.Left + pad, by, room, pctFont.Height), ink, 0, TextFormatFlags.Right);
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) tips.Dispose();
            base.Dispose(disposing);
        }
    }

    /// 날짜별 히트맵: 한 열이 한 주(위가 일요일), 오른쪽 끝이 이번 주. 오늘은 테두리를 두른다.
    sealed class DayHeatControl : Control
    {
        Dictionary<string, int[]> log = new Dictionary<string, int[]>();
        readonly ToolTip tips = new ToolTip();
        string tipKey;
        public const int Weeks = 20;

        static int Side { get { return Dpi.S(13); } }
        static int Gap { get { return Dpi.S(3); } }
        public static Size Fitting { get { return new Size(Weeks * (Side + Gap) - Gap, 7 * (Side + Gap) - Gap); } }

        public DayHeatControl()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            Size = Fitting;
        }

        public void Set(Dictionary<string, int[]> dayLog)
        {
            log = dayLog ?? new Dictionary<string, int[]>();
            tipKey = null;
            tips.SetToolTip(this, "");
            Invalidate();
        }

        /// 칸 (주, 요일)이 며칠 전인지. 아직 오지 않은 날이면 -1.
        static int Back(int week, int weekday)
        {
            int today = (int)DateTime.Now.DayOfWeek;                 // 일요일 = 0
            return (Weeks - 1 - week) * 7 + (today - weekday);
        }

        int[] Value(string key)
        {
            int[] v;
            return log.TryGetValue(key, out v) && v != null && v.Length >= 2 ? v : new[] { 0, 0 };
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            string key = null, text = "";
            int step = Side + Gap;
            int w = e.X / Math.Max(1, step), d = e.Y / Math.Max(1, step);
            if (e.X >= 0 && e.Y >= 0 && w < Weeks && d < 7 && e.X % step < Side && e.Y % step < Side)
            {
                int back = Back(w, d);
                if (back >= 0)
                {
                    key = Heat.DayKey(-back);
                    int[] v = Value(key);
                    int n = v[0] + v[1];
                    text = n == 0 ? key + ": 안 풀었어요" : key + ": " + n + "문제 (맞힘 " + v[0] + ")";
                }
            }
            if (key == tipKey) return;
            tipKey = key;
            tips.SetToolTip(this, text);
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            Theme.PaintBehind(g, this);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float k = Dpi.K;
            int side = Side, step = Side + Gap;
            Color empty = Color.FromArgb(153, Theme.Rule);
            for (int w = 0; w < Weeks; w++)
            {
                for (int d = 0; d < 7; d++)
                {
                    int back = Back(w, d);
                    if (back < 0) continue;                              // 아직 오지 않은 날
                    int[] v = Value(Heat.DayKey(-back));
                    int lv = Heat.DayLevel(v[0] + v[1]);
                    var r = new RectangleF(w * step, d * step, side, side);
                    Theme.FillRound(g, r, 4 * k, lv == 0 ? empty : Theme.Heat[lv]);
                    if (back == 0) Theme.StrokeRound(g, RectangleF.Inflate(r, -k, -k), 3 * k, Theme.Ink, 2 * k);
                }
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) tips.Dispose();
            base.Dispose(disposing);
        }
    }

    /// 기록 화면: 위에 큰 숫자 셋, 그 아래는 "과목별 | 날짜별" 탭으로 한 번에 하나만 보여 준다 (한 화면에 너무 많이 담지 않는다).
    sealed class StatsPage : PagePanel
    {
        readonly Deck deck;
        const int W = 580;
        int tab;                                    // 0: 과목별, 1: 날짜별, 2: 틀린 문제
        int notePage;
        const int NoteRows = 5;
        readonly ToolTip noteTips = new ToolTip();
        List<PillButton> tabButtons = new List<PillButton>();

        public StatsPage(Deck deck)
        {
            this.deck = deck;
            Text = "기록";
            Render();
        }

        public override void WillShow() { Render(); }

        /// 지금 고른 탭 (0: 과목별, 1: 날짜별, 2: 틀린 문제)
        public int Tab { get { return tab; } }

        /// 탭을 고른다 (화면을 그 자리에서 다시 그린다).
        public void SelectTab(int index)
        {
            if (IsDisposed) return;
            tab = index == 1 || index == 2 ? index : 0;
            notePage = 0;
            Render();
        }

        // 탭 버튼을 눌렀을 때: 누른 버튼이 그 자리에서 사라지지 않게, 누름 처리가 끝난 뒤에 다시 그린다.
        void PickTab(int index)
        {
            if (IsHandleCreated && Visible) BeginInvoke((Action)(() => SelectTab(index)));
            else SelectTab(index);
        }

        // 버튼을 누른 자리에서 화면을 다시 놓을 때: 누름 처리가 끝난 뒤에 한다.
        void Later(Action change)
        {
            Action go = () => { if (IsDisposed) return; change(); Render(); };
            if (IsHandleCreated && Visible) BeginInvoke(go); else go();
        }

        /// 오늘 목표와 며칠째 이어서 풀고 있는지. 보여 주기만 하고 보상은 없다. 아래 끝을 돌려준다.
        int RenderGoal(int pad, int inner, int y)
        {
            int done = deck.TodayCount, goal = deck.DailyGoal, run = deck.DayStreak;
            var box = new CardPanel();
            Txt head = Theme.Text("오늘 푼 문제", 8.25f, false, Theme.Ink2);
            head.Location = new Point(Dpi.S(12), Dpi.S(9));
            Txt big = Theme.Text(done + " / " + goal, 15f, true, done >= goal ? Theme.Good : Theme.Ink);
            big.Location = new Point(Dpi.S(12), head.Bottom + Dpi.S(4));
            Txt goalHead = Theme.Text("하루 목표", 8.25f, false, Theme.Ink2);
            List<PillButton> picks = HubForm.Tabs(Deck.Goals.Select(g => g.ToString()).ToArray(), Array.IndexOf(Deck.Goals, goal), 0, head.Bottom + Dpi.S(4),
                i => Later(() => deck.DailyGoal = Deck.Goals[i]));
            int shift = inner - Dpi.S(12) - picks[picks.Count - 1].Right;
            foreach (PillButton b in picks) { b.Left += shift; box.Controls.Add(b); }
            goalHead.Location = new Point(picks[0].Left + Dpi.S(2), Dpi.S(9));
            Txt note = Theme.Text((done >= goal ? "목표를 채웠어요" : (goal - done) + "문제 남았어요") + (run > 0 ? " · " + run + "일 연속" : ""), 8.25f, false, Theme.Ink2)
                .Within(Math.Max(1, picks[0].Left - Dpi.S(8) - big.Right - Dpi.S(10)));
            note.Location = new Point(big.Right + Dpi.S(10), big.Bottom - note.Height - Dpi.S(4));
            box.Controls.AddRange(new Control[] { head, big, note, goalHead });
            box.Bounds = new Rectangle(pad, y, inner, Math.Max(big.Bottom, picks[0].Bottom) + Dpi.S(10));
            Controls.Add(box);
            return box.Bottom;
        }

        int RenderNote(int pad, int inner, int y)
        {
            List<Deck.WrongItem> items = deck.WrongNote;
            int pages = Math.Max(1, (items.Count + NoteRows - 1) / NoteRows);
            notePage = Math.Min(Math.Max(0, notePage), pages - 1);
            Txt about = Theme.Text(items.Count == 0 ? "틀린 문제가 없어요. 틀린 문제는 여기에 모였다가, 간격을 두고 두 번 맞히면 빠져요."
                : "틀린 문제 " + items.Count + "개 · 간격을 두고 두 번 맞히면 빠져요", 8.25f, false, Theme.Ink2, inner);
            about.Location = new Point(pad, y);
            Controls.Add(about);
            y = about.Bottom + Dpi.S(8);
            noteTips.RemoveAll();
            foreach (Deck.WrongItem item in items.Skip(notePage * NoteRows).Take(NoteRows))
            {
                Card c = item.Card;
                var box = new CardPanel();
                string whenText = item.InDays == null ? "곧 다시" : item.InDays == 0 ? "오늘 다시" : item.InDays == 1 ? "내일 다시" : item.InDays + "일 뒤 다시";
                Txt when = Theme.Text(whenText, 8.25f, true, item.InDays == 0 ? Theme.AccentLo : Theme.Ink2);
                Txt times = Theme.Text(item.Wrong + "번 틀림", 8.25f, false, Theme.Ink3);
                int side = Math.Max(Dpi.S(80), Math.Max(when.Width, times.Width)), textW = inner - Dpi.S(24) - side - Dpi.S(8);
                Txt q = Theme.Text(c.Q, 9f, true, Theme.Ink, textW);
                Txt why = Theme.Text((c.A ? "O" : "X") + (c.Why.Length > 0 ? " · " + c.Why : ""), 8.25f, false, Theme.Ink2).Within(textW);
                q.Location = new Point(Dpi.S(12), Dpi.S(9));
                why.Location = new Point(Dpi.S(12), q.Bottom + Dpi.S(3));
                when.Location = new Point(inner - Dpi.S(12) - when.Width, Dpi.S(9));
                times.Location = new Point(inner - Dpi.S(12) - times.Width, Math.Max(why.Top, when.Bottom));
                box.Controls.AddRange(new Control[] { q, why, when, times });
                box.Bounds = new Rectangle(pad, y, inner, Math.Max(why.Bottom, times.Bottom) + Dpi.S(9));
                string full = c.Topic + "\n" + c.Q + "\n" + (c.A ? "O" : "X") + (c.Why.Length > 0 ? " — " + c.Why : "");
                noteTips.SetToolTip(box, full);
                noteTips.SetToolTip(q, full);
                noteTips.SetToolTip(why, full);
                Controls.Add(box);
                y = box.Bottom + Dpi.S(6);
            }
            if (pages > 1)
            {
                List<PillButton> turn = HubForm.Tabs(new[] { "이전", "다음" }, -1, pad, y, i => Later(() => notePage += i == 0 ? -1 : 1));
                turn[0].Enabled = notePage > 0;
                turn[1].Enabled = notePage < pages - 1;
                foreach (PillButton b in turn) Controls.Add(b);
                Txt at = Theme.Text((notePage + 1) + " / " + pages, 8.25f, false, Theme.Ink2);
                at.Location = new Point(turn[1].Right + Dpi.S(8), y + (turn[1].Height - at.Height) / 2);
                Controls.Add(at);
                y = turn[1].Bottom + Dpi.S(6);
            }
            return y;
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) noteTips.Dispose();
            base.Dispose(disposing);
        }

        public void Render()
        {
            SuspendLayout();
            foreach (Control c in Controls.Cast<Control>().ToList()) { Controls.Remove(c); c.Dispose(); }

            List<Deck.TopicStat> stats = deck.TopicStats;
            int total = stats.Sum(s => s.Total), seen = stats.Sum(s => s.Seen), right = stats.Sum(s => s.Right), wrong = stats.Sum(s => s.Wrong);
            int pad = Dpi.S(20), inner = Dpi.S(W) - pad * 2, y = Dpi.S(16);

            // 위: 큰 숫자 셋
            var nums = new[]
            {
                new[] { seen.ToString(), "풀어 본 문항 / " + total },
                new[] { Heat.Percent(seen, total) + "%", "전체 진도" },
                new[] { right + wrong > 0 ? Heat.Percent(right, right + wrong) + "%" : "–", "정답률" },
            };
            int gap = Dpi.S(8), bw = (inner - gap * 2) / 3, boxH = 0;
            var boxes = new List<CardPanel>();
            for (int i = 0; i < nums.Length; i++)
            {
                var box = new CardPanel();
                Txt big = Theme.Text(nums[i][0], 19f, true, i == 0 ? Theme.AccentLo : Theme.Ink);
                Txt small = Theme.Text(nums[i][1], 8.25f, false, Theme.Ink2).Within(bw - Dpi.S(24));
                big.Location = new Point(Dpi.S(12), Dpi.S(9));
                small.Location = new Point(Dpi.S(12), big.Bottom + Dpi.S(2));
                box.Controls.Add(big);
                box.Controls.Add(small);
                boxH = Math.Max(boxH, small.Bottom + Dpi.S(10));
                boxes.Add(box);
            }
            for (int i = 0; i < boxes.Count; i++)
            {
                boxes[i].Bounds = new Rectangle(pad + i * (bw + gap), y, bw, boxH);
                Controls.Add(boxes[i]);
            }
            y += boxH + Dpi.S(14);

            // 탭: 과목별 | 날짜별 | 틀린 문제
            tabButtons = HubForm.Tabs(new[] { "과목별", "날짜별", "틀린 문제" }, tab, pad, y, PickTab);
            foreach (PillButton b in tabButtons) Controls.Add(b);
            y += tabButtons[0].Height + Dpi.S(10);

            if (tab == 0)
            {
                // 과목별
                int legendW = Legend(pad + inner, y);
                Txt about = Theme.Text("색이 진할수록 그 과목 문항을 많이 풀어 본 것 · 오른쪽 숫자는 정답률", 8.25f, false, Theme.Ink2)
                    .Within(inner - legendW - Dpi.S(8));
                about.Location = new Point(pad + Dpi.S(2), y + Math.Max(0, (Dpi.S(13) - about.Height) / 2));
                Controls.Add(about);
                y += Math.Max(Dpi.S(13), about.Height) + Dpi.S(8);
                int rows = Math.Max(1, (stats.Count + 4) / 5);
                int tileH = Math.Max(Dpi.S(46), Theme.Ui(8.25f, true).Height + Theme.Ui(8f).Height + Dpi.S(16));
                var heat = new TopicHeatControl { Bounds = new Rectangle(pad, y, inner, rows * tileH + (rows - 1) * Dpi.S(6)) };
                heat.Set(stats);
                Controls.Add(heat);
                y += heat.Height + Dpi.S(14);
            }
            else if (tab == 2) y = RenderNote(pad, inner, y) + Dpi.S(8);
            else
            {
                // 날짜별
                Txt about2 = Theme.Text("최근 " + DayHeatControl.Weeks + "주 · 하루에 푼 문제 수", 8.25f, false, Theme.Ink2);
                about2.Location = new Point(pad + Dpi.S(2), y);
                Controls.Add(about2);
                y += about2.Height + Dpi.S(10);
                var days = new DayHeatControl { Location = new Point(pad, y) };
                days.Set(deck.DayLog);
                Controls.Add(days);
                int dx = days.Right + Dpi.S(20), dw = pad + inner - dx;
                string from = Heat.DayKey(-6);
                int recent = deck.DayLog.Where(kv => string.CompareOrdinal(kv.Key, from) >= 0).Sum(kv => kv.Value.Length >= 2 ? kv.Value[0] + kv.Value[1] : 0);
                Txt week = Theme.Text("이번 7일", 8.25f, false, Theme.Ink2);
                week.Location = new Point(dx, y);
                Txt weekNum = Theme.Text(recent + "문제", 15f, true);
                weekNum.Location = new Point(dx, week.Bottom + Dpi.S(2));
                Txt since = Theme.Text("날짜별 기록은 이 버전부터 쌓여요. 예전에 푼 것은 과목별에만 들어 있습니다.", 8.25f, false, Theme.Ink3, dw);
                since.Location = new Point(dx, weekNum.Bottom + Dpi.S(8));
                Controls.AddRange(new Control[] { week, weekNum, since });
                y = RenderGoal(pad, inner, Math.Max(days.Bottom, since.Bottom) + Dpi.S(14)) + Dpi.S(14);
            }

            Txt foot = Theme.Text((tab == 0 ? "기본 제공 문항만 셉니다. " : "") + "기록은 이 PC 에만 저장돼요.", 8.25f, false, Theme.Ink3, inner);
            foot.Location = new Point(pad, y);
            Controls.Add(foot);
            y = foot.Bottom + Dpi.S(14);

            Size = new Size(Dpi.S(W), y);
            ResumeLayout();
            Invalidate();
        }

        /// 범례 "적게 ▢▢▢▢▢ 많이" 를 오른쪽 끝(right)에 맞춰 놓고 너비를 돌려준다.
        int Legend(int right, int y)
        {
            Txt more = Theme.Text("많이", 8.25f, false, Theme.Ink3), less = Theme.Text("적게", 8.25f, false, Theme.Ink3);
            int side = Dpi.S(13), step = Dpi.S(16), dotsW = step * 4 + side;
            int width = less.Width + Dpi.S(5) + dotsW + Dpi.S(5) + more.Width;
            int x = right - width;
            less.Location = new Point(x, y + (side - less.Height) / 2);
            var dots = new LegendDots { Bounds = new Rectangle(less.Right + Dpi.S(5), y, dotsW, side) };
            more.Location = new Point(dots.Right + Dpi.S(5), y + (side - more.Height) / 2);
            Controls.AddRange(new Control[] { less, dots, more });
            return width;
        }

        sealed class LegendDots : Control
        {
            public LegendDots()
            {
                SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
                SetStyle(ControlStyles.Selectable, false);
                TabStop = false;
            }

            protected override void OnPaintBackground(PaintEventArgs e) { }

            protected override void OnPaint(PaintEventArgs e)
            {
                Graphics g = e.Graphics;
                Theme.PaintBehind(g, this);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                float k = Dpi.K;
                int side = Dpi.S(13), step = Dpi.S(16);
                for (int i = 0; i < Theme.Heat.Length; i++)
                {
                    var r = new RectangleF(i * step, 0, side, side);
                    Theme.FillRound(g, r, 4 * k, Theme.Heat[i]);
                    if (i == 0) Theme.StrokeRound(g, RectangleF.Inflate(r, -k * 0.75f, -k * 0.75f), 3.5f * k, Theme.Rule, 1.5f * k);
                }
            }
        }

        // ── 자체 점검용 ──
        public Size ContentSize { get { return Size; } }
        /// 탭 버튼들의 글자와, 불이 켜진 칸
        public string[] TabTitles { get { return tabButtons.Select(b => b.Text).ToArray(); } }
        public int TabLit { get { return tabButtons.FindIndex(b => b.Primary); } }
        /// 지금 화면에 놓인 히트맵: 과목별 칸과 날짜별 칸이 각각 몇 개인지 (탭마다 하나만 있어야 한다)
        public int TopicHeatCount { get { return Controls.OfType<TopicHeatControl>().Count(); } }
        public int DayHeatCount { get { return Controls.OfType<DayHeatControl>().Count(); } }
    }
}
