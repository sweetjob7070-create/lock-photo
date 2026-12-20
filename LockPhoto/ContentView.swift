import CryptoKit
import EventKit
import HealthKit
import LocalAuthentication
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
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
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .font(.subheadline.bold())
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
            .font(.subheadline.bold())
            .foregroundStyle(Theme.pink)
    }
}

extension View {
    func creamPage(title: String) -> some View {
        self
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.cream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    PageTitle(title: title)
                }
            }
    }

    func pinkBorderBox() -> some View {
        self
            .background(Theme.cream)
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Theme.pink, lineWidth: 1.5)
            }
    }
}

// MARK: - 目錄首頁

struct ContentView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 24) {
                    NavigationLink {
                        PeriodView()
                    } label: {
                        PinkButtonLabel(title: "姨媽來了", systemImage: "calendar.badge.clock")
                    }

                    NavigationLink {
                        NotesView()
                    } label: {
                        PinkButtonLabel(title: "時光手帳", systemImage: "note.text")
                    }

                    NavigationLink {
                        DiaryView()
                    } label: {
                        PinkButtonLabel(title: "今日片段", systemImage: "book.closed")
                    }

                    NavigationLink {
                        ExpenseView()
                    } label: {
                        PinkButtonLabel(title: "天天記帳", systemImage: "dollarsign.circle")
                    }

                    NavigationLink {
                        ShoppingListView()
                    } label: {
                        PinkButtonLabel(title: "購物清單", systemImage: "cart")
                    }

                    NavigationLink {
                        InventoryView()
                    } label: {
                        PinkButtonLabel(title: "庫存盤點", systemImage: "shippingbox")
                    }

                    NavigationLink {
                        CarrierView()
                    } label: {
                        PinkButtonLabel(title: "載具條碼", systemImage: "barcode.viewfinder")
                    }

                    NavigationLink {
                        BackupView()
                    } label: {
                        PinkButtonLabel(title: "備份", systemImage: "externaldrive")
                    }
                }
                .padding(.horizontal)
                Spacer()
            }
            .background(Theme.cream.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(Theme.pink)
    }
}

// MARK: - 備份匯出 / 匯入

struct BackupFile: Codable {
    var defaults: [String: Data]
    var strings: [String: String]
    var bookmark: Double?
    var files: [String: Data]
    var carrierImage: Data?
}

struct BackupView: View {
    @State private var status = ""
    @State private var exportURL: URL?
    @State private var showImporter = false

    private let dataKeys = ["noah.notes.v1", "noah.vault.v1", "noah.diary.v1", "noah.expenses.v1", "noah.shopping.v1", "noah.inventory.v1", "noah.period.v1"]
    private let stringKeys = ["noah.diary.pin.hash", "noah.diary.pin.salt", "noah.vault.pin.hash", "noah.vault.pin.salt"]

    var body: some View {
        VStack(spacing: 24) {
            Text("備份包含今日片段、保險箱、時光手帳記事、天天記帳、購物清單、庫存盤點、姨媽來了、載具圖片和密碼。存到 iCloud 雲碟，換安裝方式後再匯入。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
            Button {
                authenticate { exportBackup() }
            } label: {
                PinkButtonLabel(title: "匯出備份", systemImage: "square.and.arrow.up")
            }
            Button {
                authenticate { showImporter = true }
            } label: {
                PinkButtonLabel(title: "匯入備份", systemImage: "square.and.arrow.down")
            }
            if !status.isEmpty {
                Text(status).font(.subheadline).foregroundStyle(Theme.pink)
            }
            Spacer()
        }
        .padding()
        .creamPage(title: "備份")
        .sheet(item: $exportURL) { url in
            ShareSheet(items: [url])
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): importBackup(from: url)
            case .failure: status = "匯入失敗"
            }
        }
    }

    private func authenticate(_ action: @escaping () -> Void) {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            action(); return
        }
        DiaryLockState.shared.isAuthenticating = true
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "確認是你本人再備份") { success, _ in
            DispatchQueue.main.async {
                DiaryLockState.shared.isAuthenticating = false
                if success { action() } else { status = "Face ID 沒通過" }
            }
        }
    }

    private func exportBackup() {
        var defaults: [String: Data] = [:]
        for key in dataKeys {
            if let data = UserDefaults.standard.data(forKey: key) { defaults[key] = data }
        }
        var strings: [String: String] = [:]
        for key in stringKeys {
            if let value = UserDefaults.standard.string(forKey: key) { strings[key] = value }
        }
        var files: [String: Data] = [:]
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let folder = docs.appendingPathComponent("DiaryImages", isDirectory: true)
            if let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
                for name in names {
                    if let data = try? Data(contentsOf: folder.appendingPathComponent(name)) {
                        files[name] = data
                    }
                }
            }
        }
        var carrier: Data?
        if let url = SharedStore.sharedImageURL {
            carrier = try? Data(contentsOf: url)
        }
        let bookmarkValue = UserDefaults.standard.double(forKey: "noah.diary.bookmark")
        let backup = BackupFile(defaults: defaults, strings: strings, bookmark: bookmarkValue == 0 ? nil : bookmarkValue, files: files, carrierImage: carrier)
        do {
            let data = try JSONEncoder().encode(backup)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmm"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("NoahArk-backup-\(formatter.string(from: Date())).json")
            try data.write(to: url, options: .atomic)
            exportURL = url
            status = "備份檔做好了，存到 iCloud 雲碟"
        } catch {
            status = "匯出失敗"
        }
    }

    private func importBackup(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let backup = try JSONDecoder().decode(BackupFile.self, from: data)
            for (key, value) in backup.defaults { UserDefaults.standard.set(value, forKey: key) }
            for (key, value) in backup.strings { UserDefaults.standard.set(value, forKey: key) }
            if let bookmark = backup.bookmark {
                UserDefaults.standard.set(bookmark, forKey: "noah.diary.bookmark")
            }
            if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let folder = docs.appendingPathComponent("DiaryImages", isDirectory: true)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for (name, fileData) in backup.files {
                    try? fileData.write(to: folder.appendingPathComponent(name), options: .atomic)
                }
            }
            if let carrier = backup.carrierImage, let image = UIImage(data: carrier) {
                _ = SharedStore.save(image)
                WidgetCenter.shared.reloadAllTimelines()
            }
            status = "匯入完成，重新打開 App 看資料"
        } catch {
            status = "匯入失敗，檔案不對"
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Apple 提醒 / 行事曆同步

@MainActor
final class EventKitService: ObservableObject {
    @Published var reminders: [EKReminder] = []
    @Published var events: [EKEvent] = []
    @Published var reminderAccess = false
    @Published var eventAccess = false
    @Published var errorMessage = ""

    private let store = EKEventStore()

    init() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.reload()
            }
        }
    }

    func requestAndLoad() async {
        do {
            reminderAccess = try await store.requestFullAccessToReminders()
        } catch {
            reminderAccess = false
        }
        do {
            eventAccess = try await store.requestFullAccessToEvents()
        } catch {
            eventAccess = false
        }
        await reload()
    }

    func reload() async {
        if reminderAccess {
            let predicate = store.predicateForReminders(in: nil)
            let fetched: [EKReminder] = await withCheckedContinuation { continuation in
                store.fetchReminders(matching: predicate) { reminders in
                    continuation.resume(returning: reminders ?? [])
                }
            }
            reminders = fetched.sorted {
                if $0.isCompleted != $1.isCompleted { return !$0.isCompleted }
                let lhs = $0.dueDateComponents?.date ?? .distantFuture
                let rhs = $1.dueDateComponents?.date ?? .distantFuture
                return lhs < rhs
            }
        }
        if eventAccess {
            let start = Date().addingTimeInterval(-180 * 24 * 60 * 60)
            let end = Date().addingTimeInterval(365 * 24 * 60 * 60)
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        }
    }

    func findReminder(withID id: String) -> EKReminder? {
        reminders.first { $0.calendarItemIdentifier == id }
    }

    func findEvent(withID id: String) -> EKEvent? {
        events.first { $0.calendarItemIdentifier == id }
    }

    func toggleReminder(_ reminder: EKReminder) async {
        reminder.isCompleted.toggle()
        save(reminder)
        await reload()
    }

    func saveReminder(id: String?, title: String, notes: String, hasDue: Bool, dueDate: Date) async {
        let reminder: EKReminder
        if let id, let existing = findReminder(withID: id) {
            reminder = existing
        } else {
            reminder = EKReminder(eventStore: store)
            reminder.calendar = store.defaultCalendarForNewReminders()
        }
        reminder.title = title
        reminder.notes = notes.isEmpty ? nil : notes
        reminder.dueDateComponents = hasDue
            ? Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: dueDate)
            : nil
        save(reminder)
        await reload()
    }

    func deleteReminder(_ reminder: EKReminder) async {
        do {
            try store.remove(reminder, commit: true)
        } catch {
            errorMessage = "刪除提醒失敗：\(error.localizedDescription)"
        }
        await reload()
    }

    private func save(_ reminder: EKReminder) {
        do {
            try store.save(reminder, commit: true)
        } catch {
            errorMessage = "儲存提醒失敗：\(error.localizedDescription)"
        }
    }

    func saveEvent(id: String?, title: String, notes: String, start: Date, end: Date, isAllDay: Bool) async {
        let event: EKEvent
        if let id, let existing = findEvent(withID: id) {
            event = existing
        } else {
            event = EKEvent(eventStore: store)
            event.calendar = store.defaultCalendarForNewEvents
        }
        event.title = title
        event.notes = notes.isEmpty ? nil : notes
        event.startDate = start
        event.endDate = max(end, start.addingTimeInterval(60))
        event.isAllDay = isAllDay
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            errorMessage = "儲存行程失敗：\(error.localizedDescription)"
        }
        await reload()
    }

    func deleteEvent(_ event: EKEvent) async {
        do {
            try store.remove(event, span: .thisEvent, commit: true)
        } catch {
            errorMessage = "刪除行程失敗：\(error.localizedDescription)"
        }
        await reload()
    }
}

// MARK: - 記事本

struct NoteItem: Identifiable, Codable {
    var id = UUID()
    var title: String
    var body: String
    var updatedAt = Date()
    var imageFiles: [String] = []
    var liveVideoFiles: [String: String] = [:]
    var linkURLs: [String] = []

    init(id: UUID = UUID(), title: String, body: String) {
        self.id = id
        self.title = title
        self.body = body
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        imageFiles = try container.decodeIfPresent([String].self, forKey: .imageFiles) ?? []
        liveVideoFiles = try container.decodeIfPresent([String: String].self, forKey: .liveVideoFiles) ?? [:]
        linkURLs = try container.decodeIfPresent([String].self, forKey: .linkURLs) ?? []
    }
}

final class NotesStore: ObservableObject {
    @Published var notes: [NoteItem] = [] {
        didSet { save() }
    }

    private let key: String
    private var isLoading = false

