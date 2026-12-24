import SwiftUI

@main
struct OmogiQuizApp: App {
    @State private var store = Store()
    var body: some Scene {
        WindowGroup { HomeView().environment(store).preferredColorScheme(.light).tint(Color.leaf) }
    }
}

/// 문항과 기록. 기록은 이 폰의 파일 하나에만 둔다.
@Observable final class Store {
    let all: [Question]
    var saveFailed = false
    var progress: Progress {
        didSet { do { try progress.save(Self.file); saveFailed = false } catch { saveFailed = true } }
    }
    private static let file = URL.applicationSupportDirectory.appending(path: "progress.json")

    init() {
        let url = Bundle.main.url(forResource: "questions", withExtension: "txt")!
        all = parseQuestions(try! String(contentsOf: url, encoding: .utf8))
        progress = Progress.load(Self.file)
    }
    var topics: [(name: String, all: [Question])] {
        Dictionary(grouping: all, by: \.topic).map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 }
    }
}

// 색은 omogi/theme.swift 와 같다. 글자로 쓰는 색은 크림색 바탕에서 읽히도록 더 진하게 했다.
extension Color {
    init(hex: Int) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static let cream = Color(hex: 0xf7f0dc), panel = Color(hex: 0xfffaec), rule = Color(hex: 0xe6d9b8)
    static let ink = Color(hex: 0x5a4633), ink2 = Color(hex: 0x75614b)
    static let leaf = Color(hex: 0x23734f), bad = Color(hex: 0xb0452c)
}

/// 오모기. sprites.png 는 36×28 칸이 옆으로 이어진 그림이다 (tools/make_pet_sprites.py).
struct Bird: View {
    enum Pose: Int { case sit = 0, happy = 9, sad = 11 }
    var pose = Pose.sit
    private static let sheet = UIImage(named: "sprites.png")?.cgImage
    var body: some View {
        if let img = Self.sheet?.cropping(to: CGRect(x: pose.rawValue * 36, y: 0, width: 36, height: 28)) {
            Image(decorative: img, scale: 1).resizable().interpolation(.none).frame(width: 144, height: 112)
        }
    }
}

struct Pill: ButtonStyle {
    var fill = Color.leaf, ink = Color.white
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(ink).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 54).padding(.horizontal, 12)
            .background(fill, in: .rect(cornerRadius: 18))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}

struct Round: Identifiable { let id = UUID(); let questions: [Question] }

struct HomeView: View {
    @Environment(Store.self) private var store
    @State private var round: Round?
    @State private var showTopics = false

    var body: some View {
        let p = store.progress, wrong = p.wrongOnes(store.all).filter { !p.flagged.contains($0.id) }
        let today = p.days[Progress.day(.now)] ?? 0
        ScrollView {
            VStack(spacing: 14) {
                Bird(pose: today > 0 ? .happy : .sit).padding(.top, 36)
                Text(today > 0 ? "오늘 \(today)문제 풀었어요" : "오늘의 10문제, 풀어 볼까요?")
                    .font(.title2.bold()).multilineTextAlignment(.center)
                Text("\(p.streak() > 0 ? "\(p.streak())일째 이어서 · " : "")전체 \(store.all.count)문항 중 \(store.all.filter { p.records[$0.id] != nil }.count)문항 풀어 봄")
                    .font(.subheadline).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button(today > 0 ? "10문제 더 풀기" : "10문제 풀기") { round = Round(questions: p.pick(10, from: store.all)) }
                        .buttonStyle(Pill())
                        .disabled(p.topicsOff.count == store.topics.count)
                    Button("틀린 문제 다시 풀기 (\(wrong.count))") { round = Round(questions: Array(wrong.shuffled().prefix(10))) }
                        .buttonStyle(Pill(fill: .panel, ink: .ink)).disabled(wrong.isEmpty)
                    Button("과목 고르기 (\(store.topics.count - p.topicsOff.count)/\(store.topics.count))") { showTopics = true }
                        .buttonStyle(Pill(fill: .panel, ink: .ink))
                }.padding(.top, 14)
                if store.saveFailed {
                    Text("기록을 저장하지 못했어요. 저장 공간을 확인해 주세요.").font(.footnote).foregroundStyle(Color.bad)
                }
                Text("시험 공부용입니다. AI가 쓴 문항이라 틀린 곳이 있을 수 있으니 진료 판단에 쓰지 마세요.")
                    .font(.footnote).foregroundStyle(Color.ink2).multilineTextAlignment(.center).padding(.top, 10)
            }.padding(22).frame(maxWidth: .infinity)
        }
        .foregroundStyle(Color.ink).background(Color.cream)
        .fullScreenCover(item: $round) { QuizView(questions: $0.questions) }
        .sheet(isPresented: $showTopics) { TopicsView() }
    }
}

