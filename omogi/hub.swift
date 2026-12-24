import Cocoa

// 창 하나. 위쪽 메뉴로 화면(홈·기록·옷장·마을·편지·친구·설정)을 오간다.
// 화면마다 따로 창을 띄우지 않고, 화면의 내용(NSView)을 이 창 안에 갈아 끼운다.
enum PageID: Int {
    case home, stats, wardrobe, village, letters, friends, settings, subjects, compose
    /// 위쪽 메뉴에서 불이 켜질 칸 (과목 고르기는 홈, 편지 쓰기는 편지에 딸린 화면이다).
    var nav: PageID {
        switch self {
        case .subjects: return .home
        case .compose: return .letters
        default: return self
        }
    }
}

protocol HubPage: AnyObject {
    /// 이 화면의 내용. 크기는 화면이 스스로 정한다 (너비는 Hub.W 이하).
    func pageView(_ id: PageID) -> NSView
    /// 화면이 보이기 직전에 불린다. 여기서 내용을 새로 그린다.
    func pageWillShow(_ id: PageID)
}

final class Hub: NSObject {
    static let shared = Hub()
    static let W: CGFloat = 600
    static let navH: CGFloat = 60
    /// 화면을 내주는 곳 (AppController 가 정한다).
    var provider: ((PageID) -> HubPage)?
    var unread: (() -> Int)?
    private(set) var window: NSWindow?
    private(set) var current = PageID.home
    private let nav = NSView()
    private weak var shown: NSView?

    func isShowing(_ id: PageID) -> Bool { return window?.isVisible == true && current == id }