    init(key: String = "noah.notes.v1", presets: [NoteItem]? = nil) {
        self.key = key
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([NoteItem].self, from: data) {
            isLoading = true
            notes = decoded
            isLoading = false
        } else if let presets {
            notes = presets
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

enum NotesTab: String, CaseIterable {
    case mine = "我的記事"
    case reminders = "提醒"
    case events = "行事曆"
}

struct NotesView: View {
    @StateObject private var store = NotesStore()
    @StateObject private var eventKit = EventKitService()
    @State private var tab: NotesTab = .mine
    @State private var editingReminderID: String?
    @State private var showingNewReminder = false
    @State private var editingEventID: String?
    @State private var showingNewEvent = false

    var body: some View {
        VStack(spacing: 0) {
            tabBar
                .padding(.horizontal)
                .padding(.vertical, 12)

            switch tab {
            case .mine:
                myNotesList
            case .reminders:
                remindersList
            case .events:
                eventsList
            }
        }
        .creamPage(title: "時光手帳")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    switch tab {
                    case .mine:
                        store.notes.insert(NoteItem(title: "", body: ""), at: 0)
                    case .reminders:
                        showingNewReminder = true
                    case .events:
                        showingNewEvent = true
                    }
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(Theme.pink)
                }
            }
        }
        .task {
            await eventKit.requestAndLoad()
        }
        .sheet(isPresented: $showingNewReminder) {
            ReminderEditorView(eventKit: eventKit, reminderID: nil)
        }
        .sheet(item: Binding(
            get: { editingReminderID.map { IdentifiedString(value: $0) } },
            set: { editingReminderID = $0?.value }
        )) { item in
            ReminderEditorView(eventKit: eventKit, reminderID: item.value)
        }
        .sheet(isPresented: $showingNewEvent) {
            EventEditorView(eventKit: eventKit, eventID: nil)
        }
        .sheet(item: Binding(
            get: { editingEventID.map { IdentifiedString(value: $0) } },
            set: { editingEventID = $0?.value }
        )) { item in
            EventEditorView(eventKit: eventKit, eventID: item.value)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            ForEach(NotesTab.allCases, id: \.self) { item in
                Button {
                    tab = item
                } label: {
                    Text(item.rawValue)
                        .font(.footnote.bold())
                        .foregroundStyle(tab == item ? Theme.cream : Theme.pink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(tab == item ? Theme.pink : Theme.cream)
                        .clipShape(Capsule())
                        .overlay {
                            Capsule().stroke(Theme.pink, lineWidth: 1.5)
                        }
                }
            }
        }
    }

    private var myNotesList: some View {
        List {
            NavigationLink {
                VaultView()
            } label: {
                Label("保險箱", systemImage: "lock.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
            }
            .listRowBackground(Theme.cream)

            ForEach(store.notes) { note in
                NavigationLink {
                    NoteEditorView(note: binding(for: note))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.title.isEmpty ? "未命名記事" : note.title)
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                        if !note.body.isEmpty {
                            Text(note.body)
                                .font(.footnote)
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
    }

    private var remindersList: some View {
        Group {
            if !eventKit.reminderAccess {
                permissionView(text: "還沒有允許讀取 Apple 提醒。按下面的按鈕允許後，這裡就會自動顯示你的提醒事項，在這裡新增、打勾、刪除也會同步回 Apple 提醒。")
            } else if eventKit.reminders.isEmpty {
                emptyView(text: "Apple 提醒目前沒有事項。點右上角 + 新增一則，會同步到 Apple 提醒。")
            } else {
                List {
                    ForEach(eventKit.reminders, id: \.calendarItemIdentifier) { reminder in
                        HStack(alignment: .top, spacing: 12) {
                            Button {
                                Task { await eventKit.toggleReminder(reminder) }
                            } label: {
                                Image(systemName: reminder.isCompleted ? "checkmark.circle.fill" : "circle")
                                    .font(.headline)
                                    .foregroundStyle(Theme.pink)
                            }
                            .buttonStyle(.plain)

                            Button {
                                editingReminderID = reminder.calendarItemIdentifier
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(reminder.title ?? "未命名提醒")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(Theme.pink)
                                        .strikethrough(reminder.isCompleted, color: Theme.pink)
                                    if let due = reminder.dueDateComponents?.date {
                                        Text(due, format: .dateTime.year().month().day().hour().minute())
                                            .font(.footnote)
                                            .foregroundStyle(Theme.pink)
                                    }
                                    if let notes = reminder.notes, !notes.isEmpty {
                                        Text(notes)
                                            .font(.footnote)
                                            .foregroundStyle(Theme.pink)
                                            .lineLimit(2)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                        .listRowBackground(Theme.cream)
                    }
                    .onDelete { offsets in
                        let targets = offsets.map { eventKit.reminders[$0] }
                        Task {
                            for reminder in targets {
                                await eventKit.deleteReminder(reminder)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable {
                    await eventKit.reload()
                }
            }
        }
    }

    private var eventsList: some View {
        Group {
            if !eventKit.eventAccess {
                permissionView(text: "還沒有允許讀取 Apple 行事曆。按下面的按鈕允許後，這裡就會自動顯示你的行程，在這裡新增、修改、刪除也會同步回 Apple 行事曆。")
            } else {
                EventsCalendarView(eventKit: eventKit) { eventID in
                    editingEventID = eventID
                }
            }
        }
    }

    private func permissionView(text: String) -> some View {
        VStack(spacing: 20) {
            Text(text)
                .foregroundStyle(Theme.pink)
            Button {
                Task { await eventKit.requestAndLoad() }
            } label: {
                PinkButtonLabel(title: "允許存取", systemImage: "checkmark.shield")
            }
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("到設定開啟權限")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func emptyView(text: String) -> some View {
        Text(text)
            .foregroundStyle(Theme.pink)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

struct IdentifiedString: Identifiable {
    let value: String
    var id: String { value }
}

struct NoteEditorView: View {
    @Binding var note: NoteItem
    @State private var showingPhotoPicker = false
    @State private var viewingImage: String?
    @State private var showingLinkPrompt = false
    @State private var linkText = ""
    @State private var showingCalculator = false

    private var detectedLinks: [URL] {
        note.linkURLs.compactMap { URL(string: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("", text: $note.title, prompt: Text("標題").foregroundStyle(Theme.pink))
                .font(.headline)
                .foregroundStyle(Theme.pink)
                .padding()
                .pinkBorderBox()

            HStack(spacing: 8) {
                toolButton(title: "連結", systemImage: "link") { showingLinkPrompt = true }
                toolButton(title: "圖片", systemImage: "photo.badge.plus") { showingPhotoPicker = true }
                toolButton(title: "序號", systemImage: "list.number") { insertNumber() }
                toolButton(title: "計算機", systemImage: "plus.forwardslash.minus") { showingCalculator = true }
            }

            if !note.imageFiles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(note.imageFiles, id: \.self) { file in
                            ZStack(alignment: .topTrailing) {
                                Button {
                                    viewingImage = file
                                } label: {
                                    DiaryImageThumbnail(file: file)
                                }
                                Button {
                                    note.imageFiles.removeAll { $0 == file }
                                    note.liveVideoFiles[file] = nil
                                    DiaryImageFiles.delete(file)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(Theme.pink)
                                        .background(Theme.cream)
                                        .clipShape(Circle())
                                }
                                .offset(x: 6, y: -6)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            TextEditor(text: $note.body)
                .foregroundStyle(Theme.pink)
                .scrollContentBackground(.hidden)
                .padding(8)
                .pinkBorderBox()
                .onChange(of: note.body) { _, newBody in
                    extractPastedLinks(from: newBody)
                }

            if !detectedLinks.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(detectedLinks, id: \.absoluteString) { url in
                        LinkPreviewCard(url: url)
                            .contextMenu {
                                Button(role: .destructive) {
                                    note.linkURLs.removeAll { $0 == url.absoluteString }
                                } label: {
                                    Label("刪除這個連結", systemImage: "trash")
                                }
                            }
                    }
                }
            }
        }
        .padding()
        .creamPage(title: "時光手帳")
        .alert("插入連結", isPresented: $showingLinkPrompt) {
            TextField("https://", text: $linkText)
                .keyboardType(.URL)
                .autocorrectionDisabled()
            Button("插入") {
                let trimmed = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && !note.linkURLs.contains(trimmed) {
                    note.linkURLs.append(trimmed)
                }
                linkText = ""
            }
            Button("取消", role: .cancel) { linkText = "" }
        }
        .sheet(isPresented: $showingPhotoPicker) {
            DiaryPhotoPicker { picked in
                for item in picked {
                    note.imageFiles.append(item.imageFile)
                    if let videoFile = item.videoFile {
                        note.liveVideoFiles[item.imageFile] = videoFile
                    }
                }
            }
        }
        .sheet(item: $viewingImage) { file in
            DiaryImageViewer(imageFile: file, videoFile: note.liveVideoFiles[file])
        }
        .sheet(isPresented: $showingCalculator) {
            CalculatorView { text in
                appendToBody(text)
            }
        }
    }

    private func toolButton(
        title: String, systemImage: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.footnote.bold())
                .foregroundStyle(Theme.pink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .pinkBorderBox()
        }
    }

    private func extractPastedLinks(from body: String) {
        // 直接貼進內文的長連結，自動收起來變成預覽卡片，版面保持乾淨
        guard let last = body.last, last.isWhitespace,
              let detector = try? NSDataDetector(
                  types: NSTextCheckingResult.CheckingType.link.rawValue
              ) else { return }
        let range = NSRange(body.startIndex..., in: body)
        let matches = detector.matches(in: body, range: range)
            .filter { $0.url?.absoluteString.contains("://") == true }
        guard !matches.isEmpty else { return }
        var cleaned = body
        for match in matches.reversed() {
            if let url = match.url, !note.linkURLs.contains(url.absoluteString) {
                note.linkURLs.append(url.absoluteString)
            }
            if let matchRange = Range(match.range, in: cleaned) {
                cleaned.removeSubrange(matchRange)
            }
        }
        note.body = cleaned
            .replacingOccurrences(of: "\n\n\n", with: "\n\n")
    }

    private func appendToBody(_ text: String) {
        if note.body.isEmpty {
            note.body = text
        } else if note.body.hasSuffix("\n") {
            note.body += text
        } else {
            note.body += "\n" + text
        }
    }

    private func insertNumber() {
        let numberedLines = note.body
            .components(separatedBy: "\n")
            .filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard let dotIndex = trimmed.firstIndex(of: ".") else { return false }
                let prefix = trimmed[..<dotIndex]
                return !prefix.isEmpty && prefix.allSatisfy(\.isNumber)
            }
        appendToBody("\(numberedLines.count + 1). ")
    }
}

struct CalculatorView: View {
    let onInsert: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var expression = ""
    @State private var resultText = ""

    private let rows: [[String]] = [
        ["7", "8", "9", "÷"],
        ["4", "5", "6", "×"],
        ["1", "2", "3", "-"],
        ["0", ".", "⌫", "+"]
    ]

    var body: some View {
        VStack(spacing: 16) {
            PageTitle(title: "計算機")
                .font(.headline)

            VStack(alignment: .trailing, spacing: 8) {
                Text(expression.isEmpty ? "0" : expression)
                    .font(.title2.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(2)
                Text(resultText.isEmpty ? " " : "= \(resultText)")
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding()
            .pinkBorderBox()

            ForEach(rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(row, id: \.self) { key in
                        Button {
                            tap(key)
                        } label: {
                            Text(key)
                                .font(.title3.bold())
                                .foregroundStyle(Theme.pink)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .pinkBorderBox()
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                Button {
                    expression = ""
                    resultText = ""
                } label: {
                    Text("清除")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .pinkBorderBox()
                }
                Button {
                    calculate()
                } label: {
                    Text("=")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.cream)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.pink)
                        .clipShape(Capsule())
                }
            }

            Button {
                calculate()
                if !resultText.isEmpty {
                    onInsert("\(expression)=\(resultText)")
                    dismiss()
                }
            } label: {
                PinkButtonLabel(title: "算式貼到內文", systemImage: "doc.on.doc")
            }

            Button {
                calculate()
                if !resultText.isEmpty {
                    onInsert(resultText)
                    dismiss()
                }
            } label: {
                Text("只貼結果")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .pinkBorderBox()
            }

            Spacer()
        }
        .padding()
        .background(Theme.cream.ignoresSafeArea())
    }

    private func tap(_ key: String) {
        if key == "⌫" {
            if !expression.isEmpty { expression.removeLast() }
        } else {
            expression += key
        }
        resultText = ""
    }

    private func calculate() {
        var parser = ExpressionParser(expression)
        guard let number = parser.parse() else {
            resultText = ""
            return
        }
        if number == number.rounded() && abs(number) < 1e15 {
            resultText = String(Int(number))
        } else {
            resultText = String(format: "%.10g", number)
        }
    }
}

struct ExpressionParser {
    private let characters: [Character]
    private var index = 0

    init(_ text: String) {
        characters = Array(text.replacingOccurrences(of: " ", with: ""))
    }

    mutating func parse() -> Double? {
        guard !characters.isEmpty, let value = parseExpression(), index == characters.count else {
            return nil
        }
        return value
    }

    private mutating func parseExpression() -> Double? {
        guard var value = parseTerm() else { return nil }
        while index < characters.count && (characters[index] == "+" || characters[index] == "-") {
            let operation = characters[index]
            index += 1
            guard let next = parseTerm() else { return nil }
            value = operation == "+" ? value + next : value - next
        }
        return value
    }

    private mutating func parseTerm() -> Double? {
        guard var value = parseFactor() else { return nil }
        while index < characters.count && (characters[index] == "×" || characters[index] == "÷") {
            let operation = characters[index]
            index += 1
            guard let next = parseFactor() else { return nil }
            if operation == "÷" {
                guard next != 0 else { return nil }
                value /= next
            } else {
                value *= next
            }
        }
        return value
    }

    private mutating func parseFactor() -> Double? {
        guard index < characters.count else { return nil }
        if characters[index] == "-" {
            index += 1
            guard let value = parseFactor() else { return nil }
            return -value
        }
        var text = ""
        var sawDot = false
        while index < characters.count {
            let character = characters[index]
            if character.isNumber {
                text.append(character)
                index += 1
            } else if character == "." && !sawDot {
                sawDot = true
                text.append(character)
                index += 1
            } else {
                break
            }
        }
        return Double(text)
    }
}



struct LinkPreviewData: Equatable {
    var title: String
    var imageURL: URL?
}

enum LinkPreviewService {
    private static var cache: [String: LinkPreviewData] = [:]

    static func fetch(_ url: URL) async -> LinkPreviewData {
        if let cached = cache[url.absoluteString] {
            return cached
        }
        var result = LinkPreviewData(title: url.host ?? url.absoluteString, imageURL: nil)

        // Instagram 先試 oEmbed，拿不到再抓網頁
        if let host = url.host, host.contains("instagram.com") {
            if let oembed = await fetchInstagramOEmbed(url) {
                result = oembed
                cache[url.absoluteString] = result
                return result
            }
        }

        var request = URLRequest(url: url)
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        request.timeoutInterval = 10
        if let (data, _) = try? await URLSession.shared.data(for: request),
           let html = String(data: data, encoding: .utf8) {
            if let title = metaContent(html, property: "og:title")
                ?? metaContent(html, property: "twitter:title")
                ?? pageTitle(html) {
                result.title = title
            }
            if let image = metaContent(html, property: "og:image")
                ?? metaContent(html, property: "twitter:image") {
                result.imageURL = URL(string: image, relativeTo: url)?.absoluteURL
            }
        }
        cache[url.absoluteString] = result
        return result
    }

    private static func fetchInstagramOEmbed(_ url: URL) async -> LinkPreviewData? {
        var components = URLComponents(string: "https://api.instagram.com/oembed/")
        components?.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        guard let oembedURL = components?.url,
              let (data, response) = try? await URLSession.shared.data(from: oembedURL),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let title = (json["title"] as? String)
            ?? (json["author_name"] as? String)
            ?? "Instagram"
        let image = (json["thumbnail_url"] as? String).flatMap { URL(string: $0) }
        return LinkPreviewData(title: title, imageURL: image)
    }

    private static func metaContent(_ html: String, property: String) -> String? {
        let patterns = [
            "<meta[^>]+property=[\"']\(property)[\"'][^>]+content=[\"']([^\"']+)[\"']",
            "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+property=[\"']\(property)[\"']",
            "<meta[^>]+name=[\"']\(property)[\"'][^>]+content=[\"']([^\"']+)[\"']"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(
                   in: html, range: NSRange(html.startIndex..., in: html)
               ),
               let range = Range(match.range(at: 1), in: html) {
                return decodeEntities(String(html[range]))
            }
        }
        return nil
    }

    private static func pageTitle(_ html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "<title[^>]*>([^<]+)</title>", options: [.caseInsensitive]
        ),
        let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
        let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return decodeEntities(String(html[range]).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func decodeEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}

struct LinkPreviewCard: View {
    let url: URL
    @State private var preview: LinkPreviewData?

    private var domainName: String {
        let host = (url.host ?? "").lowercased()
        let known: [(String, String)] = [
            ("instagram.com", "Instagram"),
            ("youtube.com", "YouTube"),
            ("youtu.be", "YouTube"),
            ("facebook.com", "Facebook"),
            ("fb.watch", "Facebook"),
            ("threads.net", "Threads"),
            ("threads.com", "Threads"),
            ("tiktok.com", "TikTok"),
            ("twitter.com", "X"),
            ("x.com", "X"),
            ("line.me", "LINE"),
            ("google.", "Google"),
            ("apple.com", "Apple"),
            ("shopee.", "蝦皮"),
            ("pchome.", "PChome"),
            ("momoshop.", "momo"),
            ("ruten.", "露天"),
            ("books.com.tw", "博客來"),
            ("wikipedia.org", "維基百科"),
            ("github.com", "GitHub"),
            ("netflix.com", "Netflix"),
            ("spotify.com", "Spotify"),
            ("twitch.tv", "Twitch"),
            ("dcard.tw", "Dcard"),
            ("ptt.cc", "PTT"),
            ("yahoo.", "Yahoo")
        ]
        for (pattern, name) in known where host.contains(pattern) {
            return name
        }
        return url.host ?? "網站"
    }

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                if let imageURL = preview?.imageURL {
                    AsyncImage(url: imageURL) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        Theme.cream
                    }
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    Image(systemName: "link")
                        .font(.title3)
                        .foregroundStyle(Theme.pink)
                        .frame(width: 72, height: 72)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(preview?.title ?? "\(domainName)連結")
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("\(domainName)連結 · \(url.host ?? "")")
                        .font(.caption2)
                        .foregroundStyle(Theme.pink)
                }
                Spacer()
            }
            .padding(10)
            .pinkBorderBox()
        }
        .task {
            preview = await LinkPreviewService.fetch(url)
        }
    }
}

// MARK: - 保險箱（我的記事裡的密碼記事本）

struct VaultView: View {
    @StateObject private var store = NotesStore(key: "noah.vault.v1", presets: [])
    @State private var unlocked = false
    @State private var showingChangePIN = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if !unlocked {
                DiaryLockView(pinStore: VaultPIN, name: "保險箱") {
                    unlocked = true
                }
            } else {
                List {
                    ForEach(store.notes) { note in
                        NavigationLink {
                            NoteEditorView(note: binding(for: note))
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(note.title.isEmpty ? "未命名記事" : note.title)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                                if !note.body.isEmpty {
                                    Text(note.body)
                                        .font(.footnote)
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
            }
        }
        .creamPage(title: "保險箱")
        .toolbar {
            if unlocked {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 16) {
                        Button {
                            showingChangePIN = true
                        } label: {
                            Image(systemName: "key")
                                .foregroundStyle(Theme.pink)
                        }
                        Button {
                            store.notes.insert(NoteItem(title: "", body: ""), at: 0)
                        } label: {
                            Image(systemName: "plus")
                                .foregroundStyle(Theme.pink)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingChangePIN) {
            ChangePINView(pinStore: VaultPIN, name: "保險箱")
        }
        .onDisappear {
            unlocked = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && !DiaryLockState.shared.isAuthenticating {
                unlocked = false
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

// MARK: - 行事曆日曆視圖（週一為第一天，5 週浮動日曆）

struct EventsCalendarView: View {
    @ObservedObject var eventKit: EventKitService
    let onEditEvent: (String) -> Void

    @State private var selectedDay: Date

    init(eventKit: EventKitService, onEditEvent: @escaping (String) -> Void) {
        self.eventKit = eventKit
        self.onEditEvent = onEditEvent
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        _selectedDay = State(initialValue: today)
    }

    private var gridDays: [Date] {
        let calendar = Calendar.current
        // 浮動日曆：今天這一週永遠在第二排，第一排是上週
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today) // 1=週日
        let offsetFromMonday = (weekday + 5) % 7
        let thisMonday = calendar.date(
            byAdding: .day, value: -offsetFromMonday, to: today
        ) ?? today
        let firstDay = calendar.date(byAdding: .day, value: -7, to: thisMonday) ?? thisMonday
        // 只列 5 排（例如 2026/12/18 時列到隔月 10 號那排為止）
        return (0..<35).compactMap {
            calendar.date(byAdding: .day, value: $0, to: firstDay)
        }
    }

    private var selectedDayEvents: [EKEvent] {
        eventKit.events.filter {
            Calendar.current.isDate($0.startDate, inSameDayAs: selectedDay)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            calendarCard

            if selectedDayEvents.isEmpty {
                Text("這天沒有行程")
                    .foregroundStyle(Theme.pink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                Spacer()
            } else {
                List {
                    ForEach(selectedDayEvents, id: \.calendarItemIdentifier) { event in
                        Button {
                            onEditEvent(event.calendarItemIdentifier)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(event.startDate, format: .dateTime.hour().minute())
                                    .font(.footnote)
                                    .foregroundStyle(Theme.pink)
                                Text(event.title ?? "未命名行程")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                                if let notes = event.notes, !notes.isEmpty {
                                    Text(notes)
                                        .font(.footnote)
                                        .foregroundStyle(Theme.pink)
                                        .lineLimit(2)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.cream)
                    }
                    .onDelete { offsets in
                        let targets = offsets.map { selectedDayEvents[$0] }
                        Task {
                            for event in targets {
                                await eventKit.deleteEvent(event)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .padding(.top, 4)
    }

    private var calendarCard: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let year = calendar.component(.year, from: today)
        let month = calendar.component(.month, from: today)

        return VStack(spacing: 10) {
            Text("\(String(year))年\(month)月")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)

            HStack(spacing: 0) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { weekday in
                    Text(weekday)
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible()), count: 7),
                spacing: 6
            ) {
                ForEach(gridDays, id: \.self) { day in
                    let inMonth = calendar.component(.month, from: day) == month
                        && calendar.component(.year, from: day) == year
                    let isToday = calendar.isDate(day, inSameDayAs: today)
                    let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                    let hasEvent = eventKit.events.contains {
                        calendar.isDate($0.startDate, inSameDayAs: day)
                    }

                    Button {
                        selectedDay = day
                    } label: {
                        VStack(spacing: 2) {
                            Text("\(calendar.component(.day, from: day))")
                                .font(.subheadline)
                                .foregroundStyle(isToday ? Theme.cream : Theme.pink)
                            Circle()
                                .fill(hasEvent ? (isToday ? Theme.cream : Theme.pink) : Color.clear)
                                .frame(width: 5, height: 5)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(isToday ? Theme.pink : Theme.cream)
                        .clipShape(Circle())
                        .overlay {
                            if isSelected && !isToday {
                                Circle().stroke(Theme.pink, lineWidth: 2)
                            }
                        }
                        .opacity(inMonth ? 1 : 0.35)
                    }
                }
            }
        }
        .padding(16)
        .background(Theme.cream)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(Theme.pink, lineWidth: 1.5)
        }
        .shadow(color: Theme.pink.opacity(0.35), radius: 12, x: 0, y: 6)
        .padding(.horizontal)
    }
}


// MARK: - 中英文日期時間選擇（時間可選到秒）

struct BilingualDateTimePicker: View {
    let title: String
    @Binding var date: Date
    var showsTime: Bool = true
    @State private var showingPicker = false

    private var dateText: String {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                          "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(year).\(month).\(day)  \(monthNames[month - 1]) \(day), \(year)"
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    var body: some View {
        Button {
            showingPicker = true
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                Spacer()
                Text(showsTime ? "\(dateText)  \(timeText)" : dateText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding()
            .pinkBorderBox()
        }
        .sheet(isPresented: $showingPicker) {
            BilingualDateTimeSheet(date: $date, showsTime: showsTime)
        }
    }
}

struct BilingualDateTimeSheet: View {
    @Binding var date: Date
    let showsTime: Bool
    @Environment(\.dismiss) private var dismiss

    @State private var pickedDay: Date
    @State private var hour: Int
    @State private var minute: Int
    @State private var second: Int

    init(date: Binding<Date>, showsTime: Bool) {
        _date = date
        self.showsTime = showsTime
        let calendar = Calendar.current
        let value = date.wrappedValue
        _pickedDay = State(initialValue: calendar.startOfDay(for: value))
        _hour = State(initialValue: calendar.component(.hour, from: value))
        _minute = State(initialValue: calendar.component(.minute, from: value))
        _second = State(initialValue: calendar.component(.second, from: value))
    }

    private var summaryText: String {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: pickedDay)
        let month = calendar.component(.month, from: pickedDay)
        let day = calendar.component(.day, from: pickedDay)
        let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                          "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(year)年\(month)月\(day)日  \(monthNames[month - 1]) \(day), \(year)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                PageTitle(title: "選擇日期\(showsTime ? "時間" : "")")

                DatePicker("", selection: $pickedDay, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .tint(Theme.pink)
                    .labelsHidden()

                Text(summaryText)
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                if showsTime {
                    HStack(spacing: 0) {
                        wheel(title: "時 Hour", selection: $hour, values: Array(0...23)) {
                            String(format: "%02d", $0)
                        }
                        wheel(title: "分 Minute", selection: $minute, values: Array(0...59)) {
                            String(format: "%02d", $0)
                        }
                        wheel(title: "秒 Second", selection: $second, values: Array(0...59)) {
                            String(format: "%02d", $0)
                        }
                    }
                    .frame(height: 130)
                }

                Button {
                    let calendar = Calendar.current
                    var components = calendar.dateComponents([.year, .month, .day], from: pickedDay)
                    components.hour = showsTime ? hour : 0
                    components.minute = showsTime ? minute : 0
                    components.second = showsTime ? second : 0
                    if let picked = calendar.date(from: components) {
                        date = picked
                    }
                    dismiss()
                } label: {
                    PinkButtonLabel(title: "確定", systemImage: "checkmark")
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
        .presentationDetents([.large])
    }

    private func wheel(
        title: String,
        selection: Binding<Int>,
        values: [Int],
        label: @escaping (Int) -> String
    ) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(Theme.pink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Picker(title, selection: selection) {
                ForEach(values, id: \.self) { value in
                    Text(label(value))
                        .foregroundStyle(Theme.pink)
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .clipped()
        }
        .frame(maxWidth: .infinity)
    }
}


struct ReminderEditorView: View {
    @ObservedObject var eventKit: EventKitService
    let reminderID: String?
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var hasDue = false
    @State private var dueDate = Date().addingTimeInterval(60 * 60)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageTitle(title: reminderID == nil ? "新增提醒" : "編輯提醒")
                .font(.headline)

            TextField("提醒標題", text: $title)
                .font(.headline)
                .foregroundStyle(Theme.pink)
                .padding()
                .pinkBorderBox()

            Toggle("設定時間", isOn: $hasDue)
                .foregroundStyle(Theme.pink)
                .tint(Theme.pink)
                .padding()
                .pinkBorderBox()

            if hasDue {
                BilingualDateTimePicker(title: "時間", date: $dueDate)
            }

            TextEditor(text: $notes)
                .foregroundStyle(Theme.pink)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 120)
                .pinkBorderBox()

            Button {
                Task {
                    await eventKit.saveReminder(
                        id: reminderID,
                        title: title.isEmpty ? "未命名提醒" : title,
                        notes: notes,
                        hasDue: hasDue,
                        dueDate: dueDate
                    )
                    dismiss()
                }
            } label: {
                PinkButtonLabel(title: "儲存到 Apple 提醒", systemImage: "checkmark")
            }

            if let reminderID, let reminder = eventKit.findReminder(withID: reminderID) {
                Button {
                    Task {
                        await eventKit.deleteReminder(reminder)
                        dismiss()
                    }
                } label: {
                    Text("刪除這則提醒")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .pinkBorderBox()
                }
            }

            Spacer()
        }
        .padding()
        .background(Theme.cream.ignoresSafeArea())
        .onAppear {
            if let reminderID, let reminder = eventKit.findReminder(withID: reminderID) {
                title = reminder.title ?? ""
                notes = reminder.notes ?? ""
                if let due = reminder.dueDateComponents?.date {
                    hasDue = true
                    dueDate = due
                }
            }
        }
    }
}

struct EventEditorView: View {
    @ObservedObject var eventKit: EventKitService
    let eventID: String?
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var start = Date().addingTimeInterval(60 * 60)
    @State private var end = Date().addingTimeInterval(2 * 60 * 60)
    @State private var isAllDay = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle(title: eventID == nil ? "新增行程" : "編輯行程")
                    .font(.headline)

                TextField("行程標題", text: $title)
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                Toggle("整天", isOn: $isAllDay)
                    .foregroundStyle(Theme.pink)
                    .tint(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                BilingualDateTimePicker(title: "開始", date: $start, showsTime: !isAllDay)

                BilingualDateTimePicker(title: "結束", date: $end, showsTime: !isAllDay)

                TextEditor(text: $notes)
                    .foregroundStyle(Theme.pink)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 120)
                    .pinkBorderBox()

                Button {
                    Task {
                        await eventKit.saveEvent(
                            id: eventID,
                            title: title.isEmpty ? "未命名行程" : title,
                            notes: notes,
                            start: start,
                            end: end,
                            isAllDay: isAllDay
                        )
                        dismiss()
                    }
                } label: {
                    PinkButtonLabel(title: "儲存到 Apple 行事曆", systemImage: "checkmark")
                }

                if let eventID, let event = eventKit.findEvent(withID: eventID) {
                    Button {
                        Task {
                            await eventKit.deleteEvent(event)
                            dismiss()
                        }
                    } label: {
                        Text("刪除這則行程")
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .pinkBorderBox()
                    }
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
        .onAppear {
            if let eventID, let event = eventKit.findEvent(withID: eventID) {
                title = event.title ?? ""
                notes = event.notes ?? ""
                start = event.startDate
                end = event.endDate
                isAllDay = event.isAllDay
            }
        }
    }
}

// MARK: - 日記密碼鎖

struct PINStore {
    let hashKey: String
    let saltKey: String

    var hasPIN: Bool {
        UserDefaults.standard.string(forKey: hashKey) != nil
    }

    func set(_ pin: String) {
        let salt = UUID().uuidString
        UserDefaults.standard.set(salt, forKey: saltKey)
        UserDefaults.standard.set(Self.digest(pin + salt), forKey: hashKey)
    }

    func verify(_ pin: String) -> Bool {
        guard let salt = UserDefaults.standard.string(forKey: saltKey),
              let stored = UserDefaults.standard.string(forKey: hashKey) else {
            return false
        }
        return Self.digest(pin + salt) == stored
    }

    private static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

let DiaryPIN = PINStore(hashKey: "noah.diary.pin.hash", saltKey: "noah.diary.pin.salt")
let VaultPIN = PINStore(hashKey: "noah.vault.pin.hash", saltKey: "noah.vault.pin.salt")

struct DiaryLockView: View {
    var pinStore: PINStore = DiaryPIN
    var name: String = "今日片段"
    let onUnlock: () -> Void
    @State private var pin = ""
    @State private var confirmPIN = ""
    @State private var message = ""
    @State private var showPINEntry = false
    @State private var triedFaceID = false
    @FocusState private var pinFocused: Bool

    private var isSetup: Bool { !pinStore.hasPIN }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill")
                .font(.system(size: 44))
                .foregroundStyle(Theme.pink)

            if isSetup || showPINEntry {
                Text(isSetup ? "第一次使用，先設定\(name)密碼" : "輸入\(name)密碼")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)

                if isSetup {
                    Text("自己另外設一組，至少 4 個數字。之後也可以用 Face ID 解鎖。")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                        .multilineTextAlignment(.center)
                }

                SecureField("", text: $pin, prompt: Text("\(name)密碼").foregroundStyle(Theme.pink))
                    .keyboardType(.numberPad)
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .multilineTextAlignment(.center)
                    .padding()
                    .pinkBorderBox()
                    .focused($pinFocused)
                    .onChange(of: pin) { _, newValue in
                        // 輸入正確密碼就自動解鎖，不用按按鈕
                        if !isSetup && pinStore.verify(newValue) {
                            onUnlock()
                        }
                    }

                if isSetup {
                    SecureField("", text: $confirmPIN, prompt: Text("再輸入一次").foregroundStyle(Theme.pink))
                        .keyboardType(.numberPad)
                        .font(.headline)
                        .foregroundStyle(Theme.pink)
                        .multilineTextAlignment(.center)
                        .padding()
                        .pinkBorderBox()

                    if !message.isEmpty {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(Theme.pink)
                    }

                    Button {
                        submitSetup()
                    } label: {
                        PinkButtonLabel(title: "設定密碼並進入\(name)", systemImage: "lock.open")
                    }
                } else {
                    Button {
                        showPINEntry = false
                        pin = ""
                        authenticateWithFaceID()
                    } label: {
                        Label("用 Face ID 解鎖", systemImage: "faceid")
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .pinkBorderBox()
                    }
                }
            }

            Spacer()
        }
        .padding()
        .padding(.top, 40)
        .onAppear {
            // 一進日記先跳 Face ID，辨識不了、點「輸入日記密碼」才出現密碼畫面
            if !isSetup && !triedFaceID {
                triedFaceID = true
                authenticateWithFaceID()
            }
        }
    }

    private func submitSetup() {
        guard pin.count >= 4 else {
            message = "密碼至少要 4 個數字"
            return
        }
        guard pin == confirmPIN else {
            message = "兩次輸入不一樣，再試一次"
            return
        }
        pinStore.set(pin)
        onUnlock()
    }

    private func authenticateWithFaceID() {
        let context = LAContext()
        context.localizedFallbackTitle = "輸入\(name)密碼"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            showPINEntry = true
            pinFocused = true
            return
        }
        DiaryLockState.shared.isAuthenticating = true
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "解鎖\(name)") { success, _ in
            DispatchQueue.main.async {
                if success {
                    onUnlock()
                    // 遮罩晚一點再恢復，避免解鎖後還停在鎖定畫面等
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        DiaryLockState.shared.isAuthenticating = false
                    }
                } else {
                    DiaryLockState.shared.isAuthenticating = false
                    // 辨識失敗或點了「輸入日記密碼」，才顯示密碼畫面
                    showPINEntry = true
                    pinFocused = true
                }
            }
        }
    }
}

final class DiaryLockState: ObservableObject {
    static let shared = DiaryLockState()
    @Published var isAuthenticating = false
}

struct ChangePINView: View {
    var pinStore: PINStore = DiaryPIN
    var name: String = "今日片段"
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var confirmPIN = ""
    @State private var message = ""

    var body: some View {
        VStack(spacing: 20) {
            PageTitle(title: "更換\(name)密碼")
                .font(.headline)

            SecureField("新密碼，至少 4 個數字", text: $pin)
                .keyboardType(.numberPad)
                .font(.headline)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
                .padding()
                .pinkBorderBox()

            SecureField("再輸入一次", text: $confirmPIN)
                .keyboardType(.numberPad)
                .font(.headline)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
                .padding()
                .pinkBorderBox()

            if !message.isEmpty {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
            }

            Button {
                guard pin.count >= 4 else {
                    message = "密碼至少要 4 個數字"
                    return
                }
                guard pin == confirmPIN else {
                    message = "兩次輸入不一樣，再試一次"
                    return
                }
                pinStore.set(pin)
                dismiss()
            } label: {
                PinkButtonLabel(title: "儲存新密碼", systemImage: "checkmark")
            }

            Spacer()
        }
        .padding()
        .padding(.top, 40)
        .background(Theme.cream.ignoresSafeArea())
    }
}

// MARK: - 日記

struct DiaryEntry: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var title: String
    var body: String
    var firstTypedAt: Date?
    var imageFiles: [String] = []
    var liveVideoFiles: [String: String] = [:]

    init(id: UUID = UUID(), date: Date = Date(), title: String, body: String) {
        self.id = id
        self.date = date
        self.title = title
        self.body = body
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        date = try container.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        firstTypedAt = try container.decodeIfPresent(Date.self, forKey: .firstTypedAt)
        imageFiles = try container.decodeIfPresent([String].self, forKey: .imageFiles) ?? []
        liveVideoFiles = try container.decodeIfPresent([String: String].self, forKey: .liveVideoFiles) ?? [:]
    }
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
            entries = Self.mergedByDay(decoded)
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

    private static func mergedByDay(_ decoded: [DiaryEntry]) -> [DiaryEntry] {
        var byDay: [Date: DiaryEntry] = [:]
        for entry in decoded {
            let day = Calendar.current.startOfDay(for: entry.date)
            if var existing = byDay[day] {
                let extra = entry.title.isEmpty ? entry.body : "\(entry.title)\n\(entry.body)"
                existing.body = [existing.body, extra].filter { !$0.isEmpty }.joined(separator: "\n\n")
                existing.imageFiles += entry.imageFiles
                existing.liveVideoFiles.merge(entry.liveVideoFiles) { current, _ in current }
                if existing.firstTypedAt == nil { existing.firstTypedAt = entry.firstTypedAt }
                byDay[day] = existing
            } else {
                var copy = entry
                copy.date = day
                if !copy.title.isEmpty {
                    copy.body = [copy.title, copy.body].filter { !$0.isEmpty }.joined(separator: "\n\n")
                    copy.title = ""
                }
                byDay[day] = copy
            }
        }
        return byDay.values.sorted { $0.date > $1.date }
    }

    func entry(for day: Date) -> DiaryEntry? {
        let target = Calendar.current.startOfDay(for: day)
        return entries.first { Calendar.current.isDate($0.date, inSameDayAs: target) }
    }

    func upsert(_ entry: DiaryEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else if let index = entries.firstIndex(where: {
            Calendar.current.isDate($0.date, inSameDayAs: entry.date)
        }) {
            var copy = entry
            copy.id = entries[index].id
            entries[index] = copy
        } else {
            entries.append(entry)
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - 日記書本（每一季一本，四季集齊合成一本）

struct SeasonBook: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date // 不含當天

    var coverYear: Int { Calendar.current.component(.year, from: start) }

    var zodiacEmoji: String {
        let animals = ["🐵", "🐔", "🐶", "🐷", "🐭", "🐮", "🐯", "🐰", "🐲", "🐍", "🐴", "🐑"]
        return animals[((coverYear % 12) + 12) % 12]
    }

    private var lastDay: Date {
        Calendar.current.date(byAdding: .day, value: -1, to: end) ?? end
    }

    var westernRange: String {
        let calendar = Calendar.current
        let startYear = calendar.component(.year, from: start)
        let startMonth = calendar.component(.month, from: start)
        let endYear = calendar.component(.year, from: lastDay)
        let endMonth = calendar.component(.month, from: lastDay)
        if startYear == endYear {
            return "西元\(startYear)年\(startMonth)月~\(endMonth)月"
        }
        return "西元\(startYear)年\(startMonth)月~\(endYear)年\(endMonth)月"
    }

    var rocRange: String {
        let calendar = Calendar.current
        let startYear = calendar.component(.year, from: start)
        let startMonth = calendar.component(.month, from: start)
        let endYear = calendar.component(.year, from: lastDay)
        let endMonth = calendar.component(.month, from: lastDay)
        if startYear == endYear {
            return "民國\(startYear - 1911)年(\(Self.zodiacName(startYear)))\(startMonth)月~\(endMonth)月"
        }
        return "民國\(startYear - 1911)年(\(Self.zodiacName(startYear)))\(startMonth)月~\(endYear - 1911)年(\(Self.zodiacName(endYear)))\(endMonth)月"
    }

    var coverLines: [String] {
        let calendar = Calendar.current
        let startYear = calendar.component(.year, from: start)
        let startMonth = calendar.component(.month, from: start)
        let endYear = calendar.component(.year, from: lastDay)
        let endMonth = calendar.component(.month, from: lastDay)
        return [
            "西元",
            "\(startYear)年\(String(format: "%02d", startMonth))月",
            "~",
            "\(endYear)年\(String(format: "%02d", endMonth))月",
            "民國",
            "\(startYear - 1911)年(\(Self.zodiacName(startYear)))\(String(format: "%02d", startMonth))月",
            "~",
            "\(endYear - 1911)年(\(Self.zodiacName(endYear)))\(String(format: "%02d", endMonth))月"
        ]
    }

    static func zodiacName(_ year: Int) -> String {
        let names = ["猴", "雞", "狗", "豬", "鼠", "牛", "虎", "兔", "龍", "蛇", "馬", "羊"]
        return names[((year % 12) + 12) % 12]
    }

    static func books(earliestEntry: Date?, today: Date = Date()) -> [SeasonBook] {
        let calendar = Calendar.current
        let anchor = min(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)) ?? today,
            earliestEntry ?? today
        )
        // 產生從最早一季到當季的每一季
        var periods: [(title: String, start: Date, end: Date, cycle: Int)] = []
        var cursor = seasonStart(of: anchor)
        let currentStart = seasonStart(of: today)
        while cursor <= currentStart {
            let end = calendar.date(byAdding: .month, value: 3, to: cursor) ?? cursor
            let month = calendar.component(.month, from: cursor)
            let year = calendar.component(.year, from: cursor)
            let title: String
            switch month {
            case 3: title = "春季"
            case 6: title = "夏季"
            case 9: title = "秋季"
            default: title = "冬季"
            }
            // 一年從 3 月到隔年 2 月
            let cycleYear = month >= 3 ? year : year - 1
            periods.append((title, cursor, end, cycleYear))
            cursor = end
        }

        var books: [SeasonBook] = []
        let cycles = Dictionary(grouping: periods, by: { $0.cycle })
        for cycle in cycles.keys.sorted() {
            let group = (cycles[cycle] ?? []).sorted { $0.start < $1.start }
            let cycleEnd = calendar.date(
                from: DateComponents(year: cycle + 1, month: 3, day: 1)
            ) ?? today
            if group.count == 4 && today >= cycleEnd {
                // 春夏秋冬四季集齊，合成一本
                if let first = group.first, let last = group.last {
                    books.append(SeasonBook(
                        id: "year-\(cycle)", title: "四季",
                        start: first.start, end: last.end
                    ))
                }
            } else {
                for period in group {
                    books.append(SeasonBook(
                        id: "\(period.title)-\(period.start.timeIntervalSince1970)",
                        title: period.title, start: period.start, end: period.end
                    ))
                }
            }
        }
        // 當季在最左邊，越往右年代越久遠
        return books.sorted { $0.start > $1.start }
    }

    static func seasonStart(of date: Date) -> Date {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        switch month {
        case 3...5:
            return calendar.date(from: DateComponents(year: year, month: 3, day: 1)) ?? date
        case 6...8:
            return calendar.date(from: DateComponents(year: year, month: 6, day: 1)) ?? date
        case 9...11:
            return calendar.date(from: DateComponents(year: year, month: 9, day: 1)) ?? date
        case 12:
            return calendar.date(from: DateComponents(year: year, month: 12, day: 1)) ?? date
        default:
            return calendar.date(from: DateComponents(year: year - 1, month: 12, day: 1)) ?? date
        }
    }
}

struct DiaryView: View {
    @StateObject private var store = DiaryStore()
    @State private var unlocked = false
    @State private var selectedBook: SeasonBook?
    @State private var showingChangePIN = false
    @Environment(\.scenePhase) private var scenePhase

    private var books: [SeasonBook] {
        SeasonBook.books(earliestEntry: store.entries.map(\.date).min())
    }

    var body: some View {
        Group {
            if !unlocked {
                DiaryLockView {
                    unlocked = true
                }
            } else if let selectedBook {
                DiaryBookView(store: store, book: selectedBook) {
                    self.selectedBook = nil
                }
            } else {
                bookshelf
            }
        }
        .creamPage(title: "今日片段")
        .navigationBarBackButtonHidden(unlocked && selectedBook != nil)
        .toolbar {
            if unlocked && selectedBook == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingChangePIN = true
                    } label: {
                        Image(systemName: "key")
                            .foregroundStyle(Theme.pink)
                    }
                }
            }
        }
        .sheet(isPresented: $showingChangePIN) {
            ChangePINView()
        }
        .onDisappear {
            unlocked = false
            selectedBook = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && !DiaryLockState.shared.isAuthenticating {
                unlocked = false
                selectedBook = nil
            }
        }
    }

    private var bookshelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 24) {
                ForEach(books) { book in
                    Button {
                        selectedBook = book
                    } label: {
                        BookCoverView(book: book)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
        }
    }
}

struct BookCoverView: View {
    let book: SeasonBook

    var body: some View {
        HStack(spacing: 0) {
            // 書脊
            Rectangle()
                .fill(Theme.cream.opacity(0.35))
                .frame(width: 10)
            VStack(spacing: 6) {
                Text(book.title)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.cream)
                Spacer().frame(height: 10)
                ForEach(Array(book.coverLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(Theme.cream)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer().frame(height: 10)
                Text(book.zodiacEmoji)
                    .font(.system(size: 56))
                Spacer()
                Text(String(book.coverYear))
                    .font(.headline)
                    .foregroundStyle(Theme.cream)
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        }
        .frame(width: 250, height: 380)
        .background(Theme.pink)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: Theme.pink.opacity(0.45), radius: 12, x: 0, y: 8)
    }
}

enum DiaryBookmark {
    private static let key = "noah.diary.bookmark"
    static var day: Date? {
        get {
            let value = UserDefaults.standard.double(forKey: key)
            return value > 0 ? Date(timeIntervalSince1970: value) : nil
        }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }
}

struct DiaryBookView: View {
    @ObservedObject var store: DiaryStore
    let book: SeasonBook
    let onBack: () -> Void

    @State private var showingCalendar = false
    @State private var selectedDay: Date

    init(store: DiaryStore, book: SeasonBook, onBack: @escaping () -> Void) {
        self.store = store
        self.book = book
        self.onBack = onBack
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let lastDay = calendar.date(byAdding: .day, value: -1, to: book.end) ?? book.start
        _selectedDay = State(initialValue: min(max(today, book.start), lastDay))
    }

    private var days: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let lastDay = calendar.date(byAdding: .day, value: -1, to: book.end) ?? book.start
        let end = min(lastDay, today)
        guard book.start <= end else { return [book.start] }
        var result: [Date] = []
        var day = book.start
        while day <= end {
            result.append(day)
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? end.addingTimeInterval(86400)
        }
        return result
    }

    private var lastWrittenDay: Date? {
        store.entries
            .filter {
                $0.date >= book.start && $0.date < book.end
                    && (!$0.body.isEmpty || !$0.imageFiles.isEmpty)
            }
            .map { Calendar.current.startOfDay(for: $0.date) }
            .max()
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    onBack()
                } label: {
                    Label("書櫃", systemImage: "chevron.left")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                }
                Spacer()
                Text(book.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                Spacer()
                Button {
                    if let bookmark = DiaryBookmark.day,
                       bookmark >= book.start && bookmark < book.end {
                        selectedDay = Calendar.current.startOfDay(for: bookmark)
                        showingCalendar = false
                    } else if let lastWrittenDay {
                        selectedDay = lastWrittenDay
                        showingCalendar = false
                    }
                } label: {
                    Image(systemName: "bookmark.fill")
                        .foregroundStyle(Theme.pink)
                }
            }

            HStack(spacing: 12) {
                modeButton(title: "月曆", isSelected: showingCalendar) {
                    showingCalendar = true
                }
                modeButton(title: "內頁", isSelected: !showingCalendar) {
                    showingCalendar = false
                }
            }

            if showingCalendar {
                DiaryCalendarView(store: store, book: book, selectedDay: $selectedDay) {
                    showingCalendar = false
                }
            } else {
                TabView(selection: $selectedDay) {
                    ForEach(days, id: \.self) { day in
                        DiaryPageView(
                            store: store,
                            day: day,
                            isSelected: Calendar.current.isDate(day, inSameDayAs: selectedDay)
                        )
                        .tag(day)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private func modeButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(isSelected ? Theme.cream : Theme.pink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(isSelected ? Theme.pink : Theme.cream)
                .clipShape(Capsule())
                .overlay {
                    Capsule().stroke(Theme.pink, lineWidth: 1.5)
                }
        }
    }
}

struct DiaryCalendarView: View {
    @ObservedObject var store: DiaryStore
    let book: SeasonBook
    @Binding var selectedDay: Date
    let onPickDay: () -> Void

    private var months: [Date] {
        let calendar = Calendar.current
        var result: [Date] = []
        var month = book.start
        while month < book.end {
            result.append(month)
            month = calendar.date(byAdding: .month, value: 1, to: month) ?? book.end
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                ForEach(months, id: \.self) { month in
                    monthView(month)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func monthView(_ month: Date) -> some View {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: month)
        let monthNumber = calendar.component(.month, from: month)
        let dayCount = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let firstWeekday = calendar.component(.weekday, from: month) - 1
        let today = calendar.startOfDay(for: Date())

        return VStack(spacing: 10) {
            Text("\(String(year))年\(monthNumber)月")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)

            HStack(spacing: 0) {
                ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) { weekday in
                    Text(weekday)
                        .font(.caption2)
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible()), count: 7),
                spacing: 8
            ) {
                ForEach(0..<firstWeekday, id: \.self) { _ in
                    Color.clear.frame(height: 40)
                }
                ForEach(1...dayCount, id: \.self) { dayNumber in
                    let day = calendar.date(
                        from: DateComponents(year: year, month: monthNumber, day: dayNumber)
                    ) ?? month
                    let isFuture = day > today
                    let hasContent = store.entry(for: day).map {
                        !$0.body.isEmpty || !$0.imageFiles.isEmpty
                    } ?? false
                    let isToday = calendar.isDate(day, inSameDayAs: today)

                    Button {
                        selectedDay = day
                        onPickDay()
                    } label: {
                        VStack(spacing: 2) {
                            Text("\(dayNumber)")
                                .font(.subheadline)
                                .foregroundStyle(isToday ? Theme.cream : Theme.pink)
                            Circle()
                                .fill(hasContent ? (isToday ? Theme.cream : Theme.pink) : Color.clear)
                                .frame(width: 5, height: 5)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(isToday ? Theme.pink : Theme.cream)
                        .clipShape(Circle())
                        .opacity(isFuture ? 0.35 : 1)
                    }
                    .disabled(isFuture)
                    .contextMenu {
                        Button {
                            DiaryBookmark.day = day
                        } label: {
                            Label("書籤夾在這天", systemImage: "bookmark")
                        }
                    }
                }
            }
        }
    }
}

struct DiaryPageView: View {
    @ObservedObject var store: DiaryStore
    let day: Date
    let isSelected: Bool

    @State private var showingPhotoPicker = false
    @State private var viewingImage: String?
    @State private var bookmarkDay: Date? = DiaryBookmark.day

    private var entryBinding: Binding<DiaryEntry> {
        Binding(
            get: {
                store.entry(for: day)
                    ?? DiaryEntry(date: Calendar.current.startOfDay(for: day), title: "", body: "")
            },
            set: { store.upsert($0) }
        )
    }

    var body: some View {
        if !isSelected {
            VStack(spacing: 12) {
                Text(dayText)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                Spacer()
            }
            .padding(.top, 24)
        } else {
            pageContent
        }
    }

    private var isBookmarked: Bool {
        guard let bookmarkDay else { return false }
        return Calendar.current.isDate(bookmarkDay, inSameDayAs: day)
    }

    private var dayText: String {
        day.formatted(
            Date.FormatStyle(date: .long, time: .omitted)
                .locale(Locale(identifier: "zh_TW"))
        )
    }

    private var timeText: String {
        guard let firstTypedAt = entryBinding.wrappedValue.firstTypedAt else {
            return "--:--:--"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: firstTypedAt)
    }

    private var pageContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(dayText)
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                Spacer()
                Text(timeText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.pink)
                Button {
                    if isBookmarked {
                        DiaryBookmark.day = nil
                        bookmarkDay = nil
                    } else {
                        let target = Calendar.current.startOfDay(for: day)
                        DiaryBookmark.day = target
                        bookmarkDay = target
                    }
                } label: {
                    Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(Theme.pink)
                }
            }

            if !entryBinding.wrappedValue.imageFiles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(entryBinding.wrappedValue.imageFiles, id: \.self) { file in
                            ZStack(alignment: .topTrailing) {
                                Button {
                                    viewingImage = file
                                } label: {
                                    DiaryImageThumbnail(file: file)
                                }
                                Button {
                                    removeImage(file)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(Theme.pink)
                                        .background(Theme.cream)
                                        .clipShape(Circle())
                                }
                                .offset(x: 6, y: -6)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            TextEditor(text: bodyBinding)
                .foregroundStyle(Theme.pink)
                .scrollContentBackground(.hidden)
                .padding(8)
                .pinkBorderBox()

            Button {
                showingPhotoPicker = true
            } label: {
                Label("加入照片", systemImage: "photo.badge.plus")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .pinkBorderBox()
            }
        }
        .padding(.vertical, 8)
        .sheet(isPresented: $showingPhotoPicker) {
            DiaryPhotoPicker { picked in
                addPickedPhotos(picked)
            }
        }
        .sheet(item: $viewingImage) { file in
            DiaryImageViewer(
                imageFile: file,
                videoFile: entryBinding.wrappedValue.liveVideoFiles[file]
            )
        }
    }

    private var bodyBinding: Binding<String> {
        Binding(
            get: { entryBinding.wrappedValue.body },
            set: { newValue in
                var entry = entryBinding.wrappedValue
                if entry.firstTypedAt == nil && !newValue.isEmpty {
                    entry.firstTypedAt = Date()
                }
                entry.body = newValue
                store.upsert(entry)
            }
        )
    }

    private func removeImage(_ file: String) {
        var entry = entryBinding.wrappedValue
        entry.imageFiles.removeAll { $0 == file }
        entry.liveVideoFiles[file] = nil
        store.upsert(entry)
        DiaryImageFiles.delete(file)
    }

    private func addPickedPhotos(_ picked: [(imageFile: String, videoFile: String?)]) {
        guard !picked.isEmpty else { return }
        var entry = entryBinding.wrappedValue
        for item in picked {
            entry.imageFiles.append(item.imageFile)
            if let videoFile = item.videoFile {
                entry.liveVideoFiles[item.imageFile] = videoFile
            }
        }
        store.upsert(entry)
    }
}

enum DiaryImageFiles {
    static var directory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("DiaryImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func url(for file: String) -> URL {
        directory.appendingPathComponent(file)
    }

    static func delete(_ file: String) {
        try? FileManager.default.removeItem(at: url(for: file))
    }
}

struct DiaryImageThumbnail: View {
    let file: String

    var body: some View {
        if let image = UIImage(contentsOfFile: DiaryImageFiles.url(for: file).path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 110, height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            RoundedRectangle(cornerRadius: 12)
                .stroke(Theme.pink, lineWidth: 1.5)
                .frame(width: 110, height: 110)
        }
    }
}

struct DiaryImageViewer: View {
    let imageFile: String
    let videoFile: String?

    var body: some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            if let videoFile {
                LivePhotoView(
                    imageURL: DiaryImageFiles.url(for: imageFile),
                    videoURL: DiaryImageFiles.url(for: videoFile)
                )
            } else if let image = UIImage(contentsOfFile: DiaryImageFiles.url(for: imageFile).path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            }
        }
    }
}

struct LivePhotoView: UIViewRepresentable {
    let imageURL: URL
    let videoURL: URL

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        let placeholder = UIImage(contentsOfFile: imageURL.path)
        PHLivePhoto.request(
            withResourceFileURLs: [imageURL, videoURL],
            placeholderImage: placeholder,
            targetSize: CGSize(width: 1200, height: 1200),
            contentMode: .aspectFit
        ) { livePhoto, _ in
            DispatchQueue.main.async {
                view.livePhoto = livePhoto
                view.startPlayback(with: .full)
            }
        }
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {}
}

struct DiaryPhotoPicker: UIViewControllerRepresentable {
    let onPick: ([(imageFile: String, videoFile: String?)]) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .any(of: [.images, .livePhotos])
        configuration.selectionLimit = 0
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, dismiss: dismiss)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: ([(imageFile: String, videoFile: String?)]) -> Void
        let dismiss: DismissAction

        init(onPick: @escaping ([(imageFile: String, videoFile: String?)]) -> Void, dismiss: DismissAction) {
            self.onPick = onPick
            self.dismiss = dismiss
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            dismiss()
            guard !results.isEmpty else {
                onPick([])
                return
            }
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { _ in
                var picked: [(imageFile: String, videoFile: String?)] = []
                let group = DispatchGroup()
                for result in results {
                    guard let assetID = result.assetIdentifier,
                          let asset = PHAsset.fetchAssets(
                            withLocalIdentifiers: [assetID], options: nil
                          ).firstObject else { continue }
                    group.enter()
                    Self.save(asset: asset) { item in
                        if let item { picked.append(item) }
                        group.leave()
                    }
                }
                group.notify(queue: .main) {
                    self.onPick(picked)
                }
            }
        }

        private static func save(
            asset: PHAsset,
            completion: @escaping ((imageFile: String, videoFile: String?)?) -> Void
        ) {
            let resources = PHAssetResource.assetResources(for: asset)
            guard let photo = resources.first(where: { $0.type == .photo }) else {
                completion(nil)
                return
            }
            let base = UUID().uuidString
            let imageFile = "\(base).jpg"
            let imageURL = DiaryImageFiles.url(for: imageFile)
            PHAssetResourceManager.default().writeData(
                for: photo, toFile: imageURL, options: nil
            ) { error in
                guard error == nil else {
                    completion(nil)
                    return
                }
                if let video = resources.first(where: { $0.type == .pairedVideo }) {
                    let videoFile = "\(base).mov"
                    let videoURL = DiaryImageFiles.url(for: videoFile)
                    PHAssetResourceManager.default().writeData(
                        for: video, toFile: videoURL, options: nil
                    ) { videoError in
                        completion((imageFile, videoError == nil ? videoFile : nil))
                    }
                } else {
                    completion((imageFile, nil))
                }
            }
        }
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}


// MARK: - 記帳

struct ExpenseItem: Identifiable, Codable {
    var id = UUID()
    var amount: Double
    var isIncome: Bool
    var category: String
    var note: String
    var date = Date()
}

final class ExpenseStore: ObservableObject {
    @Published var items: [ExpenseItem] = [] { didSet { save() } }
    private let key = "noah.expenses.v1"
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ExpenseItem].self, from: data) {
            isLoading = true
            items = decoded
            isLoading = false
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct ExpenseView: View {
    @StateObject private var store = ExpenseStore()
    @State private var showingEditor = false
    @State private var editingItem: ExpenseItem?

    private var sorted: [ExpenseItem] { store.items.sorted { $0.date > $1.date } }

    private var monthItems: [ExpenseItem] {
        let calendar = Calendar.current
        return store.items.filter {
            calendar.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }
    }
    private var monthIncome: Double { monthItems.filter(\.isIncome).reduce(0) { $0 + $1.amount } }
    private var monthExpense: Double { monthItems.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount } }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                summaryCard(title: "本月收入", amount: monthIncome)
                summaryCard(title: "本月支出", amount: monthExpense)
                summaryCard(title: "本月結餘", amount: monthIncome - monthExpense)
            }
            .padding(.horizontal)
            .padding(.top, 12)

            if sorted.isEmpty {
                Text("還沒有紀錄，點右上角 + 新增一筆")
                    .foregroundStyle(Theme.pink)
                    .padding()
                Spacer()
            } else {
                List {
                    ForEach(sorted) { item in
                        Button {
                            editingItem = item
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.category + (item.note.isEmpty ? "" : " · \(item.note)"))
                                        .font(.subheadline.bold())
                                        .foregroundStyle(Theme.pink)
                                    Text(item.date, format: .dateTime.year().month().day().hour().minute().second())
                                        .font(.footnote)
                                        .foregroundStyle(Theme.pink)
                                }
                                Spacer()
                                Text("\(item.isIncome ? "+" : "-")\(formatAmount(item.amount))")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                            }
                        }
                        .listRowBackground(Theme.cream)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { sorted[$0].id }
                        store.items.removeAll { ids.contains($0.id) }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .creamPage(title: "天天記帳")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingEditor = true
                } label: {
                    Image(systemName: "plus").foregroundStyle(Theme.pink)
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            ExpenseEditorView(item: nil) { store.items.append($0) }
        }
        .sheet(item: $editingItem) { item in
            ExpenseEditorView(item: item) { updated in
                if let index = store.items.firstIndex(where: { $0.id == updated.id }) {
                    store.items[index] = updated
                }
            }
        }
    }

    private func summaryCard(title: String, amount: Double) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(Theme.pink)
            Text(formatAmount(amount))
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .pinkBorderBox()
    }

    private func formatAmount(_ amount: Double) -> String {
        amount == amount.rounded()
            ? String(Int(amount))
            : String(format: "%.2f", amount)
    }
}

struct ExpenseEditorView: View {
    let item: ExpenseItem?
    let onSave: (ExpenseItem) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var amountText: String
    @State private var isIncome: Bool
    @State private var category: String
    @State private var note: String
    @State private var date: Date

    private let categories = ["餐飲", "交通", "購物", "娛樂", "醫療", "居住", "薪水", "其他"]

    init(item: ExpenseItem?, onSave: @escaping (ExpenseItem) -> Void) {
        self.item = item
        self.onSave = onSave
        _amountText = State(initialValue: item.map {
            $0.amount == $0.amount.rounded() ? String(Int($0.amount)) : String($0.amount)
        } ?? "")
        _isIncome = State(initialValue: item?.isIncome ?? false)
        _category = State(initialValue: item?.category ?? "餐飲")
        _note = State(initialValue: item?.note ?? "")
        _date = State(initialValue: item?.date ?? Date())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle(title: item == nil ? "新增一筆" : "編輯一筆")
                    .font(.headline)

                HStack(spacing: 12) {
                    typeButton(title: "支出", selected: !isIncome) { isIncome = false }
                    typeButton(title: "收入", selected: isIncome) { isIncome = true }
                }

                TextField("", text: $amountText, prompt: Text("金額").foregroundStyle(Theme.pink))
                    .keyboardType(.decimalPad)
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                    ForEach(categories, id: \.self) { name in
                        Button {
                            category = name
                        } label: {
                            Text(name)
                                .font(.footnote.bold())
                                .foregroundStyle(category == name ? Theme.cream : Theme.pink)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(category == name ? Theme.pink : Theme.cream)
                                .clipShape(Capsule())
                                .overlay { Capsule().stroke(Theme.pink, lineWidth: 1.5) }
                        }
                    }
                }

                TextField("", text: $note, prompt: Text("備註").foregroundStyle(Theme.pink))
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                BilingualDateTimePicker(title: "日期", date: $date)

                Button {
                    guard let amount = Double(amountText), amount > 0 else { return }
                    var saved = item ?? ExpenseItem(
                        amount: amount, isIncome: isIncome, category: category, note: note
                    )
                    saved.amount = amount
                    saved.isIncome = isIncome
                    saved.category = category
                    saved.note = note
                    saved.date = date
                    onSave(saved)
                    dismiss()
                } label: {
                    PinkButtonLabel(title: "儲存", systemImage: "checkmark")
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
    }

    private func typeButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(selected ? Theme.cream : Theme.pink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(selected ? Theme.pink : Theme.cream)
                .clipShape(Capsule())
                .overlay { Capsule().stroke(Theme.pink, lineWidth: 1.5) }
        }
    }
}

// MARK: - 購物清單

struct ShoppingItem: Identifiable, Codable {
    var id = UUID()
    var name: String
    var quantity: String
    var category: String = "消耗品"
    var repeatFrequency: String = "不重複"
    var nextDueDate: Date?
    var isBought = false
    var createdAt = Date()

    init(name: String, quantity: String, category: String = "消耗品", repeatFrequency: String = "不重複") {
        self.name = name
        self.quantity = quantity
        self.category = category
        self.repeatFrequency = repeatFrequency
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        quantity = try container.decodeIfPresent(String.self, forKey: .quantity) ?? ""
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "消耗品"
        repeatFrequency = try container.decodeIfPresent(String.self, forKey: .repeatFrequency) ?? "不重複"
        nextDueDate = try container.decodeIfPresent(Date.self, forKey: .nextDueDate)
        isBought = try container.decodeIfPresent(Bool.self, forKey: .isBought) ?? false
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

final class ShoppingStore: ObservableObject {
    @Published var items: [ShoppingItem] = [] { didSet { save() } }
    private let key = "noah.shopping.v1"
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ShoppingItem].self, from: data) {
            isLoading = true
            items = decoded
            isLoading = false
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct ShoppingListView: View {
    @StateObject private var store = ShoppingStore()
    @State private var newName = ""
    @State private var newQuantity = ""
    @State private var selectedCategory = "消耗品"
    @State private var selectedRepeat = "不重複"

    private let categories = ["消耗品", "耐用品", "貴重品", "租賃品"]
    private let repeatOptions = ["不重複", "天", "週", "雙週", "月", "季", "年"]

    private var sorted: [ShoppingItem] {
        store.items.filter { $0.category == selectedCategory }.sorted {
            if $0.isBought != $1.isBought { return !$0.isBought }
            return $0.createdAt < $1.createdAt
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(category)
                            .font(.footnote.bold())
                            .foregroundStyle(selectedCategory == category ? Theme.cream : Theme.pink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(selectedCategory == category ? Theme.pink : Theme.cream)
                            .clipShape(Capsule())
                            .overlay { Capsule().stroke(Theme.pink, lineWidth: 1.5) }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 12)

            HStack(spacing: 10) {
                TextField("", text: $newName, prompt: Text("要買什麼").foregroundStyle(Theme.pink))
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()
                TextField("", text: $newQuantity, prompt: Text("數量").foregroundStyle(Theme.pink))
                    .foregroundStyle(Theme.pink)
                    .frame(width: 84)
                    .padding()
                    .pinkBorderBox()
                Button {
                    addItem()
                } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.cream)
                        .padding(16)
                        .background(Theme.pink)
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text("重複")
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                    ForEach(repeatOptions, id: \.self) { option in
                        Button {
                            selectedRepeat = option
                        } label: {
                            Text(option == "不重複" ? option : "每\(option)")
                                .font(.footnote.bold())
                                .foregroundStyle(selectedRepeat == option ? Theme.cream : Theme.pink)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(selectedRepeat == option ? Theme.pink : Theme.cream)
                                .clipShape(Capsule())
                                .overlay { Capsule().stroke(Theme.pink, lineWidth: 1.5) }
                        }
                    }
                }
                .padding(.horizontal)
            }

            if sorted.isEmpty {
                Text("這個分類是空的，在上面輸入要買的東西")
                    .foregroundStyle(Theme.pink)
                    .padding()
                Spacer()
            } else {
                List {
                    ForEach(sorted) { item in
                        HStack(spacing: 12) {
                            Button {
                                toggle(item)
                            } label: {
                                Image(systemName: item.isBought ? "checkmark.circle.fill" : "circle")
                                    .font(.headline)
                                    .foregroundStyle(Theme.pink)
                            }
                            .buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                                    .strikethrough(item.isBought, color: Theme.pink)
                                if item.repeatFrequency != "不重複" {
                                    Text(repeatText(item))
                                        .font(.caption2)
                                        .foregroundStyle(Theme.pink)
                                }
                            }
                            Spacer()
                            if !item.quantity.isEmpty {
                                Text(item.quantity)
                                    .foregroundStyle(Theme.pink)
                            }
                        }
                        .listRowBackground(Theme.cream)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { sorted[$0].id }
                        store.items.removeAll { ids.contains($0.id) }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)

                if sorted.contains(where: \.isBought) {
                    Button {
                        store.items.removeAll { $0.isBought && $0.category == selectedCategory }
                    } label: {
                        Text("清除已買的")
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .pinkBorderBox()
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 12)
                }
            }
        }
        .creamPage(title: "購物清單")
        .onAppear {
            refreshDueItems()
        }
    }

    private func addItem() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.items.append(ShoppingItem(
            name: name,
            quantity: newQuantity.trimmingCharacters(in: .whitespaces),
            category: selectedCategory,
            repeatFrequency: selectedRepeat
        ))
        newName = ""
        newQuantity = ""
    }

    private func toggle(_ item: ShoppingItem) {
        if let index = store.items.firstIndex(where: { $0.id == item.id }) {
            store.items[index].isBought.toggle()
            if store.items[index].isBought {
                store.items[index].nextDueDate = nextDate(
                    from: Date(), frequency: store.items[index].repeatFrequency
                )
            } else {
                store.items[index].nextDueDate = nil
            }
        }
    }

    private func nextDate(from date: Date, frequency: String) -> Date? {
        let calendar = Calendar.current
        switch frequency {
        case "天": return calendar.date(byAdding: .day, value: 1, to: date)
        case "週": return calendar.date(byAdding: .day, value: 7, to: date)
        case "雙週": return calendar.date(byAdding: .day, value: 14, to: date)
        case "月": return calendar.date(byAdding: .month, value: 1, to: date)
        case "季": return calendar.date(byAdding: .month, value: 3, to: date)
        case "年": return calendar.date(byAdding: .year, value: 1, to: date)
        default: return nil
        }
    }

    private func repeatText(_ item: ShoppingItem) -> String {
        if let nextDueDate = item.nextDueDate {
            let formatter = DateFormatter()
            formatter.dateFormat = "M/d"
            return "每\(item.repeatFrequency) · 下次 \(formatter.string(from: nextDueDate))"
        }
        return "每\(item.repeatFrequency)"
    }

    private func refreshDueItems() {
        let today = Calendar.current.startOfDay(for: Date())
        for index in store.items.indices {
            if store.items[index].isBought,
               let due = store.items[index].nextDueDate,
               Calendar.current.startOfDay(for: due) <= today {
                store.items[index].isBought = false
                store.items[index].nextDueDate = nil
            }
        }
    }
}

// MARK: - 家用庫存紀錄

struct InventoryItem: Identifiable, Codable {
    var id = UUID()
    var name: String
    var quantity: Int
    var unit: String
    var lowThreshold: Int
    var expiryDate: Date?
}

final class InventoryStore: ObservableObject {
    @Published var items: [InventoryItem] = [] { didSet { save() } }
    private let key = "noah.inventory.v1"
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([InventoryItem].self, from: data) {
            isLoading = true
            items = decoded
            isLoading = false
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct InventoryView: View {
    @StateObject private var store = InventoryStore()
    @State private var showingEditor = false
    @State private var editingItem: InventoryItem?

    var body: some View {
        Group {
            if store.items.isEmpty {
                VStack(spacing: 16) {
                    Text("還沒有庫存紀錄，點右上角 + 新增")
                        .foregroundStyle(Theme.pink)
                    Spacer()
                }
                .padding(.top, 24)
            } else {
                List {
                    ForEach(store.items) { item in
                        HStack(spacing: 12) {
                            Button {
                                editingItem = item
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        Text(item.name)
                                            .font(.subheadline.bold())
                                            .foregroundStyle(Theme.pink)
                                        if item.quantity <= item.lowThreshold {
                                            Text("快沒了")
                                                .font(.caption2.bold())
                                                .foregroundStyle(Theme.cream)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(Theme.pink)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    if let expiry = item.expiryDate {
                                        Text("到期 \(expiry, format: .dateTime.year().month().day())")
                                            .font(.footnote)
                                            .foregroundStyle(Theme.pink)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)

                            Button {
                                changeQuantity(item, by: -1)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .font(.headline)
                                    .foregroundStyle(Theme.pink)
                            }
                            .buttonStyle(.plain)

                            Text("\(item.quantity)\(item.unit)")
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.pink)
                                .frame(minWidth: 52)

                            Button {
                                changeQuantity(item, by: 1)
                            } label: {
                                Image(systemName: "plus.circle")
                                    .font(.headline)
                                    .foregroundStyle(Theme.pink)
                            }
                            .buttonStyle(.plain)
                        }
                        .listRowBackground(Theme.cream)
                    }
                    .onDelete { offsets in
                        store.items.remove(atOffsets: offsets)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .creamPage(title: "庫存盤點")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingEditor = true
                } label: {
                    Image(systemName: "plus").foregroundStyle(Theme.pink)
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            InventoryEditorView(item: nil) { store.items.append($0) }
        }
        .sheet(item: $editingItem) { item in
            InventoryEditorView(item: item) { updated in
                if let index = store.items.firstIndex(where: { $0.id == updated.id }) {
                    store.items[index] = updated
                }
            }
        }
    }

    private func changeQuantity(_ item: InventoryItem, by delta: Int) {
        if let index = store.items.firstIndex(where: { $0.id == item.id }) {
            store.items[index].quantity = max(0, store.items[index].quantity + delta)
        }
    }
}

struct InventoryEditorView: View {
    let item: InventoryItem?
    let onSave: (InventoryItem) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var quantityText: String
    @State private var unit: String
    @State private var thresholdText: String
    @State private var hasExpiry: Bool
    @State private var expiryDate: Date

    init(item: InventoryItem?, onSave: @escaping (InventoryItem) -> Void) {
        self.item = item
        self.onSave = onSave
        _name = State(initialValue: item?.name ?? "")
        _quantityText = State(initialValue: item.map { String($0.quantity) } ?? "1")
        _unit = State(initialValue: item?.unit ?? "個")
        _thresholdText = State(initialValue: item.map { String($0.lowThreshold) } ?? "1")
        _hasExpiry = State(initialValue: item?.expiryDate != nil)
        _expiryDate = State(initialValue: item?.expiryDate ?? Date())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle(title: item == nil ? "新增庫存" : "編輯庫存")
                    .font(.headline)

                TextField("", text: $name, prompt: Text("名稱，例如：衛生紙").foregroundStyle(Theme.pink))
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                HStack(spacing: 12) {
                    TextField("", text: $quantityText, prompt: Text("數量").foregroundStyle(Theme.pink))
                        .keyboardType(.numberPad)
                        .foregroundStyle(Theme.pink)
                        .padding()
                        .pinkBorderBox()
                    TextField("", text: $unit, prompt: Text("單位").foregroundStyle(Theme.pink))
                        .foregroundStyle(Theme.pink)
                        .frame(width: 90)
                        .padding()
                        .pinkBorderBox()
                }

                HStack(spacing: 12) {
                    Text("低於多少提醒快沒了")
                        .foregroundStyle(Theme.pink)
                    Spacer()
                    TextField("", text: $thresholdText, prompt: Text("1").foregroundStyle(Theme.pink))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.pink)
                        .frame(width: 70)
                        .padding()
                        .pinkBorderBox()
                }

                Toggle("有到期日", isOn: $hasExpiry)
                    .foregroundStyle(Theme.pink)
                    .tint(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                if hasExpiry {
                    BilingualDateTimePicker(title: "到期日", date: $expiryDate, showsTime: false)
                }

                Button {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty else { return }
                    var saved = item ?? InventoryItem(
                        name: trimmed, quantity: 0, unit: unit, lowThreshold: 1
                    )
                    saved.name = trimmed
                    saved.quantity = Int(quantityText) ?? 0
                    saved.unit = unit
                    saved.lowThreshold = Int(thresholdText) ?? 1
                    saved.expiryDate = hasExpiry ? expiryDate : nil
                    onSave(saved)
                    dismiss()
                } label: {
                    PinkButtonLabel(title: "儲存", systemImage: "checkmark")
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
    }
}

// MARK: - 經期記錄推算

struct PeriodRecord: Identifiable, Codable {
    var id = UUID()
    var startDate: Date
    var endDate: Date?
}

final class PeriodStore: ObservableObject {
    @Published var records: [PeriodRecord] = [] { didSet { save() } }
    private let key = "noah.period.v1"
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([PeriodRecord].self, from: data) {
            isLoading = true
            records = decoded
            isLoading = false
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct PeriodView: View {
    @StateObject private var store = PeriodStore()
    @State private var showingEditor = false
    @State private var editingRecord: PeriodRecord?

    private var sorted: [PeriodRecord] {
        store.records.sorted { $0.startDate > $1.startDate }
    }

    private var cycleGaps: [Int] {
        let starts = sorted.map { Calendar.current.startOfDay(for: $0.startDate) }
        guard starts.count >= 2 else { return [] }
        var gaps: [Int] = []
        for index in 0..<(starts.count - 1) {
            let gap = Calendar.current.dateComponents(
                [.day], from: starts[index + 1], to: starts[index]
            ).day ?? 28
            if gap >= 15 && gap <= 60 { gaps.append(gap) }
        }
        return gaps
    }

    // 平均週期：全部樣本加總除以樣本數
    private var averageCycle: Double {
        guard !cycleGaps.isEmpty else { return 28 }
        return Double(cycleGaps.reduce(0, +)) / Double(cycleGaps.count)
    }

    private var averageLength: Int {
        let lengths = sorted.compactMap { record -> Int? in
            guard let end = record.endDate else { return nil }
            let days = Calendar.current.dateComponents(
                [.day],
                from: Calendar.current.startOfDay(for: record.startDate),
                to: Calendar.current.startOfDay(for: end)
            ).day ?? 0
            return days >= 1 && days <= 14 ? days + 1 : nil
        }
        guard !lengths.isEmpty else { return 5 }
        return Int((Double(lengths.reduce(0, +)) / Double(lengths.count)).rounded())
    }

    private var nextPredicted: Date? {
        guard let last = sorted.first else { return nil }
        return Calendar.current.date(
            byAdding: .day, value: Int(averageCycle.rounded()),
            to: Calendar.current.startOfDay(for: last.startDate)
        )
    }

    var body: some View {
        VStack(spacing: 14) {
            predictionCard
                .padding(.horizontal)
                .padding(.top, 12)

            if sorted.isEmpty {
                Text("還沒有紀錄，點右上角 + 記錄這次開始日")
                    .foregroundStyle(Theme.pink)
                    .padding()
                Spacer()
            } else {
                List {
                    ForEach(sorted) { record in
                        Button {
                            editingRecord = record
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("開始 \(record.startDate, format: .dateTime.year().month().day())")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                                if let end = record.endDate {
                                    Text("結束 \(end, format: .dateTime.year().month().day())")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.pink)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .listRowBackground(Theme.cream)
                    }
                    .onDelete { offsets in
                        let targets = offsets.map { sorted[$0] }
                        let ids = targets.map(\.id)
                        store.records.removeAll { ids.contains($0.id) }
                        Task {
                            for target in targets {
                                await PeriodHealthSync.deleteFromHealth(record: target)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .creamPage(title: "姨媽來了")
        .task {
            await PeriodHealthSync.requestAndSync(store: store)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingEditor = true
                } label: {
                    Image(systemName: "plus").foregroundStyle(Theme.pink)
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            PeriodEditorView(record: nil) { record in
                store.records.append(record)
                Task { await PeriodHealthSync.requestAndSync(store: store) }
            }
        }
        .sheet(item: $editingRecord) { record in
            PeriodEditorView(record: record) { updated in
                if let index = store.records.firstIndex(where: { $0.id == updated.id }) {
                    store.records[index] = updated
                }
                Task { await PeriodHealthSync.requestAndSync(store: store) }
            }
        }
    }

    private var predictionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let next = nextPredicted {
                let calendar = Calendar.current
                let ovulation = calendar.date(byAdding: .day, value: -14, to: next) ?? next
                let fertileStart = calendar.date(byAdding: .day, value: -5, to: ovulation) ?? ovulation
                let fertileEnd = calendar.date(byAdding: .day, value: 1, to: ovulation) ?? ovulation
                let daysLeft = calendar.dateComponents(
                    [.day], from: calendar.startOfDay(for: Date()), to: next
                ).day ?? 0

                Text("下次預估 \(next, format: .dateTime.year().month().day())（\(daysLeft >= 0 ? "還有 \(daysLeft) 天" : "已過 \(abs(daysLeft)) 天")）")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                Text("平均週期 \(String(format: "%.1f", averageCycle)) 天（共 \(cycleGaps.count) 個樣本）· 平均經期 \(averageLength) 天")
                    .foregroundStyle(Theme.pink)
                Text("排卵日推估 \(ovulation, format: .dateTime.month().day()) · 易孕期 \(fertileStart, format: .dateTime.month().day()) ~ \(fertileEnd, format: .dateTime.month().day())")
                    .foregroundStyle(Theme.pink)
                Text("推算僅供參考，不能當作避孕或醫療依據")
                    .font(.caption2)
                    .foregroundStyle(Theme.pink)
            } else {
                Text("記錄第一次開始日後，這裡會推算下次日期")
                    .foregroundStyle(Theme.pink)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .pinkBorderBox()
    }
}


// MARK: - 姨媽來了與 Apple 健康經期雙向同步

enum PeriodHealthSync {
    private static let healthStore = HKHealthStore()

    static var menstrualType: HKCategoryType? {
        HKObjectType.categoryType(forIdentifier: .menstrualFlow)
    }

    static func requestAndSync(store: PeriodStore) async {
        guard HKHealthStore.isHealthDataAvailable(), let type = menstrualType else { return }
        do {
            try await healthStore.requestAuthorization(toShare: [type], read: [type])
        } catch {
            return
        }
        let healthDays = await readHealthDays(type: type)
        await MainActor.run {
            mergeHealthDays(healthDays, into: store)
        }
        await writeLocalDays(store: store, type: type, existingHealthDays: healthDays)
    }

    private static func readHealthDays(type: HKCategoryType) async -> Set<Date> {
        let predicate = HKQuery.predicateForSamples(
            withStart: Date().addingTimeInterval(-5 * 365 * 24 * 60 * 60),
            end: Date().addingTimeInterval(24 * 60 * 60)
        )
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type, predicate: predicate,
                limit: HKObjectQueryNoLimit, sortDescriptors: nil
            ) { _, samples, _ in
                let days = Set((samples ?? []).map {
                    Calendar.current.startOfDay(for: $0.startDate)
                })
                continuation.resume(returning: days)
            }
            healthStore.execute(query)
        }
    }

    @MainActor
    private static func mergeHealthDays(_ healthDays: Set<Date>, into store: PeriodStore) {
        guard !healthDays.isEmpty else { return }
        let calendar = Calendar.current
        // 把連續的日期合成一段紀錄
        let sortedDays = healthDays.sorted()
        var groups: [(start: Date, end: Date)] = []
        for day in sortedDays {
            if var last = groups.last,
               let next = calendar.date(byAdding: .day, value: 1, to: last.end),
               calendar.isDate(next, inSameDayAs: day) {
                last.end = day
                groups[groups.count - 1] = last
            } else {
                groups.append((day, day))
            }
        }
        for group in groups {
            let exists = store.records.contains {
                calendar.isDate($0.startDate, inSameDayAs: group.start)
            }
            if !exists {
                store.records.append(PeriodRecord(
                    startDate: group.start,
                    endDate: calendar.isDate(group.start, inSameDayAs: group.end) ? nil : group.end
                ))
            }
        }
    }

    private static func writeLocalDays(
        store: PeriodStore, type: HKCategoryType, existingHealthDays: Set<Date>
    ) async {
        let calendar = Calendar.current
        var samples: [HKCategorySample] = []
        let records = await MainActor.run { store.records }
        for record in records {
            let start = calendar.startOfDay(for: record.startDate)
            let end = calendar.startOfDay(for: record.endDate ?? record.startDate)
            var day = start
            while day <= end {
                if !existingHealthDays.contains(day) {
                    samples.append(HKCategorySample(
                        type: type,
                        value: HKCategoryValueMenstrualFlow.unspecified.rawValue,
                        start: day,
                        end: calendar.date(byAdding: .day, value: 1, to: day) ?? day
                    ))
                }
                day = calendar.date(byAdding: .day, value: 1, to: day) ?? end.addingTimeInterval(86400)
            }
        }
        guard !samples.isEmpty else { return }
        try? await healthStore.save(samples)
    }

    static func deleteFromHealth(record: PeriodRecord) async {
        guard HKHealthStore.isHealthDataAvailable(), let type = menstrualType else { return }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: record.startDate)
        let end = calendar.date(
            byAdding: .day, value: 1,
            to: calendar.startOfDay(for: record.endDate ?? record.startDate)
        ) ?? start
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        try? await healthStore.deleteObjects(of: type, predicate: predicate)
    }
}

struct PeriodEditorView: View {
    let record: PeriodRecord?
    let onSave: (PeriodRecord) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var startDate: Date
    @State private var hasEnd: Bool
    @State private var endDate: Date

    init(record: PeriodRecord?, onSave: @escaping (PeriodRecord) -> Void) {
        self.record = record
        self.onSave = onSave
        _startDate = State(initialValue: record?.startDate ?? Date())
        _hasEnd = State(initialValue: record?.endDate != nil)
        _endDate = State(initialValue: record?.endDate ?? Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageTitle(title: record == nil ? "新增紀錄" : "編輯紀錄")
                .font(.headline)

            BilingualDateTimePicker(title: "開始日", date: $startDate, showsTime: false)

            Toggle("已結束", isOn: $hasEnd)
                .foregroundStyle(Theme.pink)
                .tint(Theme.pink)
                .padding()
                .pinkBorderBox()

            if hasEnd {
                BilingualDateTimePicker(title: "結束日", date: $endDate, showsTime: false)
            }

            Button {
                var saved = record ?? PeriodRecord(startDate: startDate)
                saved.startDate = startDate
                saved.endDate = hasEnd ? endDate : nil
                onSave(saved)
                dismiss()
            } label: {
                PinkButtonLabel(title: "儲存", systemImage: "checkmark")
            }

            Spacer()
        }
        .padding()
        .background(Theme.cream.ignoresSafeArea())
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
                        .font(.caption)
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .creamPage(title: "載具條碼")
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
                .font(.subheadline.bold())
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
