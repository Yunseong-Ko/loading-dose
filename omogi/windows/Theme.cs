// 창의 생김새 (Mac 판 omogi/theme.swift 에 해당한다).
// 크림색 바탕, 갈색 글자, 잎사귀 초록 하나 — 둥근 알약 버튼과 둥근 카드로 포근하게.
// 글자는 전부 실제 글꼴과 배율로 재서 놓는다 (칸 크기를 미리 정해 두지 않는다). 그래서 글꼴이나 배율이 달라도 잘리지 않는다.

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

namespace Omogi
{
    static class Theme
    {
        public static Color Rgb(int hex) { return Color.FromArgb((hex >> 16) & 255, (hex >> 8) & 255, hex & 255); }

        public static readonly Color Bg = Rgb(0xf7f0dc);          // 크림색 바탕
        public static readonly Color Panel = Rgb(0xfffaec);       // 한 톤 밝은 카드
        public static readonly Color Ink = Rgb(0x5a4633);         // 따뜻한 갈색 글자
        public static readonly Color Ink2 = Rgb(0x8a745c);
        public static readonly Color Ink3 = Rgb(0xb3a088);
        public static readonly Color Rule = Rgb(0xe6d9b8);
        public static readonly Color Btn = Rgb(0xfffaec);
        public static readonly Color BtnHover = Rgb(0xfff3cf);
        public static readonly Color BtnShade = Rgb(0xdccfae);    // 버튼 아래 그늘
        public static readonly Color BtnOff = Rgb(0xeee3c8);      // 꺼진 버튼 (rule 을 바탕에 옅게 얹은 색)
        public static readonly Color Accent = Rgb(0x4dbb8e);      // 잎사귀 초록
        public static readonly Color AccentHi = Rgb(0x62c99e);
        public static readonly Color AccentLo = Rgb(0x349a72);
        public static readonly Color OnAccent = Rgb(0xffffff);
        public static readonly Color AccentWash = Rgb(0xe9f6e6);  // 새 버전 알림 카드의 바탕
        public static readonly Color Tag = Rgb(0xf6c95c);         // 머리띠 노랑
        public static readonly Color Good = Rgb(0x349a72);
        public static readonly Color Bad = Rgb(0xd9694f);
        /// 히트맵 색 단계 0~4
        public static readonly Color[] Heat = { Panel, Rgb(0xdff1d6), Rgb(0xb4e0bb), Rgb(0x7fcda2), AccentLo };

        // ── 글꼴 ──
        // 크기를 픽셀로 정해 Dpi.K 를 그대로 따르게 한다 (점 단위로 두면 자체 점검에서 흉내 낸 배율을 따라오지 않는다).
        static readonly Dictionary<string, Font> fonts = new Dictionary<string, Font>();
        static string family;

        static string Family
        {
            get
            {
                if (family == null)
                {
                    family = "Malgun Gothic";
                    try
                    {
                        using (var probe = new Font(family, 9f))
                            if (!string.Equals(probe.Name, family, StringComparison.OrdinalIgnoreCase)) family = SystemFonts.MessageBoxFont.FontFamily.Name;
                    }
                    catch { family = SystemFonts.MessageBoxFont.FontFamily.Name; }
                }
                return family;
            }
        }

        public static Font Ui(float pt, bool bold = false, bool mono = false)
        {
            float px = (float)Math.Round(pt * 96f / 72f * Dpi.K * 4f) / 4f;
            string key = px + (bold ? "b" : "") + (mono ? "m" : "");
            Font f;
            if (!fonts.TryGetValue(key, out f))
            {
                f = new Font(mono ? "Consolas" : Family, px, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel);
                fonts[key] = f;
            }
            return f;
        }

        // ── 글자 재기와 그리기 (같은 옵션으로 재고 그려서 둘이 어긋나지 않는다) ──
        const TextFormatFlags BaseFlags = TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding;

        static TextFormatFlags Flags(string text, int width)
        {
            if (width > 0) return BaseFlags | TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl;
            return text.IndexOf('\n') >= 0 ? BaseFlags : BaseFlags | TextFormatFlags.SingleLine;
        }