struct QuizView: View {
    let questions: [Question]
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var i = 0
    @State private var picked: Bool?
    @State private var missed: [Question] = []

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                    .accessibilityLabel("그만 풀기")
                ProgressView(value: Double(min(i + (picked == nil ? 0 : 1), questions.count)), total: Double(max(questions.count, 1)))
                Text("\(min(i + 1, questions.count))/\(questions.count)").font(.subheadline.monospacedDigit())
            }
            if i < questions.count { card(questions[i]) } else { result }
        }
        .padding(.horizontal, 20).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.ink).background(Color.cream)
        .sensoryFeedback(trigger: picked) { _, new in new.map { $0 == questions[i].a ? .success : .error } }
    }

    @ViewBuilder private func card(_ q: Question) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(q.topic).font(.subheadline.bold()).foregroundStyle(Color.leaf)
                Text(q.q).font(.title3.weight(.semibold)).lineSpacing(5)
                if let picked {
                    let ok = picked == q.a
                    Divider()
                    Label("\(ok ? "맞았어요" : "틀렸어요"). 정답은 \(q.a ? "O" : "X")", systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.headline).foregroundStyle(ok ? Color.leaf : Color.bad)
                    Text(q.why).lineSpacing(4)
                    let on = store.progress.flagged.contains(q.id)
                    Button(on ? "이상한 문항으로 표시함" : "이 문항이 이상해요", systemImage: on ? "flag.fill" : "flag") {
                        if on { store.progress.flagged.remove(q.id) } else { store.progress.flagged.insert(q.id) }
                    }.font(.subheadline).frame(minHeight: 44)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            .background(Color.panel, in: .rect(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.rule))
        }
        if picked == nil {
            HStack(spacing: 12) {
                Button("O") { answer(q, true) }.buttonStyle(Pill()).accessibilityLabel("O, 맞는 문장")
                Button("X") { answer(q, false) }.buttonStyle(Pill(fill: .bad)).accessibilityLabel("X, 틀린 문장")
            }
        } else {
            Button(i + 1 < questions.count ? "다음" : "결과 보기") { i += 1; picked = nil }.buttonStyle(Pill(fill: .ink))
        }
    }

    private func answer(_ q: Question, _ a: Bool) {
        guard picked == nil else { return }
        picked = a
        if a != q.a { missed.append(q) }
        store.progress.answer(q, correct: a == q.a)
    }

    @ViewBuilder private var result: some View {
        ScrollView {
            VStack(spacing: 12) {
                Bird(pose: missed.count * 2 > questions.count ? .sad : .happy)
                Text("\(questions.count)문제 중 \(questions.count - missed.count)문제 맞혔어요").font(.title2.bold())
                ForEach(missed) { q in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(q.q).font(.subheadline.weight(.semibold))
                        Text("정답 \(q.a ? "O" : "X"). \(q.why)").font(.subheadline).foregroundStyle(Color.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    .background(Color.panel, in: .rect(cornerRadius: 16))
                }
            }.padding(.top, 20)
        }
        Button("끝내기") { dismiss() }.buttonStyle(Pill())
    }
}

struct TopicsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let topics = store.topics, off = store.progress.topicsOff
        NavigationStack {
            List {
                Section {
                    Button(off.isEmpty ? "모두 끄기" : "모두 켜기") { store.progress.topicsOff = off.isEmpty ? Set(topics.map(\.name)) : [] }
                }
                Section("나올 과목") {
                    ForEach(topics, id: \.name) { t in
                        Toggle(isOn: Binding(get: { !off.contains(t.name) }, set: { on in
                            if on { store.progress.topicsOff.remove(t.name) } else { store.progress.topicsOff.insert(t.name) }
                        })) {
                            VStack(alignment: .leading) {
                                Text(t.name)
                                Text("\(t.all.filter { store.progress.records[$0.id] != nil }.count)/\(t.all.count) 풀어 봄").font(.caption).foregroundStyle(Color.ink2)
                            }
                        }
                    }
                }
                if !store.progress.flagged.isEmpty {
                    Section("이상하다고 표시한 문항 \(store.progress.flagged.count)개") {
                        ShareLink("목록 보내기", item: store.progress.flagged.sorted().joined(separator: "\n"))
                    }
                }
            }
            .navigationTitle("과목 고르기").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("완료") { dismiss() } }
        }
    }
}
