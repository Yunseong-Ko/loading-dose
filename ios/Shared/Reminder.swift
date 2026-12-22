// 하루 한 번 알림. "목표를 못 채웠을 때만" 되풀이하는 알림은 iOS 에 없어서, 앞으로 7일치를 하루에 하나씩 걸어 두고
// 앱을 열거나 문제를 풀 때마다 다시 맞춘다. 7일 동안 아무것도 안 하면 알림도 멈춘다.
import Foundation
import UserNotifications

enum Reminder {
    static let text = "오모기가 오늘 문제를 물고 기다려요."
    static let days = 7

    // ── 설정 (기록 파일에 같이 둔다) ──
    static var isOn: Bool { return Deck.store.bool(forKey: "remind") }
    /// 하루의 몇 분째에 알릴지. 처음에는 밤 9시
    static var minutes: Int { return Deck.store.object(forKey: "remindAt") == nil ? 21 * 60 : Deck.store.integer(forKey: "remindAt") }
    /// QuizSession.edit 안에서 부른다.
    static func set(on: Bool, minutes: Int) {
        Deck.store.set(on, forKey: "remind")
        Deck.store.set(minutes, forKey: "remindAt")
    }

    /// 앞으로 7일, 하루에 하나. 오늘 목표를 채웠거나 시각이 지났으면 내일부터
    static func dates(now: Date, hour: Int, minute: Int, metToday: Bool) -> [Date] {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        func at(_ day: Int) -> Date? {
            return cal.date(byAdding: .day, value: day, to: today).flatMap { cal.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
        }
        let first = !metToday && (at(0) ?? now) > now ? 0 : 1
        return (first..<first + days).compactMap(at)
    }

    /// 방금 읽은 기록대로면 언제 알려야 하는지
    static func plan(_ deck: Deck, now: Date) -> [Date] {
        guard isOn else { return [] }
        return dates(now: now, hour: minutes / 60, minute: minutes % 60, metToday: deck.doneToday >= deck.dailyGoal)
    }
    /// 기록을 새로 읽고 정한다. 못 읽었으면 nil
    static func plan(_ session: QuizSession, now: Date) -> [Date]? {
        var out: [Date] = []
        let read = session.edit { deck, _ in out = plan(deck, now: now) }
        return read ? out : nil
    }

    /// 걸린 알림을 지우고 다시 건다.
    static func schedule(_ dates: [Date]) async {
        let center = UNUserNotificationCenter.current(), cal = Calendar.current
        center.removeAllPendingNotificationRequests()
        for (i, date) in dates.enumerated() {
            let c = UNMutableNotificationContent()
            c.body = text
            c.sound = .default
            let when = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            center.add(UNNotificationRequest(identifier: "omogi.day.\(i)", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)), withCompletionHandler: nil)
        }
        _ = await center.pendingNotificationRequests()     // 위젯 프로그램이 멈추기 전에 다 보내지게
    }
    /// 위젯이 답한 뒤에 부른다. 앱에서는 쓰지 않는다: 부른 스레드에서 기록을 다시 읽으므로, 화면이 읽는 중이면 부딪친다.
    static func sync(_ session: QuizSession) async {
        guard let dates = plan(session, now: Date()) else { return }     // 못 읽었으면 걸어 둔 것을 그대로 둔다
        await schedule(dates)
    }

    static func ask() async -> Bool {
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
    static func denied() async -> Bool {
        return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}
