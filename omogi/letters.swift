// 편지 창: 쓰기, 받은·보낸 편지, 친구. 편지함·잠그기·배달은 letters_core.swift 에 있다.
import Cocoa

extension Pet: LetterCourier {}

// ───────────────────── 창 ─────────────────────
final class LetterWindows: NSObject, NSTextViewDelegate, HubPage {
    private let box: LetterBox
    private let composeView = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 310))
    private let inboxView = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 480))
    private let friendsView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 490))
    private var composeBuilt = false, inboxBuilt = false
    private var composeFriends: [Friend] = []
    private let friendPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let editor = NSTextView(frame: .zero)
    private let counter = NSTextField(labelWithString: "")
    private let sendButton = PxButton(title: "오모기에게 맡기기", target: nil, action: nil)
    private let tabs = NSSegmentedControl(labels: ["받은 편지", "보낸 편지"], trackingMode: .selectOne, target: nil, action: nil)
    private let list = NSTextView(frame: .zero)
    private let nameField = NSTextField(string: "")
    private let codeField = NSTextField(string: "")
    private let handleField = NSTextField(string: "")
    private var friendsNote = ""
    private var rowFriends: [Friend] = []
    private let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 a h:mm"
        return f
    }()

    init(box: LetterBox) {
        self.box = box
        super.init()
        box.onChange = { [weak self] in
            guard let s = self else { return }
            if Hub.shared.isShowing(.letters) { s.renderList() }
            if Hub.shared.isShowing(.friends) { s.renderFriends() }
            if Hub.shared.isShowing(.compose) { s.reloadPicker() }
        }
    }

    func pageView(_ id: PageID) -> NSView {
        switch id {
        case .compose: return composeView
        case .friends: return friendsView
        default: return inboxView
        }
    }

    func pageWillShow(_ id: PageID) {
        switch id {
        case .compose: showCompose()
        case .friends: showFriends()
        default: showInbox()
        }
    }

    private func warn(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    // ── 편지 쓰기 ──
    private func showCompose() {
        if !composeBuilt {
            composeBuilt = true
            let root = NSView(frame: NSRect(x: 20, y: 0, width: 380, height: 300))
            composeView.addSubview(root)
            let toLabel = NSTextField(labelWithString: "받는 사람")
            toLabel.textColor = Theme.ink
            toLabel.frame = NSRect(x: 20, y: 262, width: 60, height: 18)
            friendPicker.frame = NSRect(x: 84, y: 256, width: 176, height: 28)
            // 친구가 없으면 받는 사람에 연습 상대만 보인다. 여기서 바로 친구를 맺으러 갈 수 있게 한다.
            let add = PxButton(title: "친구 추가…", target: self, action: #selector(addFriendTapped))
            add.frame = NSRect(x: 264, y: 254, width: 100, height: 30)
            add.bezelStyle = .rounded
            root.addSubview(add)
            let scroll = NSScrollView(frame: NSRect(x: 20, y: 96, width: 340, height: 150))
            scroll.hasVerticalScroller = true
            scroll.borderType = .bezelBorder
            editor.frame = NSRect(x: 0, y: 0, width: 340, height: 150)
            editor.autoresizingMask = [.width]
            editor.isRichText = false
            editor.font = .systemFont(ofSize: 14)
            editor.textContainerInset = NSSize(width: 6, height: 8)
            editor.delegate = self
            scroll.documentView = editor
            counter.frame = NSRect(x: 20, y: 70, width: 340, height: 18)
            counter.alignment = .right
            counter.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            let hint = NSTextField(wrappingLabelWithString: "30분에서 3시간 사이에 도착해요. 가끔은 오모기가 길을 잃기도 해요.")
            hint.frame = NSRect(x: 20, y: 18, width: 190, height: 44)
            hint.font = .systemFont(ofSize: 11)
            hint.textColor = Theme.ink2
            sendButton.frame = NSRect(x: 214, y: 20, width: 150, height: 32)
            sendButton.primary = true
            sendButton.keyEquivalent = "\r"
            sendButton.keyEquivalentModifierMask = [.command]
            sendButton.target = self
            sendButton.action = #selector(sendTapped)
            for v in [toLabel, friendPicker, scroll, counter, hint, sendButton] as [NSView] { root.addSubview(v) }
        }
        composeFriends = []
        reloadPicker()
        updateCounter()
        DispatchQueue.main.async { [weak self] in
            if Hub.shared.isShowing(.compose), let s = self { Hub.shared.window?.makeFirstResponder(s.editor) }
        }
        box.refreshFriends()
    }

    @objc private func addFriendTapped() { Hub.shared.open(.friends) }
    @objc private func writeTapped() { Hub.shared.open(.compose) }

    // 친구 목록이 바뀌면(방금 친구가 됐을 때 등) 받는 사람 목록도 고른 것을 지키며 새로 채운다.
    private func reloadPicker() {
        let chosen = friendPicker.indexOfSelectedItem >= 0 && friendPicker.indexOfSelectedItem < composeFriends.count
            ? composeFriends[friendPicker.indexOfSelectedItem].id : nil
        let hadFriends = composeFriends.count > 1
        composeFriends = box.friends
        friendPicker.removeAllItems()
        friendPicker.addItems(withTitles: composeFriends.map { $0.label })
        if let i = composeFriends.firstIndex(where: { $0.id == chosen }), hadFriends || composeFriends.count == 1 { friendPicker.selectItem(at: i) }
        else if composeFriends.count > 1 { friendPicker.selectItem(at: 1) }      // 친구가 생겼으면 연습 상대 대신 첫 친구
    }

    func textDidChange(_ notification: Notification) { updateCounter() }

    private func updateCounter() {
        let n = editor.string.trimmingCharacters(in: .whitespacesAndNewlines).count
        counter.stringValue = "\(n) / \(letterMaxChars)"
        counter.textColor = n > letterMaxChars ? .systemRed : .secondaryLabelColor
        sendButton.isEnabled = n > 0 && n <= letterMaxChars
    }

    @objc private func sendTapped() {
        let i = friendPicker.indexOfSelectedItem
        guard i >= 0, i < composeFriends.count else { return }
        sendButton.isEnabled = false
        box.send(editor.string, to: composeFriends[i]) { [weak self] problem in
            guard let s = self else { return }
            if let problem = problem {
                s.updateCounter()
                s.warn("편지를 보내지 못했어요", problem)
                return
            }
            s.editor.string = ""
            s.updateCounter()
            Hub.shared.open(.letters)
        }
    }

    // ── 편지함 ──
    private func showInbox() {
        if !inboxBuilt {
            inboxBuilt = true
            let root = inboxView
            tabs.frame = NSRect(x: 16, y: 440, width: 200, height: 26)
            let write = PxButton(title: "편지 쓰기", target: self, action: #selector(writeTapped))
            write.frame = NSRect(x: 420 - 16 - 110, y: 436, width: 110, height: 32)
            write.primary = true
            root.addSubview(write)
            tabs.selectedSegment = 0
            tabs.target = self
            tabs.action = #selector(tabChanged)
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 428))
            scroll.hasVerticalScroller = true
            scroll.drawsBackground = false
            list.frame = NSRect(x: 0, y: 0, width: 420, height: 428)
            list.autoresizingMask = [.width]
            list.isEditable = false
            list.drawsBackground = false
            list.textContainerInset = NSSize(width: 16, height: 14)
            scroll.documentView = list
            root.addSubview(tabs)
            root.addSubview(scroll)
        }
        if box.unreadCount > 0 { tabs.selectedSegment = 0 }
        renderList()
        box.markAllRead()       // 새 편지 표시는 이번에 그린 화면에만 남는다
        box.poll(serverNow: true)
    }

    @objc private func tabChanged() { renderList() }

    private func renderList() {
        let out = NSMutableAttributedString()
        let head: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor]
        let bodyStyle = NSMutableParagraphStyle()
        bodyStyle.paragraphSpacing = 18
        bodyStyle.lineSpacing = 3
        let body: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor, .paragraphStyle: bodyStyle]
        let tag: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.systemRed]
        func add(_ title: String, _ mark: String?, _ text: String) {
            out.append(NSAttributedString(string: title, attributes: head))
            if let m = mark { out.append(NSAttributedString(string: "  " + m, attributes: tag)) }
            // 편지 안의 줄바꿈은 문단이 갈리지 않게 줄 나눔 문자로 바꾼다.
            out.append(NSAttributedString(string: "\n" + text.replacingOccurrences(of: "\n", with: "\u{2028}") + "\n", attributes: body))
        }
        if tabs.selectedSegment == 0 {
            for l in box.inbox { add("\(l.fromName) · \(stamp.string(from: l.at))", l.read ? nil : "새 편지", l.body) }
            if box.inbox.isEmpty { add("아직 받은 편지가 없어요", nil, "위의 ‘편지 쓰기’에서 나에게 연습 편지를 보내 보세요.") }
        } else {
            for l in box.sent { add("\(l.toName) · \(stamp.string(from: l.at))", l.lost ? "잃어버림" : nil, l.body) }
            if box.sent.isEmpty { add("아직 보낸 편지가 없어요", nil, "") }
        }
        list.textStorage?.setAttributedString(out)
        list.scrollToBeginningOfDocument(nil)
    }

    // ── 친구 ──
    private func showFriends() {
        friendsNote = ""
        renderFriends()
        box.refreshFriends()
    }

    private func label(_ text: String, _ frame: NSRect, size: CGFloat = 13, weight: NSFont.Weight = .regular,
                       color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.frame = frame
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        return l
    }

    private func button(_ title: String, _ frame: NSRect, _ action: Selector, tag: Int = 0) -> NSButton {
        let b = PxButton(title: title, target: self, action: action)
        b.frame = frame
        b.bezelStyle = .rounded
        b.controlSize = .small
        b.font = .systemFont(ofSize: 11)
        b.tag = tag
        return b
    }

    // 창의 내용을 지금 상태에 맞게 새로 그린다 (서버 없음 / 시작 전 / 사용 중).
    private func renderFriends() {
        let root = friendsView
        // 글을 쓰던 중이면 지우지 않는다.
        if Hub.shared.isShowing(.friends), let editing = Hub.shared.window?.firstResponder as? NSTextView, editing.delegate === nameField || editing.delegate === codeField || editing.delegate === handleField,
           !editing.string.isEmpty { return }
        root.subviews.forEach { $0.removeFromSuperview() }
        let W: CGFloat = 400
        // 친구가 많으면 창을 그만큼 키운다 (네 명까지는 기본 높이).
        rowFriends = box.profile == nil ? [] : Array(box.serverFriends.sorted {
            ($0.incoming ? 0 : $0.status == "accepted" ? 1 : 2) < ($1.incoming ? 0 : $1.status == "accepted" ? 1 : 2) }.prefix(12))
        // 내용에 맞춰 화면 높이를 정한다 (서버 없음·시작 전은 고정, 사용 중은 친구 수만큼).
        var y: CGFloat = 150
        if box.serverAvailable && box.profile == nil { y = friendsNote.isEmpty ? 330 : 374 }
        else if box.serverAvailable {
            let rowsH = CGFloat(max(1, rowFriends.count)) * 44
            let noteH: CGFloat = friendsNote.isEmpty ? 0 : 24
            y = 288 + noteH + rowsH
        }
        if abs(root.frame.height - y) > 0.5 {
            root.setFrameSize(NSSize(width: W, height: y))
            if Hub.shared.isShowing(.friends) { Hub.shared.layout() }
        }

        guard box.serverAvailable else {
            root.addSubview(label("아직 편지 서버가 연결되지 않았어요", NSRect(x: 24, y: y - 46, width: W - 48, height: 22), size: 15, weight: .semibold))
            root.addSubview(label("지금은 ‘편지 쓰기’에서 나에게 보내는 연습 편지만 쓸 수 있어요. 서버가 준비되면 이 창에서 친구 코드를 주고받아 친구를 맺게 됩니다.",
                                  NSRect(x: 24, y: y - 116, width: W - 48, height: 60), color: .secondaryLabelColor))
            return
        }

        guard let me = box.profile else {
            root.addSubview(label("친구와 편지 주고받기", NSRect(x: 24, y: y - 46, width: W - 48, height: 22), size: 15, weight: .semibold))
            root.addSubview(label("시작하면 아래 이름과 편지를 잠그는 공개 키가 편지 서버에 저장되고, 친구 코드가 만들어져요. 이메일이나 비밀번호는 필요 없어요.\n\n편지 내용은 받는 친구만 열 수 있게 잠가서 보내므로 서버에서는 읽을 수 없어요. 언제든 이 창에서 서버의 내 정보를 지울 수 있어요.",
                                  NSRect(x: 24, y: y - 180, width: W - 48, height: 124), color: .secondaryLabelColor))
            root.addSubview(label("친구에게 보일 이름", NSRect(x: 24, y: y - 214, width: 150, height: 18), size: 12))
            nameField.frame = NSRect(x: 24, y: y - 244, width: 220, height: 24)
            nameField.placeholderString = "20자까지"
            root.addSubview(nameField)
            root.addSubview(label("아이디 — 친구가 나를 찾을 때 씁니다 (안 정해도 돼요)", NSRect(x: 24, y: y - 278, width: W - 48, height: 18), size: 12))
            handleField.frame = NSRect(x: 24, y: y - 308, width: 220, height: 24)
            handleField.placeholderString = "영문 소문자·숫자·_ 3~16자"
            handleField.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            root.addSubview(handleField)
            let go = button("시작하기", NSRect(x: 252, y: y - 312, width: 100, height: 30), #selector(startTapped))
            go.controlSize = .regular
            go.font = .systemFont(ofSize: 13)
            (go as? PxButton)?.primary = true
            root.addSubview(go)
            if !friendsNote.isEmpty { root.addSubview(label(friendsNote, NSRect(x: 24, y: y - 354, width: W - 48, height: 36), size: 12, color: .systemRed)) }
            return
        }

        // 내 아이디가 있으면 아이디를 크게, 없으면 친구 코드를 크게 보여 준다.
        let big = me.handle.map { "@" + $0 } ?? me.code
        root.addSubview(label(me.handle == nil ? "\(me.name)의 친구 코드" : "\(me.name)의 아이디   ·   친구 코드 \(me.code)",
                              NSRect(x: 24, y: y - 44, width: 330, height: 18), size: 12, color: .secondaryLabelColor))
        let code = label(big, NSRect(x: 24, y: y - 78, width: 260, height: 30), size: 24, weight: .semibold)
        code.font = .monospacedSystemFont(ofSize: big.count > 12 ? 19 : 24, weight: .semibold)
        code.isSelectable = true
        root.addSubview(code)
        root.addSubview(button("복사", NSRect(x: 290, y: y - 74, width: 86, height: 26), #selector(copyCode)))
        y -= 92

        handleField.frame = NSRect(x: 24, y: y - 22, width: 220, height: 22)
        handleField.placeholderString = me.handle == nil ? "아이디 정하기 (영문 소문자·숫자·_)" : "새 아이디로 바꾸기"
        handleField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        root.addSubview(handleField)
        root.addSubview(button(me.handle == nil ? "아이디 정하기" : "아이디 바꾸기", NSRect(x: 252, y: y - 24, width: 100, height: 26), #selector(handleTapped)))
        y -= 38

        root.addSubview(Theme.stamp("친구 추가", x: 24, y: y - 20))
        root.addSubview(label("친구의 아이디나 코드를 받았다면", NSRect(x: 88, y: y - 21, width: 240, height: 18), size: 11, color: .secondaryLabelColor))
        codeField.frame = NSRect(x: 24, y: y - 50, width: 220, height: 24)
        codeField.placeholderString = "아이디 또는 8자 코드"
        codeField.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        root.addSubview(codeField)
        root.addSubview(button("친구 요청", NSRect(x: 252, y: y - 52, width: 86, height: 26), #selector(requestTapped)))
        y -= 60
        if !friendsNote.isEmpty {
            root.addSubview(label(friendsNote, NSRect(x: 24, y: y - 20, width: W - 48, height: 18), size: 12, color: .secondaryLabelColor))
            y -= 24
        }

        root.addSubview(Theme.line(x: 24, y: y - 8, width: W - 48))
        y -= 16
        let accepted = rowFriends.filter { $0.status == "accepted" && !$0.incoming }.count
        root.addSubview(Theme.stamp("친구 \(accepted)명", x: 24, y: y - 22))
        y -= 26

        if rowFriends.isEmpty {
            root.addSubview(label("아직 친구가 없어요. 위의 코드를 친구에게 보내거나, 친구의 코드를 입력해 보세요.",
                                  NSRect(x: 24, y: y - 44, width: W - 48, height: 36), size: 12, color: .secondaryLabelColor))
        }
        for (i, f) in rowFriends.enumerated() {
            let state = f.incoming ? "친구 요청이 왔어요" : f.status == "accepted" ? "친구" : "수락을 기다리는 중"
            root.addSubview(label(f.label, NSRect(x: 24, y: y - 24, width: 176, height: 18), weight: .medium))
            root.addSubview(label(state, NSRect(x: 24, y: y - 40, width: 170, height: 15), size: 11, color: .secondaryLabelColor))
            if f.incoming {
                let ok = button("수락", NSRect(x: 204, y: y - 36, width: 52, height: 24), #selector(acceptTapped(_:)), tag: i)
                (ok as? PxButton)?.primary = true
                root.addSubview(ok)
                root.addSubview(button("거절", NSRect(x: 260, y: y - 36, width: 52, height: 24), #selector(declineTapped(_:)), tag: i))
                root.addSubview(button("차단", NSRect(x: 316, y: y - 36, width: 52, height: 24), #selector(blockTapped(_:)), tag: i))
            } else {
                root.addSubview(button(f.status == "accepted" ? "끊기" : "취소", NSRect(x: 260, y: y - 36, width: 52, height: 24), #selector(removeTapped(_:)), tag: i))
                if f.status == "accepted" {
                    root.addSubview(button("차단", NSRect(x: 316, y: y - 36, width: 52, height: 24), #selector(blockTapped(_:)), tag: i))
                }
            }
            y -= 44
        }
        root.addSubview(button("서버에서 내 정보 지우기…", NSRect(x: 20, y: 14, width: 170, height: 24), #selector(leaveTapped)))
    }

    private func redrawFriends(note: String) {
        friendsNote = note
        nameField.stringValue = ""
        codeField.stringValue = ""
        handleField.stringValue = ""
        Hub.shared.window?.makeFirstResponder(nil)
        renderFriends()
    }

    @objc private func startTapped() {
        let name = nameField.stringValue, handle = handleField.stringValue
        Hub.shared.window?.makeFirstResponder(nil)
        box.goOnline(name: name, handle: handle) { [weak self] problem in
            if problem == nil { self?.box.poll(serverNow: true) }
            self?.redrawFriends(note: problem ?? "")
        }
    }

    @objc private func copyCode() {
        guard let me = box.profile else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(me.handle.map { "@" + $0 } ?? me.code, forType: .string)
        redrawFriends(note: "복사했어요. 친구에게 보내 주세요.")
    }

    @objc private func handleTapped() {
        let wanted = handleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return }
        box.setHandle(wanted) { [weak self] problem in self?.redrawFriends(note: problem ?? "아이디를 정했어요.") }
    }

    @objc private func requestTapped() {
        let code = codeField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        box.requestFriend(code: code) { [weak self] note in self?.redrawFriends(note: note) }
    }

    private func friend(_ sender: NSButton) -> Friend? {
        return sender.tag < rowFriends.count ? rowFriends[sender.tag] : nil
    }

    @objc private func acceptTapped(_ sender: NSButton) {
        guard let f = friend(sender) else { return }
        box.respond(to: f, accept: true) { [weak self] in self?.redrawFriends(note: "\(f.name)와(과) 친구가 됐어요.") }
    }

    @objc private func declineTapped(_ sender: NSButton) {
        guard let f = friend(sender) else { return }
        box.respond(to: f, accept: false) { [weak self] in self?.redrawFriends(note: "") }
    }

    @objc private func removeTapped(_ sender: NSButton) {
        guard let f = friend(sender) else { return }
        box.remove(f, block: false) { [weak self] in self?.redrawFriends(note: "") }
    }

    @objc private func blockTapped(_ sender: NSButton) {
        guard let f = friend(sender) else { return }
        let alert = NSAlert()
        alert.messageText = "\(f.name)을(를) 차단할까요?"
        alert.informativeText = "서로 편지를 보낼 수 없게 되고, 이 사람은 다시 친구 요청을 할 수 없어요. 오는 중이던 편지도 사라져요."
        alert.addButton(withTitle: "차단")
        alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        box.remove(f, block: true) { [weak self] in self?.redrawFriends(note: "") }
    }

    @objc private func leaveTapped() {
        let alert = NSAlert()
        alert.messageText = "서버에서 내 정보를 지울까요?"
        alert.informativeText = "친구 관계와 오가는 중인 편지가 모두 사라지고, 친구 코드도 없어져요. 이 Mac 에 이미 받은 편지는 남아요. 되돌릴 수 없어요."
        alert.addButton(withTitle: "지우기")
        alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        box.leaveServer { [weak self] problem in self?.redrawFriends(note: problem ?? "") }
    }
}
