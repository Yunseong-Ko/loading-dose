// 꼬마 뱁새(문제를 맞히면 모이는 것)와 옷장. Mac 판의 wardrobe.swift 와 같은 규칙이다.
// 전부 내 컴퓨터(%APPDATA%\Omogi\wardrobe.json)에 저장한다. 입은 옷과 오늘 맞힌 수는 마을(Village.cs)이 친구에게 보인다.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows.Forms;

namespace Omogi
{
    /// 옷 한 가지. Row 는 wear.png 의 줄 번호 (tools/make_pet_sprites.py 의 ITEMS 순서).
    sealed class WearItem
    {
        public string Id, Name, Slot, Note;
        public int Row, Price;          // Price 가 0 이면 살 수 없고 조건을 채우면 받는다
    }

    static class Wardrobe
    {
        public const int DailyCap = 150;         // 하루에 받을 수 있는 꼬마 뱁새
        public const int MedalGoal = 100;       // 한 과목에서 이만큼 맞히면 그 과목 배지
        public const string Head = "머리", Face = "얼굴", Neck = "목";
        public static event Action Changed;

        // 값은 싼 것부터 가파르게 오른다 (처음 몇 개는 금방, 뒤로 갈수록 오래). 살 수 있는 11개의 값을 더하면 5,390 으로 기본 문항 수(2,820)의 두 배쯤이다.
        // 마지막 왕관은 살 수 없고, 기본 문항을 전부 한 번씩 풀어 보면 받는다. Row 는 wear.png 의 줄 번호라 순서와 상관없다.
        public static readonly WearItem[] Items =
        {
            new WearItem { Id = "scarf", Row = 0, Name = "빨간 목도리", Slot = Neck, Price = 50 },
            new WearItem { Id = "straw", Row = 1, Name = "밀짚모자", Slot = Head, Price = 100 },
            new WearItem { Id = "glasses", Row = 2, Name = "동그란 안경", Slot = Face, Price = 150 },
            new WearItem { Id = "mask", Row = 33, Name = "수술 마스크", Slot = Face, Price = 220 },
            new WearItem { Id = "scrubcap", Row = 3, Name = "수술모", Slot = Head, Price = 300 },
            new WearItem { Id = "bowtie", Row = 34, Name = "나비넥타이", Slot = Neck, Price = 400 },
            new WearItem { Id = "steth", Row = 4, Name = "청진기", Slot = Neck, Price = 520 },
            new WearItem { Id = "phones", Row = 35, Name = "헤드폰", Slot = Head, Price = 650 },
            new WearItem { Id = "shades", Row = 36, Name = "선글라스", Slot = Face, Price = 800 },
            new WearItem { Id = "gradcap", Row = 5, Name = "학사모", Slot = Head, Price = 1000 },
            new WearItem { Id = "santa", Row = 37, Name = "산타 모자", Slot = Head, Price = 1200 },
            new WearItem { Id = "crown", Row = 6, Name = "왕관", Slot = Head, Price = 0, Note = "all" },     // 살 수 없다. 기본 문항을 전부 풀어 보면 받는다
        };
        /// wear.png 의 줄 수: 옷 8줄(0~7) + 과목 배지 25줄(8~32) + 새 옷 5줄(33~37)
        public const int SheetRows = 38;

        /// 과목별 배지: 그 과목에서 MedalGoal 문제를 맞히면 받는다. 순서는 packs/kmle.txt 의 과목 순서이고 wear.png 의 8번째 줄부터다.
        public static readonly string[] Topics =
        {
            "해부학", "생화학", "생리학", "병리학", "약리학", "순환기", "호흡기", "소화기", "신장", "내분비", "혈액", "종양", "감염",
            "알레르기", "류마티스", "외과 총론", "외과 각론", "산과", "부인과", "소아청소년과 총론", "소아청소년과 각론",
            "정신건강의학과", "마이너", "예방의학", "의료법규",
        };
        public static readonly WearItem[] Badges = Topics.Select((t, i) =>
            new WearItem { Id = "badge" + i, Row = 8 + i, Name = t + " 배지", Slot = Neck, Price = 0, Note = t }).ToArray();

        static bool loaded;
        static int minis, dayCount, streak, correctCount;
        static string day = "", correctDay = "";
        static HashSet<string> owned = new HashSet<string>();
        static Dictionary<string, string> worn = new Dictionary<string, string>();
        static Dictionary<string, int> topicCorrect = new Dictionary<string, int>();

        static string FilePath { get { return Path.Combine(Config.Dir, "wardrobe.json"); } }
        static string Today { get { return DateTime.Now.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture); } }