    func open(_ id: PageID) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Hub.W, height: 480), styleMask: [.titled, .closable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "Omogi"
            w.isReleasedWhenClosed = false
            Theme.dress(w)
            w.center()
            w.contentView?.addSubview(nav)
            window = w
        }
        window?.makeFirstResponder(nil)
        current = id
        provider?(id).pageWillShow(id)
        layout()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// 지금 화면의 크기에 창을 맞추고 메뉴를 다시 그린다. 화면이 제 높이를 바꿨을 때도 부른다.
    func layout() {
        guard let w = window, let root = w.contentView, let page = provider?(current) else { return }
        let pv = page.pageView(current)
        let H = pv.frame.height + Hub.navH
        if abs(root.bounds.height - H) > 0.5 {
            var f = w.frame
            let dh = H - root.bounds.height
            f.origin.y -= dh
            f.size.height += dh
            w.setFrame(f, display: true, animate: w.isVisible && !reduceMotion())
        }
        if shown !== pv {
            shown?.removeFromSuperview()
            root.addSubview(pv)
            shown = pv
        }
        pv.setFrameOrigin(NSPoint(x: ((Hub.W - pv.frame.width) / 2).rounded(), y: 0))
        nav.frame = NSRect(x: 0, y: H - Hub.navH, width: Hub.W, height: Hub.navH)
        drawNav()
    }

    private func drawNav() {
        nav.subviews.forEach { $0.removeFromSuperview() }
        let n = unread?() ?? 0
        let items: [(String, PageID)] = [("홈", .home), ("기록", .stats), ("옷장", .wardrobe), ("마을", .village),
                                         (n > 0 ? "편지 \(n)" : "편지", .letters), ("친구", .friends), ("설정", .settings)]
        let gap: CGFloat = 6, pad: CGFloat = 20
        let bw = (Hub.W - pad * 2 - gap * CGFloat(items.count - 1)) / CGFloat(items.count)
        for (i, (title, id)) in items.enumerated() {
            let b = PxButton(title: title, target: self, action: #selector(navTapped(_:)))
            b.frame = NSRect(x: pad + CGFloat(i) * (bw + gap), y: 14, width: bw, height: 32)
            b.tag = id.rawValue
            b.primary = current.nav == id
            nav.addSubview(b)
        }
        nav.addSubview(Theme.line(x: 0, y: 0, width: Hub.W))
    }

    @objc private func navTapped(_ sender: NSButton) {
        if let id = PageID(rawValue: sender.tag) { open(id) }
    }

    /// 화면 안에서 고르는 작은 탭 (옷 | 과목 배지 같은 것). 누르면 action 이 불리고 sender.tag 가 고른 칸이다.
    static func tabs(_ titles: [String], selected: Int, x: CGFloat, y: CGFloat, target: AnyObject, action: Selector) -> [NSView] {
        var out: [NSView] = [], cx = x
        for (i, t) in titles.enumerated() {
            let b = PxButton(title: t, target: target, action: action)
            b.controlSize = .small
            let w = max(64, (t as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .bold)]).width + 28)
            b.frame = NSRect(x: cx, y: y, width: w, height: 28)
            b.tag = i
            b.primary = i == selected
            out.append(b)
            cx += w + 6
        }
        return out
    }

    // 동작 확인용: 지금 창을 PNG 로 저장한다.
    func snapshot(_ id: PageID, to url: URL) {
        open(id)
        guard let v = window?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

// ───────────────────────── 홈 ─────────────────────────
// 창을 열면 처음 보이는 화면. 오늘 한 것과 자주 쓰는 버튼 몇 개만 둔다.
final class HomePage: NSObject, HubPage {
    private unowned let app: AppController
    private let view = NSView(frame: NSRect(x: 0, y: 0, width: Hub.W, height: 400))
    private let W = Hub.W
    init(app: AppController) { self.app = app }

    func pageView(_ id: PageID) -> NSView { return view }
    func pageWillShow(_ id: PageID) { render() }

    private func label(_ text: String, _ frame: NSRect, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = Theme.ink) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.frame = frame
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        return l
    }

    private func button(_ title: String, _ target: AnyObject?, _ action: Selector, _ frame: NSRect, primary: Bool = false) -> PxButton {
        let b = PxButton(title: title, target: target, action: action)
        b.frame = frame
        b.primary = primary
        return b
    }

    func render() {
        let up = Updater.shared
        let banner: Bool = { switch up.state { case .available, .downloading, .failed: return true; default: return false } }()
        let artH: CGFloat = 176
        let H = artH + (banner ? 62 : 0) + 10 + 78 + 14 + 36 + 16 + 18 + 18
        view.setFrameSize(NSSize(width: W, height: H))
        view.subviews.forEach { $0.removeFromSuperview() }

        // 머리: 동화책풍 언덕 그림 위에 이름, 언덕에 앉은 오모기. 그림은 비율대로 깔고 하늘 위쪽만 잘라 낸다.
        if let art = Theme.picture("header") {
            let clip = NSView(frame: NSRect(x: 0, y: H - artH, width: W, height: artH))
            clip.wantsLayer = true
            clip.layer?.masksToBounds = true
            let full = W * 300 / 880
            let v = NSImageView(frame: NSRect(x: 0, y: 0, width: W, height: full))
            v.image = art
            v.imageScaling = .scaleAxesIndependently
            clip.addSubview(v)
            view.addSubview(clip)
        }
        if let bird = app.pet.previewImage(wear: Wardrobe.shared.wornRows, scale: 3) {
            let v = NSImageView(frame: NSRect(x: 40, y: H - artH + 12, width: bird.size.width, height: bird.size.height))
            v.image = bird
            v.imageScaling = .scaleNone
            view.addSubview(v)
        }
        let title = label("Omogi", NSRect(x: 30, y: H - 56, width: 240, height: 36), size: 28, weight: .heavy)
        title.font = Theme.round(28, .heavy)
        view.addSubview(title)
        view.addSubview(label("화면에 사는 작은 뱁새", NSRect(x: 32, y: H - 76, width: 240, height: 18), size: 12, weight: .medium, color: Theme.ink2))
        var y = H - artH

        // 새 버전 알림
        if banner {
            let box = Theme.box(NSRect(x: 24, y: y - 54, width: W - 48, height: 48))
            box.layer?.borderColor = Theme.accent.cgColor
            box.layer?.backgroundColor = Theme.rgb(0xe9f6e6).cgColor
            var text = "", action = ""
            switch up.state {
            case .available: text = "새 버전 \(up.release?.version ?? "")이 나왔어요" + ((up.release?.notes.isEmpty ?? true) ? "" : " — \(up.release!.notes)"); action = "업데이트"
            case .downloading: text = "새 버전을 받는 중이에요… 끝나면 Omogi 가 다시 열립니다."
            case .failed(let m): text = m; action = up.release == nil ? "다시 확인" : "다시 시도"
            default: break
            }
            let l = label(text, NSRect(x: 14, y: 8, width: W - 48 - 28 - (action.isEmpty ? 0 : 104), height: 32), size: 12, weight: .medium)
            l.maximumNumberOfLines = 2
            box.addSubview(l)
            if !action.isEmpty {
                box.addSubview(button(action, self, #selector(updateTapped), NSRect(x: W - 48 - 106, y: 9, width: 94, height: 30), primary: true))
            }
            view.addSubview(box)
            y -= 62
        }
        y -= 10

        // 오늘
        let st = Study.shared, wd = Wardrobe.shared
        let card = Theme.box(NSRect(x: 24, y: y - 78, width: W - 48, height: 78))
        let small = NSTextField(labelWithString: (st.studying ? "공부 중" : "오늘") + " · " + app.goalLine)
        small.font = .systemFont(ofSize: 11, weight: .bold)
        small.textColor = st.studying ? Theme.good : Theme.ink2
        small.frame = NSRect(x: 18, y: 50, width: 360, height: 16)
        card.addSubview(small)
        let big = NSTextField(labelWithString: "\(wd.correctToday)문제")
        big.font = Theme.round(24, .bold)
        big.textColor = Theme.ink
        big.sizeToFit()
        big.frame.origin = NSPoint(x: 18, y: 14)
        card.addSubview(big)
        let rest = NSTextField(labelWithString: "공부 \(Study.clock(st.secondsToday))  ·  꼬마 뱁새 \(wd.minis)마리")
        rest.font = .systemFont(ofSize: 12)
        rest.textColor = Theme.ink2
        rest.sizeToFit()
        rest.frame.origin = NSPoint(x: big.frame.maxX + 12, y: 19)
        card.addSubview(rest)
        card.addSubview(button(st.studying ? "공부 끝" : "공부 시작", app, #selector(AppController.toggleStudy),
                               NSRect(x: W - 48 - 18 - 116, y: 21, width: 116, height: 36), primary: !st.studying))
        view.addSubview(card)
        y -= 78 + 14

        // 자주 쓰는 것 셋
        let unread = app.unreadLetters
        let bw = (W - 48 - 16) / 3
        for (i, (title, sel)) in [("문제 풀기", #selector(AppController.solveNow)),
                                  ("과목 고르기", #selector(AppController.openSubjects)),
                                  (unread > 0 ? "새 편지 \(unread)통" : "편지 쓰기", unread > 0 ? #selector(AppController.openInbox) : #selector(AppController.openCompose))].enumerated() {
            view.addSubview(button(title, app, sel, NSRect(x: 24 + CGFloat(i) * (bw + 8), y: y - 36, width: bw, height: 36)))
        }
        y -= 36 + 16

        let hint = NSTextField(labelWithString: "화면의 오모기를 오른쪽 클릭하거나, 메뉴 막대의 새 얼굴 아이콘을 눌러도 메뉴가 나와요.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = Theme.ink3
        hint.frame = NSRect(x: 24, y: y - 18, width: W - 48, height: 16)
        view.addSubview(hint)
    }

    @objc private func updateTapped() {
        if Updater.shared.state == .available { Updater.shared.install() } else { Updater.shared.check() }
    }
}
