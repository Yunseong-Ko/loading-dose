// 편지: 친구에게 쓴 쪽지를 오모기가 물고 가서 30분~3시간 뒤에 전한다. 가끔은 잃어버린다.
//
// 나르는 길은 둘이다 (LetterTransport):
//   연습 배달 LoopbackPost — 나에게 보내면 이 Mac 안에서 시간이 지난 뒤 돌아온다. 서버를 쓰지 않는다.
//   서버 배달 ServerPost (server.swift) — 친구 코드로 맺은 친구에게 간다. 사용자가 "친구…" 창에서 시작해야만 켜진다.
//
// 편지는 받는 사람만 열 수 있게 잠가서 보낸다 (LetterCrypto). Windows 판과 맞춰야 하므로 형식을 바꾸지 말 것:
//   봉투 = [버전 1바이트 = 1] + [보내는 쪽 임시 공개 키, P-256 X9.63 비압축 65바이트] + [AES-256-GCM: nonce 12 + 암호문 + tag 16]
//   키   = HKDF-SHA256(ECDH(P-256) 공유 비밀, salt 없음, info = "omogi-letter-v1" + 임시 공개 키 + 받는 사람 공개 키, 32바이트)
//
// 이 파일은 화면 코드(AppKit)를 쓰지 않는다. 창은 letters.swift, 펫과는 LetterCourier 로만 말한다.
import Foundation
import CryptoKit
import Security

// 연습 배달의 규칙 (config.json 의 "letterMinMinutes", "letterMaxMinutes", "letterLossPercent").
// 실제 서버에서는 서버가 정하므로 이 값은 쓰이지 않는다.
var letterMinMinutes = 30.0
var letterMaxMinutes = 180.0
var letterLossPercent = 8.0
let letterMaxChars = 200
let letterDailyLimit = 5          // 친구 한 명에게 하루에 보낼 수 있는 수

// ───────────────────── 이 Mac 에만 두는 비밀 ─────────────────────
// 편지 열쇠와 서버 로그인 정보를 두는 곳: ~/Library/Application Support/Omogi/secrets/ (나만 읽을 수 있는 파일).
// 처음에는 키체인에 뒀지만, 서명이 임시 서명이라 앱을 새 버전으로 바꾸면 키체인이 "다른 앱"으로 보고 막는다.
// 그러면 열쇠와 로그인이 사라져 친구 관계가 끊기므로 파일로 옮겼다. 예전 버전이 키체인에 둔 것은 처음 한 번 옮겨 온다.
enum SecretStore {
    private static let dir = supportDir.appendingPathComponent("secrets", isDirectory: true)

    static func load(_ name: String, keychainAccount: String) -> Data? {
        let url = dir.appendingPathComponent(name)
        if let d = try? Data(contentsOf: url), !d.isEmpty { return d }
        // 예전 버전의 키체인 항목이 있으면 옮겨 온다 (이때 한 번 키체인 확인 창이 뜰 수 있다).
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.omogi.mac",
                                kSecAttrAccount as String: keychainAccount, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data, !d.isEmpty else { return nil }
        save(name, d)
        Log.write("비밀 보관: \(name) 을 키체인에서 옮겨 옴")
        return d
    }