        /// 저장한 것을 다시 읽는다 (자체 점검에서 폴더를 바꾼 뒤에도 쓴다).
        public static void Reload()
        {
            loaded = true;
            minis = dayCount = streak = correctCount = 0;
            day = correctDay = "";
            owned = new HashSet<string>();
            worn = new Dictionary<string, string>();
            topicCorrect = new Dictionary<string, int>();
            try
            {
                string text = SafeFile.Read(FilePath);
                if (text == null) return;
                var j = Json.Parse(text);
                double v;
                if (Json.Number(j, "minis", out v)) minis = Math.Max(0, (int)v);
                if (Json.Number(j, "dayCount", out v)) dayCount = Math.Max(0, (int)v);
                day = Json.Str(j, "day") ?? "";
                if (Json.Number(j, "ccount", out v)) correctCount = Math.Max(0, (int)v);
                correctDay = Json.Str(j, "cday") ?? "";
                var o = Json.Strings(j, "owned");
                if (o != null) owned = new HashSet<string>(o);
                object x;
                var d = j.TryGetValue("worn", out x) ? x as IDictionary<string, object> : null;
                if (d != null) foreach (var kv in d) if (kv.Value != null) worn[kv.Key] = kv.Value.ToString();
                d = j.TryGetValue("topicCorrect", out x) ? x as IDictionary<string, object> : null;
                if (d != null) foreach (var kv in d) topicCorrect[kv.Key] = Convert.ToInt32(kv.Value);
            }
            catch (Exception e) { SafeFile.Failed(FilePath); Log.Write("wardrobe.json 을 읽지 못함: " + e.Message); }
        }

        static void Load() { if (!loaded) Reload(); }

        static void Save()
        {
            try
            {
                var j = new Dictionary<string, object>
                {
                    { "minis", minis }, { "day", day }, { "dayCount", dayCount }, { "cday", correctDay }, { "ccount", correctCount },
                    { "owned", owned.OrderBy(s => s).ToList() }, { "worn", worn }, { "topicCorrect", topicCorrect },
                };
                SafeFile.Write(FilePath, Json.Write(j));
            }
            catch (Exception e) { Log.Write("wardrobe.json 을 쓰지 못함: " + e.Message); }
            if (Changed != null) Changed();
        }

        public static int Minis { get { Load(); return minis; } }
        public static int EarnedToday { get { Load(); return day == Today ? dayCount : 0; } }
        public static bool IsWorn(string id) { Load(); return worn.Values.Contains(id); }
        public static WearItem Item(string id) { return Items.FirstOrDefault(i => i.Id == id) ?? Badges.FirstOrDefault(i => i.Id == id); }
        public static string TodayKey { get { return Today; } }

        /// 가진 물건인지: 산 것, 또는 조건을 채운 과목 배지
        /// 기본 문항을 얼마나 풀어 봤는지 { 푼 문항 수, 전체 문항 수 }. 왕관의 조건이다. 앱이 켜질 때 이어 준다.
        public static Func<int[]> Progress;
        public static bool SolvedAll
        {
            get
            {
                int[] p = Progress != null ? Progress() : null;
                return p != null && p.Length == 2 && p[1] > 0 && p[0] >= p[1];
            }
        }

        public static bool Owns(string id)
        {
            Load();
            if (owned.Contains(id)) return true;          // 예전에 꼬마 뱁새로 산 왕관도 그대로 가진 것이다
            if (id == "crown") return SolvedAll;
            WearItem b = Badges.FirstOrDefault(i => i.Id == id);
            return b != null && TopicCount(b.Note) >= MedalGoal;
        }

        /// 그 과목에서 지금까지 맞힌 수
        public static int TopicCount(string topic)
        {
            Load();
            int n;
            return topicCorrect.TryGetValue(topic ?? "", out n) ? n : 0;
        }

        /// 오늘 맞힌 문제 수 (마을에서 친구에게 보인다)
        public static int CorrectToday { get { Load(); return correctDay == Today ? correctCount : 0; } }

        /// 입은 옷의 이름들을 겹치는 순서대로 (서버에 올리는 값, 예: "scarf,glasses,straw")
        public static string WornNames
        {
            get
            {
                Load();
                var names = new List<string>();
                foreach (string slot in new[] { Neck, Face, Head })
                {
                    string id;
                    if (worn.TryGetValue(slot, out id) && !string.IsNullOrEmpty(id)) names.Add(id);
                }
                return string.Join(",", names);
            }
        }

