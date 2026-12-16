import PhotosUI
import SwiftUI
import WidgetKit

// 配色規則：
// 米白底 (#FDF8F4) 上面的字一律 #E36D85
// 粉色按鈕 (#E36D85) 上面的字一律 #FDF8F4
enum Theme {
    static let cream = Color(red: 253 / 255, green: 248 / 255, blue: 244 / 255) // #FDF8F4
    static let pink = Color(red: 227 / 255, green: 109 / 255, blue: 133 / 255) // #E36D85
}

struct PinkButtonLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
            .foregroundStyle(Theme.cream)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.pink)
            .clipShape(Capsule())
            .shadow(color: Theme.pink.opacity(0.45), radius: 12, x: 0, y: 8)
    }
}

struct PageTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(Theme.pink)
    }
}

// MARK: - 目錄首頁

struct ContentView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    NavigationLink {
                        NotesView()
                    } label: {
                        PinkButtonLabel(title: "記事本", systemImage: "note.text")
                    }

                    NavigationLink {
                        DiaryView()
                    } label: {
                        PinkButtonLabel(title: "日記", systemImage: "book.closed")
                    }

                    NavigationLink {
                        CarrierView()
                    } label: {
                        PinkButtonLabel(title: "載具", systemImage: "barcode.viewfinder")
                    }
                }
                .padding()
                .padding(.top, 40)
            }
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.cream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .tint(Theme.pink)
    }
}

// MARK: - 記事本

struct NoteItem: Identifiable, Codable {
    var id = UUID()
    var title: String
    var body: String
    var updatedAt = Date()
}

final class NotesStore: ObservableObject {
    @Published var notes: [NoteItem] = [] {
        didSet { save() }
    }

    private let key = "noah.notes.v1"
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([NoteItem].self, from: data) {
            isLoading = true
            notes = decoded
            isLoading = false
        } else {
            notes = [
                NoteItem(
                    title: "歡迎使用記事本",
                    body: "這裡可以隨手記下想記的事情。\n\n點右上角的 + 可以新增一則記事，點進來就能編輯，往左滑可以刪除。寫好的內容會自動存在手機裡。"
                ),
                NoteItem(
                    title: "待辦事項範例",
                    body: "☐ 要買的東西\n☐ 要打的電話\n☐ 要繳的費用\n\n完成一項就把 ☐ 改成 ☑，或直接把那一行刪掉。"
                )
            ]
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(notes) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct NotesView: View {
    @StateObject private var store = NotesStore()

    var body: some View {
        List {
            ForEach(store.notes) { note in
                NavigationLink {
                    NoteEditorView(note: binding(for: note))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.title.isEmpty ? "未命名記事" : note.title)
                            .font(.headline)
                            .foregroundStyle(Theme.pink)
                        if !note.body.isEmpty {
                            Text(note.body)
                                .font(.subheadline)
                                .foregroundStyle(Theme.pink)
                                .lineLimit(2)
                        }
                    }
                }
                .listRowBackground(Theme.cream)
            }
            .onDelete { offsets in
                store.notes.remove(atOffsets: offsets)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.cream.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.cream, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                PageTitle(title: "記事本")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.notes.insert(NoteItem(title: "", body: ""), at: 0)
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(Theme.pink)
                }
            }
        }
    }

    private func binding(for note: NoteItem) -> Binding<NoteItem> {
        Binding(
            get: { store.notes.first(where: { $0.id == note.id }) ?? note },
            set: { newValue in
                if let index = store.notes.firstIndex(where: { $0.id == note.id }) {
                    var updated = newValue
                    updated.updatedAt = Date()
                    store.notes[index] = updated
                }
            }
        )
    }
}

struct NoteEditorView: View {
    @Binding var note: NoteItem

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("標題", text: $note.title)
                .font(.title3.bold())
                .foregroundStyle(Theme.pink)
                .padding()
                .background(Theme.cream)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Theme.pink, lineWidth: 1.5)
                }

            TextEditor(text: $note.body)
                .foregroundStyle(Theme.pink)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Theme.cream)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Theme.pink, lineWidth: 1.5)
                }
        }
        .padding()
        .background(Theme.cream.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.cream, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                PageTitle(title: "記事本")
            }
        }
    }
}

// MARK: - 日記

struct DiaryEntry: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var title: String
    var body: String
}

final class DiaryStore: ObservableObject {
    @Published var entries: [DiaryEntry] = [] {
        didSet { save() }
    }

