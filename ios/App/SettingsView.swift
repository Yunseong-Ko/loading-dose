import SwiftUI

/// 처리방침과 연락처. project.yml 의 OMOGI_PRIVACY_URL, OMOGI_CONTACT 에서 온다. 비어 있으면 그 줄을 숨긴다.
enum AppLinks {
    static func privacy(_ s: String) -> URL? { return s.isEmpty ? nil : URL(string: s) }
    static func contact(_ s: String) -> URL? { return s.isEmpty ? nil : URL(string: "mailto:" + s) }
    static func info(_ key: String) -> String { return Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var blocked = false          // 휴대폰 설정에서 알림이 막혀 있는지
    @State private var erasing = false
    @State private var eraseFailed = false

    var body: some View {
        let deck = model.session.deck
        NavigationStack {
            Form {
                Section("하루 목표") {
                    Picker("하루 목표", selection: Binding(get: { model.snap.goal }, set: { g in model.edit { d, _ in d.dailyGoal = g } })) {
                        ForEach(Deck.goals, id: \.self) { Text("\($0)문제").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Toggle("하루 한 번 알림", isOn: Binding(get: { Reminder.isOn }, set: { on in Task { blocked = await !model.setReminder(on) } }))
                    if Reminder.isOn { DatePicker("알릴 시각", selection: time, displayedComponents: .hourAndMinute) }
                    if blocked { Text("설정에서 알림을 허용해 주세요").foregroundStyle(Look.bad) }
                } header: { Text("알림") } footer: {
                    Text("그날 목표를 채우지 못했을 때만 알려요. 7일 동안 문제를 풀지 않으면 알림도 멈춰요.")
                }
                Section {
                    ForEach(deck.packTopics, id: \.name) { t in
                        let on = !deck.packOff.contains(t.name)
                        Toggle(isOn: Binding(get: { on }, set: { _ in model.toggleTopic(t.name) })) {
                            Text(t.name) + Text("  \(t.count)문제").font(Look.text(.footnote))
                        }
                        .disabled(on && deck.packTopics.count - deck.packOff.count == 1)
                    }
                } header: { Text("과목") } footer: { Text("적어도 한 과목은 켜 두어야 해요.") }
                Section {
                    NavigationLink("표시한 문항 \(deck.flaggedCards.count)개") { FlaggedView() }
                } header: { Text("이상한 문항") } footer: { Text("\"이 문항이 이상해요\"를 누른 문항이에요. 다시 나오지 않고, 목록을 만들어 보낼 수 있어요.") }
                Section("안내") {
                    Text(WelcomeView.notice)
                    Text(WelcomeView.apart)
                    if let url = AppLinks.privacy(AppLinks.info("OmogiPrivacyURL")) { Link("개인정보 처리방침", destination: url) }
                    if let url = AppLinks.contact(AppLinks.info("OmogiContact")) { Link("문의하기", destination: url) }
                    LabeledContent("버전", value: AppLinks.info("CFBundleShortVersionString"))
                }
                Section {
                    Button("모두 지우고 처음부터", role: .destructive) { erasing = true }
                    if eraseFailed { Text("지우지 못했어요. 잠시 뒤 다시 해 주세요.").foregroundStyle(Look.bad) }
                }
            }
            .font(Look.text(.body))
            .scrollContentBackground(.hidden)
            .background(Look.bg.ignoresSafeArea())
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
            .alert("모두 지울까요?", isPresented: $erasing) {
                Button("모두 지우기", role: .destructive) { eraseFailed = !model.eraseAll() }
                Button("그만두기", role: .cancel) {}
            } message: {
                Text("푼 기록, 복습 날짜, 꼬마 뱁새, 옷, 배지, 표시한 문항이 모두 지워지고 되돌릴 수 없어요.")
            }
        }
        .tint(Look.good)
        .foregroundStyle(Look.ink)
        .task { if Reminder.isOn { blocked = await Reminder.denied() } }
    }

    private var time: Binding<Date> {
        let cal = Calendar.current
        return Binding(get: { cal.date(bySettingHour: Reminder.minutes / 60, minute: Reminder.minutes % 60, second: 0, of: Date()) ?? Date() },
                       set: { d in model.edit { _, _ in Reminder.set(on: true, minutes: cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d)) } })
    }
}
