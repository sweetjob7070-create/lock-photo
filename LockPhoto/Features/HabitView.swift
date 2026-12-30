import SwiftUI
import UserNotifications

// MARK: - 習慣養成
//
// 資料只存在本機 UserDefaults (key: noah.habits.v1)，JSON 編碼。
// 語氣原則：不懲罰、不責備。沒打卡只是「今天還沒」，streak 在今天結束前
// 不會被判定中斷 (今天未打卡時，連續天數先算到昨天為止)。

// MARK: 日期字串工具

/// 打卡紀錄以 "yyyy-MM-dd" 字串保存，避免時區換算把日期推錯一天。
enum HabitDay {
    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func date(fromKey key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        return calendar.date(from: components)
    }
}

// MARK: 頻率

enum HabitFrequency: Codable, Equatable {
    /// 每天
    case daily
    /// 指定星期幾 (Calendar weekday：1 = 週日，2 = 週一，...，7 = 週六)
    case weekdays([Int])
    /// 每週 X 次 (哪幾天都可以)
    case timesPerWeek(Int)

    var label: String {
        switch self {
        case .daily:
            return "每天"
        case .weekdays(let days):
            let names = ["日", "一", "二", "三", "四", "五", "六"]
            // 顯示順序固定週一到週日
            let ordered = [2, 3, 4, 5, 6, 7, 1].filter { days.contains($0) }
            if ordered.count == 7 { return "每天" }
            return "每週" + ordered.map { names[$0 - 1] }.joined(separator: "、")
        case .timesPerWeek(let count):
            return "每週 \(count) 次"
        }
    }

    /// 這一天是不是「排定要做」的日子。
    /// 每週 X 次沒有固定日子，任何一天都算可以做。
    func isDue(on date: Date, calendar: Calendar = .current) -> Bool {
        switch self {
        case .daily, .timesPerWeek:
            return true
        case .weekdays(let days):
            return days.contains(calendar.component(.weekday, from: date))
        }
    }

    var isTimesPerWeek: Bool {
        if case .timesPerWeek = self { return true }
        return false
    }
}

// MARK: Habit model