    private let key = "noah.diary.v1"
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([DiaryEntry].self, from: data) {
            isLoading = true
            entries = decoded
            isLoading = false
        } else {
            entries = [
                DiaryEntry(
                    title: "今天開始寫日記",
                    body: "今天開始使用日記了。\n\n天氣：\n心情：\n今天發生了什麼事：\n\n不用寫很多，一兩句也可以，之後回頭看會很有趣。"
                ),
                DiaryEntry(
                    title: "心情紀錄範例",
                    body: "心情：開心 / 普通 / 累累的\n睡眠：幾點睡、幾點起床\n吃到了什麼好吃的：\n想記住的一件小事："
                )
            ]
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct DiaryView: View {
    @StateObject private var store = DiaryStore()

    private var sortedEntries: [DiaryEntry] {
        store.entries.sorted { $0.date > $1.date }
    }

    var body: some View {
        List {
            ForEach(sortedEntries) { entry in
                NavigationLink {
                    DiaryEditorView(entry: binding(for: entry))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.date, format: .dateTime.year().month().day().weekday())
                            .font(.subheadline)
                            .foregroundStyle(Theme.pink)
                        Text(entry.title.isEmpty ? "未命名日記" : entry.title)
                            .font(.headline)
                            .foregroundStyle(Theme.pink)
                        if !entry.body.isEmpty {
                            Text(entry.body)
                                .font(.subheadline)
                                .foregroundStyle(Theme.pink)
                                .lineLimit(2)
                        }
                    }
                }
                .listRowBackground(Theme.cream)
            }
            .onDelete { offsets in
                let ids = offsets.map { sortedEntries[$0].id }
                store.entries.removeAll { ids.contains($0.id) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.cream.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.cream, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                PageTitle(title: "日記")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.entries.insert(DiaryEntry(title: "", body: ""), at: 0)
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(Theme.pink)
                }
            }
        }
    }

    private func binding(for entry: DiaryEntry) -> Binding<DiaryEntry> {
        Binding(
            get: { store.entries.first(where: { $0.id == entry.id }) ?? entry },
            set: { newValue in
                if let index = store.entries.firstIndex(where: { $0.id == entry.id }) {
                    store.entries[index] = newValue
                }
            }
        )
    }
}

struct DiaryEditorView: View {
    @Binding var entry: DiaryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DatePicker("日期", selection: $entry.date, displayedComponents: .date)
                .foregroundStyle(Theme.pink)
                .tint(Theme.pink)
                .padding()
                .background(Theme.cream)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Theme.pink, lineWidth: 1.5)
                }

            TextField("標題", text: $entry.title)
                .font(.title3.bold())
                .foregroundStyle(Theme.pink)
                .padding()
                .background(Theme.cream)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Theme.pink, lineWidth: 1.5)
                }

            TextEditor(text: $entry.body)
                .foregroundStyle(Theme.pink)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Theme.cream)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Theme.pink, lineWidth: 1.5)
                }
        }
        .padding()
        .background(Theme.cream.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.cream, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                PageTitle(title: "日記")
            }
        }
    }
}

// MARK: - 載具（原本的鎖定畫面圖片）

struct CarrierView: View {
    @State private var selectedItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var statusMessage = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                previewSection
                chooseSection
                lockCardSection

                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.cream, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                PageTitle(title: "載具")
            }
        }
        .onAppear {
            image = SharedStore.loadImage()
        }
        .onChange(of: selectedItem) { _, newItem in
            Task { await loadPickedImage(newItem) }
        }
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("要顯示的圖片", systemImage: "photo")
                .font(.headline)
                .foregroundStyle(Theme.pink)

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 44))
                        .foregroundStyle(Theme.pink)
                    Text("尚未選擇圖片")
                        .foregroundStyle(Theme.pink)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .padding()
        .background(Theme.cream)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(Theme.pink, lineWidth: 1.5)
        }
    }

    private var chooseSection: some View {
        PhotosPicker(selection: $selectedItem, matching: .images) {
            PinkButtonLabel(title: "從照片選擇圖片", systemImage: "photo.badge.plus")
        }
    }

    private var lockCardSection: some View {
        Button {
            Task { await startLockScreenOnlyCard() }
        } label: {
            PinkButtonLabel(title: "圖片顯示4小時", systemImage: "lock.rectangle.stack")
        }
        .disabled(image == nil)
        .opacity(image == nil ? 0.5 : 1)
    }

    private func loadPickedImage(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            if let data = try await item.loadTransferable(type: Data.self),
               let picked = UIImage(data: data) {
                await MainActor.run {
                    apply(image: picked)
                }
            }
        } catch {
            await MainActor.run {
                statusMessage = "讀取圖片失敗：\(error.localizedDescription)"
            }
        }
    }

    private func apply(image newImage: UIImage) {
        image = newImage
        let shared = SharedStore.save(newImage)
        WidgetCenter.shared.reloadAllTimelines()
        statusMessage = shared
            ? "圖片已儲存，鎖定卡會使用這張圖。"
            : "圖片已儲存在 App 內，但共用空間無法寫入，鎖定卡可能讀不到。請把錯誤訊息截圖給奶茶看。"
    }

    private func startLockScreenOnlyCard() async {
        do {
            try await LockCardService.startLockScreenOnlyCard()
            statusMessage = "已設定"
        } catch {
            statusMessage = "設定失敗：\(error.localizedDescription)"
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