        /// width 가 0 이면 한 줄(또는 준 줄바꿈 그대로), 0 보다 크면 그 너비에서 줄을 바꿔 잰다.
        public static Size Measure(string text, Font font, int width = 0)
        {
            if (string.IsNullOrEmpty(text)) return new Size(0, font.Height);
            Size s = TextRenderer.MeasureText(text, font, new Size(width > 0 ? width : int.MaxValue, int.MaxValue), Flags(text, width));
            return new Size(s.Width, Math.Max(s.Height, 1));
        }

        public static void Draw(Graphics g, string text, Font font, Rectangle r, Color color, int wrapWidth = 0, TextFormatFlags extra = TextFormatFlags.Default)
        {
            if (string.IsNullOrEmpty(text)) return;
            TextRenderer.DrawText(g, text, font, r, color,
                Flags(text, wrapWidth) | extra | TextFormatFlags.PreserveGraphicsClipping | TextFormatFlags.PreserveGraphicsTranslateTransform);
        }

        public static GraphicsPath Round(RectangleF r, float radius)
        {
            float d = Math.Max(1f, Math.Min(radius * 2, Math.Min(r.Width, r.Height)));
            var p = new GraphicsPath();
            p.AddArc(r.Left, r.Top, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Top, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.Left, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        public static void FillRound(Graphics g, RectangleF r, float radius, Color fill)
        {
            using (GraphicsPath p = Round(r, radius))
            using (var b = new SolidBrush(fill))
                g.FillPath(b, p);
        }

        public static void StrokeRound(Graphics g, RectangleF r, float radius, Color color, float width)
        {
            using (GraphicsPath p = Round(r, radius))
            using (var pen = new Pen(color, width))
                g.DrawPath(pen, p);
        }

        /// 이 컨트롤 뒤에 깔린 색 (둥근 모서리 바깥을 이 색으로 칠한다).
        public static Color Behind(Control c)
        {
            Control p = c.Parent;
            return p != null ? p.BackColor : Bg;
        }

        // ── 그림 (실행 파일 안에 들어 있다: header.png 언덕 그림, paper.png 종이 결) ──
        static readonly Dictionary<string, Bitmap> pictures = new Dictionary<string, Bitmap>();

        /// 실행 파일에 넣어 둔 그림. 없거나 못 읽으면 null (그러면 민무늬 크림색으로 그린다).
        public static Bitmap Picture(string name)
        {
            Bitmap b;
            if (pictures.TryGetValue(name, out b)) return b;
            b = null;
            try
            {
                using (Stream st = Assembly.GetExecutingAssembly().GetManifestResourceStream(name + ".png"))
                {
                    if (st != null)
                        using (var raw = new Bitmap(st)) b = new Bitmap(raw);       // 스트림을 닫아도 되게 베껴 둔다
                }
            }
            catch (Exception e) { b = null; Log.Write("그림을 읽지 못함 (" + name + "): " + e.Message); }
            pictures[name] = b;
            return b;
        }

        /// 그림을 부드럽게(바이큐빅) 늘이거나 줄여 그린다.
        public static void DrawSmooth(Graphics g, Image image, Rectangle dest, RectangleF source)
        {
            InterpolationMode im = g.InterpolationMode;
            PixelOffsetMode pm = g.PixelOffsetMode;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            using (var attr = new ImageAttributes())
            {
                attr.SetWrapMode(WrapMode.TileFlipXY);       // 가장자리가 옅어지지 않게
                g.DrawImage(image, dest, source.X, source.Y, source.Width, source.Height, GraphicsUnit.Pixel, attr);
            }
            g.InterpolationMode = im;
            g.PixelOffsetMode = pm;
        }

        // 종이 결: paper.png 를 절반 크기(96dpi 에서 128px)로 깔아 바탕을 채운다.
        static TextureBrush paper;
        static float paperK;
        static bool paperFailed;

        static TextureBrush Paper
        {
            get
            {
                if (paperFailed) return null;
                if (paper != null && paperK == Dpi.K) return paper;
                try
                {
                    Bitmap src = Picture("paper");
                    if (src == null) { paperFailed = true; return null; }
                    int side = Math.Max(16, Dpi.S(128));
                    var tile = new Bitmap(side, side, PixelFormat.Format32bppPArgb);
                    using (Graphics g = Graphics.FromImage(tile))
                    using (var attr = new ImageAttributes())
                    {
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                        attr.SetWrapMode(WrapMode.Tile);     // 이어 붙는 무늬라 가장자리는 반대편에서 이어 읽는다
                        g.DrawImage(src, new Rectangle(0, 0, side, side), 0, 0, src.Width, src.Height, GraphicsUnit.Pixel, attr);
                    }
                    if (paper != null) paper.Dispose();
                    paper = new TextureBrush(tile, WrapMode.Tile);
                    paperK = Dpi.K;
                    return paper;
                }
                catch (Exception e)
                {
                    paperFailed = true;
                    Log.Write("종이 결을 만들지 못함: " + e.Message);
                    return null;
                }
            }
        }

        /// 종이 결이 준비됐는지 (자체 점검용)
        public static bool HasPaper { get { return Paper != null; } }

        static bool IsPaper(Control c) { return c is ThemedForm || c is PaperPanel || c is PagePanel; }

        /// c 의 왼쪽 위가 종이의 기준점(창 내용의 왼쪽 위)에서 얼마나 떨어져 있는지. c 가 종이 위에 놓인 것이 아니면 false.
        static bool PaperOffset(Control c, out Point offset)
        {
            int x = 0, y = 0;
            Control cur = c;
            offset = Point.Empty;
            while (cur != null)
            {
                var form = cur as ThemedForm;
                if (form != null)
                {
                    Point scroll = form.AutoScrollPosition;      // 스크롤하면 종이도 내용과 함께 움직인다
                    offset = new Point(x - scroll.X, y - scroll.Y);
                    return true;
                }
                Control p = cur.Parent;
                if (p == null)
                {
                    offset = new Point(x, y);
                    return cur is PaperPanel || cur is PagePanel;
                }
                if (!IsPaper(p)) return false;
                x += cur.Left;
                y += cur.Top;
                cur = p;
            }
            return false;
        }

        /// 종이 결로 area 를 채운다 (origin: 이 그림판의 (0,0) 이 종이 기준점에서 떨어진 거리). 종이가 없으면 민무늬 크림색.
        public static void FillPaper(Graphics g, Rectangle area, Point origin)
        {
            TextureBrush b = Paper;
            if (b == null) { using (var flat = new SolidBrush(Bg)) g.FillRectangle(flat, area); return; }
            b.ResetTransform();
            b.TranslateTransform(-origin.X, -origin.Y);
            g.FillRectangle(b, area);
        }

        /// 이 컨트롤의 바닥을 칠한다: 종이 위에 놓였으면 창의 종이 결을 이어 그리고, 카드나 목록 안이면 그 색으로 칠한다.
        public static void PaintBehind(Graphics g, Control c)
        {
            Point origin;
            if ((IsPaper(c) || (c.Parent != null && IsPaper(c.Parent))) && PaperOffset(c, out origin))
            {
                FillPaper(g, c.ClientRectangle, origin);
                return;
            }
            g.Clear(c.Parent != null ? c.Parent.BackColor : Bg);
        }

        /// 창에 크림색 바탕을 입힌다 (ThemedForm 이 만들어질 때 부른다).
        public static void Dress(Form f)
        {
            f.BackColor = Bg;
            f.ForeColor = Ink;
            f.Font = Ui(9f);
            f.HandleCreated += (s, e) =>
            {
                try
                {
                    // Windows 11: 제목 줄도 같은 색으로. Windows 10 에서는 무시된다.
                    int caption = Bg.R | (Bg.G << 8) | (Bg.B << 16), text = Ink.R | (Ink.G << 8) | (Ink.B << 16);
                    Native.DwmSetWindowAttribute(f.Handle, 35 /* DWMWA_CAPTION_COLOR */, ref caption, 4);
                    Native.DwmSetWindowAttribute(f.Handle, 36 /* DWMWA_TEXT_COLOR */, ref text, 4);
                }
                catch { }
            };
        }

        /// 입력 칸·목록 같은 기본 컨트롤에 색을 맞춘다.
        public static void Tint(Control c)
        {
            c.BackColor = Panel;
            c.ForeColor = Ink;
        }

        /// 글자. width 가 0 보다 크면 그 너비에서 줄을 바꾼다. 크기는 글자에 맞춰진다.
        public static Txt Text(string text, float pt, bool bold = false, Color? color = null, int width = 0)
        {
            var t = new Txt { Font = Ui(pt, bold), ForeColor = color ?? Ink, Text = text ?? "" };
            t.Fit(width);
            return t;
        }

        /// 가는 가로줄
        public static Control Line(int x, int y, int width)
        {
            return new Panel { Bounds = new Rectangle(x, y, width, Math.Max(1, Dpi.S(2))), BackColor = Rule, TabStop = false };
        }

        /// 자체 점검용: 글자가 제 칸보다 큰 컨트롤이나, 부모 밖으로 나간 컨트롤이 있으면 그 이름을 돌려준다.
        public static string FitProblem(Control root)
        {
            foreach (Control c in root.Controls)
            {
                Rectangle room = root.DisplayRectangle;
                if (c.Left < room.Left || c.Top < room.Top || c.Right > Math.Max(room.Right, root.ClientSize.Width) || c.Bottom > Math.Max(room.Bottom, root.ClientSize.Height))
                    return "칸 밖: " + Name(c) + " " + c.Bounds + " (부모 " + room.Size + ")";
                var fit = c as IFitText;
                if (fit != null)
                {
                    Size need = fit.TextNeed();
                    if (need.Width > c.Width || need.Height > c.Height)
                        return "글자가 칸보다 큼: " + Name(c) + " (필요 " + need.Width + "x" + need.Height + ", 칸 " + c.Width + "x" + c.Height + ")";
                }
                string inner = FitProblem(c);
                if (inner != null) return inner;
            }
            return null;
        }

        static string Name(Control c)
        {
            string t = (c.Text ?? "").Replace("\n", " ");
            return c.GetType().Name + " \"" + (t.Length > 16 ? t.Substring(0, 16) + "…" : t) + "\"";
        }
    }

    /// 글자를 그리는 컨트롤이 제 글자에 필요한 크기를 알려 준다 (자체 점검에서 칸과 견준다).
    interface IFitText
    {
        Size TextNeed();
    }

    /// 글자 한 덩이. Label 대신 쓴다: 재는 방법과 그리는 방법이 같아서 잰 크기 그대로 들어간다.
    sealed class Txt : Control, IFitText
    {
        int wrap;                                   // 0 이면 줄을 바꾸지 않는다
        public HorizontalAlignment Align = HorizontalAlignment.Left;
        /// 켜면 칸보다 긴 한 줄 글자를 … 으로 줄인다 (이름처럼 길이를 모르는 글자에 쓴다).
        public bool Ellipsis;

        public Txt()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            AccessibleRole = AccessibleRole.StaticText;
        }

        /// 글자에 맞게 크기를 잡는다. width 가 0 보다 크면 그 너비에서 줄을 바꾼다.
        public Txt Fit(int width = 0)
        {
            wrap = Math.Max(0, width);
            Size s = Theme.Measure(Text, Font, wrap);
            Size = new Size(wrap > 0 ? wrap : s.Width, s.Height);
            return this;
        }

        /// 한 줄 글자를 주어진 너비 안에 둔다 (넘치면 … 으로 줄인다).
        public Txt Within(int width)
        {
            wrap = 0;
            Ellipsis = true;
            Size s = Theme.Measure(Text, Font, 0);
            Size = new Size(Math.Max(1, Math.Min(width, s.Width)), s.Height);
            return this;
        }

        public Size TextNeed()
        {
            if (Ellipsis) return new Size(0, Theme.Measure(Text, Font, 0).Height);
            Size s = Theme.Measure(Text, Font, wrap);
            return s;
        }

        public override Size GetPreferredSize(Size proposedSize) { return Theme.Measure(Text, Font, wrap); }

        protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Invalidate(); }
        protected override void OnPaintBackground(PaintEventArgs e) { }

