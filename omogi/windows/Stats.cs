// 기록 창: 과목별로 얼마나 풀었는지(히트맵)와 날짜별로 푼 수. 전부 이 PC 에 있는 기록으로 그린다.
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
            return DateTime.Now.Date.AddDays(offset).ToString("yyyy-MM-dd");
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

    sealed class StatsForm : ThemedForm
    {
        readonly Deck deck;
        readonly PaperPanel body = new PaperPanel();
        const int W = 580;

        public StatsForm(Deck deck)
        {
            this.deck = deck;
            Text = "기록";
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            MinimizeBox = false;
            StartPosition = FormStartPosition.Manual;
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            Controls.Add(body);
            Render();
            Dpi.Center(this);
        }

        public void Render()
        {
            SuspendLayout();
            if (AutoScroll) AutoScrollPosition = Point.Empty;
            foreach (Control c in body.Controls.Cast<Control>().ToList()) { body.Controls.Remove(c); c.Dispose(); }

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
                body.Controls.Add(boxes[i]);
            }
            y += boxH + Dpi.S(14);

            // 과목별
            var tag = new TagLabel("과목별") { Location = new Point(pad, y) };
            body.Controls.Add(tag);
            int legendW = Legend(pad + inner, y + (tag.Height - Dpi.S(13)) / 2);
            Txt about = Theme.Text("색이 진할수록 그 과목 문항을 많이 풀어 본 것 · 오른쪽 숫자는 정답률", 8.25f, false, Theme.Ink2)
                .Within(inner - tag.Width - Dpi.S(8) - legendW - Dpi.S(8));
            about.Location = new Point(tag.Right + Dpi.S(8), y + (tag.Height - about.Height) / 2);
            body.Controls.Add(about);
            y += tag.Height + Dpi.S(8);
            int rows = Math.Max(1, (stats.Count + 4) / 5);
            int tileH = Math.Max(Dpi.S(46), Theme.Ui(8.25f, true).Height + Theme.Ui(8f).Height + Dpi.S(16));
            var heat = new TopicHeatControl { Bounds = new Rectangle(pad, y, inner, rows * tileH + (rows - 1) * Dpi.S(6)) };
            heat.Set(stats);
            body.Controls.Add(heat);
            y += heat.Height + Dpi.S(16);

            // 날짜별
            var tag2 = new TagLabel("날짜별") { Location = new Point(pad, y) };
            body.Controls.Add(tag2);
            Txt about2 = Theme.Text("최근 " + DayHeatControl.Weeks + "주 · 하루에 푼 문제 수", 8.25f, false, Theme.Ink2);
            about2.Location = new Point(tag2.Right + Dpi.S(8), y + (tag2.Height - about2.Height) / 2);
            body.Controls.Add(about2);
            y += tag2.Height + Dpi.S(10);
            var days = new DayHeatControl { Location = new Point(pad, y) };
            days.Set(deck.DayLog);
            body.Controls.Add(days);
            int dx = days.Right + Dpi.S(20), dw = pad + inner - dx;
            string from = Heat.DayKey(-6);
            int recent = deck.DayLog.Where(kv => string.CompareOrdinal(kv.Key, from) >= 0).Sum(kv => kv.Value.Length >= 2 ? kv.Value[0] + kv.Value[1] : 0);
            Txt week = Theme.Text("이번 7일", 8.25f, false, Theme.Ink2);
            week.Location = new Point(dx, y);
            Txt weekNum = Theme.Text(recent + "문제", 15f, true);
            weekNum.Location = new Point(dx, week.Bottom + Dpi.S(2));
            Txt since = Theme.Text("날짜별 기록은 이 버전부터 쌓여요. 예전에 푼 것은 과목별에만 들어 있습니다.", 8.25f, false, Theme.Ink3, dw);
            since.Location = new Point(dx, weekNum.Bottom + Dpi.S(8));
            body.Controls.AddRange(new Control[] { week, weekNum, since });
            y = Math.Max(days.Bottom, since.Bottom) + Dpi.S(14);

            Txt foot = Theme.Text("기본 제공 문항만 셉니다. 기록은 이 PC 에만 저장돼요.", 8.25f, false, Theme.Ink3, inner);
            foot.Location = new Point(pad, y);
            body.Controls.Add(foot);
            y = foot.Bottom + Dpi.S(14);

            body.Bounds = new Rectangle(0, 0, Dpi.S(W), y);
            Dpi.SizeToContent(this, body.Size);
            ResumeLayout();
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
            body.Controls.AddRange(new Control[] { less, dots, more });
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

        public void Open()
        {
            Render();
            Show();
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            Activate();
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); return; }
            base.OnFormClosing(e);
        }

        /// 자체 점검용: 창 안쪽을 통째로 PNG 로 남긴다 (화면보다 길어도 잘리지 않는다).
        public void Snapshot(string path) { Dpi.Snapshot(body, path); }
        public Size ContentSize { get { return body.Size; } }
    }
}