struct Habit: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    /// SF Symbol 名稱
    var systemImage: String = "checkmark.circle"
    var frequency: HabitFrequency = .daily
    /// 提醒時間：從午夜起算的分鐘數 (例如 21:30 = 1290)，nil = 不提醒
    var reminderMinutes: Int? = nil
    var createdAt: Date = Date()
    /// 打卡紀錄，元素是 "yyyy-MM-dd"，保持排序且不重複
    var checkIns: [String] = []

    var reminderHour: Int? { reminderMinutes.map { $0 / 60 } }
    var reminderMinute: Int? { reminderMinutes.map { $0 % 60 } }

    var reminderLabel: String? {
        guard let hour = reminderHour, let minute = reminderMinute else { return nil }
        return String(format: "%02d:%02d", hour, minute)
    }

    func isChecked(on date: Date, calendar: Calendar = .current) -> Bool {
        checkIns.contains(HabitDay.key(for: date, calendar: calendar))
    }

    mutating func toggleCheckIn(on date: Date, calendar: Calendar = .current) {
        let key = HabitDay.key(for: date, calendar: calendar)
        if let index = checkIns.firstIndex(of: key) {
            checkIns.remove(at: index)
        } else {
            checkIns.append(key)
            checkIns.sort()
        }
    }

    // MARK: 連續紀錄 (streak)

    /// 連續單位：每天/指定星期幾算「天」，每週 X 次算「週」
    var streakUnit: String { frequency.isTimesPerWeek ? "週" : "天" }

    var streakValue: Int { streak(asOf: Date()) }

    /// 連續紀錄。溫和算法：今天還沒打卡不算中斷，先算到昨天 (或上週) 為止。
    func streak(asOf reference: Date, calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: reference)
        let createdDay = calendar.startOfDay(for: createdAt)
        let checked = Set(checkIns)

        switch frequency {
        case .timesPerWeek(let target):
            guard target > 0 else { return 0 }
            guard var weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start
            else { return 0 }
            // 本週還沒達標不算中斷，從上週開始往回數
            if checkedCount(from: weekStart, days: 7, checked: checked, calendar: calendar) < target {
                guard let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: weekStart)
                else { return 0 }
                weekStart = previous
            }
            var count = 0
            while count < 520 {
                guard let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart)
                else { break }
                if weekEnd <= createdDay { break }
                if checkedCount(from: weekStart, days: 7, checked: checked, calendar: calendar) >= target {
                    count += 1
                } else {
                    break
                }
                guard let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: weekStart)
                else { break }
                weekStart = previous
            }
            return count

        case .daily, .weekdays:
            var count = 0
            var day = today
            var guardCount = 0
            while day >= createdDay && guardCount < 3650 {
                guardCount += 1
                if frequency.isDue(on: day, calendar: calendar) {
                    if checked.contains(HabitDay.key(for: day, calendar: calendar)) {
                        count += 1
                    } else if day != today {
                        break
                    }
                    // 今天排定但還沒打卡：不中斷，繼續往昨天數
                }
                guard let previous = calendar.date(byAdding: .day, value: -1, to: day)
                else { break }
                day = previous
            }
            return count
        }
    }

    private func checkedCount(from start: Date, days: Int,
                              checked: Set<String>, calendar: Calendar) -> Int {
        var total = 0
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            if checked.contains(HabitDay.key(for: day, calendar: calendar)) { total += 1 }
        }
        return total
    }

    // MARK: 本週進度

    /// 本週已打卡次數 (未封頂)
    func checkInsThisWeek(reference: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: reference) else { return 0 }
        return checkedCount(from: interval.start, days: 7,
                            checked: Set(checkIns), calendar: calendar)
    }

    /// 本週進度 (done 已封頂在 target，畫進度條用)
    func weekProgress(reference: Date = Date(),
                      calendar: Calendar = .current) -> (done: Int, target: Int) {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: reference) else {
            return (0, 0)
        }
        let done = checkInsThisWeek(reference: reference, calendar: calendar)
        let target: Int
        switch frequency {
        case .timesPerWeek(let count):
            target = max(count, 1)
        case .daily, .weekdays:
            // 只算建立日之後、本週內排定的天數，月中新建的習慣不會一開始就落後
            let createdDay = calendar.startOfDay(for: createdAt)
            var scheduled = 0
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: interval.start)
                else { continue }
                if day >= createdDay && frequency.isDue(on: day, calendar: calendar) {
                    scheduled += 1
                }
            }
            target = max(scheduled, 1)
        }
        return (min(done, target), target)
    }

    /// 今天要不要出現在「今日習慣」列表
    func isDueToday(reference: Date = Date(), calendar: Calendar = .current) -> Bool {
        switch frequency {
        case .daily:
            return true
        case .weekdays:
            return frequency.isDue(on: reference, calendar: calendar)
        case .timesPerWeek(let target):
            // 本週已達標就不必再出現催人；今天已打卡的留著顯示完成狀態
            return isChecked(on: reference, calendar: calendar)
                || checkInsThisWeek(reference: reference, calendar: calendar) < target
        }
    }
}

/// 首頁小卡用的連續紀錄摘要
struct HabitStreakSummary: Equatable {
    let value: Int
    let unit: String // "天" 或 "週"
}

// MARK: - HabitStore

final class HabitStore: ObservableObject {
    /// 首頁小卡和習慣頁共用同一份，避免兩邊狀態不一致
    static let shared = HabitStore()
    static let storageKey = "noah.habits.v1"

    @Published private(set) var habits: [Habit] = [] {
        didSet { save() }
    }

    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([Habit].self, from: data) {
            isLoading = true
            habits = decoded
            isLoading = false
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(habits) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    // MARK: CRUD

    func add(_ habit: Habit) {
        habits.append(habit)
        rescheduleReminders()
    }

    func update(_ habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index] = habit
        rescheduleReminders()
    }

    func delete(id: UUID) {
        habits.removeAll { $0.id == id }
        rescheduleReminders()
    }

    /// 一鍵打卡/取消打卡 (預設今天)
    func toggleCheckIn(id: UUID, on date: Date = Date()) {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        habits[index].toggleCheckIn(on: date)
    }

    func habit(id: UUID) -> Habit? {
        habits.first { $0.id == id }
    }

    // MARK: 今日彙總