        protected override void OnPaint(PaintEventArgs e)
        {
            Theme.PaintBehind(e.Graphics, this);
            TextFormatFlags extra = Align == HorizontalAlignment.Right ? TextFormatFlags.Right
                : Align == HorizontalAlignment.Center ? TextFormatFlags.HorizontalCenter : TextFormatFlags.Left;
            if (Ellipsis) extra |= TextFormatFlags.EndEllipsis;
            Theme.Draw(e.Graphics, Text, Font, ClientRectangle, ForeColor, wrap, extra);
        }
    }

    /// 소제목 머리띠: 노란 알약에 갈색 글자.
    sealed class TagLabel : Control, IFitText
    {
        public TagLabel(string text)
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            AccessibleRole = AccessibleRole.StaticText;
            Font = Theme.Ui(8.25f, true);
            Text = text;
            Size = TextNeed();
        }

        public Size TextNeed()
        {
            Size s = Theme.Measure(Text, Font, 0);
            return new Size(s.Width + Dpi.S(18), Math.Max(Dpi.S(20), s.Height + Dpi.S(4)));
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            Theme.PaintBehind(g, this);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            Theme.FillRound(g, new RectangleF(0, 0, Width, Height), Height / 2f, Theme.Tag);
            Size s = Theme.Measure(Text, Font, 0);
            Theme.Draw(g, Text, Font, new Rectangle((Width - s.Width) / 2, (Height - s.Height) / 2, s.Width, s.Height), Theme.Ink);
        }
    }

    /// 둥근 알약 버튼. Button 과 똑같이 만들고 쓴다 (Tab 으로 옮겨 가고 Space·Enter 로 누른다).
    /// Primary 를 켜면 초록으로 칠한다. 아래에 3px 그늘이 있고, 누르면 그만큼 내려앉는다.
    class PillButton : Button, IFitText
    {
        bool primary, hover, down, marked;

        /// 그늘 없이 납작한 칸으로 그린다 (과목 배지처럼 작은 칸에 두 줄을 넣을 때).
        public bool Flat;

        public PillButton()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            FlatStyle = FlatStyle.Flat;
            FlatAppearance.BorderSize = 0;
            UseMnemonic = false;
            Font = Theme.Ui(9f, true);
            ForeColor = Theme.Ink;
        }

        public PillButton(string text, Action click = null) : this()
        {
            Text = text;
            if (click != null) Click += (s, e) => click();
        }

        public bool Primary
        {
            get { return primary; }
            set { if (primary != value) { primary = value; Invalidate(); } }
        }

        /// 초록 테두리를 두른다 (달고 있는 배지).
        public bool Marked
        {
            get { return marked; }
            set { if (marked != value) { marked = value; Invalidate(); } }
        }

        /// 작은 글자 (바닥 줄의 버튼, 친구 목록의 버튼)
        public bool Small
        {
            set { Font = Theme.Ui(value ? 8.25f : 9f, true); }
        }

        int Lift { get { return Flat ? 0 : Dpi.S(3); } }

        public Size TextNeed()
        {
            Size s = Theme.Measure(Text, Font, 0);
            return Flat ? new Size(s.Width + Dpi.S(6), s.Height + Dpi.S(4)) : new Size(s.Width + Dpi.S(22), s.Height + Dpi.S(10) + Lift);
        }

        public override Size GetPreferredSize(Size proposedSize) { return TextNeed(); }

        /// 글자에 맞는 크기로 맞춘다 (적어도 minWidth x minHeight).
        public PillButton Fit(int minWidth = 0, int minHeight = 0)
        {
            Size s = TextNeed();
            Size = new Size(Math.Max(minWidth, s.Width), Math.Max(minHeight, s.Height));
            return this;
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hover = false; down = false; Invalidate(); }
        protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (e.Button == MouseButtons.Left) { down = true; Invalidate(); } }
        protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); if (down) { down = false; Invalidate(); } }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if ((e.Button & MouseButtons.Left) == 0) return;
            bool inside = ClientRectangle.Contains(e.Location);
            if (inside != down) { down = inside; Invalidate(); }
        }
        protected override void OnKeyDown(KeyEventArgs e) { base.OnKeyDown(e); if (e.KeyCode == Keys.Space && !down) { down = true; Invalidate(); } }
        protected override void OnKeyUp(KeyEventArgs e) { base.OnKeyUp(e); if (down) { down = false; Invalidate(); } }
        protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); down = false; Invalidate(); }
        protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
        protected override void OnEnabledChanged(EventArgs e) { base.OnEnabledChanged(e); hover = down = false; Invalidate(); }
        protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Invalidate(); }
        protected override void OnPaintBackground(PaintEventArgs e) { }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            Theme.PaintBehind(g, this);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            bool on = Enabled;
            float k = Dpi.K;
            int lift = Lift;
            var face = new RectangleF(0.5f, 0.5f, Width - 1f, Height - lift - 1f);
            float radius = Flat ? 8 * k : Math.Min(face.Height / 2f, 14 * k);
            if (on && !Flat)
            {
                var shade = face;
                shade.Offset(0, lift);
                Theme.FillRound(g, shade, radius, primary ? Theme.AccentLo : Theme.BtnShade);
            }
            if (down && on && !Flat) face.Offset(0, lift - 1);
            RectangleF inner = RectangleF.Inflate(face, -1, -1);
            if (on || !Flat)
            {
                Color fill = !on ? Theme.BtnOff
                    : primary ? (hover ? Theme.AccentHi : Theme.Accent)
                    : (hover || down ? Theme.BtnHover : Theme.Btn);
                Theme.FillRound(g, inner, radius, fill);
            }
            if (on && marked) Theme.StrokeRound(g, inner, radius, Theme.Accent, 2f * k);
            else if (on && !primary) Theme.StrokeRound(g, inner, radius, Theme.BtnShade, 1.5f * k);

            Color color = !on ? Theme.Ink3 : primary ? Theme.OnAccent : ForeColor;
            Size s = Theme.Measure(Text, Font, 0);
            Rectangle box = Rectangle.Round(inner);
            int room = box.Width - Dpi.S(4);
            if (s.Width > room && Text.IndexOf('\n') < 0)
                Theme.Draw(g, Text, Font, new Rectangle(box.Left + Dpi.S(2), box.Top + (box.Height - s.Height) / 2, room, s.Height), color, 0, TextFormatFlags.EndEllipsis);
            else
                Theme.Draw(g, Text, Font, new Rectangle(box.Left + (box.Width - s.Width) / 2, box.Top + (box.Height - s.Height) / 2, s.Width, s.Height), color, 0, TextFormatFlags.HorizontalCenter);

            if (Focused && ShowFocusCues && on)
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                using (GraphicsPath p = Theme.Round(RectangleF.Inflate(inner, -3 * k, -3 * k), Math.Max(2f, radius - 3 * k)))
                using (var pen = new Pen(primary ? Theme.OnAccent : Theme.AccentLo, Math.Max(1f, k)) { DashStyle = DashStyle.Dot })
                    g.DrawPath(pen, p);
            }
        }
    }

    /// 둥근 체크 상자. 켜지면 초록으로 차고 흰 체크가 그려진다. 제목과 그 아래 설명(Note)을 한 컨트롤이 함께 그리고,
    /// 둘 다 너비에 맞춰 줄을 바꾼다. Tab 으로 옮겨 가고 Space·Enter 로 켜고 끈다.
    sealed class PillCheck : CheckBox, IFitText
    {
        string note = "";
        bool hover;
        public Font NoteFont = Theme.Ui(8.25f);

        public PillCheck()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            FlatStyle = FlatStyle.Flat;
            AutoSize = false;
            UseMnemonic = false;
            Font = Theme.Ui(9.75f, true);
            ForeColor = Theme.Ink;
        }

        public PillCheck(string text, string note = "") : this()
        {
            Text = text;
            Note = note;
        }

        public string Note
        {
            get { return note; }
            set { note = value ?? ""; AccessibleDescription = note; Invalidate(); }
        }

        int Side { get { return Dpi.S(18); } }
        int TextX { get { return Side + Dpi.S(9); } }
        int Pad { get { return Dpi.S(3); } }
        int RowH { get { return Math.Max(Side, Font.Height); } }
        int TextRoom(int width) { return Math.Max(1, width - TextX - Dpi.S(2)); }

        int TitleBlock(int room)
        {
            return Math.Max(Side, (RowH - Font.Height) / 2 + Theme.Measure(Text, Font, room).Height);
        }

        /// 이 너비에 놓았을 때 필요한 높이
        public int HeightFor(int width)
        {
            int room = TextRoom(width), h = TitleBlock(room);
            if (note.Length > 0) h += Dpi.S(2) + Theme.Measure(note, NoteFont, room).Height;
            return h + Pad * 2;
        }

        /// 이 너비에 맞춰 높이를 잡는다.
        public PillCheck Fit(int width)
        {
            Size = new Size(width, HeightFor(width));
            return this;
        }

        /// 한 줄로 놓았을 때 필요한 너비
        public int WidthNeed
        {
            get { return TextX + Dpi.S(2) + Math.Max(Theme.Measure(Text, Font, 0).Width, note.Length > 0 ? Theme.Measure(note, NoteFont, 0).Width : 0); }
        }

        public Size TextNeed()
        {
            int room = TextRoom(Width);
            int widest = Theme.Measure(Text, Font, room).Width;                     // 줄을 바꿔도 남는 가장 긴 줄 (칸보다 긴 낱말이 있으면 넘친다)
            if (note.Length > 0) widest = Math.Max(widest, Theme.Measure(note, NoteFont, room).Width);
            return new Size(widest > room ? TextX + Dpi.S(2) + widest : 0, HeightFor(Width));
        }

        public override Size GetPreferredSize(Size proposedSize)
        {
            int w = proposedSize.Width > 1 ? proposedSize.Width : WidthNeed;
            return new Size(w, HeightFor(w));
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hover = false; Invalidate(); }
        protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
        protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Invalidate(); }
        protected override void OnCheckedChanged(EventArgs e) { base.OnCheckedChanged(e); Invalidate(); }
        protected override void OnEnabledChanged(EventArgs e) { base.OnEnabledChanged(e); Invalidate(); }
        protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Invalidate(); }
        protected override void OnPaintBackground(PaintEventArgs e) { }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter && !e.Alt && !e.Control && Enabled)
            {
                e.Handled = true;
                e.SuppressKeyPress = true;
                Checked = !Checked;
                return;
            }
            base.OnKeyDown(e);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            Theme.PaintBehind(g, this);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float k = Dpi.K;
            int side = Side, rowH = RowH;
            var box = new RectangleF(k, Pad + (rowH - side) / 2f, side, side);
            if (Checked)
            {
                Theme.FillRound(g, box, 6 * k, Enabled ? Theme.Accent : Theme.Ink3);
                float cx = box.Left + box.Width / 2f, cy = box.Top + box.Height / 2f;
                using (var pen = new Pen(Color.White, 2.4f * k) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
                    g.DrawLines(pen, new[] { new PointF(cx - 4.5f * k, cy), new PointF(cx - 1.5f * k, cy + 3.5f * k), new PointF(cx + 4.5f * k, cy - 3.5f * k) });
            }
            else
            {
                RectangleF inner = RectangleF.Inflate(box, -k, -k);
                Theme.FillRound(g, inner, 5 * k, Theme.Panel);
                Theme.StrokeRound(g, inner, 5 * k, hover && Enabled ? Theme.Ink3 : Theme.BtnShade, 2 * k);
            }

            int x = TextX, room = TextRoom(Width);
            int y = Pad + (rowH - Font.Height) / 2;
            Size title = Theme.Measure(Text, Font, room);
            Theme.Draw(g, Text, Font, new Rectangle(x, y, room, title.Height), Enabled ? ForeColor : Theme.Ink3, room);
            if (note.Length > 0)
            {
                int ny = Pad + TitleBlock(room) + Dpi.S(2);
                Theme.Draw(g, note, NoteFont, new Rectangle(x, ny, room, Math.Max(1, Height - ny)), Enabled ? Theme.Ink2 : Theme.Ink3, room);
            }

            if (Focused && ShowFocusCues)
            {
                using (GraphicsPath p = Theme.Round(new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f), 6 * k))
                using (var pen = new Pen(Theme.AccentLo, Math.Max(1f, k)) { DashStyle = DashStyle.Dot })
                    g.DrawPath(pen, p);
            }
        }
    }

    /// 둥근 카드. 안에 다른 컨트롤을 넣을 수 있다.
    sealed class CardPanel : Panel
    {
        Color border = Theme.Rule;

        public CardPanel()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = Theme.Panel;
            TabStop = false;
        }

        public CardPanel Tinted(Color fill, Color edge)
        {
            BackColor = fill;
            border = edge;
            Invalidate();
            return this;
        }

        protected override void OnPaintBackground(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            Theme.PaintBehind(g, this);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float k = Dpi.K;
            var r = new RectangleF(k, k, Width - 2 * k, Height - 2 * k);
            Theme.FillRound(g, r, 14 * k, BackColor);
            Theme.StrokeRound(g, r, 14 * k, border, 2 * k);
        }
    }

    /// 모든 창의 바탕: 종이 결을 깔고(없으면 민무늬 크림색), 글자색과 글꼴을 맞춘다.
    class ThemedForm : Form
    {
        public ThemedForm()
        {
            Theme.Dress(this);
            DoubleBuffered = true;
            SetStyle(ControlStyles.ResizeRedraw, true);
        }

        protected override void OnPaintBackground(PaintEventArgs e)
        {
            Theme.PaintBehind(e.Graphics, this);
        }

        protected override void OnScroll(ScrollEventArgs se)
        {
            base.OnScroll(se);
            Invalidate();
        }
    }

    /// 창 안에서 내용을 올려 두는 판. 창과 같은 종이 결을 이어 그린다.
    sealed class PaperPanel : Panel
    {
        public PaperPanel()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = Theme.Bg;
            TabStop = false;
        }

        protected override void OnPaintBackground(PaintEventArgs e)
        {
            Theme.PaintBehind(e.Graphics, this);
        }
    }

    /// 창 안에서 갈아 끼우는 화면 하나 (홈·기록·옷장…). 예전에는 화면마다 창이 따로 있었는데, 이제는 창(HubForm) 하나가
    /// 이 판들을 번갈아 보여 준다. 화면은 제 내용에 맞춰 Size 를 정하고, 창이 그 크기에 맞춘다 (화면보다 길면 창이 스크롤한다).
    class PagePanel : ContainerControl
    {
        public PagePanel()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            AutoScaleMode = AutoScaleMode.None;         // 자동 배율은 쓰지 않는다. 크기는 Dpi.S() 와 잰 글자 크기로 직접 정한다.
            BackColor = Theme.Bg;
            ForeColor = Theme.Ink;
            Font = Theme.Ui(9f);
            TabStop = false;
            Visible = false;                            // 창이 이 화면을 고를 때 보이게 한다
        }

        protected override void OnPaintBackground(PaintEventArgs e)
        {
            Theme.PaintBehind(e.Graphics, this);
        }

        /// 화면이 보이기 직전에 불린다. 여기서 내용을 지금 상태로 다시 그린다.
        public virtual void WillShow() { }

        /// 화면이 보인 직후에 불린다 (입력 칸에 커서를 두거나, 서버에서 새 소식을 받아 올 때).
        public virtual void DidShow() { }
    }

    /// 그림 한 장 (픽셀 그림은 미리 키워서 준다). 바닥은 놓인 곳의 종이 결이나 카드 색을 그대로 잇는다.
    /// 그림은 이 컨트롤이 없어질 때 함께 치운다.
    sealed class Pic : Control
    {
        Image image;

        public Pic(Image image, Rectangle bounds)
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, false);
            TabStop = false;
            this.image = image;
            Bounds = bounds;
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }

        protected override void OnPaint(PaintEventArgs e)
        {
            Theme.PaintBehind(e.Graphics, this);
            if (image == null) return;
            e.Graphics.InterpolationMode = InterpolationMode.NearestNeighbor;
            e.Graphics.DrawImageUnscaled(image, (Width - image.Width) / 2, (Height - image.Height) / 2);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && image != null) { image.Dispose(); image = null; }
            base.Dispose(disposing);
        }
    }
}
