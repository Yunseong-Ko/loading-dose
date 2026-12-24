// 앱과 위젯이 같이 쓰는 기록 파일. 두 프로그램이 번갈아 써도 서로 덮어쓰지 않게, 잠그고 → 읽고 → 바꾸고 → 한 번에 저장한다.
import Foundation

final class FileStore: RecordStore {
    enum Failure: Error {
        case unreadable      // 파일은 있는데 못 읽음 (재부팅 뒤 첫 잠금 해제 전). 이때 저장하면 기록이 지워지므로 아무것도 쓰지 않는다
        case busy            // 다른 프로그램이 2초 넘게 잡고 있음
    }

    private let file: URL, lock: URL, backup: URL, broken: URL
    private var values: [String: Any] = [:]
    private var changed = false          // 이번에 저장할 것이 있는지
    private var keepsBackup = true       // 지금 파일을 백업으로 남겨도 되는지
    private static let gate = NSLock()   // 한 프로그램 안의 여러 스레드용. 파일 잠금은 프로그램 사이에서 쓴다

    init(file: URL) {
        self.file = file
        lock = URL(fileURLWithPath: file.path + ".lock")
        backup = URL(fileURLWithPath: file.path + ".bak")
        broken = file.deletingPathExtension().appendingPathExtension("broken.plist")
    }

    /// 잠근 채로 읽고, body 를 하고, 바뀐 것이 있으면 저장한다. body 안에서 다시 부르면 안 된다.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        FileStore.gate.lock()
        defer { FileStore.gate.unlock() }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(lock.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.unreadable }
        defer { close(fd) }              // 닫으면 잠금도 풀린다
        // 운영체제의 대기 줄에 서서 최대 2초 기다린다. 몇 ms 마다 두드려 보면, 상대가 연달아 쓸 때 틈을 못 얻고 포기하게 된다.
        var ask = flocktimeout()
        ask.fl.l_type = Int16(F_WRLCK)
        ask.fl.l_whence = Int16(SEEK_SET)
        ask.timeout = timespec(tv_sec: 2, tv_nsec: 0)
        while fcntl(fd, F_SETLKWTIMEOUT, &ask) != 0 {
            guard errno == EINTR else { throw Failure.busy }
        }
        changed = false
        keepsBackup = true
        values = try load()
        let result = try body()
        if changed { try save() }
        return result
    }

    private func load() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        if let good = try FileStore.parse(file) { return good }
        // 여기부터는 파일이 깨진 것이다. 깨진 파일로 백업을 덮지 않는다.
        keepsBackup = false
        changed = true
        if FileManager.default.fileExists(atPath: backup.path), let good = try FileStore.parse(backup) { return good }
        try? FileManager.default.removeItem(at: broken)
        try FileManager.default.moveItem(at: file, to: broken)
        return [:]
    }

    /// 못 읽으면 던지고, 읽었는데 내용이 깨졌으면 nil
    private static func parse(_ url: URL) throws -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { throw Failure.unreadable }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    private func save() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        if keepsBackup && FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.copyItem(at: file, to: backup)
        }
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }

    /// 백업과 깨진 채 옮겨 둔 파일을 지운다 (모두 지우기를 저장한 뒤에 부른다).
    func removeBackups() {
        for url in [backup, broken] { try? FileManager.default.removeItem(at: url) }
    }

    // ── RecordStore ──
    var keys: [String] { return Array(values.keys) }
    func object(forKey key: String) -> Any? { return values[key] }
    func dictionary(forKey key: String) -> [String: Any]? { return values[key] as? [String: Any] }
    func stringArray(forKey key: String) -> [String]? { return values[key] as? [String] }
    func string(forKey key: String) -> String? { return values[key] as? String }
    func integer(forKey key: String) -> Int { return (values[key] as? NSNumber)?.intValue ?? 0 }
    func bool(forKey key: String) -> Bool { return (values[key] as? NSNumber)?.boolValue ?? false }
    func set(_ value: Any?, forKey key: String) { values[key] = value; changed = true }
    func removeObject(forKey key: String) { values[key] = nil; changed = true }
}