    static func save(_ name: String, _ data: Data?) {
        let fm = FileManager.default
        let url = dir.appendingPathComponent(name)
        guard let data = data else { try? fm.removeItem(at: url); return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

// ───────────────────── 잠그기 ─────────────────────
enum LetterCrypto {
    private static let info = Data("omogi-letter-v1".utf8)
    private static var cached: P256.KeyAgreement.PrivateKey?

    /// 이 Mac 의 편지 열쇠. 처음 쓸 때 만들어 SecretStore 에 둔다.
    static func identity() -> P256.KeyAgreement.PrivateKey {
        if let k = cached { return k }
        if let d = SecretStore.load("letter-key", keychainAccount: "letter-key-p256"),
           let k = try? P256.KeyAgreement.PrivateKey(rawRepresentation: d) {
            cached = k
            return k
        }
        let k = P256.KeyAgreement.PrivateKey()
        SecretStore.save("letter-key", k.rawRepresentation)
        Log.write("편지: 새 열쇠를 만듦")
        cached = k
        return k
    }

    static var publicKey: Data { return identity().publicKey.x963Representation }

    private static func key(_ secret: SharedSecret, _ eph: Data, _ recipient: Data) -> SymmetricKey {
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(), sharedInfo: info + eph + recipient, outputByteCount: 32)
    }

    static func seal(_ text: String, to recipient: Data) -> Data? {
        guard let pub = try? P256.KeyAgreement.PublicKey(x963Representation: recipient) else { return nil }
        let eph = P256.KeyAgreement.PrivateKey()
        let ephPub = eph.publicKey.x963Representation
        guard let secret = try? eph.sharedSecretFromKeyAgreement(with: pub),
              let box = try? AES.GCM.seal(Data(text.utf8), using: key(secret, ephPub, recipient)),
              let combined = box.combined else { return nil }
        return Data([1]) + ephPub + combined
    }

    static func open(_ envelope: Data, with me: P256.KeyAgreement.PrivateKey = identity()) -> String? {
        let bytes = [UInt8](envelope)
        guard bytes.count > 1 + 65 + 28, bytes[0] == 1 else { return nil }
        let ephPub = Data(bytes[1..<66])
        guard let pub = try? P256.KeyAgreement.PublicKey(x963Representation: ephPub),
              let secret = try? me.sharedSecretFromKeyAgreement(with: pub),
              let box = try? AES.GCM.SealedBox(combined: Data(bytes[66...])),
              let plain = try? AES.GCM.open(box, using: key(secret, ephPub, me.publicKey.x963Representation)) else { return nil }
        return String(data: plain, encoding: .utf8)
    }
}

// ───────────────────── 배달 ─────────────────────
struct Friend {
    var id: String
    var name: String
    var publicKey: Data?         // 서로 친구가 된 뒤에만 있다
    var status: String           // "practice"(나 자신), "accepted", "pending"
    var incoming: Bool           // 상대가 나에게 보낸 요청
    var handle: String? = nil    // 상대가 정한 아이디 (없을 수 있다)
    /// 목록에 보여 줄 이름: "이름 (@아이디)"
    var label: String { return handle.map { "\(name) (@\($0))" } ?? name }
}

struct Arrival {
    var id: String
    var fromName: String
    var envelope: Data
}

/// 편지를 나르는 길.
protocol LetterTransport {
    /// 잠근 편지를 맡긴다. 언제 도착할지, 잃어버릴지는 맡은 쪽이 정하고 보낸 쪽에는 알려 주지 않는다. 돌려주는 값은 편지 ID.
    func send(envelope: Data, to friend: Friend, fromName: String, done: @escaping (Result<String, ServerError>) -> Void)
    /// 나에게 도착한 편지와, 내가 보낸 것 가운데 잃어버린 편지의 ID 를 가져온다.
    func fetch(done: @escaping (_ arrived: [Arrival], _ lost: [String]) -> Void)
    /// 저장을 마쳤으니 맡은 쪽에서 지워도 된다고 알린다.
    func ack(arrived: [String], lost: [String])
}

/// 연습 배달: 서버 노릇을 이 Mac 의 파일 하나가 한다. 보낸 편지가 시간이 지나면 나에게 돌아온다.
final class LoopbackPost: LetterTransport {
    private struct Item: Codable {
        var id: String
        var fromName: String
        var envelope: Data
        var deliverAt: Date
        var lost: Bool
    }
    private let url = supportDir.appendingPathComponent("practice-post.json")

    private func load() -> [Item] {
        return LetterBox.read([Item].self, from: url) ?? []
    }

    func send(envelope: Data, to friend: Friend, fromName: String, done: @escaping (Result<String, ServerError>) -> Void) {
        let lo = min(letterMinMinutes, letterMaxMinutes), hi = max(letterMinMinutes, letterMaxMinutes)
        let item = Item(id: UUID().uuidString, fromName: fromName, envelope: envelope,
                        deliverAt: Date().addingTimeInterval(Double.random(in: lo...hi) * 60),
                        lost: Double.random(in: 0..<100) < letterLossPercent)
        LetterBox.write(load() + [item], to: url)
        done(.success(item.id))
    }

    func fetch(done: @escaping ([Arrival], [String]) -> Void) {
        let due = load().filter { $0.deliverAt <= Date() }
        done(due.filter { !$0.lost }.map { Arrival(id: $0.id, fromName: $0.fromName, envelope: $0.envelope) },
             due.filter { $0.lost }.map { $0.id })
    }

    func ack(arrived: [String], lost: [String]) {
        let gone = Set(arrived + lost)
        guard !gone.isEmpty else { return }
        LetterBox.write(load().filter { !gone.contains($0.id) }, to: url)
    }
}

/// 편지를 나르고 소식을 전하는 쪽 (Mac 에서는 Pet). 편지함은 이것만 알고 화면은 모른다.
protocol LetterCourier: AnyObject {
    var isHoldingMail: Bool { get }
    func carryOut() -> Bool
    func bringMail(_ text: String) -> Bool
    func reportLost(_ text: String) -> Bool
}

// ───────────────────── 편지함 ─────────────────────
final class LetterBox {
    struct Received: Codable {
        var id: String
        var fromName: String
        var body: String
        var at: Date
        var read: Bool
    }
    struct Sent: Codable {
        var id: String
        var toID: String
        var toName: String
        var body: String
        var at: Date
        var lost: Bool
        var lostTold: Bool       // 잃어버렸다고 펫이 알렸는지
    }
    struct Profile: Codable {
        var code: String
        var name: String
        var handle: String?      // 내가 정한 아이디
    }
    private struct Saved: Codable {
        var inbox: [Received] = []
        var sent: [Sent] = []
        var profile: Profile?    // 편지 서버에 등록한 내 이름과 친구 코드
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// 있는데 읽지(해석하지) 못한 파일들. 다음 write 가 덮어쓰기 전에 <이름>.unreadable 로 남긴다.
    private static var unreadable = Set<String>()
    private static let unreadableLock = NSLock()

    /// 파일을 읽어 해석한다. 파일이 없으면 nil. 있는데 못 읽거나 해석하지 못하면 nil 을 주고,
    /// 다음 저장이 원래 파일을 빈 것으로 덮어쓰기 전에 옆에 남겨 두도록 표시한다.
    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        if let d = try? Data(contentsOf: url), let v = try? decoder.decode(type, from: d) { return v }
        unreadableLock.lock(); unreadable.insert(url.path); unreadableLock.unlock()
        Log.write("편지: \(url.lastPathComponent) 를 읽지 못함")
        return nil
    }

    /// 남겨 둔 복사본 이름
    static func keptURL(_ url: URL) -> URL { return URL(fileURLWithPath: url.path + ".unreadable") }

    static func write<T: Encodable>(_ value: T, to url: URL) {
        unreadableLock.lock(); let keep = unreadable.remove(url.path) != nil; unreadableLock.unlock()
        if keep, FileManager.default.fileExists(atPath: url.path) {
            let kept = keptURL(url)
            try? FileManager.default.removeItem(at: kept)
            if (try? FileManager.default.copyItem(at: url, to: kept)) != nil {
                Log.write("편지: 읽지 못한 \(url.lastPathComponent) 를 덮어쓰기 전에 \(kept.lastPathComponent) 로 남김")
            }
        }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted]
        guard let data = try? e.encode(value) else { return }
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)   // 나만 읽을 수 있게
    }