    var todayHabits: [Habit] { habits.filter { $0.isDueToday() } }
    var restingHabits: [Habit] { habits.filter { !$0.isDueToday() } }
    var todayDoneCount: Int { todayHabits.filter { $0.isChecked(on: Date()) }.count }
    var todayTotalCount: Int { todayHabits.count }

    /// 全部習慣合計的本週進度
    func weekProgress(reference: Date = Date()) -> (done: Int, target: Int) {
        habits.reduce(into: (done: 0, target: 0)) { result, habit in
            let progress = habit.weekProgress(reference: reference)
            result.done += progress.done
            result.target += progress.target
        }
    }

    /// 最長的連續紀錄 (優先顯示以天計的，沒有才顯示以週計的)
    var bestStreak: HabitStreakSummary? {
        let dayStreaks = habits.filter { !$0.frequency.isTimesPerWeek }.map { $0.streakValue }
        if let best = dayStreaks.max(), best > 0 {
            return HabitStreakSummary(value: best, unit: "天")
        }
        let weekStreaks = habits.filter { $0.frequency.isTimesPerWeek }.map { $0.streakValue }
        if let best = weekStreaks.max(), best > 0 {
            return HabitStreakSummary(value: best, unit: "週")
        }
        return nil
    }

    // MARK: 提醒

    /// 依目前習慣重新排本地通知。沒開通知權限時只會清掉舊的、不會跳權限詢問；
    /// 權限只在使用者於編輯頁主動打開提醒開關時才申請。
    func rescheduleReminders() {
        HabitReminderService.sync(habits: habits)
    }
}

// MARK: - 本地通知提醒

enum HabitReminderService {
    private static let identifierPrefix = "noah.habit."

    /// 使用者主動開啟提醒時才呼叫。回傳是否已授權 (主執行緒)。
    static func requestAuthorization(completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
    }

    static func authorizationStatus(completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let granted = settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
            DispatchQueue.main.async { completion(granted) }
        }
    }

    /// 清掉本功能排過的通知，再依習慣設定重排。
    /// 未授權時不排任何通知，也不申請權限。
    static func sync(habits: [Habit]) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            let granted = settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
            center.getPendingNotificationRequests { pending in
                let oldIDs = pending
                    .map { $0.identifier }
                    .filter { $0.hasPrefix(identifierPrefix) }
                if !oldIDs.isEmpty {
                    center.removePendingNotificationRequests(withIdentifiers: oldIDs)
                }
                guard granted else { return }
                for habit in habits {
                    schedule(habit, center: center)
                }
            }
        }
    }

    private static func schedule(_ habit: Habit, center: UNUserNotificationCenter) {
        guard let hour = habit.reminderHour, let minute = habit.reminderMinute else { return }

        let content = UNMutableNotificationContent()
        content.title = "習慣養成"
        content.body = "\(habit.name)：有空的話，現在做一點點就好。"
        content.sound = .default

        let baseID = identifierPrefix + habit.id.uuidString
        switch habit.frequency {
        case .daily, .timesPerWeek:
            // 每週 X 次沒有固定日子，先每天同一時間輕輕提醒
            var components = DateComponents()
            components.hour = hour
            components.minute = minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            center.add(UNNotificationRequest(identifier: baseID, content: content, trigger: trigger))
        case .weekdays(let days):
            for weekday in days {
                var components = DateComponents()
                components.weekday = weekday
                components.hour = hour
                components.minute = minute
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
                center.add(UNNotificationRequest(identifier: "\(baseID).\(weekday)",
                                                 content: content, trigger: trigger))
            }
        }
    }
}

// MARK: - 習慣養成頁

struct HabitView: View {
    @ObservedObject private var store: HabitStore
    /// 單一 sheet 狀態:新增/編輯共用一個 .sheet,不互相擋住。
    private enum ActiveSheet: Identifiable {
        case new
        case edit(Habit)
        var id: String {
            switch self {
            case .new: return "new"
            case .edit(let habit): return "edit-\(habit.id.uuidString)"
            }
        }
    }
    @State private var activeSheet: ActiveSheet?
    @State private var pendingDelete: Habit?
    @State private var displayedMonth: Date

    init(store: HabitStore = .shared) {
        _store = ObservedObject(wrappedValue: store)
        _displayedMonth = State(initialValue: Self.startOfMonth(Date()))
    }

