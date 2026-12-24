import Cocoa

// 옷장 화면. 꼬마 뱁새·옷·배지의 규칙과 저장은 wardrobe_core.swift 에 있다.

/// 옷장 창: 가진 꼬마 뱁새 수, 입은 모습, 물건 목록.
final class WardrobeWindow: NSObject, HubPage {
    private let pet: Pet
    private let view = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 480))
    private var tab = 0                    // 0 옷, 1 과목 배지
    private let W: CGFloat = 600, rowH: CGFloat = 50, cellH: CGFloat = 40
    private var itemRows: Int { return (Wardrobe.items.count + 1) / 2 }       // 옷은 두 줄로 늘어놓는다

    init(pet: Pet) {
        self.pet = pet
        super.init()
        NotificationCenter.default.addObserver(forName: Wardrobe.changed, object: nil, queue: .main) { [weak self] _ in
            if Hub.shared.isShowing(.wardrobe) { self?.render() }
        }
    }

    func pageView(_ id: PageID) -> NSView { return view }
    func pageWillShow(_ id: PageID) { render() }
    func debugTab(_ t: Int) { tab = t }

    @objc private func pick(_ sender: NSButton) {
        tab = sender.tag
        render()
        Hub.shared.layout()
    }

    private func label(_ text: String, _ frame: NSRect, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.frame = frame
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.lineBreakMode = .byTruncatingTail
        return l
    }

    private func picture(_ rows: [Int], _ frame: NSRect, scale: CGFloat) -> NSImageView {
        let v = NSImageView(frame: frame)
        v.image = pet.previewImage(wear: rows, scale: scale)
        v.imageScaling = .scaleNone
        v.wantsLayer = true
        v.layer?.magnificationFilter = .nearest
        return v
    }

    private func render() {
        let root = view
        let wd = Wardrobe.shared
        let H: CGFloat = 150 + 44 + (tab == 0 ? rowH * CGFloat(itemRows) + 8 : 24 + cellH * 5) + 40
        root.setFrameSize(NSSize(width: W, height: H))
        root.subviews.forEach { $0.removeFromSuperview() }

        // 위: 지금 모습과 가진 수
        root.addSubview(picture(wd.wornRows, NSRect(x: 20, y: H - 132, width: 144, height: 112), scale: 4))
        root.addSubview(label("꼬마 뱁새 \(wd.minis)마리", NSRect(x: 180, y: H - 62, width: 300, height: 26), size: 20, weight: .semibold, color: Theme.ink))
        root.addSubview(label("오늘 받은 수 \(wd.earnedToday) / \(Wardrobe.dailyCap)", NSRect(x: 180, y: H - 84, width: 300, height: 16), size: 12, color: Theme.ink2))
        let how = NSTextField(wrappingLabelWithString: "문제를 맞히면 1마리. 다섯 번 연속으로 맞혀 펑 터지면, 흩어지는 꼬마들을 눌러서 잡으세요.")
        how.frame = NSRect(x: 180, y: H - 128, width: 340, height: 36)
        how.font = .systemFont(ofSize: 11)
        how.textColor = Theme.ink2
        root.addSubview(how)
        root.addSubview(Theme.line(x: 20, y: H - 146, width: W - 40))

        // 옷 | 과목 배지 가운데 하나만 보여 준다.
        let have = Wardrobe.items.filter { wd.owns($0.id) }.count
        let got = Wardrobe.badges.filter { wd.owns($0.id) }.count
        let tabY = H - 150 - 36
        let tabViews = Hub.tabs(["옷 \(have)/\(Wardrobe.items.count)", "과목 배지 \(got)/\(Wardrobe.badges.count)"], selected: tab, x: 20, y: tabY, target: self, action: #selector(pick(_:)))
        tabViews.forEach { root.addSubview($0) }
        let listTop = tabY - 8

        if tab == 0 {
            let colW = (W - 40 - 16) / 2
            for (i, it) in Wardrobe.items.enumerated() {
                let x = 20 + CGFloat(i % 2) * (colW + 16), y = listTop - CGFloat(i / 2 + 1) * rowH
                let have = wd.owns(it.id)
                root.addSubview(picture(have ? wd.rowsTrying(it.id) : [it.row], NSRect(x: x, y: y - 3, width: 72, height: 50), scale: 2))
                root.addSubview(label(it.name, NSRect(x: x + 76, y: y + 24, width: colW - 76 - 80, height: 18), size: 13, weight: .medium, color: Theme.ink))
                let locked = !have && it.price == 0                 // 왕관: 살 수 없고 전 문항을 풀어야 받는다
                let can = have || (!locked && wd.minis >= it.price)
                var sub = it.slot.rawValue
                if locked {
                    let p = wd.progress?() ?? (0, 0)
                    sub = "전 문항 풀기 · \(p.0)/\(p.1)"
                } else if !have { sub += " · \(it.price)마리" } else if wd.isWorn(it.id) { sub += " · 입고 있어요" }
                root.addSubview(label(sub, NSRect(x: x + 76, y: y + 7, width: colW - 76 - 80, height: 16), size: 11, color: can ? Theme.ink2 : Theme.ink3))
                let b = PxButton(title: have ? (wd.isWorn(it.id) ? "벗기" : "입히기") : locked ? "잠김" : "사기", target: self, action: have ? #selector(wear(_:)) : #selector(buy(_:)))
                b.frame = NSRect(x: x + colW - 76, y: y + 9, width: 76, height: 30)
                b.identifier = NSUserInterfaceItemIdentifier(it.id)
                b.isEnabled = can
                b.primary = !have && can
                root.addSubview(b)
            }
        } else {
            // 과목 배지: 한 과목에서 100문제를 맞히면 받는다. 받은 것은 누르면 달고, 다시 누르면 뗀다.
            root.addSubview(label("한 과목에서 \(Wardrobe.medalGoal)문제를 맞히면 받아요. 받은 배지를 누르면 목에 답니다.", NSRect(x: 20, y: listTop - 20, width: W - 40, height: 16), size: 11, color: Theme.ink2))
            let top = listTop - 24 - cellH
            let cw = (W - 40) / 5
            for (i, it) in Wardrobe.badges.enumerated() {
                let have = wd.owns(it.id), n = wd.topicCorrect[it.note] ?? 0
                let b = PxButton(title: "", target: self, action: #selector(wear(_:)))
                b.frame = NSRect(x: 20 + CGFloat(i % 5) * cw, y: top - CGFloat(i / 5) * cellH, width: cw - 4, height: cellH - 4)
                b.identifier = NSUserInterfaceItemIdentifier(it.id)
                b.isEnabled = have
                let short = it.note.replacingOccurrences(of: "소아청소년과", with: "소아").replacingOccurrences(of: "정신건강의학과", with: "정신")
                let mark = wd.isWorn(it.id) ? "● " : ""
                let text = NSMutableAttributedString(string: mark + short + "\n", attributes: [.font: NSFont.systemFont(ofSize: 11, weight: have ? .semibold : .regular),
                                                                                           .foregroundColor: have ? Theme.ink : Theme.ink3])
                text.append(NSAttributedString(string: have ? "받음" : "\(n)/\(Wardrobe.medalGoal)", attributes: [.font: NSFont.systemFont(ofSize: 10),
                                                                                                             .foregroundColor: Theme.ink2]))
                let para = NSMutableParagraphStyle()
                para.alignment = .center
                text.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: text.length))
                b.attributedTitle = text
                root.addSubview(b)
            }
        }
        root.addSubview(label("이 Mac 에 저장됩니다. 입은 옷은 마을에서 친구에게 보여요.", NSRect(x: 20, y: 14, width: W - 40, height: 16), size: 11, color: Theme.ink3))
    }

    @objc private func buy(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue, Wardrobe.shared.buy(id) else { return }
        Wardrobe.shared.toggleWear(id)          // 사자마자 입혀 본다
    }

    @objc private func wear(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        Wardrobe.shared.toggleWear(id)
    }
}
