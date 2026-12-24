// 색과 글자. Mac 판(omogi/theme.swift)과 같은 값이다.
import SwiftUI
import UIKit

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

    static func font(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { return .system(size: size, weight: weight, design: .rounded) }
    /// 설정에서 정한 글자 크기를 따르는 글꼴 (앱 화면용)
    static func text(_ style: Font.TextStyle, _ weight: Font.Weight = .medium) -> Font { return .system(style, design: .rounded, weight: weight) }
}

/// 상자 안에 다 들어가는 가장 큰 글자 크기를 찾는다. 말줄임표를 쓰지 않기 위한 것이다.
enum TextFit {
    static let gap: CGFloat = 8            // 여러 글을 위아래로 놓을 때의 사이

    /// 안 들어가면 nil. 글자 모양은 Look.font(크기) 와 같다.
    static func size(_ texts: [String], in box: CGSize, preferred: CGFloat, min smallest: CGFloat) -> CGFloat? {
        var size = max(preferred, smallest)
        while size >= smallest {
            let total = texts.reduce(0) { $0 + height($1, size: size, width: box.width) } + gap * CGFloat(max(0, texts.count - 1))
            if total <= box.height { return size }
            size -= 0.5
        }
        return nil
    }
    static func size(_ text: String, in box: CGSize, preferred: CGFloat, min smallest: CGFloat) -> CGFloat? {
        return size([text], in: box, preferred: preferred, min: smallest)
    }

    static func height(_ text: String, size: CGFloat, width: CGFloat) -> CGFloat {
        let plain = UIFont.systemFont(ofSize: size, weight: .medium)
        let font = plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? plain
        let p = NSMutableParagraphStyle()
        p.lineBreakStrategy = .standard    // 한글 낱말이 줄 끝에서 쪼개지지 않게 (SwiftUI 의 Text 와 같다)
        let r = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                attributes: [.font: font, .paragraphStyle: p], context: nil)
        return ceil(r.height)
    }
}