    private static func startOfMonth(_ date: Date) -> Date {
        Calendar.current.dateInterval(of: .month, for: date)?.start
            ?? Calendar.current.startOfDay(for: date)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerSection
                if store.habits.isEmpty {
                    emptySection
                } else {
                    weekProgressSection
                    todaySection
                    if !store.restingHabits.isEmpty {
                        restingSection
                    }
                    HabitHeatmapView(habits: store.habits,
                                     displayedMonth: $displayedMonth)
                }
                addButton
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .creamPage(title: "習慣養成")
        .onAppear { store.rescheduleReminders() }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .new:
                HabitEditorView(store: store, habit: nil)
            case .edit(let habit):
                HabitEditorView(store: store, habit: habit)
            }
        }
        .confirmationDialog("確定要刪除這個習慣嗎?",
                            isPresented: Binding(
                                get: { pendingDelete != nil },
                                set: { if !$0 { pendingDelete = nil } }
                            ),
                            titleVisibility: .visible) {
            Button("刪除", role: .destructive) {
                if let habit = pendingDelete { store.delete(id: habit.id) }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("這個習慣和它的打卡紀錄會一起刪掉。")
        }
    }

    // MARK: 區塊

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(NoahDate.text(Date()))
                .font(.subheadline)
                .foregroundStyle(Theme.pink.opacity(0.75))
            Text(headerMessage)
                .font(.title3.bold())
                .foregroundStyle(Theme.pink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
    }

    private var headerMessage: String {
        if store.habits.isEmpty {
            return "慢慢來，先挑一個小習慣"
        }
        if store.todayTotalCount == 0 {
            return "今天沒有排定的習慣，休息一下"
        }
        if store.todayDoneCount == store.todayTotalCount {
            return "今天的都完成了，做得很好"
        }
        if store.todayDoneCount == 0 {
            return "今天想先從哪一個開始？"
        }
        return "已經完成 \(store.todayDoneCount) 個，剩下的慢慢來"
    }

    private var emptySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "leaf")
                .font(.largeTitle)
                .foregroundStyle(Theme.pink)
            Text("還沒有習慣。從一個小小的開始就好，例如喝一杯水、走路十分鐘。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var weekProgressSection: some View {
        let progress = store.weekProgress()
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本週進度")
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                Spacer()
                Text("\(progress.done) / \(progress.target)")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
            }
            ProgressView(value: Double(progress.done),
                         total: Double(max(progress.target, 1)))
                .tint(Theme.pink)
            Text(weekProgressMessage(done: progress.done, target: progress.target))
                .font(.footnote)
                .foregroundStyle(Theme.pink.opacity(0.75))
        }
        .padding(.horizontal, 4)
    }

    private func weekProgressMessage(done: Int, target: Int) -> String {
        if target > 0 && done >= target {
            return "這一週的份量都完成了，剩下的時間輕鬆就好。"
        }
        if done == 0 {
            return "這一週還沒開始，隨時都可以是第一天。"
        }
        return "有在前進就很好，不用一次補完。"
    }

    private var todaySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("今日習慣")
                .font(.headline)
                .foregroundStyle(Theme.pink)
            if store.todayHabits.isEmpty {
                Text("今天沒有排定的習慣。")
                    .font(.subheadline)
                    .foregroundStyle(Theme.pink.opacity(0.75))
            }
            ForEach(store.todayHabits) { habit in
                HabitRowView(habit: habit,
                             isCheckedToday: habit.isChecked(on: Date()),
                             showsCheckButton: true,
                             onToggle: {
                                 withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
                                     store.toggleCheckIn(id: habit.id)
                                 }
                             },
                             onEdit: { activeSheet = .edit(habit) })
                    .contextMenu {
                        Button { activeSheet = .edit(habit) } label: {
                            Label("編輯", systemImage: "pencil")
                        }
                        Button(role: .destructive) { pendingDelete = habit } label: {
                            Label("刪除", systemImage: "trash")
                        }
                    }
            }
        }
    }

    private var restingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("今天休息")
                .font(.headline)
                .foregroundStyle(Theme.pink)
            ForEach(store.restingHabits) { habit in
                HabitRowView(habit: habit,
                             isCheckedToday: habit.isChecked(on: Date()),
                             showsCheckButton: false,
                             onToggle: {},
                             onEdit: { activeSheet = .edit(habit) })
                    .contextMenu {
                        Button { activeSheet = .edit(habit) } label: {
                            Label("編輯", systemImage: "pencil")
                        }
                        Button(role: .destructive) { pendingDelete = habit } label: {
                            Label("刪除", systemImage: "trash")
                        }
                    }
            }
        }
    }

    private var addButton: some View {
        Button {
            activeSheet = .new
        } label: {
            PinkButtonLabel(title: "新增習慣", systemImage: "plus")
        }
        .buttonStyle(.plain)
    }
}