        /// 친구가 올린 옷 이름들을 줄 번호로 바꾼다 (모르는 이름은 건너뛴다).
        public static int[] RowsForNames(string names)
        {
            var rows = new List<int>();
            foreach (string n in (names ?? "").Split(new[] { ',' }, StringSplitOptions.RemoveEmptyEntries))
            {
                WearItem it = Item(n.Trim());
                if (it != null) rows.Add(it.Row);
            }
            return rows.ToArray();
        }

        /// 꼬마 뱁새를 n 마리 받는다. 하루 상한을 넘는 만큼은 버린다. 실제로 받은 수를 돌려준다.
        public static int Earn(int n)
        {
            Load();
            int today = EarnedToday;
            int got = Math.Max(0, Math.Min(n, DailyCap - today));
            if (got <= 0) return 0;
            day = Today;
            dayCount = today + got;
            minis += got;
            Save();
            return got;
        }

        /// 문제에 답했을 때. popped: 5연속에 펑 터지는 동작이 켜져 있는지 (꺼져 있으면 5연속 보너스를 바로 준다).
        /// 돌려주는 값: 이번 답으로 받은 꼬마 뱁새 수
        public static int Answered(bool correct, string topic, bool popped)
        {
            Load();
            if (!correct) { streak = 0; return 0; }
            correctCount = CorrectToday + 1;
            correctDay = Today;
            streak++;
            int got = Earn(1);
            if (streak >= 5)
            {
                streak = 0;
                if (!popped) got += Earn(10);
            }
            if (!string.IsNullOrEmpty(topic))
            {
                int n;
                topicCorrect.TryGetValue(topic, out n);
                topicCorrect[topic] = n + 1;
            }
            Save();
            return got;
        }

        public static bool Buy(string id)
        {
            Load();
            WearItem it = Item(id);
            if (it == null || it.Price <= 0 || owned.Contains(id) || minis < it.Price) return false;
            minis -= it.Price;
            owned.Add(id);
            Save();
            return true;
        }

        /// 입히거나(같은 자리의 다른 물건은 벗는다), 이미 입고 있으면 벗긴다.
        public static void ToggleWear(string id)
        {
            Load();
            WearItem it = Item(id);
            if (it == null || !Owns(id)) return;
            string now;
            if (worn.TryGetValue(it.Slot, out now) && now == id) worn.Remove(it.Slot); else worn[it.Slot] = id;
            Save();
        }

        static int[] Rows(Dictionary<string, string> w)
        {
            var rows = new List<int>();
            foreach (string slot in new[] { Neck, Face, Head })          // 목 → 얼굴 → 머리 순서로 겹친다
            {
                string id;
                if (w.TryGetValue(slot, out id) && Item(id) != null) rows.Add(Item(id).Row);
            }
            return rows.ToArray();
        }

        /// 입은 물건의 줄 번호
        public static int[] WornRows { get { Load(); return Rows(worn); } }

        /// 이 물건을 입혀 본 모습 (지금 입은 것에서 같은 자리만 바꾼다)
        public static int[] RowsTrying(string id)
        {
            Load();
            WearItem it = Item(id);
            if (it == null) return WornRows;
            var w = new Dictionary<string, string>(worn);
            w[it.Slot] = id;
            return Rows(w);
        }

