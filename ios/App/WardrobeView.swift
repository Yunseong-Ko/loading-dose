import SwiftUI

enum ItemState: Equatable {
    case worn, owned, canBuy
    case short(Int)             // 몇 마리 모자란지
    case locked(String)         // 살 수 없고 조건을 채워야 받는 것과 그 조건
}

func itemState(_ item: WearItem, in w: Wardrobe) -> ItemState {
    if w.owns(item.id) { return w.isWorn(item.id) ? .worn : .owned }
    if item.price > 0 { return w.minis >= item.price ? .canBuy : .short(item.price - w.minis) }
    if item.id == "crown" {
        let p = w.progress?() ?? (seen: 0, total: 0)
        return .locked("문제 \(p.total.formatted(.number.locale(Locale(identifier: "ko_KR"))))개를 모두 한 번씩 풀면 받아요 (지금 \(p.seen)개)")
    }
    return .locked("\(item.note)에서 \(Wardrobe.medalGoal)문제를 맞히면 받아요 (지금 \(w.topicCorrect[item.note] ?? 0)문제)")
}

struct WardrobeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var picked: String?
    private let w = Wardrobe.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle("옷장")
                mirror
                Text("옷").font(Look.text(.headline, .bold))
                grid(Wardrobe.items)
                Text("과목 배지").font(Look.text(.headline, .bold))
                grid(Wardrobe.badges)
            }
            .padding(20)
        }
        .background(Look.bg.ignoresSafeArea())
    }

    /// 거울: 고른 것을 입어 본 모습과 살 수 있는지
    private var mirror: some View {
        VStack(spacing: 10) {
            BirdPicture(pose: .front, wear: picked.map { w.rowsTrying($0) } ?? model.snap.wear, pixel: 4)
            Text("꼬마 뱁새 \(w.minis)마리").font(Look.text(.headline, .bold))
            Text("오늘 받은 수 \(w.earnedToday) / \(Wardrobe.dailyCap)").font(Look.text(.footnote))
            if let item = picked.flatMap({ w.item($0) }) { action(item) } else {
                Text("아래에서 골라 입어 보세요.").font(Look.text(.subheadline))
            }
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    @ViewBuilder private func action(_ item: WearItem) -> some View {
        Text(item.name).font(Look.text(.subheadline, .bold))
        switch itemState(item, in: w) {
        case .worn: Button("벗기") { model.edit { _, w in w.toggleWear(item.id) }; picked = nil }.buttonStyle(BigButton(color: Look.good))
        case .owned: Button("입기") { model.edit { _, w in w.toggleWear(item.id) } }.buttonStyle(BigButton(color: Look.good))
        case .canBuy: Button("\(item.price)마리로 사기") { model.buyAndWear(item.id) }.buttonStyle(BigButton(color: Look.good))
        case .short(let n):
            Button("\(item.price)마리로 사기") {}.buttonStyle(BigButton(color: Look.ink2)).disabled(true)
            Text("\(n)마리 더 모으면 살 수 있어요").font(Look.text(.footnote))
        case .locked(let how): Text(how).font(Look.text(.footnote)).multilineTextAlignment(.center)
        }
    }

    private func grid(_ items: [WearItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
            ForEach(items, id: \.id) { item in
                Button { picked = item.id } label: { tile(item) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(picked == item.id ? .isSelected : [])
            }
        }
    }

    private func tile(_ item: WearItem) -> some View {
        let state = itemState(item, in: w)
        let note: String
        switch state {
        case .worn: note = "입고 있어요"
        case .owned: note = "가지고 있어요"
        case .canBuy, .short: note = "\(item.price)마리"
        case .locked: note = "조건을 채우면"
        }
        let have = state == .worn || state == .owned
        return VStack(spacing: 4) {
            BirdPicture(pose: .front, wear: [item.row], pixel: 2).opacity(have || item.price > 0 ? 1 : 0.45)
            Text(item.name).font(Look.text(.caption, .bold)).multilineTextAlignment(.center)
            Text(note).font(Look.text(.caption2))
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Look.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(picked == item.id ? Look.good : Look.rule, lineWidth: picked == item.id ? 2 : 1))
    }
}
