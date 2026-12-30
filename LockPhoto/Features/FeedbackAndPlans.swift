import SwiftUI

// 意見箱：本機草稿與佇列。雙向回覆需同步伺服器(供應商未定)，
// 未連線前只存本機並明示尚未送出，不假裝已送達。
struct FeedbackDraft: Identifiable, Codable {
    var id = UUID()
    var category: String
    var text: String
    var createdAt = Date()
    var status: String = "草稿(尚未送出)"
}

final class FeedbackStore: ObservableObject {
    @Published var drafts: [FeedbackDraft] = [] { didSet { save() } }
    private let key = "noah.feedback.drafts.v1"
    private var loading = false
    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([FeedbackDraft].self, from: data) {
            loading = true; drafts = decoded; loading = false
        }
    }
    private func save() {
        guard !loading, let data = try? JSONEncoder().encode(drafts) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

struct FeedbackView: View {
    @StateObject private var store = FeedbackStore()
    @State private var category = "建議"
    @State private var text = ""
    @State private var notice = ""
    @State private var noticeIsError = false
    var body: some View {
        Form {
            Section("寫意見") {
                Picker("類別", selection: $category) {
                    Text("建議").tag("建議"); Text("問題回報").tag("問題回報"); Text("許願").tag("許願")
                }
                .foregroundStyle(Theme.pink)
                .tint(Theme.buttonFill)
                .listRowBackground(Theme.cream)
                TextEditor(text: $text).frame(minHeight: 120)
                    .foregroundStyle(Theme.pink)
                    .scrollContentBackground(.hidden)
                    .background(Theme.card)
                    .listRowBackground(Theme.cream)
                Text("附截圖前請確認沒有日記或保險箱內容。")
                    .font(.footnote).foregroundStyle(Theme.muted)
                    .listRowBackground(Theme.cream)
                Button {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        notice = "還沒寫內容，先寫一點再存草稿。"
                        noticeIsError = true
                        return
                    }
                    store.drafts.insert(FeedbackDraft(category: category, text: trimmed), at: 0)
                    text = ""
                    notice = "已存成草稿（尚未送出）。"
                    noticeIsError = false
                } label: {
                    PinkButtonLabel(title: "存成草稿", systemImage: "tray.and.arrow.down")
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.cream)
                if !notice.isEmpty {
                    Text(notice)
                        .font(.footnote.bold())
                        .foregroundStyle(noticeIsError ? Theme.nosePink : Theme.accent)
                        .listRowBackground(Theme.cream)
                }
            }
            Section("我的意見") {
                if store.drafts.isEmpty {
                    Text("還沒有意見").foregroundStyle(Theme.muted)
                        .listRowBackground(Theme.cream)
                }
                ForEach(store.drafts) { draft in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(draft.category) · \(draft.status)")
                            .font(.subheadline.bold()).foregroundStyle(Theme.pink)
                        Text(draft.text).font(.footnote).foregroundStyle(Theme.pink)
                        Text(NoahDate.text(draft.createdAt)).font(.caption).foregroundStyle(Theme.muted)
                    }
                    .listRowBackground(Theme.cream)
                }
                .onDelete { store.drafts.remove(atOffsets: $0) }
                Text("意見箱雙向回覆需要同步伺服器，尚未啟用；草稿先存在手機裡，啟用後可送出。")
                    .font(.footnote).foregroundStyle(Theme.muted)
                    .listRowBackground(Theme.cream)
            }
        }
        .scrollContentBackground(.hidden)
        .tint(Theme.buttonFill)
        .creamPage(title: "意見箱")
    }
}

// 訂閱/支持者包 UI 外殼：價格與內容待她決定，購買停用，不串金流。
struct PlansView: View {
    var body: some View {
        List {
            Section("雲端同步訂閱(尚未啟用)") {
                planRow("文字版", "NT$30/月", "文字資料同步儲存")
                planRow("輕量版", "NT$60/月", "文字 + 一點照片影片")
                planRow("高級版", "NT$90/月", "文字 + 照片影片，不限容量，獎勵廣告消失")
                Text("第一次訂閱 7 天免費試用，試用內取消不收錢。半年/年繳折扣與同步供應商決定後開放購買。")
                    .font(.footnote).foregroundStyle(Theme.muted)
                    .listRowBackground(Theme.cream)
            }
            Section("支持者包(尚未啟用)") {
                Text("一次性購買，包含去除橫幅廣告。價格與內容決定後開放。")
                    .font(.footnote).foregroundStyle(Theme.muted)
                    .listRowBackground(Theme.cream)
            }
            Section {
                Text("免費版就是完整本機 App，付費只買雲端同步與儲存，安全功能永遠免費。")
                    .font(.footnote).foregroundStyle(Theme.muted)
                    .listRowBackground(Theme.cream)
            }
        }
        .scrollContentBackground(.hidden)
        .tint(Theme.buttonFill)
        .creamPage(title: "訂閱與支持")
    }
    private func planRow(_ name: String, _ price: String, _ detail: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline).foregroundStyle(Theme.pink)
                Text(detail).font(.footnote).foregroundStyle(Theme.muted)
                    .listRowBackground(Theme.cream)
            }
            Spacer()
            Text(price).font(.subheadline.bold()).foregroundStyle(Theme.pink)
        }
        .listRowBackground(Theme.cream)
    }
}