// MARK: 習慣列

struct HabitRowView: View {
    let habit: Habit
    let isCheckedToday: Bool
    let showsCheckButton: Bool
    let onToggle: () -> Void
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if showsCheckButton {
                Button(action: onToggle) {
                    Image(systemName: isCheckedToday ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(Theme.pink)
                        .scaleEffect(isCheckedToday ? 1.15 : 1.0)
                        .symbolEffect(.bounce, value: isCheckedToday)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCheckedToday ? "取消打卡 \(habit.name)" : "打卡 \(habit.name)")
            }

            // 打卡鈕以外的區域點了進編輯，和打卡鈕分開避免互相干擾;
            // 用 Button 而非整卡 onTapGesture,內外層點擊不疊加。
            Button(action: onEdit) {
            HStack(spacing: 12) {
                Image(systemName: habit.systemImage)
                    .font(.title3)
                    .foregroundStyle(Theme.pink)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text(habit.name)
                        .font(.body.bold())
                        .foregroundStyle(Theme.pink)
                        .strikethrough(isCheckedToday && showsCheckButton, color: Theme.pink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.pink.opacity(0.75))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                if habit.streakValue > 0 {
                    VStack(spacing: 1) {
                        Text("\(habit.streakValue)")
                            .font(.headline.bold())
                            .foregroundStyle(Theme.pink)
                        Text("連續\(habit.streakUnit)")
                            .font(.caption2)
                            .foregroundStyle(Theme.pink.opacity(0.75))
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink.opacity(0.5))
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("編輯 \(habit.name)")
        }
        .padding(14)
        .pinkBorderBox()
    }

    private var subtitle: String {
        var parts = [habit.frequency.label]
        if case .timesPerWeek(let target) = habit.frequency {
            parts.append("本週 \(habit.checkInsThisWeek()) / \(target) 次")
        }
        if let reminder = habit.reminderLabel {
            parts.append("\(reminder) 提醒")
        }
        if !showsCheckButton {
            parts.append("今天不用做")
        }
        return parts.joined(separator: "・")
    }
}

// MARK: 月曆熱力圖

/// 當月每天的打卡深淺：顏色越深，那天排定的習慣完成得越多。
/// 未來的日子只畫框、不上色；今天有一圈外框。
struct HabitHeatmapView: View {
    let habits: [Habit]
    @Binding var displayedMonth: Date

    @State private var calendarResetToken = 0
    /// 日曆本身是垂直無限捲動,嵌在整頁 ScrollView 裡會搶手勢、
    /// 整頁滑不動。預設停用日曆捲動 (整頁照常滑),按「滑月份」
    /// 才啟用日曆自己的捲動看前後月份,再按一次回到整頁捲動。
    @State private var calendarScrollEnabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("足跡日曆")
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                Spacer()
                Button {
                    calendarScrollEnabled.toggle()
                } label: {
                    Text(calendarScrollEnabled ? "滑整頁" : "滑月份")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.buttonText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Theme.buttonFill)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    displayedMonth = Self.startOfMonth(Date())
                    calendarResetToken += 1
                } label: {
                    Text("今天")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.buttonText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Theme.buttonFill)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            NoahInfiniteCalendar(anchorDay: Date(),
                                 resetToken: calendarResetToken,
                                 height: 320) { day in
                cell(for: day)
            }
            .scrollDisabled(!calendarScrollEnabled)

            HStack(spacing: 6) {
                Text("少")
                    .font(.caption2)
                    .foregroundStyle(Theme.pink.opacity(0.75))
                ForEach([0.08, 0.35, 0.65, 1.0], id: \.self) { opacity in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Theme.pink.opacity(opacity))
                        .frame(width: 14, height: 14)
                }
                Text("多")
                    .font(.caption2)
                    .foregroundStyle(Theme.pink.opacity(0.75))
                Spacer()
                Text("空白的日子也沒關係")
                    .font(.caption2)
                    .foregroundStyle(Theme.pink.opacity(0.75))
            }
        }
        .padding(.horizontal, 4)
    }

    private static func startOfMonth(_ date: Date) -> Date {
        let calendar = Calendar.current
        return calendar.date(
            from: calendar.dateComponents([.year, .month], from: date))
            ?? date
    }

    /// 那天排定習慣的完成比例 (0...1)；沒有排定習慣時回傳 nil
    private func completionRatio(on day: Date) -> Double? {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: day)
        let due = habits.filter { habit in
            calendar.startOfDay(for: habit.createdAt) <= dayStart
                && habit.frequency.isDue(on: day, calendar: calendar)
        }
        guard !due.isEmpty else { return nil }
        let done = due.filter { $0.isChecked(on: day, calendar: calendar) }.count
        return Double(done) / Double(due.count)
    }

    @ViewBuilder
    private func cell(for day: Date) -> some View {
        let calendar = Calendar.current
        let isToday = calendar.isDateInToday(day)
        let isFuture = calendar.startOfDay(for: day) > calendar.startOfDay(for: Date())
        let ratio = isFuture ? nil : completionRatio(on: day)
        let fillOpacity = ratio.map { $0 == 0 ? 0.08 : 0.25 + 0.75 * $0 } ?? 0.0

        Text("\(calendar.component(.day, from: day))")
            .font(.caption.bold())
            .foregroundStyle(textColor(ratio: ratio, isFuture: isFuture))
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Theme.pink.opacity(fillOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Theme.pink, lineWidth: isToday ? 2 : 0)
            )
    }

    private func textColor(ratio: Double?, isFuture: Bool) -> Color {
        if isFuture { return Theme.pink.opacity(0.35) }
        if let ratio, ratio > 0.6 { return Theme.cream }
        return Theme.pink
    }
}

