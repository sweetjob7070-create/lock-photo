import PhotosUI
import SwiftUI
import UserNotifications
import Vision
import WidgetKit

// MARK: - 說明提示 (第一次顯示,設定可全部打開)

enum HelpTextSettings {
    static let showAllKey = "noah.help.showAll"
    static let seenKey = "noah.help.seen.v1"

    static var showAll: Bool {
        UserDefaults.standard.bool(forKey: showAllKey)
    }

    static func hasSeen(_ id: String) -> Bool {
        let seen = UserDefaults.standard.stringArray(forKey: seenKey) ?? []
        return seen.contains(id)
    }

    static func markSeen(_ id: String) {
        var seen = UserDefaults.standard.stringArray(forKey: seenKey) ?? []
        if !seen.contains(id) {
            seen.append(id)
            UserDefaults.standard.set(seen, forKey: seenKey)
        }
    }
}

struct HelpHintModifier: ViewModifier {
    let id: String
    let text: String
    @AppStorage(HelpTextSettings.showAllKey) private var showAll = false
    @State private var dismissed = false
    @State private var seen = false

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top) {
                if (showAll || !seen) && !dismissed {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lightbulb")
                            .foregroundStyle(Theme.pink)
                        Text(text)
                            .font(.footnote)
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("知道了") {
                            HelpTextSettings.markSeen(id)
                            seen = true
                            dismissed = true
                        }
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                    }
                    .padding(12)
                    .background(Theme.soft)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal)
                    .padding(.top, 6)
                }
            }
            .onAppear { seen = HelpTextSettings.hasSeen(id) }
    }
}

extension View {
    func helpHint(id: String, text: String) -> some View {
        modifier(HelpHintModifier(id: id, text: text))
    }
}

// MARK: - 載具卡計時

struct CarrierCountdownView: View {
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { context in
            let start = CarrierNotificationScheduler.lastStartDate()
            let expiry = start?.addingTimeInterval(CarrierNotificationScheduler.cardLifetime)
            VStack(alignment: .leading, spacing: 6) {
                Label("鎖屏卡計時", systemImage: "timer")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                if let expiry {
                    if expiry > context.date && !LockCardService.hasVisibleCard {
                        // 小卡不見了(例如更新 App 被系統清掉):不要假裝還在,
                        // 顯示恢復中並立刻重新放卡,結束時間不重置。
                        Text("小卡恢復中…")
                            .font(.headline.bold())
                            .foregroundStyle(Theme.text)
                        Text("原定 \(timeText(expiry)) 消失,打開 App 會自動放回來")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    } else if expiry > context.date {
                        let remaining = Int(expiry.timeIntervalSince(context.date))
                        Text("還剩 \(remaining / 3600) 小時 \((remaining % 3600) / 60) 分 \(remaining % 60) 秒")
                            .font(.headline.bold())
                            .foregroundStyle(Theme.text)
                        Text("\(timeText(expiry)) 消失")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    } else {
                        Text("已消失")
                            .font(.headline.bold())
                            .foregroundStyle(Theme.text)
                        Text("上次 \(timeText(expiry)) 到期,按下面按鈕重新顯示")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                } else {
                    Text("未設定")
                        .font(.headline.bold())
                        .foregroundStyle(Theme.text)
                    Text("按下面按鈕,或用捷徑執行「鎖屏顯示」,這裡會開始計時")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Theme.soft, lineWidth: 1)
            }
        }
        .task { await CarrierNotificationScheduler.restoreCardAfterUpdateIfNeeded() }
    }

    private func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 倒數紀念獨立頁

struct MilestonesView: View {
    @ObservedObject private var store = MilestoneStore.shared
    @State private var showingNew = false
    @State private var editing: MilestoneItem?