    private let url = supportDir.appendingPathComponent("letters.json")
    private var saved = Saved()
    private let practice = LoopbackPost()
    private let server = Server.shared
    private lazy var serverPost = server.map { ServerPost(server: $0) }
    private let pet: LetterCourier?
    private var timer: Timer?
    private var lastServerPoll = Date.distantPast
    private(set) var serverFriends: [Friend] = []      // 친구와 요청 (서버에서 받은 것)
    var onChange: (() -> Void)?
    /// 서버로 새 편지가 도착했을 때 (보낸 사람 이름)
    var onNewLetter: ((String) -> Void)?

    var inbox: [Received] { return saved.inbox }
    var sent: [Sent] { return saved.sent }
    var unreadCount: Int { return saved.inbox.filter { !$0.read }.count }
    var profile: Profile? { return saved.profile }
    var serverAvailable: Bool { return server != nil }
    /// 편지 서버를 쓰는 중인지. 사용자가 "친구…" 창에서 시작해야 true 가 된다.
    var online: Bool { return server != nil && saved.profile != nil }
    /// 편지를 보낼 수 있는 상대: 연습 상대(나 자신)와 서로 친구가 된 사람들.
    var friends: [Friend] {
        return [Friend(id: "self", name: "나에게 (연습)", publicKey: LetterCrypto.publicKey, status: "practice", incoming: false)]
            + serverFriends.filter { $0.status == "accepted" && $0.publicKey != nil }
    }

    init(pet: LetterCourier?) {
        self.pet = pet
        if let s = LetterBox.read(Saved.self, from: url) { saved = s }
    }

