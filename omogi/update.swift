import Cocoa
import CryptoKit

// 앱 안에서 업데이트하기.
// GitHub 에 올려 둔 작은 안내 파일(omogi/update.json)에서 새 버전 번호, 받을 주소, 파일의 SHA-256 을 읽는다.
// 새 버전이 있으면 설정 창에 알리고, 사용자가 누르면 받아서 지금 앱과 바꾼 뒤 다시 연다.
// 알아서 깔지는 않는다. 보내는 것은 없다 (주소를 읽기만 한다).
final class Updater {
    static let shared = Updater()
    static let changed = Notification.Name("OmogiUpdateChanged")
    static let manifestURL = URL(string: "https://raw.githubusercontent.com/Yunseong-Ko/loading-dose/main/omogi/update.json")!
    /// 받을 파일은 이 주소로 시작해야 한다 (안내 파일이 다른 곳을 가리키면 받지 않는다).
    static let allowedPrefix = "https://github.com/Yunseong-Ko/"

    struct Release { let version: String; let url: URL; let sha256: String; let notes: String }
    enum State: Equatable { case idle, checking, upToDate, available, downloading, failed(String) }

    private(set) var state = State.idle { didSet { NotificationCenter.default.post(name: Updater.changed, object: nil) } }
    private(set) var release: Release?
    private var timer: Timer?

    static var current: String { return Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    static var autoCheck: Bool {
        get { return UserDefaults.standard.object(forKey: "update.autoCheck") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "update.autoCheck") }
    }