    private var sortedItems: [MilestoneItem] {
        store.items.sorted {
            $0.nextOccurrence(onOrAfter: Date()) < $1.nextOccurrence(onOrAfter: Date())
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.items.isEmpty {
                    Text("還沒有倒數紀念,點下面新增,例如生日、繳費日、旅行。")
                        .foregroundStyle(Theme.muted)
                } else {
                    ForEach(sortedItems) { item in
                        Button { editing = item } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.isCountdown
                                      ? "hourglass" : "calendar.badge.heart")
                                    .foregroundStyle(Theme.pink)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.headline)
                                        .foregroundStyle(Theme.text)
                                    Text(item.isCountdown
                                         ? "下次 \(NoahDate.text(item.nextOccurrence(onOrAfter: Date())))"
                                         : "從 \(item.dateText) 開始")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Text(item.displayText(on: Date()))
                                    .font(.headline.bold())
                                    .foregroundStyle(Theme.pink)
                            }
                            .padding(14)
                            .background(Theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(Theme.soft, lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button { showingNew = true } label: {
                    PinkButtonLabel(title: "新增倒數紀念", systemImage: "plus")
                }
            }
            .padding()
        }
        .creamPage(title: "倒數紀念")
        .helpHint(id: "milestones",
                  text: "這裡和今日片段、時光手帳裡的是同一份資料,在哪邊新增或修改,三邊都會同步。")
        .task { await MilestoneCalendarSync.importAndSyncAll() }
        .sheet(isPresented: $showingNew) {
            MilestoneEditorView(item: nil, defaultDay: Date())
        }
        .sheet(item: $editing) { item in
            MilestoneEditorView(item: item, defaultDay: Date())
        }
    }
}

// MARK: - 訂閱管理

enum SubscriptionCycle: String, Codable, CaseIterable {
    case weekly = "每週"
    case monthly = "每月"
    case quarterly = "每季"
    case halfYearly = "每半年"
    case yearly = "每年"

    var months: Double {
        switch self {
        case .weekly: return 12.0 / 52.0
        case .monthly: return 1
        case .quarterly: return 3
        case .halfYearly: return 6
        case .yearly: return 12
        }
    }
}

struct SubscriptionItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var amount: Double
    var cycle: SubscriptionCycle = .monthly
    var nextChargeDate: Date = Date()
    var paymentMethod: String = "Apple"
    var isTrial: Bool = false
    var trialEndDate: Date?
    var isCancelled: Bool = false
    var recordToExpense: Bool = false
    var lastRecordedChargeDate: Date?

    var monthlyAmount: Double { amount / cycle.months }
}

final class SubscriptionStore: ObservableObject {
    static let shared = SubscriptionStore()
    static let storageKey = "noah.subscriptions.v1"

    @Published var items: [SubscriptionItem] = [] {
        didSet {
            // 初始化載入時絕不能呼叫 WidgetSummaryWriter:它會回頭存取
            // SubscriptionStore.shared,而 shared 的 dispatch_once 還沒完成,
            // 遞迴鎖死閃退 (2026-12-29 crash log)。
            guard !isLoading else { return }
            save()
            scheduleNotifications()
            WidgetSummaryWriter.refresh()
        }
    }
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([SubscriptionItem].self, from: data) {
            isLoading = true
            items = decoded
            isLoading = false
        }
    }

    var monthlyTotal: Double {
        items.filter { !$0.isCancelled }.reduce(0) { $0 + $1.monthlyAmount }
    }

    func upsert(_ item: SubscriptionItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
    }

    func delete(_ item: SubscriptionItem) {
        items.removeAll { $0.id == item.id }
    }

    /// 匯入合併:同名更新金額/日期/取消狀態,不重複新增。回傳更新筆數。
    @discardableResult
    func mergeImported(_ imported: [SubscriptionItem]) -> Int {
        var updated = items
        for incoming in imported {
            let key = incoming.name.trimmingCharacters(in: .whitespaces).lowercased()
            if let index = updated.firstIndex(where: {
                $0.name.trimmingCharacters(in: .whitespaces).lowercased() == key
            }) {
                updated[index].amount = incoming.amount
                updated[index].nextChargeDate = incoming.nextChargeDate
                updated[index].isCancelled = incoming.isCancelled
                if incoming.cycle != .monthly { updated[index].cycle = incoming.cycle }
            } else {
                updated.append(incoming)
            }
        }
        items = updated
        return imported.count
    }

    /// 手動把一筆扣款記到天天記帳,同一扣款日不重複記。
    func recordChargeToExpense(_ item: SubscriptionItem) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return false }
        if let last = items[index].lastRecordedChargeDate,
           Calendar.current.isDate(last, inSameDayAs: item.nextChargeDate) {
            return false
        }
        var expenses: [ExpenseItem] = []
        if let data = UserDefaults.standard.data(forKey: "noah.expenses.v1"),
           let decoded = try? JSONDecoder().decode([ExpenseItem].self, from: data) {
            expenses = decoded
        }
        expenses.append(ExpenseItem(
            amount: item.amount, isIncome: false,
            category: "訂閱", note: item.name, date: item.nextChargeDate))
        if let data = try? JSONEncoder().encode(expenses) {
            UserDefaults.standard.set(data, forKey: "noah.expenses.v1")
        }
        items[index].lastRecordedChargeDate = item.nextChargeDate
        return true
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private func scheduleNotifications() {
        guard !isLoading else { return }
        let center = UNUserNotificationCenter.current()
        let current = items
        center.getPendingNotificationRequests { requests in
            let stale = requests.map(\.identifier)
                .filter { $0.hasPrefix("noah.subscription.") }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for item in current where !item.isCancelled {
                Self.schedule(
                    id: "noah.subscription.charge.\(item.id.uuidString)",
                    title: "訂閱快扣款了",
                    body: "\(item.name) 將在 \(NoahDate.text(item.nextChargeDate)) 扣款 NT$ \(Int(item.amount.rounded()))",
                    date: Calendar.current.date(
                        byAdding: .day, value: -3, to: item.nextChargeDate))
                if item.isTrial, let trialEnd = item.trialEndDate {
                    Self.schedule(
                        id: "noah.subscription.trial.\(item.id.uuidString)",
                        title: "試用快到期了",
                        body: "\(item.name) 試用到 \(NoahDate.text(trialEnd)),不想訂記得先取消",
                        date: Calendar.current.date(
                            byAdding: .day, value: -2, to: trialEnd))
                }
            }
        }
    }

    private static func schedule(id: String, title: String, body: String, date: Date?) {
        guard let date, date > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: components, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(
            options: [.alert, .sound]) { _, _ in }
    }
}

