import Cocoa

// 창의 생김새. 크림색 바탕, 갈색 글자, 잎사귀 초록 하나 — 둥근 알약 버튼과 둥근 카드로 포근하게.
enum Theme {
    static func rgb(_ hex: Int) -> NSColor {
        return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    static let bg = rgb(0xf7f0dc)          // 크림색 바탕
    static let panel = rgb(0xfffaec)       // 한 톤 밝은 카드
    static let ink = rgb(0x5a4633)         // 따뜻한 갈색 글자
    static let ink2 = rgb(0x8a745c)
    static let ink3 = rgb(0xb3a088)
    static let rule = rgb(0xe6d9b8)
    static let btn = rgb(0xfffaec)
    static let btnHover = rgb(0xfff3cf)
    static let btnShade = rgb(0xdccfae)    // 버튼 아래 그늘
    static let accent = rgb(0x4dbb8e)      // 잎사귀 초록
    static let accentHi = rgb(0x62c99e)
    static let accentLo = rgb(0x349a72)
    static let onAccent = rgb(0xffffff)
    static let tag = rgb(0xf6c95c)         // 머리띠 노랑
    static let good = rgb(0x349a72)
    static let bad = rgb(0xd9694f)

    /// 앱에 든 그림 (pet 폴더).
    static func picture(_ name: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "pet") else { return nil }
        return NSImage(contentsOf: url)
    }
    /// 종이결 바탕 (그림이 없으면 nil 이라 크림색 단색으로 칠한다).
    static let paper: NSColor? = {
        guard let img = picture("paper") else { return nil }
        img.size = NSSize(width: 128, height: 128)           // 2배 화면에 맞춰 절반 크기로 깐다
        return NSColor(patternImage: img)
    }()

    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        return round(size, weight)
    }
    /// 둥근 글꼴 (숫자·영문). 한글은 시스템 글꼴 그대로 나온다.
    static func round(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if let d = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) { return f }
        return base
    }

    /// 창에 크림색 바탕을 입힌다. 창을 만든 직후에 한 번 부른다.
    static func dress(_ w: NSWindow) {
        w.appearance = NSAppearance(named: .aqua)
        let fill = paper ?? bg
        w.backgroundColor = fill
        w.titlebarAppearsTransparent = true
        w.contentView?.wantsLayer = true
        w.contentView?.layer?.backgroundColor = fill.cgColor
    }

    /// 소제목 머리띠: 노란 알약에 갈색 글자.
    static func stamp(_ text: String, x: CGFloat, y: CGFloat) -> NSView {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: 11, weight: .bold)
        l.textColor = ink
        l.sizeToFit()
        let v = NSView(frame: NSRect(x: x, y: y - 1, width: l.frame.width + 18, height: 20))
        v.wantsLayer = true
        v.layer?.backgroundColor = tag.cgColor
        v.layer?.cornerRadius = 10
        l.frame.origin = NSPoint(x: 9, y: (20 - l.frame.height) / 2)
        v.addSubview(l)
        return v
    }

    /// 가는 가로줄.
    static func line(x: CGFloat, y: CGFloat, width: CGFloat) -> NSView {
        let v = NSView(frame: NSRect(x: x, y: y, width: width, height: 2))
        v.wantsLayer = true
        v.layer?.backgroundColor = rule.cgColor
        v.layer?.cornerRadius = 1
        return v
    }

    /// 둥근 카드.
    static func box(_ frame: NSRect, fill: NSColor = panel) -> NSView {
        let v = NSView(frame: frame)
        v.wantsLayer = true
        v.layer?.backgroundColor = fill.cgColor
        v.layer?.borderColor = rule.cgColor
        v.layer?.borderWidth = 2
        v.layer?.cornerRadius = 14
        return v
    }
}

/// 둥근 알약 버튼. NSButton 과 똑같이 만들고 쓴다. `primary` 를 켜면 초록으로 칠한다.
final class PxButton: NSButton {
    var primary = false { didSet { needsDisplay = true } }
    private var hovering = false
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let down = isHighlighted && isEnabled
        let lift: CGFloat = 3                          // 아래 그늘의 두께. 누르면 그만큼 내려앉는다.
        let dir: CGFloat = isFlipped ? 1 : -1
        var face = NSRect(x: 0, y: isFlipped ? 0 : lift, width: bounds.width, height: bounds.height - lift)
        let radius = min(face.height / 2, 14)
        if isEnabled {
            (primary ? Theme.accentLo : Theme.btnShade).setFill()
            NSBezierPath(roundedRect: face.offsetBy(dx: 0, dy: dir * lift), xRadius: radius, yRadius: radius).fill()
        }
        if down { face = face.offsetBy(dx: 0, dy: dir * (lift - 1)) }
        let fill: NSColor = !isEnabled ? Theme.rule.withAlphaComponent(0.55)
            : primary ? (hovering ? Theme.accentHi : Theme.accent) : (hovering ? Theme.btnHover : Theme.btn)
        fill.setFill()
        let path = NSBezierPath(roundedRect: face.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
        path.fill()
        if !primary && isEnabled {
            Theme.btnShade.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }

        let text: NSAttributedString
        if attributedTitle.length > 0, attributedTitle.string.contains("\n") {
            text = attributedTitle                     // 두 줄짜리(배지)는 준 그대로 그린다
        } else {
            let color: NSColor = !isEnabled ? Theme.ink3 : (primary ? Theme.onAccent : Theme.ink)
            let size: CGFloat = controlSize == .small ? 11.5 : 12.5
            text = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: color])
        }
        let s = text.size()
        text.draw(at: NSPoint(x: face.midX - s.width / 2, y: face.midY - s.height / 2))
    }
}

/// 둥근 체크 상자. 켜지면 초록으로 차고 흰 체크가 그려진다.
final class PxCheck: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        let side: CGFloat = 18
        let box = NSRect(x: 1, y: (bounds.height - side) / 2, width: side, height: side)
        let path = NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6)
        (state == .on ? Theme.accent : Theme.panel).setFill()
        path.fill()
        if state != .on {
            Theme.btnShade.setStroke()
            path.lineWidth = 2
            NSBezierPath(roundedRect: box.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5).stroke()
        } else {
            let up: CGFloat = isFlipped ? -1 : 1       // 화면에서 위쪽으로 가는 방향
            let c = NSPoint(x: box.midX, y: box.midY)
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: c.x - 4.5, y: c.y))
            tick.line(to: NSPoint(x: c.x - 1.5, y: c.y - 3.5 * up))
            tick.line(to: NSPoint(x: c.x + 4.5, y: c.y + 3.5 * up))
            tick.lineWidth = 2.4
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            NSColor.white.setStroke()
            tick.stroke()
        }
        let f = font ?? NSFont.systemFont(ofSize: 13)
        let text = NSAttributedString(string: title, attributes: [.font: f, .foregroundColor: isEnabled ? Theme.ink : Theme.ink3])
        let s = text.size()
        text.draw(at: NSPoint(x: box.maxX + 8, y: (bounds.height - s.height) / 2))
    }
}