    /// "0.10.1" > "0.9" 처럼 숫자로 견준다.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// 안내 파일을 읽는다. 형식이 틀리거나 주소가 엉뚱하면 nil.
    static func parse(_ data: Data, platform: String = "mac") -> Release? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let p = root[platform] as? [String: Any],
              let v = p["version"] as? String, let u = p["url"] as? String, let h = p["sha256"] as? String,
              u.hasPrefix(allowedPrefix), let url = URL(string: u), h.count == 64 else { return nil }
        return Release(version: v, url: url, sha256: h.lowercased(), notes: p["notes"] as? String ?? "")
    }

    /// 켜고 30초 뒤에 한 번, 그 뒤로 하루에 한 번 확인한다.
    func start() {
        guard timer == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in if Updater.autoCheck { self?.check() } }
        let t = Timer(timeInterval: 24 * 3600, repeats: true) { [weak self] _ in if Updater.autoCheck { self?.check() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func check(done: (() -> Void)? = nil) {
        if state == .checking || state == .downloading { return }
        state = .checking
        var req = URLRequest(url: Updater.manifestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("Omogi-Mac/\(Updater.current)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            DispatchQueue.main.async {
                guard let s = self else { return }
                defer { done?() }
                guard let data = data, (resp as? HTTPURLResponse)?.statusCode == 200, let r = Updater.parse(data) else {
                    Log.write("업데이트: 확인하지 못함")
                    s.state = .failed("업데이트를 확인하지 못했어요. 인터넷 연결을 확인해 주세요.")
                    return
                }
                if Updater.isNewer(r.version, than: Updater.current) {
                    s.release = r
                    s.state = .available
                    Log.write("업데이트: 새 버전 \(r.version) (지금 \(Updater.current))")
                } else {
                    s.release = nil
                    s.state = .upToDate
                }
            }
        }.resume()
    }

    /// 새 버전을 받아 지금 앱과 바꾸고 다시 연다. 실패하면 지금 앱은 그대로 둔다.
    func install() {
        guard state == .available, let r = release else { return }
        let dest = Bundle.main.bundleURL
        guard dest.pathExtension == "app", FileManager.default.isWritableFile(atPath: dest.deletingLastPathComponent().path) else {
            state = .failed("이 위치에서는 앱을 바꿀 수 없어요. Omogi 를 응용 프로그램 폴더로 옮긴 뒤 다시 해 주세요.")
            return
        }
        state = .downloading
        Log.write("업데이트: \(r.version) 받는 중")
        URLSession.shared.downloadTask(with: r.url) { [weak self] tmp, resp, _ in
            let fail: (String) -> Void = { msg in DispatchQueue.main.async { Log.write("업데이트 실패: \(msg)"); self?.state = .failed(msg) } }
            guard let tmp = tmp, (resp as? HTTPURLResponse)?.statusCode == 200, let data = try? Data(contentsOf: tmp) else {
                return fail("새 버전을 받지 못했어요. 잠시 뒤에 다시 해 주세요.")
            }
            switch Updater.unpack(data, sha256: r.sha256) {
            case .failure(let e): fail(e.message)
            case .success(let got):
                DispatchQueue.main.async {
                    guard Updater.swap(dest: dest, fresh: got.fresh, work: got.work, reopen: true) else { return fail("앱을 바꾸지 못했어요.") }
                    Log.write("업데이트: \(r.version) 으로 바꾸고 다시 엶")
                    NSApp.terminate(nil)
                }
            }
        }.resume()
    }

    struct Problem: Error { let message: String }

    /// 받은 zip 을 확인하고 풀어서, 바꿔 넣을 앱의 위치를 돌려준다. 하나라도 어긋나면 설치하지 않는다.
    static func unpack(_ data: Data, sha256: String) -> Result<(fresh: URL, work: URL), Problem> {
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == sha256 else { return .failure(Problem(message: "받은 파일이 안내된 것과 달라서 설치하지 않았어요.")) }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("omogi-update-\(UUID().uuidString)", isDirectory: true)
        let zip = work.appendingPathComponent("Omogi-Mac.zip")
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            try data.write(to: zip)
        } catch { return .failure(Problem(message: "받은 파일을 저장하지 못했어요.")) }
        func giveUp(_ m: String) -> Result<(fresh: URL, work: URL), Problem> {
            try? FileManager.default.removeItem(at: work)
            return .failure(Problem(message: m))
        }
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path]) else { return giveUp("받은 파일을 풀지 못했어요.") }
        let fresh = work.appendingPathComponent("Omogi.app")
        guard let info = NSDictionary(contentsOf: fresh.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              run("/usr/bin/codesign", ["--verify", "--deep", "--strict", fresh.path]) else {
            return giveUp("받은 앱이 올바르지 않아서 설치하지 않았어요.")
        }
        guard sameSigner(fresh) else { return giveUp("받은 앱의 서명이 지금 앱과 달라서 설치하지 않았어요.") }
        return .success((fresh, work))
    }

    /// 이 앱이 꺼지기를 기다렸다가 바꾸는 스크립트를 띄운다. 옮기다 실패하면 예전 앱을 되돌린다.
    static func swap(dest: URL, fresh: URL, work: URL, reopen: Bool) -> Bool {
        let script = """
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        OLD="$1.old-$$"
        mv "$1" "$OLD" && { mv "$2" "$1" && rm -rf "$OLD" || mv "$OLD" "$1"; }
        \(reopen ? "open \"$1\"" : ":")
        rm -rf "$3"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "omogi-update", dest.path, fresh.path, work.path]
        do { try p.run() } catch { return false }
        return true
    }

    private static func run(_ tool: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// 받은 앱이 지금 앱과 같은 인증서로 서명됐는지. 지금 앱이 임시 서명(ad-hoc)이면 견줄 것이 없어 통과시킨다.
    private static func sameSigner(_ app: URL) -> Bool {
        var me: SecCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let self_ = me else { return false }
        var meStatic: SecStaticCode?
        guard SecCodeCopyStaticCode(self_, [], &meStatic) == errSecSuccess, let mine = meStatic else { return false }
        var infoRef: CFDictionary?
        SecCodeCopySigningInformation(mine, SecCSFlags(rawValue: kSecCSSigningInformation), &infoRef)
        let certs = (infoRef as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        if certs.isEmpty { return true }
        var req: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(mine, [], &req) == errSecSuccess, let requirement = req else { return false }
        var other: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &other) == errSecSuccess, let theirs = other else { return false }
        return SecStaticCodeCheckValidity(theirs, [], requirement) == errSecSuccess
    }
}
