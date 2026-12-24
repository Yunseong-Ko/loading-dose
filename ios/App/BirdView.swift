import SwiftUI

/// 앱 안의 새. 앉아 있을 때만 가끔 눈을 깜빡인다. "동작 줄이기"가 켜져 있으면 가만히 있는다.
struct BirdView: View {
    let pose: BirdPose, wear: [Int]
    var pixel = 4
    @State private var blinking = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        BirdPicture(pose: blinking && pose == .sit ? .blink : pose, wear: wear, pixel: pixel)
            .task(id: still) {
                blinking = false
                while !still && !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(3.5))
                    blinking = !Task.isCancelled
                    try? await Task.sleep(for: .seconds(0.15))
                    blinking = false
                }
            }
    }
}