// MARK: 新增/編輯習慣

struct HabitEditorView: View {
    @ObservedObject private var store: HabitStore
    /// nil = 新增；有值 = 編輯既有習慣
    private let original: Habit?

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var systemImage: String
    @State private var frequencyKind: FrequencyKind
    @State private var selectedWeekdays: Set<Int>
    @State private var timesPerWeek: Int
    @State private var reminderOn: Bool
    @State private var reminderDate: Date
    @State private var reminderAuthorized: Bool?
    @State private var showingDeleteConfirm = false

    enum FrequencyKind: String, CaseIterable, Identifiable {
        case daily = "每天"
        case weekdays = "指定星期"
        case timesPerWeek = "每週幾次"
        var id: String { rawValue }
    }

    private static let iconChoices = [
        "checkmark.circle", "drop.fill", "figure.walk", "book.fill",
        "pencil", "music.note", "bed.double.fill", "leaf.fill",
        "heart.fill", "cup.and.saucer.fill", "dumbbell.fill", "sun.max.fill",
        "moon.fill", "fork.knife", "pills.fill", "paintbrush.fill"
    ]

    /// 顯示順序週一到週日，值是 Calendar weekday
    private struct WeekdayChoice: Identifiable {
        let weekday: Int
        let name: String
        var id: Int { weekday }
    }

    private static let weekdayChoices: [WeekdayChoice] = [
        WeekdayChoice(weekday: 2, name: "一"),
        WeekdayChoice(weekday: 3, name: "二"),
        WeekdayChoice(weekday: 4, name: "三"),
        WeekdayChoice(weekday: 5, name: "四"),
        WeekdayChoice(weekday: 6, name: "五"),
        WeekdayChoice(weekday: 7, name: "六"),
        WeekdayChoice(weekday: 1, name: "日")
    ]

