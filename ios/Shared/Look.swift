// 색과 글자. Mac 판(omogi/theme.swift)과 같은 값이다.
import SwiftUI

enum Look {
    private static func rgb(_ hex: Int) -> Color {
        return Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let bg = rgb(0xf7f0dc)          // 크림색 바탕
    static let panel = rgb(0xfffaec)       // 한 톤 밝은 카드
    static let ink = rgb(0x5a4633)         // 갈색 글자
    static let ink2 = rgb(0x8a745c)
    static let rule = rgb(0xe6d9b8)
    static let accent = rgb(0x4dbb8e)      // 잎사귀 초록
    static let tag = rgb(0xf6c95c)         // 머리띠 노랑
    static let good = rgb(0x349a72)
    static let bad = rgb(0xd9694f)
}
