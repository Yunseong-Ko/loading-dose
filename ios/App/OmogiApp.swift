import SwiftUI

@main
struct OmogiApp: App {
    /// 검사가 이 앱에 얹혀 돌 때는 화면이 진짜 기록을 만지지 않게 비워 둔다
    private let testing = NSClassFromString("XCTestCase") != nil
    var body: some Scene {
        WindowGroup {
            if testing { Color.clear } else { Text("Omogi") }
        }
    }
}
