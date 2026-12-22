// 새 그림. Mac 판과 같은 그림 파일(omogi/pet)에서 한 칸을 꺼내 옷을 겹치고, 픽셀이 뭉개지지 않게 정수배로 키운다.
import CoreGraphics
import Foundation
import ImageIO

/// sprites.png 의 칸 번호
enum BirdPose: Int { case sit = 0, blink = 2, happy = 9, sad = 11, sleep = 12, front = 14, nest = 24 }

enum BirdArt {
    static let width = 36, height = 28
    private static let body = load("sprites"), wear = load("wear")

    private static func load(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// wear: wear.png 의 줄 번호들, 겹치는 순서대로. 없는 번호는 건너뛴다.
    static func image(_ pose: BirdPose, wear rows: [Int], pixel: Int) -> CGImage? {
        guard let body = body, pixel > 0,
              let ctx = CGContext(data: nil, width: width * pixel, height: height * pixel, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        let all = CGRect(x: 0, y: 0, width: width * pixel, height: height * pixel)
        func draw(_ sheet: CGImage?, row: Int) {
            guard let sheet = sheet, row >= 0, (row + 1) * height <= sheet.height,
                  let cell = sheet.cropping(to: CGRect(x: pose.rawValue * width, y: row * height, width: width, height: height)) else { return }
            ctx.draw(cell, in: all)
        }
        draw(body, row: 0)
        for row in rows { draw(wear, row: row) }
        return ctx.makeImage()
    }
}

extension QuizSnapshot {
    var pose: BirdPose {
        switch mode {
        case .needsNotice, .unavailable: return .front
        case .question: return doneToday >= goal ? .nest : .sit
        case .answered(let correct): return correct ? .happy : .sad
        }
    }
}