    private func save() {
        LetterBox.write(saved, to: url)
        onChange?()
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let s = self else { return }
            // 이미 서버를 쓰고 있었으면 등록을 한 번 더 확인한다 (로그인 정보가 사라졌어도 여기서 다시 이어진다).
            if let p = s.saved.profile, s.server != nil { s.goOnline(name: p.name) { _ in } }
            s.poll()
        }
    }

    // ── 서버: 시작·친구 ──
    /// 편지 서버에 내 이름과 편지 공개 키를 등록하고 친구 코드를 받는다. 실패하면 이유를 돌려준다.
    func goOnline(name: String, handle: String = "", done: @escaping (String?) -> Void) {
        guard let server = server else { done("이 앱에는 편지 서버가 연결되어 있지 않아요."); return }
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        guard !clean.isEmpty else { done("이름을 적어 주세요."); return }
        server.call("omogi_register", ["p_name": clean, "p_public_key": LetterCrypto.publicKey.base64EncodedString()]) { [weak self] r in
            guard let s = self else { return }
            switch r {
            case .failure(let e): done(e.message)
            case .success(let v):
                guard let j = v as? [String: Any], let code = j["code"] as? String else { done("서버의 대답을 읽지 못했어요."); return }
                if s.saved.profile?.code != code { Log.write("편지: 서버에 등록함") }
                s.saved.profile = Profile(code: code, name: clean, handle: j["handle"] as? String)
                s.save()
                let wanted = handle.trimmingCharacters(in: .whitespacesAndNewlines)
                if wanted.isEmpty { s.refreshFriends { done(nil) } }
                else { s.setHandle(wanted) { problem in s.refreshFriends { done(problem) } } }
            }
        }
    }

    /// 아이디를 정하거나 바꾼다. 안 되면 이유를 돌려준다.
    func setHandle(_ handle: String, done: @escaping (String?) -> Void) {
        guard online, let server = server else { done("먼저 편지 서버를 시작해 주세요."); return }
        server.call("omogi_set_handle", ["p_handle": handle]) { [weak self] r in
            switch r {
            case .failure(let e): done(e.message)
            case .success(let v):
                guard let h = (v as? [String: Any])?["handle"] as? String else { done("서버의 대답을 읽지 못했어요."); return }
                self?.saved.profile?.handle = h
                self?.save()
                done(nil)
            }
        }
    }

    /// 서버의 내 계정(친구 관계, 오가는 중인 편지)을 지우고 서버 쓰기를 그만둔다. 이 Mac 에 받은 편지는 남는다.
    func leaveServer(done: @escaping (String?) -> Void) {
        guard let server = server else { done(nil); return }
        server.call("omogi_delete_account") { [weak self] r in
            if case .failure(let e) = r { done(e.message); return }
            server.forget()
            self?.saved.profile = nil
            self?.serverFriends = []
            self?.save()
            Log.write("편지: 서버 계정을 지움")
            done(nil)
        }
    }

    func refreshFriends(done: (() -> Void)? = nil) {
        guard online, let server = server else { done?(); return }
        server.call("omogi_list_friends") { [weak self] r in
            if case .success(let v) = r, let rows = v as? [[String: Any]] {
                self?.serverFriends = rows.compactMap { j in
                    guard let id = j["id"] as? String, let name = j["name"] as? String, let status = j["status"] as? String else { return nil }
                    return Friend(id: id, name: name, publicKey: (j["public_key"] as? String).flatMap { Data(base64Encoded: $0) },
                                  status: status, incoming: j["incoming"] as? Bool ?? false, handle: j["handle"] as? String)
                }
                self?.onChange?()
            }
            done?()
        }
    }

    /// 아이디나 친구 코드로 요청한다. 결과를 한 줄로 돌려준다.
    func requestFriend(code: String, done: @escaping (String) -> Void) {
        guard online, let server = server else { done("먼저 편지 서버를 시작해 주세요."); return }
        server.call("omogi_request_friend", ["p_code": code]) { [weak self] r in
            switch r {
            case .failure(let e): done(e.message)
            case .success(let v):
                let j = v as? [String: Any]
                let name = j?["name"] as? String ?? "친구"
                let accepted = j?["status"] as? String == "accepted"
                self?.refreshFriends { done(accepted ? "\(name)와(과) 친구가 됐어요." : "\(name)에게 요청을 보냈어요. 수락하면 친구가 돼요.") }
            }
        }
    }

    func respond(to friend: Friend, accept: Bool, done: @escaping () -> Void) {
        server?.call("omogi_respond_friend", ["p_friend": friend.id, "p_accept": accept]) { [weak self] _ in self?.refreshFriends(done: done) }
    }

    func remove(_ friend: Friend, block: Bool, done: @escaping () -> Void) {
        server?.call("omogi_remove_friend", ["p_friend": friend.id, "p_block": block]) { [weak self] _ in self?.refreshFriends(done: done) }
    }

    // ── 보내기·받기 ──
    private func transport(for friendID: String) -> LetterTransport? {
        return friendID == "self" ? practice : serverPost
    }

    /// 편지를 맡긴다. 보낼 수 없으면 이유를, 보냈으면 nil 을 돌려준다.
    func send(_ text: String, to friend: Friend, done: @escaping (String?) -> Void) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.isEmpty { done("편지가 비어 있어요."); return }
        if body.count > letterMaxChars { done("\(letterMaxChars)자까지만 쓸 수 있어요."); return }
        let today = saved.sent.filter { $0.toID == friend.id && $0.at > Date().addingTimeInterval(-86400) }.count
        if today >= letterDailyLimit { done("한 친구에게는 하루에 \(letterDailyLimit)통까지만 보낼 수 있어요."); return }
        guard let key = friend.publicKey, let envelope = LetterCrypto.seal(body, to: key),
              let via = transport(for: friend.id) else { done("편지를 잠그지 못했어요."); return }
        via.send(envelope: envelope, to: friend, fromName: "나") { [weak self] r in
            guard let s = self else { return }
            switch r {
            case .failure(let e): done(e.message)
            case .success(let id):
                s.saved.sent.insert(Sent(id: id, toID: friend.id, toName: friend.name, body: body, at: Date(), lost: false, lostTold: false), at: 0)
                s.save()
                Log.write("편지: 한 통을 맡김 (\(friend.id == "self" ? "연습" : "서버"))")
                _ = s.pet?.carryOut()
                done(nil)
            }
        }
    }

    func markAllRead() {
        guard unreadCount > 0 else { return }
        for i in saved.inbox.indices { saved.inbox[i].read = true }
        save()
    }

    /// 새로 온 것을 가져오고, 펫이 알릴 것이 있으면 알린다. 연습 배달은 매번, 서버는 5분에 한 번 (now 면 바로) 확인한다.
    func poll(serverNow: Bool = false) {
        collect(from: practice)
        if online, let post = serverPost, serverNow || Date().timeIntervalSince(lastServerPoll) > 300 {
            lastServerPoll = Date()
            collect(from: post)
        }
    }

    private func collect(from via: LetterTransport) {
        via.fetch { [weak self] arrived, lost in
            guard let s = self else { return }
            var changed = false
            for a in arrived where !s.saved.inbox.contains(where: { $0.id == a.id }) {
                // 열 수 없는 편지(열쇠가 바뀐 경우 등)도 서버에서는 지워야 하므로, 못 읽었다는 말로 남긴다.
                let body = LetterCrypto.open(a.envelope) ?? "(이 편지는 열 수 없었어요.)"
                s.saved.inbox.insert(Received(id: a.id, fromName: a.fromName, body: body, at: Date(), read: false), at: 0)
                changed = true
                if via is ServerPost { s.onNewLetter?(a.fromName) }
            }
            for id in lost {
                if let i = s.saved.sent.firstIndex(where: { $0.id == id }), !s.saved.sent[i].lost {
                    s.saved.sent[i].lost = true
                    changed = true
                }
            }
            if changed {
                Log.write("편지: 도착 \(arrived.count)통, 누락 \(lost.count)통")
                s.save()
            }
            via.ack(arrived: arrived.map { $0.id }, lost: lost)      // 저장한 뒤에 지우게 한다
            s.present()
        }
    }

    // 펫이 지금 나설 수 없으면 다음 확인 때 다시 시도한다.
    private func present() {
        guard let pet = pet else { return }
        if let first = saved.inbox.first(where: { !$0.read }), !pet.isHoldingMail {
            let n = unreadCount
            _ = pet.bringMail(n > 1 ? "편지 \(n)통이 왔어요 — 눌러서 열기" : "\(first.fromName)의 편지가 왔어요 — 눌러서 열기")
            return
        }
        if let i = saved.sent.firstIndex(where: { $0.lost && !$0.lostTold }), !pet.isHoldingMail,
           pet.reportLost("\(saved.sent[i].toName)에게 가던 편지를 잃어버렸어요…") {
            saved.sent[i].lostTold = true
            save()
        }
    }
}
