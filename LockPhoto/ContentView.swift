import CryptoKit
import EventKit
import LocalAuthentication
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
            let start = Date().addingTimeInterval(-24 * 60 * 60)
            let end = Date().addingTimeInterval(60 * 24 * 60 * 60)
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
            ? Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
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

enum NotesTab: String, CaseIterable {
    case mine = "我的記事"
    case reminders = "Apple提醒"
    case events = "Apple行事曆"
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
        .creamPage(title: "記事本")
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
                        .font(.subheadline.bold())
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
                                    .font(.title3)
                                    .foregroundStyle(Theme.pink)
                            }
                            .buttonStyle(.plain)

                            Button {
                                editingReminderID = reminder.calendarItemIdentifier
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(reminder.title ?? "未命名提醒")
                                        .font(.headline)
                                        .foregroundStyle(Theme.pink)
                                        .strikethrough(reminder.isCompleted, color: Theme.pink)
                                    if let due = reminder.dueDateComponents?.date {
                                        Text(due, format: .dateTime.year().month().day().hour().minute())
                                            .font(.subheadline)
                                            .foregroundStyle(Theme.pink)
                                    }
                                    if let notes = reminder.notes, !notes.isEmpty {
                                        Text(notes)
                                            .font(.subheadline)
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
                permissionView(text: "還沒有允許讀取 Apple 行事曆。按下面的按鈕允許後，這裡就會自動顯示你接下來的行程，在這裡新增、修改、刪除也會同步回 Apple 行事曆。")
            } else if eventKit.events.isEmpty {
                emptyView(text: "接下來 60 天 Apple 行事曆沒有行程。點右上角 + 新增一則，會同步到 Apple 行事曆。")
            } else {
                List {
                    ForEach(eventKit.events, id: \.calendarItemIdentifier) { event in
                        Button {
                            editingEventID = event.calendarItemIdentifier
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(event.startDate, format: .dateTime.year().month().day().weekday().hour().minute())
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.pink)
                                Text(event.title ?? "未命名行程")
                                    .font(.headline)
                                    .foregroundStyle(Theme.pink)
                                if let notes = event.notes, !notes.isEmpty {
                                    Text(notes)
                                        .font(.subheadline)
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
                        let targets = offsets.map { eventKit.events[$0] }
                        Task {
                            for event in targets {
                                await eventKit.deleteEvent(event)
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
                    .font(.headline)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("標題", text: $note.title)
                .font(.title3.bold())
                .foregroundStyle(Theme.pink)
                .padding()
                .pinkBorderBox()

            TextEditor(text: $note.body)
                .foregroundStyle(Theme.pink)
                .scrollContentBackground(.hidden)
                .padding(8)
                .pinkBorderBox()
        }
        .padding()
        .creamPage(title: "記事本")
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
                .font(.title3)

            TextField("提醒標題", text: $title)
                .font(.title3.bold())
                .foregroundStyle(Theme.pink)
                .padding()
                .pinkBorderBox()

            Toggle("設定時間", isOn: $hasDue)
                .foregroundStyle(Theme.pink)
                .tint(Theme.pink)
                .padding()
                .pinkBorderBox()

            if hasDue {
                DatePicker("時間", selection: $dueDate)
                    .foregroundStyle(Theme.pink)
                    .tint(Theme.pink)
                    .padding()
                    .pinkBorderBox()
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
                        .font(.headline)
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
                    .font(.title3)

                TextField("行程標題", text: $title)
                    .font(.title3.bold())
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                Toggle("整天", isOn: $isAllDay)
                    .foregroundStyle(Theme.pink)
                    .tint(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                DatePicker("開始", selection: $start, displayedComponents: isAllDay ? [.date] : [.date, .hourAndMinute])
                    .foregroundStyle(Theme.pink)
                    .tint(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                DatePicker("結束", selection: $end, displayedComponents: isAllDay ? [.date] : [.date, .hourAndMinute])
                    .foregroundStyle(Theme.pink)
                    .tint(Theme.pink)
                    .padding()
                    .pinkBorderBox()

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
                            .font(.headline)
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

enum DiaryPIN {
    private static let hashKey = "noah.diary.pin.hash"
    private static let saltKey = "noah.diary.pin.salt"

    static var hasPIN: Bool {
        UserDefaults.standard.string(forKey: hashKey) != nil
    }

    static func set(_ pin: String) {
        let salt = UUID().uuidString
        UserDefaults.standard.set(salt, forKey: saltKey)
        UserDefaults.standard.set(digest(pin + salt), forKey: hashKey)
    }

    static func verify(_ pin: String) -> Bool {
        guard let salt = UserDefaults.standard.string(forKey: saltKey),
              let stored = UserDefaults.standard.string(forKey: hashKey) else {
            return false
        }
        return digest(pin + salt) == stored
    }

    private static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct DiaryLockView: View {
    let onUnlock: () -> Void
    @State private var pin = ""
    @State private var confirmPIN = ""
    @State private var message = ""
    @State private var isAuthenticating = false
    @State private var triedFaceID = false

    private var isSetup: Bool { !DiaryPIN.hasPIN }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill")
                .font(.system(size: 44))
                .foregroundStyle(Theme.pink)

            Text(isSetup ? "第一次使用，先設定日記密碼" : "輸入日記密碼")
                .font(.headline)
                .foregroundStyle(Theme.pink)

            Text(isSetup ? "這個密碼跟手機解鎖密碼不一樣，自己另外設一組，至少 4 個數字。之後也可以用 Face ID 解鎖。" : "這個密碼跟手機解鎖密碼不一樣。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)

            SecureField("日記密碼", text: $pin)
                .keyboardType(.numberPad)
                .font(.title3)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
                .padding()
                .pinkBorderBox()

            if isSetup {
                SecureField("再輸入一次", text: $confirmPIN)
                    .keyboardType(.numberPad)
                    .font(.title3)
                    .foregroundStyle(Theme.pink)
                    .multilineTextAlignment(.center)
                    .padding()
                    .pinkBorderBox()
            }

            if !message.isEmpty {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.pink)
            }

            Button {
                submit()
            } label: {
                PinkButtonLabel(title: isSetup ? "設定密碼並進入日記" : "解鎖", systemImage: "lock.open")
            }

            if !isSetup {
                Button {
                    authenticateWithFaceID()
                } label: {
                    Label("用 Face ID 解鎖", systemImage: "faceid")
                        .font(.headline)
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .pinkBorderBox()
                }
            }

            Spacer()
        }
        .padding()
        .padding(.top, 40)
        .onAppear {
            if !isSetup && !triedFaceID {
                triedFaceID = true
                authenticateWithFaceID()
            }
        }
    }

    private func submit() {
        if isSetup {
            guard pin.count >= 4 else {
                message = "密碼至少要 4 個數字"
                return
            }
            guard pin == confirmPIN else {
                message = "兩次輸入不一樣，再試一次"
                return
            }
            DiaryPIN.set(pin)
            onUnlock()
        } else if DiaryPIN.verify(pin) {
            onUnlock()
        } else {
            message = "密碼不對，再試一次"
            pin = ""
        }
    }

    private func authenticateWithFaceID() {
        guard !isAuthenticating else { return }
        let context = LAContext()
        context.localizedFallbackTitle = "輸入日記密碼"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return
        }
        isAuthenticating = true
        DiaryLockState.shared.isAuthenticating = true
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "解鎖日記") { success, _ in
            DispatchQueue.main.async {
                isAuthenticating = false
                DiaryLockState.shared.isAuthenticating = false
                if success {
                    onUnlock()
                }
            }
        }
    }
}

final class DiaryLockState {
    static let shared = DiaryLockState()
    var isAuthenticating = false
}

struct ChangePINView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var confirmPIN = ""
    @State private var message = ""

    var body: some View {
        VStack(spacing: 20) {
            PageTitle(title: "更換日記密碼")
                .font(.title3)

            SecureField("新密碼，至少 4 個數字", text: $pin)
                .keyboardType(.numberPad)
                .font(.title3)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
                .padding()
                .pinkBorderBox()

            SecureField("再輸入一次", text: $confirmPIN)
                .keyboardType(.numberPad)
                .font(.title3)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
                .padding()
                .pinkBorderBox()

            if !message.isEmpty {
                Text(message)
                    .font(.subheadline)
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
                DiaryPIN.set(pin)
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
    @State private var unlocked = false
    @State private var selectedEntryID: UUID?
    @State private var showingChangePIN = false
    @Environment(\.scenePhase) private var scenePhase

    private var sortedEntries: [DiaryEntry] {
        store.entries.sorted { $0.date > $1.date }
    }

    var body: some View {
        Group {
            if !unlocked {
                DiaryLockView {
                    unlocked = true
                }
            } else if let selectedEntryID,
                      store.entries.contains(where: { $0.id == selectedEntryID }) {
                DiaryEditorView(entry: binding(for: selectedEntryID)) {
                    self.selectedEntryID = nil
                }
            } else {
                diaryList
            }
        }
        .creamPage(title: "日記")
        .navigationBarBackButtonHidden(unlocked && selectedEntryID != nil)
        .toolbar {
            if unlocked && selectedEntryID == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 16) {
                        Button {
                            showingChangePIN = true
                        } label: {
                            Image(systemName: "key")
                                .foregroundStyle(Theme.pink)
                        }
                        Button {
                            let entry = DiaryEntry(title: "", body: "")
                            store.entries.insert(entry, at: 0)
                            selectedEntryID = entry.id
                        } label: {
                            Image(systemName: "plus")
                                .foregroundStyle(Theme.pink)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingChangePIN) {
            ChangePINView()
        }
        .onDisappear {
            // 跳出日記（回目錄、去載具等）就上鎖
            unlocked = false
            selectedEntryID = nil
        }
        .onChange(of: scenePhase) { _, phase in
            // 上滑到背景、切換 App 就上鎖；Face ID 驗證中不算
            if phase != .active && !DiaryLockState.shared.isAuthenticating {
                unlocked = false
                selectedEntryID = nil
            }
        }
    }

    private var diaryList: some View {
        List {
            ForEach(sortedEntries) { entry in
                Button {
                    selectedEntryID = entry.id
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.date.formatted(
                            Date.FormatStyle(date: .long, time: .omitted)
                                .locale(Locale(identifier: "zh_TW"))
                        ))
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
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.cream)
            }
            .onDelete { offsets in
                let ids = offsets.map { sortedEntries[$0].id }
                store.entries.removeAll { ids.contains($0.id) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func binding(for id: UUID) -> Binding<DiaryEntry> {
        Binding(
            get: { store.entries.first(where: { $0.id == id }) ?? DiaryEntry(title: "", body: "") },
            set: { newValue in
                if let index = store.entries.firstIndex(where: { $0.id == id }) {
                    store.entries[index] = newValue
                }
            }
        )
    }
}

struct DiaryEditorView: View {
    @Binding var entry: DiaryEntry
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                onBack()
            } label: {
                Label("日記列表", systemImage: "chevron.left")
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
            }

            DatePicker("日期", selection: $entry.date, displayedComponents: .date)
                .foregroundStyle(Theme.pink)
                .tint(Theme.pink)
                .padding()
                .pinkBorderBox()

            TextField("標題", text: $entry.title)
                .font(.title3.bold())
                .foregroundStyle(Theme.pink)
                .padding()
                .pinkBorderBox()

            TextEditor(text: $entry.body)
                .foregroundStyle(Theme.pink)
                .scrollContentBackground(.hidden)
                .padding(8)
                .pinkBorderBox()
        }
        .padding()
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
        .creamPage(title: "載具")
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