        public static void DebugGrant(int n) { Load(); minis += n; Save(); }       // 자체 점검용
    }

    /// 옷장 화면: 위에 가진 꼬마 뱁새 수와 입은 모습, 그 아래는 "옷 | 과목 배지" 탭으로 한 번에 하나만 보여 준다.
    sealed class WardrobePage : PagePanel
    {
        readonly Pet pet;
        const int RowH = 44, CellH = 35, W = 600, TabY = 134, ListTop = 174;
        int tab;                                    // 0: 옷, 1: 과목 배지
        List<PillButton> tabButtons = new List<PillButton>();
        readonly List<PillButton> itemButtons = new List<PillButton>(), badgeButtons = new List<PillButton>();

        public WardrobePage(Pet pet)
        {
            this.pet = pet;
            Text = "옷장";
            Wardrobe.Changed += OnChanged;
            Render();
        }

        static int ItemRows { get { return (Wardrobe.Items.Length + 1) / 2; } }       // 옷은 두 줄로 늘어놓는다
        static int BadgeRows { get { return (Wardrobe.Badges.Length + 4) / 5; } }

        void OnChanged() { if (!IsDisposed && Visible) Render(); }

        public override void WillShow() { Render(); }

        /// 지금 고른 탭 (0: 옷, 1: 과목 배지)
        public int Tab { get { return tab; } }

        /// 탭을 고른다 (화면을 그 자리에서 다시 그린다).
        public void SelectTab(int index)
        {
            if (IsDisposed) return;
            tab = index == 1 ? 1 : 0;
            Render();
        }

        // 탭 버튼을 눌렀을 때: 누른 버튼이 그 자리에서 사라지지 않게, 누름 처리가 끝난 뒤에 다시 그린다.
        void PickTab(int index)
        {
            if (IsHandleCreated && Visible) BeginInvoke((Action)(() => SelectTab(index)));
            else SelectTab(index);
        }

        // cropTop: 그림 위쪽의 빈 줄을 이만큼(스프라이트 픽셀) 잘라 낸다 (줄 간격이 좁은 목록에서 쓴다).
        Pic Picture(int[] rows, Rectangle r, int scale, int cropTop = 0)
        {
            Bitmap image = pet.PreviewImage(rows, Dpi.S(scale));
            if (image != null && cropTop > 0)
            {
                int cut = cropTop * Dpi.S(scale);
                Bitmap cropped = image.Clone(new Rectangle(0, cut, image.Width, image.Height - cut), image.PixelFormat);
                image.Dispose();
                image = cropped;
            }
            return new Pic(image, r);
        }

        public void Render()
        {
            SuspendLayout();
            foreach (Control c in Controls.Cast<Control>().ToList())
            {
                Controls.Remove(c);
                c.Dispose();                            // 그림(Pic)은 제 그림을 함께 치운다
            }
            itemButtons.Clear();
            badgeButtons.Clear();
            Controls.Add(Picture(Wardrobe.WornRows, Dpi.R(20, 8, 144, 112), 4));
            int tx = Dpi.S(180), tw = Dpi.S(W - 20) - tx;
            Txt minis = Theme.Text("꼬마 뱁새 " + Wardrobe.Minis + "마리", 15f, true);
            minis.Location = new Point(tx, Dpi.S(18));
            Txt today = Theme.Text("오늘 받은 수 " + Wardrobe.EarnedToday + " / " + Wardrobe.DailyCap, 9f, false, Theme.Ink2);
            today.Location = new Point(tx + Dpi.S(1), minis.Bottom + Dpi.S(4));
            Txt how = Theme.Text("문제를 맞히면 1마리. 다섯 번 연속으로 맞혀 펑 터지면, 흩어지는 꼬마들을 눌러서 잡으세요.", 8.25f, false, Theme.Ink2, tw);
            how.Location = new Point(tx + Dpi.S(1), today.Bottom + Dpi.S(6));
            Controls.AddRange(new Control[] { minis, today, how });
            Controls.Add(Theme.Line(Dpi.S(20), Dpi.S(126), Dpi.S(W - 40)));

            // 탭: 옷 n/12 | 과목 배지 n/25
            int owned = Wardrobe.Items.Count(i => Wardrobe.Owns(i.Id)), got = Wardrobe.Badges.Count(i => Wardrobe.Owns(i.Id));
            tabButtons = HubForm.Tabs(new[] { "옷 " + owned + "/" + Wardrobe.Items.Length, "과목 배지 " + got + "/" + Wardrobe.Badges.Length },
                tab, Dpi.S(20), Dpi.S(TabY), PickTab);
            foreach (PillButton b in tabButtons) Controls.Add(b);
            // 탭 버튼이 글자에 맞춰 높아졌으면(큰 글꼴) 목록을 그만큼 내린다.
            int listTop = Math.Max(ListTop, (int)Math.Ceiling((tabButtons[0].Bottom + Dpi.S(8)) / Dpi.K));
            int footTop;

            if (tab == 0)
            {
                // 물건 목록 (두 줄)
                int colW = (W - 40 - 16) / 2;
                for (int i = 0; i < Wardrobe.Items.Length; i++)
                {
                    WearItem it = Wardrobe.Items[i];
                    int x = 20 + (i % 2) * (colW + 16), y = listTop + (i / 2) * RowH;
                    bool have = Wardrobe.Owns(it.Id), wearing = Wardrobe.IsWorn(it.Id);
                    bool locked = !have && it.Price == 0;                                // 왕관: 살 수 없고 전 문항을 풀어야 받는다
                    bool can = have || (!locked && Wardrobe.Minis >= it.Price);
                    Controls.Add(Picture(have ? Wardrobe.RowsTrying(it.Id) : new[] { it.Row }, Dpi.R(x, y, 72, RowH), 2, 5));
                    int textX = Dpi.S(x + 76), textW = Dpi.S(colW - 76 - 80);
                    Txt name = Theme.Text(it.Name, 9.75f, true).Within(textW);
                    string sub = it.Slot;
                    if (locked)
                    {
                        int[] pr = Wardrobe.Progress != null ? Wardrobe.Progress() : new[] { 0, 0 };
                        sub = "전 문항 풀기 · " + pr[0] + "/" + pr[1];
                    }
                    else if (!have) sub += " · " + it.Price + "마리";
                    else if (wearing) sub += " · 입고 있어요";
                    Txt note = Theme.Text(sub, 8.25f, false, can ? Theme.Ink2 : Theme.Ink3).Within(textW);
                    int block = name.Height + Dpi.S(1) + note.Height, ty = Dpi.S(y) + Math.Max(0, (Dpi.S(RowH) - block) / 2);
                    name.Location = new Point(textX, ty);
                    note.Location = new Point(textX, name.Bottom + Dpi.S(1));
                    Controls.Add(name);
                    Controls.Add(note);
                    var b = new PillButton(have ? (wearing ? "벗기" : "입히기") : locked ? "잠김" : "사기")
                    {
                        Bounds = Dpi.R(x + colW - 76, y + (RowH - 32) / 2, 76, 32),
                        Enabled = can,
                        Primary = !have && can,                                          // 살 수 있으면 초록
                    };
                    b.Click += (s, e) =>
                    {
                        if (Wardrobe.Owns(it.Id)) Wardrobe.ToggleWear(it.Id);
                        else if (Wardrobe.Buy(it.Id)) Wardrobe.ToggleWear(it.Id);        // 사자마자 입혀 본다
                    };
                    Controls.Add(b);
                    itemButtons.Add(b);
                }
                footTop = listTop + RowH * ItemRows + 8;
            }
            else
            {
                // 과목 배지: 한 과목에서 100문제를 맞히면 받는다. 받은 것은 누르면 달고, 다시 누르면 뗀다.
                Txt about = Theme.Text("한 과목에서 " + Wardrobe.MedalGoal + "문제를 맞히면 받아요. 받은 배지를 누르면 목에 답니다.", 8.25f, false, Theme.Ink2)
                    .Within(Dpi.S(W - 40));
                about.Location = new Point(Dpi.S(22), Dpi.S(listTop));
                Controls.Add(about);
                int top = listTop + (int)Math.Ceiling(about.Height / Dpi.K) + 8, cw = (W - 40) / 5;
                for (int i = 0; i < Wardrobe.Badges.Length; i++)
                {
                    WearItem it = Wardrobe.Badges[i];
                    bool have = Wardrobe.Owns(it.Id);
                    string name = it.Note.Replace("소아청소년과", "소아").Replace("정신건강의학과", "정신");
                    var b = new PillButton(name + "\n" + (have ? "받음" : Wardrobe.TopicCount(it.Note) + "/" + Wardrobe.MedalGoal))
                    {
                        Flat = true,
                        Bounds = Dpi.R(20 + (i % 5) * cw, top + (i / 5) * CellH, cw - 4, CellH - 4),
                        Font = Theme.Ui(7.75f, have),
                        Enabled = have,
                        Marked = Wardrobe.IsWorn(it.Id),
                    };
                    b.Click += (s, e) => Wardrobe.ToggleWear(it.Id);
                    Controls.Add(b);
                    badgeButtons.Add(b);
                }
                footTop = top + CellH * BadgeRows + 8;
            }
            Txt foot = Theme.Text("이 컴퓨터에 저장됩니다. 입은 옷은 마을에서 친구에게 보여요.", 8.25f, false, Theme.Ink3);
            foot.Location = new Point(Dpi.S(20), Dpi.S(footTop));
            Controls.Add(foot);
            Size = new Size(Dpi.S(W), foot.Bottom + Dpi.S(12));
            ResumeLayout();
            Invalidate();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) Wardrobe.Changed -= OnChanged;
            base.Dispose(disposing);
        }

        // ── 자체 점검용 ──
        /// 옷 목록의 버튼들 (놓인 순서대로). 과목 배지 탭에서는 비어 있다.
        public List<PillButton> ItemButtons { get { return itemButtons.ToList(); } }
        /// 과목 배지 칸들. 옷 탭에서는 비어 있다.
        public List<PillButton> BadgeButtons { get { return badgeButtons.ToList(); } }
        public string[] TabTitles { get { return tabButtons.Select(b => b.Text).ToArray(); } }
        public int TabLit { get { return tabButtons.FindIndex(b => b.Primary); } }
    }
}