// MARK: 訂閱文字解析 (截圖 OCR / 捷徑傳入文字共用)

enum SubscriptionTextParser {
    static func parse(_ text: String) -> [SubscriptionItem] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var results: [SubscriptionItem] = []
        var pendingName: String?

        for line in lines {
            let amount = extractAmount(line)
            let date = extractDate(line)
            let cancelled = line.contains("到期") || line.contains("已取消")
                || line.contains("不會續訂")
            if amount == nil && date == nil {
                if !isNoise(line) { pendingName = cleanName(line) }
                continue
            }
            // 這行有金額或日期:名稱用同一行前段,或上一行記下的名稱
            var name = nameFromLine(line) ?? pendingName ?? "未命名訂閱"
            name = cleanName(name)
            if name.isEmpty { name = "未命名訂閱" }
            let cycle: SubscriptionCycle =
                (line.contains("/年") || line.contains("每年")) ? .yearly
                : (line.contains("/週") || line.contains("每週")) ? .weekly
                : .monthly
            if let index = results.firstIndex(where: {
                $0.name.lowercased() == name.lowercased()
            }) {
                if let amount { results[index].amount = amount }
                if let date { results[index].nextChargeDate = date }
                if cancelled { results[index].isCancelled = true }
            } else {
                results.append(SubscriptionItem(
                    name: name,
                    amount: amount ?? 0,
                    cycle: cycle,
                    nextChargeDate: date ?? Date(),
                    isCancelled: cancelled))
            }
            pendingName = nil
        }
        return results.filter { $0.amount > 0 || $0.isCancelled }
    }

    private static func isNoise(_ line: String) -> Bool {
        let noise = ["訂閱項目", "有效", "已過期", "管理訂閱", "取消訂閱",
                     "Apple", "設定", "訂閱", "續訂", "方案", "查看"]
        return noise.contains { line == $0 }
    }

    private static func cleanName(_ raw: String) -> String {
        var name = raw
        for token in ["訂閱", "方案", ":", "：", "-", "—"] {
            name = name.replacingOccurrences(of: token, with: " ")
        }
        return name.trimmingCharacters(in: .whitespaces)
    }

    private static func nameFromLine(_ line: String) -> String? {
        // 例:「iCloud+ NT$90/月」取金額前面的部分
        guard let range = line.range(
            of: #"(NT\$|\$|TWD)\s*[\d,]+"#, options: .regularExpression) else {
            return nil
        }
        let head = String(line[..<range.lowerBound])
            .trimmingCharacters(in: .whitespaces)
        return head.isEmpty ? nil : head
    }

    private static func extractAmount(_ line: String) -> Double? {
        guard let match = line.range(
            of: #"(?:NT\$|\$|TWD)\s*([\d,]+(?:\.\d+)?)"#,
            options: .regularExpression) else { return nil }
        let text = String(line[match])
            .replacingOccurrences(of: "NT$", with: "")
            .replacingOccurrences(of: "TWD", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        return Double(text)
    }

    private static func extractDate(_ line: String) -> Date? {
        let calendar = Calendar.current
        let patterns: [(String, Bool)] = [
            (#"(\d{4})年(\d{1,2})月(\d{1,2})日"#, true),
            (#"(\d{4})/(\d{1,2})/(\d{1,2})"#, true),
            (#"(\d{1,2})月(\d{1,2})日"#, false),
        ]
        for (pattern, hasYear) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(
                    in: line, range: NSRange(line.startIndex..., in: line))
            else { continue }
            func group(_ index: Int) -> Int? {
                guard let range = Range(match.range(at: index), in: line) else {
                    return nil
                }
                return Int(line[range])
            }
            var components = DateComponents()
            if hasYear {
                components.year = group(1)
                components.month = group(2)
                components.day = group(3)
            } else {
                components.year = calendar.component(.year, from: Date())
                components.month = group(1)
                components.day = group(2)
            }
            if let date = calendar.date(from: components) {
                // 沒寫年份且已過期,多半是明年
                if !hasYear && date < calendar.startOfDay(for: Date()) {
                    return calendar.date(byAdding: .year, value: 1, to: date)
                }
                return date
            }
        }
        return nil
    }

    static func recognizeText(in image: UIImage) async -> String {
        guard let cgImage = image.cgImage else { return "" }
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let lines = (request.results as? [VNRecognizedTextObservation] ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hant", "en-US"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            DispatchQueue.global(qos: .userInitiated).async {
                try? handler.perform([request])
            }
        }
    }
}

// MARK: 訂閱管理頁

struct SubscriptionsView: View {
    @ObservedObject private var store = SubscriptionStore.shared
    @State private var showingNew = false
    @State private var editing: SubscriptionItem?
    @State private var pickerItem: PhotosPickerItem?
    @State private var importedPreview: [SubscriptionItem] = []
    @State private var showingImportConfirm = false
    @State private var showingShortcutGuide = false
    @State private var statusMessage = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summaryCard
                updateSection
                if store.items.isEmpty {
                    Text("還沒有訂閱。用上面的更新訂閱、截圖匯入,或手動新增。")
                        .foregroundStyle(Theme.muted)
                } else {
                    ForEach(store.items.sorted {
                        $0.nextChargeDate < $1.nextChargeDate
                    }) { item in
                        subscriptionRow(item)
                    }
                }
                Button { showingNew = true } label: {
                    PinkButtonLabel(title: "手動新增訂閱", systemImage: "plus")
                }
                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                }
            }
            .padding()
        }
        .creamPage(title: "訂閱管理")
        .helpHint(id: "subscriptions",
                  text: "Apple 不開放讀取你的訂閱清單,所以用截圖或捷徑把訂閱頁文字傳進來解析。扣款前 3 天、試用到期前 2 天會提醒你。")
        .sheet(isPresented: $showingNew) {
            SubscriptionEditorView(item: nil)
        }
        .sheet(item: $editing) { item in
            SubscriptionEditorView(item: item)
        }
        .sheet(isPresented: $showingShortcutGuide) {
            shortcutGuide
        }
        .sheet(isPresented: $showingImportConfirm) {
            importConfirm
        }
        .onChange(of: pickerItem) { _, newItem in
            Task { await importScreenshot(newItem) }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("每月訂閱總額")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
            Text("NT$ \(Int(store.monthlyTotal.rounded()))")
                .font(.title.bold())
                .foregroundStyle(Theme.text)
            Text("共 \(store.items.filter { !$0.isCancelled }.count) 筆訂閱中")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).stroke(Theme.soft, lineWidth: 1)
        }
    }

    private var updateSection: some View {
        VStack(spacing: 10) {
            Button { runUpdateShortcut() } label: {
                PinkButtonLabel(title: "更新訂閱", systemImage: "arrow.triangle.2.circlepath")
            }
            HStack(spacing: 10) {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("截圖匯入", systemImage: "photo")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .pinkBorderBox()
                }
                Button { showingShortcutGuide = true } label: {
                    Label("捷徑教學", systemImage: "wand.and.stars")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .pinkBorderBox()
                }
            }
        }
    }

    private func subscriptionRow(_ item: SubscriptionItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.name)
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                if item.isTrial {
                    Text("試用中")
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.cream)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.yellowEye)
                        .clipShape(Capsule())
                }
                if item.isCancelled {
                    Text("已取消")
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.cream)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.muted)
                        .clipShape(Capsule())
                }
                Spacer()
                Text("NT$ \(Int(item.amount.rounded()))/\(item.cycle.rawValue)")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
            }
            Text(item.isCancelled
                 ? "\(NoahDate.text(item.nextChargeDate)) 到期,不再扣款"
                 : "下次扣款 \(NoahDate.text(item.nextChargeDate))・\(item.paymentMethod)")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
            HStack(spacing: 10) {
                Button("編輯") { editing = item }
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                if item.recordToExpense && !item.isCancelled {
                    Button("記到天天記帳") {
                        statusMessage = store.recordChargeToExpense(item)
                            ? "已記到天天記帳"
                            : "這一期已經記過了,不重複記"
                    }
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                }
            }
        }
        .padding(14)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).stroke(Theme.soft, lineWidth: 1)
        }
        .opacity(item.isCancelled ? 0.65 : 1)
    }

    private var importConfirm: some View {
        NavigationStack {
            List {
                ForEach(importedPreview) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(.headline)
                        Text("NT$ \(Int(item.amount.rounded()))・\(item.cycle.rawValue)・\(NoahDate.text(item.nextChargeDate))\(item.isCancelled ? "・已取消" : "")")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            .navigationTitle("確認匯入")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingImportConfirm = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("匯入") {
                        let count = store.mergeImported(importedPreview)
                        statusMessage = "已更新 \(count) 筆訂閱"
                        showingImportConfirm = false
                    }
                }
            }
        }
    }

    private var shortcutGuide: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("建立「更新訂閱」捷徑")
                    .font(.title3.bold())
                    .foregroundStyle(Theme.pink)
                Text("只要建立一次。之後在這頁點「更新訂閱」,就會自動跳到訂閱頁、截圖辨識、跳回諾雅方舟更新。")
                    .foregroundStyle(Theme.text)
                ForEach(Array(guideSteps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(index + 1)")
                            .font(.headline.bold())
                            .foregroundStyle(Theme.cream)
                            .frame(width: 26, height: 26)
                            .background(Theme.pink)
                            .clipShape(Circle())
                        Text(step)
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Button {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    PinkButtonLabel(title: "打開捷徑 App", systemImage: "wand.and.stars")
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
    }

    private var guideSteps: [String] {
        [
            "打開捷徑 App,點右上角 + 新增捷徑",
            "加入動作「打開 URL」,填 itms-apps://apps.apple.com/account/subscriptions",
            "加入動作「等待」,設 2 秒,讓訂閱頁載入",
            "加入動作「截圖」",
            "加入動作「從影像擷取文字」",
            "加入動作「匯入訂閱」(諾雅方舟的動作),把擷取到的文字傳給它",
            "捷徑名稱改成「更新訂閱」,按完成",
            "回到諾雅方舟這頁,點「更新訂閱」就會自動執行",
        ]
    }

    private func runUpdateShortcut() {
        let name = "更新訂閱".addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? "更新訂閱"
        guard let url = URL(string: "shortcuts://run-shortcut?name=\(name)") else {
            showingShortcutGuide = true
            return
        }
        UIApplication.shared.open(url) { success in
            if !success {
                Task { @MainActor in showingShortcutGuide = true }
            }
        }
    }

    private func importScreenshot(_ item: PhotosPickerItem?) async {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        let text = await SubscriptionTextParser.recognizeText(in: image)
        let parsed = SubscriptionTextParser.parse(text)
        await MainActor.run {
            if parsed.isEmpty {
                statusMessage = "截圖裡讀不到訂閱,請截設定裡的訂閱項目頁再試"
            } else {
                importedPreview = parsed
                showingImportConfirm = true
            }
        }
    }
}

struct SubscriptionEditorView: View {
    let item: SubscriptionItem?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amountText = ""
    @State private var cycle: SubscriptionCycle = .monthly
    @State private var nextChargeDate = Date()
    @State private var paymentMethod = "Apple"
    @State private var isTrial = false
    @State private var trialEndDate = Date()
    @State private var isCancelled = false
    @State private var recordToExpense = false

    var body: some View {
        NavigationStack {
            Form {
                Section("訂閱") {
                    TextField("名稱,例如 iCloud+", text: $name)
                    TextField("金額", text: $amountText)
                        .keyboardType(.decimalPad)
                    Picker("週期", selection: $cycle) {
                        ForEach(SubscriptionCycle.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    BilingualDateTimePicker(title: "下次扣款日", date: $nextChargeDate,
                                           showsTime: false)
                    TextField("付款方式,例如 Apple、信用卡", text: $paymentMethod)
                }
                Section("狀態") {
                    Toggle("試用中", isOn: $isTrial)
                    if isTrial {
                        BilingualDateTimePicker(title: "試用到期日", date: $trialEndDate,
                                               showsTime: false)
                    }
                    Toggle("已取消 (到期不再扣款)", isOn: $isCancelled)
                    Toggle("扣款可記到天天記帳", isOn: $recordToExpense)
                }
                if let item {
                    Section {
                        Button("刪除", role: .destructive) {
                            SubscriptionStore.shared.delete(item)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(item == nil ? "新增訂閱" : "編輯訂閱")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard let item else { return }
                name = item.name
                amountText = String(Int(item.amount.rounded()))
                cycle = item.cycle
                nextChargeDate = item.nextChargeDate
                paymentMethod = item.paymentMethod
                isTrial = item.isTrial
                trialEndDate = item.trialEndDate ?? Date()
                isCancelled = item.isCancelled
                recordToExpense = item.recordToExpense
            }
        }
    }

    private func save() {
        var saved = item ?? SubscriptionItem(name: name, amount: 0)
        saved.name = name.trimmingCharacters(in: .whitespaces)
        saved.amount = Double(amountText) ?? 0
        saved.cycle = cycle
        saved.nextChargeDate = nextChargeDate
        saved.paymentMethod = paymentMethod
        saved.isTrial = isTrial
        saved.trialEndDate = isTrial ? trialEndDate : nil
        saved.isCancelled = isCancelled
        saved.recordToExpense = recordToExpense
        SubscriptionStore.shared.requestNotificationPermission()
        SubscriptionStore.shared.upsert(saved)
        dismiss()
    }
}

// MARK: - 小工具摘要 (App 寫入 App Group,widget 讀)

enum WidgetSummaryWriter {
    static let suiteName = "group.tw.naicha.lockphoto"
    static let summaryKey = "noah.widget.summaries.v1"
    private static var lastRefresh = Date.distantPast
    private static var isRefreshing = false

    static func refresh(force: Bool = false) {
        // 防重入:buildSummaries 會存取各 store 的 shared,
        // 若某 store 初始化途中觸發 refresh,遞迴進來直接跳過。
        guard !isRefreshing else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastRefresh) > 2 else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        lastRefresh = now
        let summaries = buildSummaries()
        if let defaults = UserDefaults(suiteName: suiteName),
           let data = try? JSONEncoder().encode(summaries) {
            defaults.set(data, forKey: summaryKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func buildSummaries() -> [String: [String]] {
        let calendar = Calendar.current
        let home = HomeConfigStore.shared
        var result: [String: [String]] = [:]

        let habits = HabitStore.shared
        result["habit"] = habits.habits.isEmpty
            ? ["還沒有習慣"]
            : ["今日完成 \(habits.todayDoneCount)/\(habits.todayTotalCount)"]
                + habits.todayHabits.prefix(4).map {
                    "\($0.isChecked(on: Date()) ? "已打卡" : "未打卡") \($0.name)"
                }

        if home.showPeriodCardOnHome {
            let records = decode([PeriodRecord].self, key: "noah.period.v1") ?? []
            if let last = records.map(\.startDate).max() {
                let starts = records.map(\.startDate).sorted()
                var cycle = 28
                if starts.count >= 2 {
                    let gaps = zip(starts.dropFirst(), starts).map {
                        calendar.dateComponents([.day], from: $1, to: $0).day ?? 28
                    }.filter { $0 > 0 }
                    if !gaps.isEmpty {
                        cycle = Int((Double(gaps.reduce(0, +))
                            / Double(gaps.count)).rounded())
                    }
                }
                let next = calendar.date(byAdding: .day, value: cycle, to: last) ?? last
                let days = calendar.dateComponents(
                    [.day], from: calendar.startOfDay(for: Date()),
                    to: calendar.startOfDay(for: next)).day ?? 0
                result["period"] = [days > 0 ? "預計 \(days) 天後來"
                    : days == 0 ? "預計今天來" : "已晚 \(abs(days)) 天",
                    "下次預計 \(NoahDate.text(next))"]
            } else {
                result["period"] = ["還沒有紀錄"]
            }
        } else {
            result["period"] = ["經期紀錄與預測"]
        }

        let notes = decode([NoteItem].self, key: "noah.notes.v1") ?? []
        result["notes"] = ["共 \(notes.count) 篇記事"]
            + notes.sorted { $0.updatedAt > $1.updatedAt }.prefix(4).map {
                $0.title.isEmpty ? "未命名記事" : $0.title
            }

        var diaryLine = "每天一頁，照片和文字"
        if case .loaded(let data) = SecureStore.loadEncryptedOrLegacyPlaintext(
            forKey: "noah.diary.v1",
            isValidPlaintext: {
                (try? JSONDecoder().decode([DiaryEntry].self, from: $0)) != nil
            }),
           let entries = try? JSONDecoder().decode([DiaryEntry].self, from: data) {
            let wrote = entries.contains {
                calendar.isDateInToday($0.date)
                    && (!$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || !$0.imageFiles.isEmpty)
            }
            diaryLine = wrote ? "今天已寫" : "今天還沒寫"
        }
        result["diary"] = [diaryLine]

        let expenses = decode([ExpenseItem].self, key: "noah.expenses.v1") ?? []
        let monthItems = expenses.filter {
            calendar.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }
        if home.showBalanceCardOnHome {
            let balance = monthItems.reduce(0.0) {
                $0 + ($1.isIncome ? $1.amount : -$1.amount)
            }
            let income = monthItems.filter(\.isIncome).reduce(0.0) { $0 + $1.amount }
            let spending = monthItems.filter { !$0.isIncome }
                .reduce(0.0) { $0 + $1.amount }
            result["expense"] = ["本月結餘 NT$ \(Int(balance.rounded()))",
                                 "收入 NT$ \(Int(income.rounded()))",
                                 "支出 NT$ \(Int(spending.rounded()))"]
        } else {
            result["expense"] = ["本月記了 \(monthItems.count) 筆"]
        }

        let shopping = decode([ShoppingItem].self, key: "noah.shopping.v1") ?? []
        let pending = shopping.filter { !$0.isBought }
        result["shopping"] = pending.isEmpty
            ? ["都買完了"]
            : ["還有 \(pending.count) 樣沒買"] + pending.prefix(5).map(\.name)

        let inventory = decode([InventoryItem].self, key: "noah.inventory.v1") ?? []
        let low = inventory.filter { $0.quantity <= $0.lowThreshold }
        result["inventory"] = low.isEmpty
            ? ["庫存都夠"]
            : ["\(low.count) 樣快沒了"]
                + low.prefix(5).map { "\($0.name) 剩 \($0.quantity)\($0.unit)" }

        if let start = CarrierNotificationScheduler.lastStartDate() {
            let expiry = start.addingTimeInterval(
                CarrierNotificationScheduler.cardLifetime)
            result["carrier"] = expiry > Date()
                ? ["鎖屏顯示中", "還剩 \(Int(expiry.timeIntervalSinceNow / 60)) 分鐘"]
                : ["鎖屏卡已消失"]
        } else {
            result["carrier"] = [SharedStore.loadImage() == nil
                ? "還沒設定圖片" : "鎖屏顯示已設定"]
        }

        result["album"] = ["找重複、截圖、大檔案"]

        let milestones = MilestoneStore.shared.items.sorted {
            $0.nextOccurrence(onOrAfter: Date())
                < $1.nextOccurrence(onOrAfter: Date())
        }
        result["milestones"] = milestones.isEmpty
            ? ["還沒有紀念日"]
            : milestones.prefix(5).map {
                "\($0.name) \($0.displayText(on: Date()))"
            }

        let subscriptions = SubscriptionStore.shared
        let active = subscriptions.items.filter { !$0.isCancelled }
            .sorted { $0.nextChargeDate < $1.nextChargeDate }
        result["subscriptions"] =
            ["每月 NT$ \(Int(subscriptions.monthlyTotal.rounded()))"]
            + active.prefix(4).map {
                "\($0.name) \(NoahDate.text($0.nextChargeDate)) 扣款"
            }

        return result
    }
}
