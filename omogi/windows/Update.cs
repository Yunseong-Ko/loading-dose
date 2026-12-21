// 앱 안에서 업데이트하기 (Mac 판 omogi/update.swift 에 해당한다).
// GitHub 에 올려 둔 작은 안내 파일(omogi/update.json)에서 새 버전 번호, 받을 주소, 파일의 SHA-256 을 읽는다.
// 새 버전이 있으면 홈 화면과 메뉴에 알리고, 사용자가 누르면 받아서 지금 실행 파일과 바꾼 뒤 다시 연다.
// 알아서 깔지는 않는다. 보내는 것은 없다 (주소를 읽기만 한다).

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using WinTimer = System.Windows.Forms.Timer;

namespace Omogi
{
    sealed class UpdateRelease
    {
        public string Version, Url, Sha256, Notes;
    }

    enum UpdateState { Idle, Checking, UpToDate, Available, Downloading, Failed }

    static class Updater
    {
        public const string ManifestUrl = "https://raw.githubusercontent.com/Yunseong-Ko/loading-dose/main/omogi/update.json";
        /// 받을 파일은 이 주소로 시작해야 한다 (안내 파일이 다른 곳을 가리키면 받지 않는다).
        public const string AllowedPrefix = "https://github.com/Yunseong-Ko/";
        public const string ExeName = "Omogi.exe";
        const long MaxDownload = 200L * 1024 * 1024;

        public static event Action Changed;
        /// 새 실행 파일을 띄운 뒤 이 앱을 끝낼 때 부른다 (TrayApp 이 넣어 준다).
        public static Action Quit;

        static UpdateState state = UpdateState.Idle;
        static WinTimer first, daily;

        public static UpdateState State { get { return state; } }
        public static UpdateRelease Release { get; private set; }
        /// 실패했을 때 사용자에게 보여 줄 말
        public static string Error { get; private set; }
        public static string Current { get { return AppInfo.Version; } }

        static void Set(UpdateState next, string error = null)
        {
            state = next;
            Error = error;
            Action h = Changed;
            if (h != null) { try { h(); } catch (Exception e) { Log.Write("업데이트 알림 중 오류: " + e.Message); } }
        }

        /// "0.10.1" > "0.9" 처럼 숫자로 견준다.
        public static bool IsNewer(string a, string b)
        {
            int[] x = Parts(a), y = Parts(b);
            for (int i = 0; i < Math.Max(x.Length, y.Length); i++)
            {
                int p = i < x.Length ? x[i] : 0, q = i < y.Length ? y[i] : 0;
                if (p != q) return p > q;
            }
            return false;
        }

        static int[] Parts(string v)
        {
            return (v ?? "").Split('.').Select(s => { int n; return int.TryParse(s.Trim(), out n) ? n : 0; }).ToArray();
        }