    init(store: HabitStore, habit: Habit?) {
        _store = ObservedObject(wrappedValue: store)
        original = habit
        _name = State(initialValue: habit?.name ?? "")
        _systemImage = State(initialValue: habit?.systemImage ?? "checkmark.circle")

        var initialKind = FrequencyKind.daily
        var initialWeekdays: Set<Int> = [2, 4, 6]
        var initialTimesPerWeek = 3
        if let frequency = habit?.frequency {
            switch frequency {
            case .daily:
                break
            case .weekdays(let days):
                initialKind = .weekdays
                initialWeekdays = Set(days)
            case .timesPerWeek(let count):
                initialKind = .timesPerWeek
                initialTimesPerWeek = count
            }
        }
        _frequencyKind = State(initialValue: initialKind)
        _selectedWeekdays = State(initialValue: initialWeekdays)
        _timesPerWeek = State(initialValue: initialTimesPerWeek)

        if let minutes = habit?.reminderMinutes {
            _reminderOn = State(initialValue: true)
            _reminderDate = State(initialValue: Self.date(hour: minutes / 60, minute: minutes % 60))
        } else {
            _reminderOn = State(initialValue: false)
            _reminderDate = State(initialValue: Self.date(hour: 21, minute: 0))
        }
    }

    private static func date(hour: Int, minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty
            && (frequencyKind != .weekdays || !selectedWeekdays.isEmpty)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    nameSection
                    iconSection
                    frequencySection
                    reminderSection
                    saveButton
                    if original != nil {
                        deleteButton
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .creamPage(title: original == nil ? "新增習慣" : "編輯習慣")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Theme.pink)
                }
            }
        }
        .tint(Theme.pink)
        .onAppear {
            if reminderOn {
                HabitReminderService.authorizationStatus { reminderAuthorized = $0 }
            }
        }
        .confirmationDialog("確定要刪除這個習慣嗎?",
                            isPresented: $showingDeleteConfirm,
                            titleVisibility: .visible) {
            Button("刪除", role: .destructive) {
                if let original { store.delete(id: original.id) }
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("這個習慣和它的打卡紀錄會一起刪掉。")
        }
    }

    // MARK: 區塊

    private var nameSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("習慣名稱")
                .font(.headline)
                .foregroundStyle(Theme.pink)
            TextField("", text: $name,
                      prompt: Text("例如：喝水、散步、練琴").foregroundStyle(Theme.pink.opacity(0.5)))
                .foregroundStyle(Theme.pink)
                .padding(12)
                .pinkBorderBox()
        }
    }

    private var iconSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("圖示")
                .font(.headline)
                .foregroundStyle(Theme.pink)
            // 8 欄在手機寬度會把 40pt 圖示壓縮重疊,改 4 欄完整顯示。
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                      spacing: 12) {
                ForEach(Self.iconChoices, id: \.self) { icon in
                    Button {
                        systemImage = icon
                    } label: {
                        Image(systemName: icon)
                            .font(.title3)
                            .foregroundStyle(systemImage == icon ? Theme.buttonText : Theme.pink)
                            .frame(width: 52, height: 52)
                            .contentShape(Circle())
                            .background(systemImage == icon ? Theme.buttonFill : Theme.cream)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Theme.pink, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("圖示 \(icon)")
                }
            }
        }
    }

    private var frequencySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("多久做一次")
                .font(.headline)
                .foregroundStyle(Theme.pink)
            Picker("頻率", selection: $frequencyKind) {
                ForEach(FrequencyKind.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            switch frequencyKind {
            case .daily:
                Text("每天都可以打卡。")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink.opacity(0.75))
            case .weekdays:
                VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(Self.weekdayChoices) { choice in
                        Button {
                            if selectedWeekdays.contains(choice.weekday) {
                                selectedWeekdays.remove(choice.weekday)
                            } else {
                                selectedWeekdays.insert(choice.weekday)
                            }
                        } label: {
                            Text(choice.name)
                                .font(.subheadline.bold())
                                .foregroundStyle(selectedWeekdays.contains(choice.weekday)
                                                 ? Theme.buttonText : Theme.pink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .contentShape(Circle())
                                .background(selectedWeekdays.contains(choice.weekday)
                                            ? Theme.buttonFill : Theme.cream)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Theme.pink, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if selectedWeekdays.isEmpty {
                    Text("至少選一天。")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                }
                }
            case .timesPerWeek:
                VStack(alignment: .leading, spacing: 8) {
                    Stepper("每週 \(timesPerWeek) 次", value: $timesPerWeek, in: 1...7)
                        .foregroundStyle(Theme.pink)
                    Text("哪幾天做都可以，湊滿次數就好。")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink.opacity(0.75))
                }
            }
        }
    }

    private var reminderSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("提醒我", isOn: $reminderOn)
                .font(.headline)
                .foregroundStyle(Theme.pink)
                .tint(Theme.pink)
                .onChange(of: reminderOn) { _, isOn in
                    // 使用者主動打開提醒，才申請通知權限
                    if isOn {
                        HabitReminderService.requestAuthorization { granted in
                            reminderAuthorized = granted
                        }
                    }
                }
            if reminderOn {
                HStack {
                    Text("提醒時間")
                        .foregroundStyle(Theme.pink)
                    Spacer()
                    DatePicker("", selection: $reminderDate, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                if frequencyKind == .timesPerWeek {
                    Text("每週幾次的習慣沒有固定日子，會每天這個時間輕輕提醒。")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink.opacity(0.75))
                }
                if reminderAuthorized == false {
                    Text("通知權限還沒開啟，提醒暫時不會出現。習慣本身一樣可以打卡，想開的話可以到 iPhone「設定」裡允許通知。")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                }
            }
        }
    }

    private var saveButton: some View {
        Button {
            save()
        } label: {
            PinkButtonLabel(title: original == nil ? "加進我的習慣" : "儲存",
                            systemImage: "checkmark")
                .opacity(canSave ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!canSave)
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            showingDeleteConfirm = true
        } label: {
            Label("刪除這個習慣", systemImage: "trash")
                .font(.subheadline.bold())
                .foregroundStyle(Color.red)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func save() {
        let frequency: HabitFrequency
        switch frequencyKind {
        case .daily:
            frequency = .daily
        case .weekdays:
            frequency = .weekdays(selectedWeekdays.sorted())
        case .timesPerWeek:
            frequency = .timesPerWeek(timesPerWeek)
        }

        let reminderMinutes: Int?
        if reminderOn {
            let calendar = Calendar.current
            reminderMinutes = calendar.component(.hour, from: reminderDate) * 60
                + calendar.component(.minute, from: reminderDate)
        } else {
            reminderMinutes = nil
        }

        if var habit = original {
            habit.name = trimmedName
            habit.systemImage = systemImage
            habit.frequency = frequency
            habit.reminderMinutes = reminderMinutes
            store.update(habit)
        } else {
            store.add(Habit(name: trimmedName,
                            systemImage: systemImage,
                            frequency: frequency,
                            reminderMinutes: reminderMinutes))
        }
        dismiss()
    }
}

// MARK: - 首頁小卡

/// 首頁小卡：今日完成數/總數 + 最長連續紀錄。
/// 本身不含 NavigationLink，由首頁決定包不包連結、放哪個位置。
struct HomeHabitCardView: View {
    @ObservedObject private var store: HabitStore

    init(store: HabitStore = .shared) {
        _store = ObservedObject(wrappedValue: store)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle")
                .font(.title2)
                .foregroundStyle(Theme.pink)

            VStack(alignment: .leading, spacing: 4) {
                Text("習慣養成")
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Theme.pink.opacity(0.75))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if store.todayTotalCount > 0 {
                    ProgressView(value: Double(store.todayDoneCount),
                                 total: Double(store.todayTotalCount))
                        .tint(Theme.pink)
                }
            }

            Spacer()

            if let streak = store.bestStreak {
                VStack(spacing: 1) {
                    Text("\(streak.value)")
                        .font(.title3.bold())
                        .foregroundStyle(Theme.pink)
                    Text("連續\(streak.unit)")
                        .font(.caption2)
                        .foregroundStyle(Theme.pink.opacity(0.75))
                }
            }

            Image(systemName: "chevron.right")
                .font(.footnote.bold())
                .foregroundStyle(Theme.pink.opacity(0.5))
        }
        .padding(.horizontal, 4)
    }

    private var subtitle: String {
        if store.habits.isEmpty {
            return "還沒有習慣，點進來加一個小小的"
        }
        if store.todayTotalCount == 0 {
            return "今天沒有排定的習慣，休息一下"
        }
        if store.todayDoneCount == store.todayTotalCount {
            return "今日 \(store.todayDoneCount)/\(store.todayTotalCount)，都完成了"
        }
        return "今日完成 \(store.todayDoneCount)/\(store.todayTotalCount)，慢慢來"
    }
}
