// 집중 모드의 판단 규칙: 브라우저 창 제목만 보고 막을 사이트인지 정한다. Mac 판 omogi/focus.swift 의 matches() 에 해당한다.
// 화면이나 다른 프로그램을 건드리지 않으므로 따로 점검할 수 있다 (FocusRulesTest.cs).

using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace Omogi
{
    static class FocusRules
    {
        /// AskTab: 제목만으로는 모른다. 고른 탭의 이름을 읽어 TabAgrees 로 정한다.
        public enum Verdict { No, Yes, AskTab }

        // 막을 사이트. 제목에서 브라우저 이름을 뗀 마지막 토막이 사이트 이름이거나 "… • 사이트 이름" 꼴이면 막는다.
        // (유튜브 페이지 제목은 "… - YouTube", 인스타그램은 "Instagram" 또는 "이름 • Instagram 사진 및 동영상" 이다.
        //  사이트 이름을 검색한 결과 페이지나 그 이름이 들어간 글 제목은 해당하지 않는다.)
        // config.json 의 "blockSites" 로 바꿀 수 있다.
        public static List<string> Sites = new List<string> { "youtube", "instagram" };

        // 프로세스 이름 (.exe 제외, 소문자)
        static readonly HashSet<string> browsers = new HashSet<string>
            { "chrome", "msedge", "whale", "firefox", "brave", "opera", "vivaldi", "arc" };

        // 창 제목 끝에 붙는 이름. 뒤에 "(Incognito)", "Private Browsing" 같은 말이 더 붙기도 한다.
        static readonly Regex browserName = new Regex(
            @"^(google chrome|chrome|microsoft edge|네이버 웨일|naver whale|whale|웨일|mozilla firefox|firefox|brave|opera|vivaldi|arc)(\W.*)?$");
        static readonly Regex hidden = new Regex(@"\p{Cf}");                      // 보이지 않는 글자 (Edge 는 제 이름 안에 넣는다)
        static readonly Regex unread = new Regex(@"^\([\d+]+\)\s*");              // 알림 개수 "(3) "
        static readonly Regex morePages = new Regex(@"\s+(and \d+ more pages?|외 (페이지 \d+개|\d+개 페이지))$");      // Edge: 탭이 여럿일 때

        public static bool IsBrowser(string process)
        {
            return !string.IsNullOrEmpty(process) && browsers.Contains(process.ToLowerInvariant());
        }

        // 제목을 " - " 로 나눈 토막들
        static List<string> Split(string title)
        {
            return hidden.Replace(title ?? "", "").ToLowerInvariant().Replace(" – ", " - ").Replace(" — ", " - ")
                .Split(new[] { " - " }, StringSplitOptions.None)
                .Select(s => morePages.Replace(s.Trim(), "")).Where(s => s.Length > 0).ToList();
        }

        // 창 제목의 토막들에서 브라우저 이름부터 뒤를 뗀 것
        static List<string> PageParts(string title)
        {
            List<string> parts = Split(title);
            int i = parts.FindLastIndex(s => browserName.IsMatch(s));
            return i >= 0 ? parts.Take(i).ToList() : parts;
        }

        static bool IsSite(string part)
        {
            string s = unread.Replace(part, "");
            return Sites.Any(site => s == site || s.Contains("• " + site));
        }

        /// 창 제목이 막을 사이트의 것인지. Edge 는 끝에 프로필 이름이 붙을 수 있어, 끝에서 두 번째 토막이 맞으면 AskTab 이다.
        public static Verdict Judge(string title, bool edge)
        {
            List<string> parts = PageParts(title);
            int n = parts.Count;
            if (n > 0 && IsSite(parts[n - 1])) return Verdict.Yes;
            return edge && n > 1 && IsSite(parts[n - 2]) ? Verdict.AskTab : Verdict.No;
        }

        /// AskTab 일 때: 창 제목의 마지막 토막이 탭 이름에 없으면 프로필 이름이므로 막을 사이트가 맞다. 탭 이름을 모르면 막지 않는다.
        public static bool TabAgrees(string title, string tab)
        {
            List<string> parts = PageParts(title), names = Split(tab);
            return parts.Count > 1 && names.Count > 0 && names.Any(IsSite) && !names.Contains(parts[parts.Count - 1]);
        }
    }
}