        /// 안내 파일을 읽는다. 형식이 틀리거나 주소가 엉뚱하면 null.
        public static UpdateRelease Parse(string json, string platform = "windows")
        {
            try
            {
                Dictionary<string, object> root = Json.Parse(json);
                object o;
                if (!root.TryGetValue(platform, out o)) return null;
                var p = o as Dictionary<string, object>;
                if (p == null) return null;
                object v, u, h, n;
                if (!p.TryGetValue("version", out v) || !(v is string)) return null;
                if (!p.TryGetValue("url", out u) || !(u is string)) return null;
                if (!p.TryGetValue("sha256", out h) || !(h is string)) return null;
                string url = (string)u, hash = ((string)h).ToLowerInvariant(), version = ((string)v).Trim();
                if (version.Length == 0 || !url.StartsWith(AllowedPrefix, StringComparison.Ordinal)) return null;
                Uri parsed;
                if (!Uri.TryCreate(url, UriKind.Absolute, out parsed) || parsed.Scheme != Uri.UriSchemeHttps
                    || !string.Equals(parsed.Host, "github.com", StringComparison.OrdinalIgnoreCase)
                    || !parsed.AbsolutePath.StartsWith("/Yunseong-Ko/", StringComparison.Ordinal)) return null;      // "…/../다른계정" 같은 주소를 막는다
                if (hash.Length != 64 || hash.Any(c => !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')))) return null;
                return new UpdateRelease { Version = version, Url = url, Sha256 = hash, Notes = p.TryGetValue("notes", out n) && n is string ? (string)n : "" };
            }
            catch { return null; }
        }

        /// 켜고 30초 뒤에 한 번, 그 뒤로 하루에 한 번 확인한다. 지난번 업데이트가 남긴 예전 실행 파일도 치운다.
        public static void Start()
        {
            if (first != null) return;
            CleanOld();
            first = new WinTimer { Interval = 30000 };
            first.Tick += (s, e) =>
            {
                first.Stop();
                CleanOld();                                    // 방금 바꾼 직후에는 예전 앱이 아직 꺼지는 중일 수 있어 한 번 더 치운다
                if (Settings.UpdateAutoCheck) Check();
            };
            first.Start();
            daily = new WinTimer { Interval = 24 * 3600 * 1000 };
            daily.Tick += (s, e) => { if (Settings.UpdateAutoCheck) Check(); };
            daily.Start();
        }

        /// 자체 점검용: 바꿀 실행 파일 자리와, 바꾼 뒤 다시 여는 대신 부를 것 (평소에는 null).
        public static string TestExe;
        public static Action<string> TestRestart;

        static string ExePath { get { return TestExe ?? Application.ExecutablePath; } }

        /// 업데이트하면서 이름을 바꿔 둔 예전 실행 파일("Omogi.exe.old")을 지운다.
        public static void CleanOld()
        {
            try
            {
                string old = ExePath + ".old";
                if (File.Exists(old)) { File.Delete(old); Log.Write("업데이트: 예전 실행 파일을 지움"); }
            }
            catch { }
            try
            {
                string fresh = ExePath + ".new";
                if (File.Exists(fresh)) File.Delete(fresh);
            }
            catch { }
        }

        static void UseTls12()
        {
            try { ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; } catch { }
        }

        static HttpWebRequest Request(string url, int timeoutMs)
        {
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "GET";
            req.UserAgent = "Omogi-Windows/" + Current;
            req.Timeout = timeoutMs;
            req.ReadWriteTimeout = timeoutMs;
            req.AllowAutoRedirect = true;
            req.Headers[HttpRequestHeader.CacheControl] = "no-cache";
            return req;
        }

        public static void Check()
        {
            if (state == UpdateState.Checking || state == UpdateState.Downloading) return;
            Set(UpdateState.Checking);
            ThreadPool.QueueUserWorkItem(_ =>
            {
                UpdateRelease r = null;
                try
                {
                    UseTls12();
                    HttpWebRequest req = Request(ManifestUrl, 15000);
                    using (var resp = (HttpWebResponse)req.GetResponse())
                    {
                        if (resp.StatusCode == HttpStatusCode.OK)
                        {
                            using (var reader = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                            {
                                var buf = new char[65536];
                                int n = reader.ReadBlock(buf, 0, buf.Length);     // 안내 파일은 아주 작다. 그보다 크면 뒤는 버린다(형식이 틀려 버려진다).
                                r = Parse(new string(buf, 0, n));
                            }
                        }
                    }
                }
                catch { r = null; }
                Ui.Post(() =>
                {
                    if (r == null)
                    {
                        Log.Write("업데이트: 확인하지 못함");
                        Set(UpdateState.Failed, "업데이트를 확인하지 못했어요. 인터넷 연결을 확인해 주세요.");
                    }
                    else if (IsNewer(r.Version, Current))
                    {
                        Release = r;
                        Log.Write("업데이트: 새 버전 " + r.Version + " (지금 " + Current + ")");
                        Set(UpdateState.Available);
                    }
                    else
                    {
                        Release = null;
                        Set(UpdateState.UpToDate);
                    }
                });
            });
        }

        /// 이 폴더에 파일을 만들 수 있는지
        static bool Writable(string dir)
        {
            try
            {
                string probe = Path.Combine(dir, "omogi-write-test-" + Guid.NewGuid().ToString("N") + ".tmp");
                File.WriteAllBytes(probe, new byte[] { 1 });
                File.Delete(probe);
                return true;
            }
            catch { return false; }
        }

        public static string Sha256Hex(string path)
        {
            using (var sha = SHA256.Create())
            using (FileStream f = File.OpenRead(path))
                return string.Concat(sha.ComputeHash(f).Select(b => b.ToString("x2")));
        }

        /// 받은 zip 에서 Omogi.exe 를 꺼내 dest 에 쓴다. 문제가 있으면 사용자에게 보여 줄 말을 돌려주고, 잘 됐으면 null.
        /// 폴더 밖을 가리키는 이름("..", 절대 경로)이 하나라도 들어 있으면 통째로 버린다.
        public static string ExtractExe(string zipPath, string dest)
        {
            try
            {
                using (FileStream file = File.OpenRead(zipPath))
                using (var zip = new ZipArchive(file, ZipArchiveMode.Read))
                {
                    ZipArchiveEntry found = null;
                    foreach (ZipArchiveEntry entry in zip.Entries)
                    {
                        string name = (entry.FullName ?? "").Replace('\\', '/');
                        if (name.StartsWith("/") || name.Contains(":") || name.Split('/').Any(part => part == ".."))
                            return "받은 앱이 올바르지 않아서 설치하지 않았어요.";
                        if (name.EndsWith("/")) continue;
                        string leaf = name.Substring(name.LastIndexOf('/') + 1);
                        if (!string.Equals(leaf, ExeName, StringComparison.OrdinalIgnoreCase)) continue;
                        // 맨 위에 있는 것을 먼저, 없으면 폴더 한 겹 안의 것
                        if (found == null || name.Length < found.FullName.Length) found = entry;
                    }
                    if (found == null || found.Length < 1024 || found.Length > MaxDownload) return "받은 앱이 올바르지 않아서 설치하지 않았어요.";
                    using (Stream from = found.Open())
                    using (FileStream to = File.Create(dest))
                        from.CopyTo(to);
                }
                using (FileStream f = File.OpenRead(dest))
                    if (f.ReadByte() != 'M' || f.ReadByte() != 'Z') return "받은 앱이 올바르지 않아서 설치하지 않았어요.";
                return null;
            }
            catch (Exception e)
            {
                Log.Write("업데이트: 압축을 풀지 못함 " + e.GetType().Name);
                return "받은 파일을 풀지 못했어요.";
            }
        }

        /// 새 버전을 받아 지금 실행 파일과 바꾸고 다시 연다. 실패하면 지금 앱은 그대로 둔다.
        public static void Install()
        {
            UpdateRelease r = Release;
            if (state != UpdateState.Available || r == null) return;
            string exe = ExePath, dir = Path.GetDirectoryName(exe);
            if (string.IsNullOrEmpty(dir) || !Writable(dir))
            {
                Set(UpdateState.Failed, "이 위치에서는 바꿀 수 없어요. Omogi.exe 를 바탕 화면이나 문서 폴더처럼 내가 쓸 수 있는 곳으로 옮긴 뒤 다시 해 주세요.");
                return;
            }
            Set(UpdateState.Downloading);
            Log.Write("업데이트: " + r.Version + " 받는 중");
            ThreadPool.QueueUserWorkItem(_ =>
            {
                string work = Path.Combine(Path.GetTempPath(), "omogi-update-" + Guid.NewGuid().ToString("N"));
                Action<string> fail = msg =>
                {
                    try { Directory.Delete(work, true); } catch { }
                    Ui.Post(() => { Log.Write("업데이트 실패: " + msg); Set(UpdateState.Failed, msg); });
                };
                string zip = Path.Combine(work, "Omogi-Windows.zip");
                try { Directory.CreateDirectory(work); }
                catch { fail("받은 파일을 저장하지 못했어요."); return; }

                // 1) 받기
                bool saved = false;
                try
                {
                    UseTls12();
                    HttpWebRequest req = Request(r.Url, 60000);
                    using (var resp = (HttpWebResponse)req.GetResponse())
                    {
                        if (resp.StatusCode != HttpStatusCode.OK || resp.ContentLength > MaxDownload) { fail("새 버전을 받지 못했어요. 잠시 뒤에 다시 해 주세요."); return; }
                        using (Stream from = resp.GetResponseStream())
                        {
                            FileStream to;
                            try { to = File.Create(zip); }
                            catch { fail("받은 파일을 저장하지 못했어요."); return; }
                            using (to)
                            {
                                var buf = new byte[81920];
                                long total = 0;
                                int n;
                                while ((n = from.Read(buf, 0, buf.Length)) > 0)
                                {
                                    total += n;
                                    if (total > MaxDownload) { to.Dispose(); fail("새 버전을 받지 못했어요. 잠시 뒤에 다시 해 주세요."); return; }
                                    to.Write(buf, 0, n);
                                }
                            }
                        }
                    }
                    saved = true;
                }
                catch (IOException) { }
                catch (WebException) { }
                catch (Exception e) { Log.Write("업데이트: 받는 중 오류 " + e.GetType().Name); }
                if (!saved) { fail("새 버전을 받지 못했어요. 잠시 뒤에 다시 해 주세요."); return; }

                // 2) 안내된 파일이 맞는지
                string hash;
                try { hash = Sha256Hex(zip); }
                catch { fail("받은 파일을 저장하지 못했어요."); return; }
                if (!string.Equals(hash, r.Sha256, StringComparison.OrdinalIgnoreCase)) { fail("받은 파일이 안내된 것과 달라서 설치하지 않았어요."); return; }

                // 3) 풀기
                string fresh = Path.Combine(work, ExeName);
                string problem = ExtractExe(zip, fresh);
                if (problem != null) { fail(problem); return; }

                // 4) 바꾸고 다시 열기 (화면 스레드에서)
                Ui.Post(() =>
                {
                    string swap = Swap(exe, fresh);
                    try { Directory.Delete(work, true); } catch { }
                    if (swap != null) { Log.Write("업데이트 실패: " + swap); Set(UpdateState.Failed, swap); return; }
                    Log.Write("업데이트: " + r.Version + " 으로 바꾸고 다시 엶");
                    if (TestRestart != null) { TestRestart(exe); return; }
                    try
                    {
                        Process.Start(new ProcessStartInfo(exe, "--after-update") { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(exe) });
                    }
                    catch (Exception e)
                    {
                        // 새 파일은 제자리에 들어갔다. 다시 열지만 못했다.
                        Log.Write("업데이트: 새 앱을 열지 못함 " + e.GetType().Name);
                        Set(UpdateState.Failed, "새 버전으로 바꿨지만 다시 열지 못했어요. Omogi 를 껐다가 다시 켜 주세요.");
                        return;
                    }
                    Action quit = Quit;
                    if (quit != null) quit(); else Application.Exit();
                });
            });
        }

        /// 지금 실행 파일을 "Omogi.exe.old" 로 이름만 바꾸고(실행 중에도 된다) 새 파일을 그 자리에 둔다.
        /// 옮기다 실패하면 예전 파일을 되돌린다. 문제가 있으면 사용자에게 보여 줄 말을, 잘 됐으면 null 을 돌려준다.
        public static string Swap(string exe, string fresh)
        {
            string old = exe + ".old", staged = exe + ".new";
            try
            {
                // 먼저 같은 폴더로 가져온다 (임시 폴더가 다른 드라이브여도 마지막 바꾸기는 이름 바꾸기만으로 끝나게).
                if (File.Exists(staged)) File.Delete(staged);
                File.Copy(fresh, staged);
            }
            catch (Exception e)
            {
                Log.Write("업데이트: 새 파일을 옮기지 못함 " + e.GetType().Name);
                return "이 위치에서는 바꿀 수 없어요. Omogi.exe 를 바탕 화면이나 문서 폴더처럼 내가 쓸 수 있는 곳으로 옮긴 뒤 다시 해 주세요.";
            }
            try
            {
                if (File.Exists(old)) File.Delete(old);
                File.Move(exe, old);
            }
            catch (Exception e)
            {
                Log.Write("업데이트: 지금 파일의 이름을 바꾸지 못함 " + e.GetType().Name);
                try { File.Delete(staged); } catch { }
                return "앱을 바꾸지 못했어요.";
            }
            try
            {
                File.Move(staged, exe);
                return null;
            }
            catch (Exception e)
            {
                Log.Write("업데이트: 새 파일을 제자리에 두지 못함 " + e.GetType().Name);
                try { if (!File.Exists(exe)) File.Move(old, exe); } catch (Exception back) { Log.Write("업데이트: 예전 파일을 되돌리지 못함 " + back.GetType().Name); }
                try { File.Delete(staged); } catch { }
                return "앱을 바꾸지 못했어요.";
            }
        }

        /// 자체 점검용: 네트워크 없이 상태를 바꿔 본다.
        public static void DebugSet(UpdateState next, UpdateRelease release, string error = null)
        {
            Release = release;
            Set(next, error);
        }
    }
}
