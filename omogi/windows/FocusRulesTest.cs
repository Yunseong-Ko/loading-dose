// 자체 점검: 집중 모드가 창 제목으로 막을 사이트를 가려내는지 본다.

using System;
using System.Linq;

namespace Omogi
{
    static class FocusRulesTest
    {
        public static void Run(Action<string, bool> check)
        {
            Func<string, FocusRules.Verdict> other = t => FocusRules.Judge(t, false);
            Func<string, FocusRules.Verdict> edge = t => FocusRules.Judge(t, true);
            const FocusRules.Verdict No = FocusRules.Verdict.No, Yes = FocusRules.Verdict.Yes, Ask = FocusRules.Verdict.AskTab;
            const string Edge = "Microsoft\u200b Edge";      // Edge 는 제목의 제 이름 안에 보이지 않는 글자를 넣는다

            foreach (string t in new[]
            {
                "YouTube - Google Chrome", "해부학 강의 - YouTube - Chrome", "(3) YouTube - Google Chrome", "(99+) 심전도 - YouTube - Whale",
                "심전도 - YouTube — Mozilla Firefox", "YouTube — Mozilla Firefox Private Browsing", "YouTube - Google Chrome (Incognito)",
                "Opera - YouTube - Google Chrome", "Instagram - Chrome", "omogi (@omogi26) • Instagram 사진 및 동영상 - Google Chrome",
                "YouTube - 네이버 웨일", "YouTube - Brave", "YouTube - Vivaldi", "YouTube - Opera", "YouTube",
            })
                check("집중 모드가 막는 제목: " + t, other(t) == Yes);

            foreach (string t in new[]
            {
                "", null, "Google Chrome", "새 탭 - Google Chrome", "YouTube - 위키백과 - Google Chrome", "youtube 공부 - Google 검색 - Google Chrome",
                "인스타그램 끊는 법 - 네이버 블로그 - Whale", "YouTube 끊기 - Chrome", "나의 YouTube - Chrome", "YouTube Music - Chrome",
            })
                check("집중 모드가 두는 제목: " + (t ?? "(없음)"), other(t) == No);

            // Edge 는 제목과 제 이름 사이에 프로필 이름을 넣고, 탭이 여럿이면 "외 페이지 n개"를 붙인다.
            check("Edge: 프로필 이름이 없으면 바로 막음", edge("심전도 - YouTube - " + Edge) == Yes);
            check("Edge: 탭이 여럿이어도 막음", edge("YouTube 외 페이지 3개 - " + Edge) == Yes && edge("YouTube and 1 more page - " + Edge) == Yes);
            check("Edge: 프로필 이름일 수 있는 글자가 뒤에 있으면 탭 이름을 물어봄",
                edge("심전도 - YouTube 외 페이지 3개 - 개인 - " + Edge) == Ask && edge("YouTube and 2 more pages - Profile 1 - " + Edge) == Ask
                && edge("YouTube - [InPrivate] - " + Edge) == Ask && edge("YouTube - 위키백과 - " + Edge) == Ask);
            check("Edge: 상관없는 페이지는 묻지도 않음", edge("새 탭 - 개인 - " + Edge) == No && edge("YouTube - 위키백과 - 개인 - " + Edge) == No);
            check("Edge: 탭 이름에 없는 글자면 프로필 이름이므로 막음",
                FocusRules.TabAgrees("심전도 - YouTube 외 페이지 3개 - 개인 - " + Edge, "심전도 - YouTube")
                && FocusRules.TabAgrees("심전도 - YouTube - 개인 - " + Edge, "심전도 - YouTube - 오디오 재생 중"));
            check("Edge: 탭 이름에 있는 글자면 페이지 제목이므로 둠",
                !FocusRules.TabAgrees("YouTube - 위키백과 - " + Edge, "YouTube - 위키백과")
                && !FocusRules.TabAgrees("YouTube - 위키백과 외 페이지 2개 - " + Edge, "YouTube - 위키백과 - 메모리 사용량: 80MB"));
            check("Edge: 탭 이름을 못 읽으면 둠", !FocusRules.TabAgrees("YouTube - 개인 - " + Edge, "") && !FocusRules.TabAgrees("YouTube - 개인 - " + Edge, null));

            check("브라우저만 봄", new[] { "chrome", "msedge", "whale", "firefox", "brave", "opera", "vivaldi", "arc" }.All(FocusRules.IsBrowser)
                && new[] { "claude", "chatgpt", "notepad", "explorer", "omogi", "", null }.All(p => !FocusRules.IsBrowser(p)));

            var kept = FocusRules.Sites;
            try
            {
                FocusRules.Sites = new System.Collections.Generic.List<string> { "netflix" };
                check("config.json 의 blockSites 로 바꾼 사이트만 막음", other("넷플릭스 - Netflix - Chrome") == Yes && other("YouTube - Chrome") == No);
            }
            finally { FocusRules.Sites = kept; }
        }
    }
}
