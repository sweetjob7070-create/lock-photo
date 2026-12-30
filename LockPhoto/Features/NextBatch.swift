import PhotosUI
import SwiftUI
import UserNotifications
import Vision
import WebKit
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
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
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
    /// 單一 sheet 狀態:同一畫面掛多個 .sheet 會互相擋住,只留一個。
    private enum ActiveSheet: Identifiable {
        case new
        case edit(MilestoneItem)
        var id: String {
            switch self {
            case .new: return "new"
            case .edit(let item): return "edit-\(item.id.uuidString)"
            }
        }
    }
    @State private var activeSheet: ActiveSheet?

    private var sortedItems: [MilestoneItem] {
        store.items.sorted {
            $0.nextOccurrence(onOrAfter: Date()) < $1.nextOccurrence(onOrAfter: Date())
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.items.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "calendar.badge.heart")
                            .font(.system(size: 44))
                            .foregroundStyle(Theme.muted)
                        Text("還沒有倒數紀念")
                            .font(.headline)
                            .foregroundStyle(Theme.pink)
                        Text("點下面新增,例如生日、繳費日、旅行。")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                    ForEach(sortedItems) { item in
                        Button { activeSheet = .edit(item) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.isCountdown
                                      ? "hourglass" : "calendar.badge.heart")
                                    .foregroundStyle(Theme.pink)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.headline)
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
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
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .layoutPriority(1)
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
                Button { activeSheet = .new } label: {
                    PinkButtonLabel(title: "新增倒數紀念", systemImage: "plus")
                }
            }
            .padding()
        }
        .creamPage(title: "倒數紀念")
        .helpHint(id: "milestones",
                  text: "這裡和今日片段、時光手帳裡的是同一份資料,在哪邊新增或修改,三邊都會同步。")
        .task { await MilestoneCalendarSync.importAndSyncAll() }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .new:
                MilestoneEditorView(item: nil, defaultDay: Date())
            case .edit(let item):
                MilestoneEditorView(item: item, defaultDay: Date())
            }
        }
    }
}

// MARK: - 訂閱管理

enum SubscriptionCycle: String, Codable, CaseIterable {
    case daily = "每天"
    case weekly = "每週"
    case biweekly = "每雙週"
    case monthly = "每月"
    case bimonthly = "每雙月"
    case quarterly = "每季"
    case halfYearly = "每半年"
    case yearly = "每年"
    case biennial = "每雙年"
    case triennial = "每三年"

    /// 一個週期約幾個月,攤算月平均用。
    var months: Double {
        switch self {
        case .daily: return 12.0 / 365.0
        case .weekly: return 12.0 / 52.0
        case .biweekly: return 24.0 / 52.0
        case .monthly: return 1
        case .bimonthly: return 2
        case .quarterly: return 3
        case .halfYearly: return 6
        case .yearly: return 12
        case .biennial: return 24
        case .triennial: return 36
        }
    }

    /// 金額後面的單位,例如 NT$90/月、$890.00/年。
    var unitText: String {
        switch self {
        case .daily: return "天"
        case .weekly: return "週"
        case .biweekly: return "雙週"
        case .monthly: return "月"
        case .bimonthly: return "雙月"
        case .quarterly: return "季"
        case .halfYearly: return "半年"
        case .yearly: return "年"
        case .biennial: return "雙年"
        case .triennial: return "三年"
        }
    }

    /// 以天推算的週期(天/週/雙週)的間隔天數,其餘為 nil。
    var dayInterval: Int? {
        switch self {
        case .daily: return 1
        case .weekly: return 7
        case .biweekly: return 14
        default: return nil
        }
    }

    /// 以月推算的週期(月/雙月/季/半年/年/雙年/三年)的間隔月數,其餘為 nil。
    var monthInterval: Int? {
        switch self {
        case .monthly: return 1
        case .bimonthly: return 2
        case .quarterly: return 3
        case .halfYearly: return 6
        case .yearly: return 12
        case .biennial: return 24
        case .triennial: return 36
        default: return nil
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
    // Optional so subscriptions saved before these fields existed still decode.
    var plan: String?
    var currency: String?
    /// 週期是否來自明確單位(價格的 /年、每雙週、方案的年繳,或編輯頁手選),
    /// 而不是無單位時的預設每月。重新匯入合併時,明確單位即使沒帶金額
    /// 也要更新週期,修正舊版把 $890.00/年 誤存成每月的錯誤。
    var cycleIsExplicit: Bool?

    /// 解析不到日期時用的哨兵值,合併時不會蓋掉既有日期,畫面顯示日期未知。
    static let unknownChargeDate = Date(timeIntervalSince1970: 0)

    /// 單筆訂閱金額上限,和收入金額一致 (IncomeMoney.maxAmount);
    /// 超過視為誤輸入/誤解析,不存入也不顯示成天文數字。
    static var maxAmount: Double { IncomeMoney.maxAmount }

    var monthlyAmount: Double { IncomeMoney.clamped(amount) / cycle.months }

    /// 該月實際扣款次數:以 nextChargeDate 為錨點,依週期往前後推算
    /// 落在該月的扣款日。年繳只在扣款月扣一次全額,月繳每月一次,
    /// 週繳/雙週/天繳數該月實際次數;沒取消就一直往後推,往後每月非零。
    /// 已取消的 nextChargeDate 是到期日:到期日當天與之後不扣款,
    /// 只算到期前已扣的那幾次。試用中的第一次扣款在 nextChargeDate,
    /// 之前不算。日期未知無法推算,次數回 0(金額改用月攤算,見下)。
    func chargeCount(inMonthContaining target: Date,
                     calendar: Calendar = .current) -> Int {
        guard amount > 0, hasKnownChargeDate else { return 0 }
        let targetComponents = calendar.dateComponents([.year, .month], from: target)
        guard let monthStart = calendar.date(from: targetComponents),
              let nextMonthStart = calendar.date(
                byAdding: .month, value: 1, to: monthStart) else { return 0 }
        let anchor = calendar.startOfDay(for: nextChargeDate)
        func isCountable(_ charge: Date) -> Bool {
            // 試用:錨點是試用到期後的第一次扣款,之前還沒扣過。
            if isTrial, charge < anchor { return false }
            // 已取消:錨點是到期日,到期當天起不再扣款。
            if isCancelled, charge >= anchor { return false }
            return true
        }
        if let dayInterval = cycle.dayInterval {
            // 扣款日 = anchor + k * dayInterval,找第一個 >= 該月 1 日的 k。
            let delta = calendar.dateComponents(
                [.day], from: anchor, to: monthStart).day ?? 0
            // ceil(delta / dayInterval);負數時 Swift 整數除法往零截斷即 ceil。
            var k = delta >= 0 ? (delta + dayInterval - 1) / dayInterval
                               : delta / dayInterval
            var count = 0
            while count <= 62,
                  let charge = calendar.date(
                    byAdding: .day, value: k * dayInterval, to: anchor),
                  charge < nextMonthStart {
                if charge >= monthStart, isCountable(charge) { count += 1 }
                k += 1
            }
            return count
        }
        if let monthInterval = cycle.monthInterval {
            let anchorComponents = calendar.dateComponents(
                [.year, .month, .day], from: anchor)
            guard let anchorYear = anchorComponents.year,
                  let anchorMonth = anchorComponents.month,
                  let anchorDay = anchorComponents.day,
                  let targetYear = targetComponents.year,
                  let targetMonth = targetComponents.month else { return 0 }
            let monthDiff = (targetYear - anchorYear) * 12
                + (targetMonth - anchorMonth)
            guard monthDiff % monthInterval == 0 else { return 0 }
            // 錨點日超過該月天數(例如 31 日遇到 2 月)夾到月底,仍在該月扣。
            let daysInMonth = calendar.range(
                of: .day, in: .month, for: monthStart)?.count ?? 28
            var chargeComponents = DateComponents()
            chargeComponents.year = targetYear
            chargeComponents.month = targetMonth
            chargeComponents.day = min(anchorDay, daysInMonth)
            guard let charge = calendar.date(from: chargeComponents) else {
                return 0
            }
            return isCountable(charge) ? 1 : 0
        }
        return 0
    }

    /// 該月實際扣款金額 = 次數 * 每期金額。日期未知無法推算扣款月,
    /// 退回月攤算金額(已取消且日期未知則不算),避免整筆消失。
    func chargedAmount(inMonthContaining target: Date,
                       calendar: Calendar = .current) -> Double {
        guard amount > 0 else { return 0 }
        guard hasKnownChargeDate else {
            return isCancelled ? 0 : monthlyAmount
        }
        return IncomeMoney.clamped(
            Double(chargeCount(inMonthContaining: target,
                               calendar: calendar))
                * IncomeMoney.clamped(amount))
    }

    /// 該月攤算金額 (使用者定案的算法):年繳除 12、雙年除 24、
    /// 季除 3、週乘 52/12 等,每月都算一份,不是扣款月才全額。
    /// 已取消的到期日之前照算 (還在用),到期日所在月份之後不算;
    /// 試用中第一次扣款月份之前不算。日期未知的已取消無法判斷
    /// 到期,不算;其餘日期未知照攤算。
    func proratedAmount(inMonthContaining target: Date,
                        calendar: Calendar = .current) -> Double {
        guard amount > 0 else { return 0 }
        let targetComponents = calendar.dateComponents([.year, .month],
                                                       from: target)
        guard let monthStart = calendar.date(from: targetComponents),
              let nextMonthStart = calendar.date(
                byAdding: .month, value: 1, to: monthStart)
        else { return monthlyAmount }
        if isCancelled {
            guard hasKnownChargeDate else { return 0 }
            // 到期日是 nextChargeDate:該月 1 日已達到期日就不算,
            // 到期日還在該月內 (或之後) 照算這一個月。
            if monthStart >= calendar.startOfDay(for: nextChargeDate) {
                return 0
            }
        }
        if isTrial, hasKnownChargeDate,
           nextMonthStart <= calendar.startOfDay(for: nextChargeDate) {
            return 0
        }
        return monthlyAmount
    }

    var hasKnownChargeDate: Bool {
        nextChargeDate.timeIntervalSince1970 > 86_400
    }

    /// 例如 NT$90、$2.99;金額未知(列表頁沒有價格)顯示金額未知。
    var amountText: String {
        let safe = IncomeMoney.clamped(amount)
        guard safe > 0 else { return "金額未知" }
        let symbol = currency ?? "NT$"
        if safe == safe.rounded() {
            // 不用 Int() 轉換:舊資料若有超大金額不會溢位閃退。
            return "\(symbol)\(String(format: "%.0f", safe.rounded()))"
        }
        return String(format: "%@%.2f", symbol, safe)
    }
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

    /// 當月總額依週期攤算 (見 totalProrated)。
    var monthlyTotal: Double {
        totalProrated(inMonthContaining: Date())
    }

    /// 指定月份攤算總額:每筆依週期攤到每月 (年/12、雙年/24、
    /// 三年/36、半年/6、季/3、雙月/2、月/1、雙週/週/天依
    /// cycle.months 換算),往後每個月的總額都這樣算,訂閱沒清
    /// 就不是零;已取消到期後不算 (SubscriptionItem.proratedAmount)。
    func totalProrated(inMonthContaining target: Date) -> Double {
        items.reduce(0) { $0 + $1.proratedAmount(inMonthContaining: target) }
    }

    /// 指定月份計入攤算的訂閱筆數。
    func proratedItemCount(inMonthContaining target: Date) -> Int {
        items.filter { $0.proratedAmount(inMonthContaining: target) > 0 }.count
    }

    func upsert(_ item: SubscriptionItem) {
        var item = item
        item.amount = IncomeMoney.clamped(item.amount)
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
    }

    func delete(_ item: SubscriptionItem) {
        items.removeAll { $0.id == item.id }
    }

    /// 匯入合併:詳情頁匯入合併到同名訂閱,不重複新增。
    /// 合併鍵放寬(SubscriptionTextParser.isSameSubscription):
    /// 同名、或方案包含名稱(詳情頁方案黏著 App 名)、
    /// 或同到期日+同方案,都視為同一筆;金額/週期/日期/取消狀態
    /// 更新到既有筆。解析不到的金額(0)與日期(哨兵值)不蓋既有資料。
    /// 既有重複垃圾筆一併清掉:單字母名、未命名、App內購買直接移除
    /// (能對到既有筆時先把金額/日期併過去);方案以名稱開頭黏連的,
    /// 先剝掉名稱前綴再合併,重複筆因此消失、唯一一筆則保留清洗後的方案。
    /// 回傳實際合併/新增筆數。
    @discardableResult
    func mergeImported(_ imported: [SubscriptionItem]) -> Int {
        let unique = SubscriptionTextParser.deduplicated(imported)
        guard !unique.isEmpty else { return 0 }
        // 先整理既有清單:清垃圾名、剝方案黏連前綴、合併重複筆。
        var updated: [SubscriptionItem] = []
        var junk: [SubscriptionItem] = []
        for existing in items {
            if SubscriptionTextParser.isJunkName(existing.name) {
                junk.append(existing)
                continue
            }
            let cleaned = SubscriptionTextParser.cleanedPlan(existing)
            if let index = SubscriptionTextParser.matchIndex(
                in: updated, for: cleaned) {
                // 重複筆併入第一筆:金額/日期以重複筆帶的為準更新,
                // 解析不到的欄位(金額 0、日期未知)不會蓋掉既有資料。
                SubscriptionTextParser.applyImported(
                    cleaned, to: &updated[index])
            } else {
                updated.append(cleaned)
            }
        }
        // 垃圾名筆若能對到既有筆(方案含名稱/同到期日+同方案),
        // 把它帶的金額/日期併過去再丟棄;對不到就直接清掉。
        for item in junk {
            if let index = SubscriptionTextParser.matchIndex(
                in: updated, for: item) {
                SubscriptionTextParser.applyImported(item, to: &updated[index])
            }
        }
        var mergedCount = 0
        for incoming in unique {
            if let index = SubscriptionTextParser.matchIndex(
                in: updated, for: incoming) {
                SubscriptionTextParser.applyImported(
                    incoming, to: &updated[index])
                mergedCount += 1
            } else if !SubscriptionTextParser.isJunkName(incoming.name) {
                updated.append(SubscriptionTextParser.cleanedPlan(incoming))
                mergedCount += 1
            }
            // 垃圾名又對不到任何既有筆的匯入筆:丟棄,不新增。
        }
        items = updated
        return mergedCount
    }

    /// 網頁匯入專用。列表頁(多筆)以這次「訂閱中」清單為準:
    /// 之前誤匯入的未啟用 Apple 筆清掉,對得到的既有 Apple 筆保留
    /// 原筆合併更新(不換 id),非 Apple 付款的手動筆保留。
    /// 詳情頁通常只有一筆:只合併更新那一筆,不清掉其他訂閱。
    @discardableResult
    func replaceAppleImported(_ imported: [SubscriptionItem]) -> Int {
        let unique = SubscriptionTextParser.deduplicated(imported)
        guard !unique.isEmpty else { return 0 }
        if unique.count == 1 {
            return mergeImported(unique)
        }
        items = items.filter { existing in
            existing.paymentMethod != "Apple"
                || unique.contains {
                    SubscriptionTextParser.isSameSubscription(existing, $0)
                }
        }
        return mergeImported(unique)
    }

    /// 手動把一筆扣款記到天天記帳,同一扣款日不重複記。
    func recordChargeToExpense(_ item: SubscriptionItem) -> Bool {
        // 扣款日未知時不能記:不然會記到哨兵日期 (1970 年)。
        guard item.hasKnownChargeDate,
              let index = items.firstIndex(where: { $0.id == item.id }) else { return false }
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
            amount: IncomeMoney.clamped(item.amount), isIncome: false,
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
            for item in current where !item.isCancelled && item.hasKnownChargeDate {
                Self.schedule(
                    id: "noah.subscription.charge.\(item.id.uuidString)",
                    title: "訂閱快扣款了",
                    body: "\(item.name) 將在 \(NoahDate.text(item.nextChargeDate)) 扣款 \(item.amountText)",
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

// MARK: 訂閱文字解析 (截圖 OCR / 捷徑傳入文字 / 網頁登入匯入共用)
//
// 照 Apple 訂閱詳情頁格式:第一行 App 名,第二行方案名,接著金額週期
// (「每年 $3,390.00」「每月 $90」,也吃 NT$90/月 這種寫法),最後
// 「續訂日期:2027年12月19日」;已取消則是「將於2027年12月19日到期」。
// 詳情頁下方的「App內購買」「取消訂閱」「若現在取消...」等行一律過濾,
// 名稱只取第一個有效行,不產生未命名/App內購買/+100 這類垃圾名稱。
// 多筆詳情以 --- 分隔,例如:
//   iCloud+
//   iCloud+ 200 GB 儲存空間方案
//   每月 $90
//   續訂日期:2026年1月1日
//   取消訂閱
//   ---
//   YouTube Premium
//   個人方案
//   每月 $179
//   將於2026年1月1日到期
// 列表頁(名稱+方案+續訂日期,通常沒有金額)也要能解析:
//   有效
//   iCloud+
//   iCloud+ 200 GB
//   續訂日期:2026年1月1日
//   Apple Music
//   個人方案
//   續訂日期:2026年1月15日

enum SubscriptionTextParser {
    /// 解析整段文字(可含 --- 分隔的多筆詳情,或單張列表/詳情截圖)。
    static func parse(_ text: String) -> [SubscriptionItem] {
        let chunks = splitChunks(text)
        var results: [SubscriptionItem] = []
        for chunk in chunks {
            results.append(contentsOf: parseChunk(chunk))
        }
        return deduplicated(results)
    }

    /// 同一筆訂閱的判定(合併鍵放寬):同名、或方案包含名稱
    /// (詳情頁方案黏著 App 名,例如名稱 Netflix、方案 Netflix個人方案;
    /// 或名稱變單字母、方案才是 Netflix個人方案)、
    /// 或同到期日+同方案,都視為同一筆。
    static func isSameSubscription(
        _ a: SubscriptionItem, _ b: SubscriptionItem) -> Bool {
        matchScore(a, b) != nil
    }

    /// 符合程度,越高越優先合併;nil 表示不同筆。
    private static func matchScore(
        _ a: SubscriptionItem, _ b: SubscriptionItem) -> Int? {
        let nameA = normalizedKey(a.name)
        let nameB = normalizedKey(b.name)
        let planA = normalizedKey(a.plan ?? "")
        let planB = normalizedKey(b.plan ?? "")
        if !nameA.isEmpty, nameA == nameB,
           !isJunkName(a.name), !isJunkName(b.name) {
            return (!planA.isEmpty && planA == planB) ? 100 : 80
        }
        if planContainsName(planKey: planA, nameKey: nameB)
            || planContainsName(planKey: planB, nameKey: nameA) {
            return 60
        }
        if a.hasKnownChargeDate, b.hasKnownChargeDate,
           Calendar.current.isDate(a.nextChargeDate,
                                   inSameDayAs: b.nextChargeDate),
           !planA.isEmpty, !planB.isEmpty,
           planA == planB
            || (min(planA.count, planB.count) >= 3
                && (planA.contains(planB) || planB.contains(planA))) {
            return 40
        }
        return nil
    }

    private static func planContainsName(planKey: String, nameKey: String) -> Bool {
        // 名稱太短(單字母垃圾名)不拿來比對,避免誤合併。
        nameKey.count >= 2 && !planKey.isEmpty && planKey.contains(nameKey)
    }

    /// 在清單裡找最符合的同一筆(同名優先於方案含名稱,
    /// 再優先於同到期日+同方案)。
    static func matchIndex(
        in items: [SubscriptionItem], for item: SubscriptionItem) -> Int? {
        var best: (index: Int, score: Int)?
        for (index, existing) in items.enumerated() {
            guard let score = matchScore(existing, item) else { continue }
            if best == nil || score > best!.score {
                best = (index, score)
            }
        }
        return best?.index
    }

    /// 方案以名稱開頭黏連(名稱 Netflix、方案 Netflix個人方案)。
    static func isPlanStuckToName(name: String, plan: String?) -> Bool {
        let nameKey = normalizedKey(name)
        let planKey = normalizedKey(plan ?? "")
        return nameKey.count >= 2 && planKey.count > nameKey.count
            && planKey.hasPrefix(nameKey)
    }

    /// 剝掉方案開頭黏連的名稱:Netflix個人方案 -> 個人方案。
    /// 方案只剩名稱本身時回 nil;沒有黏連時原樣回傳。
    static func strippedPlan(plan: String, name: String) -> String? {
        guard isPlanStuckToName(name: name, plan: plan)
                || normalizedKey(plan) == normalizedKey(name),
              normalizedKey(name).count >= 2 else {
            return plan
        }
        // 逐字對掉名稱的字母/數字,中間的空白與符號(iCloud+ 的 +)跳過。
        var remaining = Array(normalizedKey(name))
        var index = plan.startIndex
        while index < plan.endIndex, !remaining.isEmpty {
            let character = plan[index]
            if character.isLetter || character.isNumber {
                guard character.lowercased() == String(remaining[0]) else {
                    return plan
                }
                remaining.removeFirst()
            }
            index = plan.index(after: index)
        }
        guard remaining.isEmpty else { return plan }
        let rest = String(plan[index...]).trimmingCharacters(
            in: CharacterSet(charactersIn: " :・-–—+"))
        return rest.isEmpty ? nil : rest
    }

    /// 清洗方案黏連:方案以名稱開頭時剝掉名稱前綴,空方案清成 nil。
    static func cleanedPlan(_ item: SubscriptionItem) -> SubscriptionItem {
        var copy = item
        guard let plan = item.plan?
            .trimmingCharacters(in: .whitespaces), !plan.isEmpty else {
            copy.plan = nil
            return copy
        }
        copy.plan = strippedPlan(plan: plan, name: item.name)
        return copy
    }

    /// 把匯入筆的資料更新到既有筆:名稱(垃圾名不蓋)、方案(先剝黏連)、
    /// 金額/週期/幣別、扣款/到期日、已取消與試用狀態。
    /// 金額 0 與日期未知不蓋既有資料。
    static func applyImported(
        _ incoming: SubscriptionItem, to existing: inout SubscriptionItem) {
        let existingName = existing.name
        if !isJunkName(incoming.name) {
            existing.name = incoming.name
        }
        if let plan = cleanedPlan(incoming).plan,
           let stripped = strippedPlan(plan: plan, name: existingName),
           !stripped.isEmpty {
            existing.plan = stripped
        }
        if incoming.amount > 0 {
            existing.amount = IncomeMoney.clamped(incoming.amount)
            // 帶金額的匯入筆週期以這次解析為準($890.00/年 是每年,
            // 不是舊版誤存的每月),重新匯入就修正舊錯誤。
            existing.cycle = incoming.cycle
            existing.cycleIsExplicit = incoming.cycleIsExplicit
            if let currency = incoming.currency {
                existing.currency = currency
            }
        } else if incoming.cycleIsExplicit == true {
            // 沒帶金額但有明確單位(例如只有「每年」一行):只更新週期,
            // 金額保留既有的;無單位的預設每月不拿來蓋既有週期。
            existing.cycle = incoming.cycle
            existing.cycleIsExplicit = true
        }
        if incoming.hasKnownChargeDate {
            existing.nextChargeDate = incoming.nextChargeDate
        }
        existing.isCancelled = incoming.isCancelled
        if incoming.isTrial {
            existing.isTrial = true
            existing.trialEndDate = incoming.trialEndDate
                ?? (incoming.hasKnownChargeDate ? incoming.nextChargeDate : nil)
        }
    }

    /// 匯入清單內部去重:同一筆判定同 isSameSubscription,
    /// 後者非空欄位蓋前者。垃圾名筆(單字母/未命名/App內購買)
    /// 能對到清單內的正常筆時併過去;對不到但帶著方案的先保留,
    /// 讓 mergeImported 能用方案含名稱/同到期日+同方案對到既有訂閱
    /// (詳情頁單獨匯入時清單裡只有它自己),合併不到才丟棄,
    /// 不會新增成重複垃圾筆。沒方案的垃圾名筆直接丟棄。
    static func deduplicated(_ items: [SubscriptionItem]) -> [SubscriptionItem] {
        var result: [SubscriptionItem] = []
        // 先放正常名筆,垃圾名筆才有對象可併。
        let ordered = items.filter { !isJunkName($0.name) }
            + items.filter { isJunkName($0.name) }
        for item in ordered {
            if let index = matchIndex(in: result, for: item) {
                applyImported(item, to: &result[index])
            } else if !isJunkName(item.name)
                        || normalizedKey(item.plan ?? "").count >= 2 {
                result.append(cleanedPlan(item))
            }
        }
        return result
    }

    /// 比對用:小寫、去掉空白與符號(iCloud+ 與 iCloud + 視為同名)。
    static func normalizedKey(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    // MARK: 分段

    private static func splitChunks(_ text: String) -> [String] {
        let normalized = normalizeFullWidth(text)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        // 一整行 --- (3 個以上 -) 是分隔線
        if let regex = try? NSRegularExpression(
            pattern: #"(?m)^[ \t]*-{3,}[ \t]*$"#) {
            let matches = regex.matches(
                in: normalized,
                range: NSRange(normalized.startIndex..., in: normalized))
            if !matches.isEmpty {
                var chunks: [String] = []
                var cursor = normalized.startIndex
                for match in matches {
                    guard let range = Range(match.range, in: normalized) else {
                        continue
                    }
                    chunks.append(String(normalized[cursor..<range.lowerBound]))
                    cursor = range.upperBound
                }
                chunks.append(String(normalized[cursor...]))
                return chunks.filter {
                    !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
            }
        }
        // 保險:--- 沒有獨立成行時也切
        if normalized.contains("---") {
            return normalized.components(separatedBy: "---").filter {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }
        return [normalized]
    }

    private static func parseChunk(_ chunk: String) -> [SubscriptionItem] {
        // 只匯入「訂閱中」區:未啟用/已過期區之後的筆數一律不抓。
        // Apple 網頁列表是「訂閱中」在前、「未啟用」在後。
        var lines = cleanedLines(chunk)
        if let cut = lines.firstIndex(where: { isInactiveSectionHeader($0) }) {
            lines = Array(lines[..<cut])
        }
        guard !lines.isEmpty else { return [] }
        // 多個續訂/到期行 = 列表頁,逐筆切;只有一個 = 詳情頁整段解析,
        // 詳情頁下方的其他方案選項價格才不會被當成新訂閱。
        let renewalLines = lines.filter {
            !isButtonOrSettingLine($0) && !isJunkLine($0)
                && isRenewalStatusLine($0)
        }.count
        if renewalLines > 1 {
            return parseList(lines)
        }
        if let item = parseDetail(lines) {
            return [item]
        }
        return parseList(lines)
    }

    // MARK: 草稿

    private struct Draft {
        var name: String?
        var planLines: [String] = []
        var amount: Double = 0
        var currency: String?
        var cycle: SubscriptionCycle = .monthly
        var cycleIsExplicit = false
        var hasPrice = false
        var date: Date?
        var isCancelled = false
        var isTrial = false

        mutating func addText(_ rawLine: String) {
            let line = SubscriptionTextParser.cleanNameOrPlan(rawLine)
            // 名稱取第一個有效行:垃圾行(App內購買/未命名/+100/若現在取消...)
            // 與純週期字(每年/每月)永遠不當名稱或方案。
            guard !line.isEmpty,
                  !SubscriptionTextParser.isNoise(line),
                  SubscriptionTextParser.cycleOnlyLine(line) == nil else {
                return
            }
            if name == nil {
                name = line
            } else if SubscriptionTextParser.normalizedKey(line)
                        == SubscriptionTextParser.normalizedKey(name ?? "") {
                return // 名稱重複出現(導覽列標題+大標題)
            } else if line.count <= 40,
                      !planLines.contains(where: {
                          SubscriptionTextParser.normalizedKey($0)
                              == SubscriptionTextParser.normalizedKey(line)
                      }) {
                planLines.append(line)
            }
        }

        mutating func applyPrice(_ price: PriceInfo) {
            amount = price.amount
            currency = price.currency
            hasPrice = true
            if let cycle = price.cycle {
                self.cycle = cycle
                cycleIsExplicit = true
            }
            // 價格同一行的前段:沒名稱就是名稱,有名稱就是方案
            // (例如「iCloud+ 200 GB NT$90/月」在名稱 iCloud+ 之後,方案取 200 GB)
            if let head = price.head {
                if let name, head.hasPrefix(name) {
                    let remainder = String(head.dropFirst(name.count))
                        .trimmingCharacters(in: CharacterSet(charactersIn: " -・:"))
                    if !remainder.isEmpty { addText(remainder) }
                } else {
                    addText(head)
                }
            }
        }

        func makeItem() -> SubscriptionItem? {
            guard let name, !name.isEmpty,
                  amount > 0 || date != nil || isCancelled else {
                return nil
            }
            var finalCycle = cycle
            var finalCycleIsExplicit = cycleIsExplicit
            if !cycleIsExplicit {
                // 價格沒寫單位時,看方案文字(年繳/雙週繳/月繳...);
                // 方案也沒寫才是無單位,維持預設每月。
                let planText = planLines.joined(separator: " ")
                if let inferred = SubscriptionTextParser.cycleFromText(planText) {
                    finalCycle = inferred
                    finalCycleIsExplicit = true
                }
            }
            let plan = planLines.joined(separator: " ")
            return SubscriptionItem(
                name: name,
                amount: amount,
                cycle: finalCycle,
                nextChargeDate: date ?? SubscriptionItem.unknownChargeDate,
                isTrial: isTrial,
                trialEndDate: isTrial ? date : nil,
                isCancelled: isCancelled,
                plan: plan.isEmpty ? nil : plan,
                currency: currency,
                cycleIsExplicit: finalCycleIsExplicit)
        }
    }

    // MARK: 詳情頁(整段一筆)

    private static func parseDetail(_ lines: [String]) -> SubscriptionItem? {
        var draft = Draft()
        for line in lines {
            if isFooterLine(line) { continue }
            // 垃圾行整行跳過,連裡面的日期/到期字眼都不採信
            // (例如「若現在取消...將於...到期」不是已取消狀態)。
            if isJunkLine(line) { continue }
            if isSectionHeader(line) {
                if isExpiredSection(line) { draft.isCancelled = true }
                continue
            }
            if let cycle = cycleOnlyLine(line) {
                draft.cycle = cycle
                draft.cycleIsExplicit = true
                continue
            }
            let price = extractPrice(line)
            let date = extractDate(line)
            let cancelled = isCancelledLine(line)
            if cancelled { draft.isCancelled = true }
            if isTrialLine(line) { draft.isTrial = true }

            if let price {
                // 只取第一個價格(目前方案);之後的是其他方案選項,忽略
                if !draft.hasPrice { draft.applyPrice(price) }
            }
            if let date, draft.date == nil, !isIrrelevantDateLine(line),
               draft.name != nil || draft.hasPrice || isRenewalStatusLine(line) {
                // 名稱/價格都還沒出現的裸日期多半是狀態列,不要當續訂日
                draft.date = date
                if draft.name == nil, let head = dateLineHead(line) {
                    draft.addText(head)
                }
            }
            guard price == nil, date == nil, !cancelled, !isNoise(line) else {
                continue
            }
            // 純文字行:第一行有意義文字是名稱,接著是方案;
            // 日期之後的文字(按鈕、其他選項、說明)不再收
            if draft.name == nil {
                draft.addText(line)
            } else if draft.date == nil, draft.planLines.count < 2 {
                draft.addText(line)
            }
        }
        return draft.makeItem()
    }

    // MARK: 列表頁(逐筆切)

    private static func parseList(_ lines: [String]) -> [SubscriptionItem] {
        var results: [SubscriptionItem] = []
        var draft = Draft()
        var sectionCancelled = false

        func flush() {
            if let item = draft.makeItem() { results.append(item) }
            draft = Draft()
            draft.isCancelled = sectionCancelled
        }

        for line in lines {
            if isFooterLine(line) { continue }
            if isJunkLine(line) { continue }
            if isSectionHeader(line) {
                // 有效/已過期是分區標題:先收上一筆,之後的筆數套用該區狀態
                flush()
                sectionCancelled = isExpiredSection(line)
                draft.isCancelled = sectionCancelled
                continue
            }
            if let cycle = cycleOnlyLine(line) {
                draft.cycle = cycle
                draft.cycleIsExplicit = true
                continue
            }
            let price = extractPrice(line)
            let date = extractDate(line)
            let cancelled = isCancelledLine(line)
            if cancelled { draft.isCancelled = true }
            if isTrialLine(line) { draft.isTrial = true }

            if let price {
                if draft.hasPrice, draft.name != nil {
                    // 上一筆已有名稱+價格又來新價格,先收上一筆
                    flush()
                }
                draft.applyPrice(price)
            }
            if let date, !isIrrelevantDateLine(line) {
                if draft.name == nil, let head = dateLineHead(line) {
                    draft.addText(head)
                }
                if draft.date == nil { draft.date = date }
                // 列表每筆以續訂/到期行結尾
                flush()
                continue
            }
            guard price == nil, !isNoise(line) else { continue }
            if cancelled {
                // 已取消單獨一行:下一行可能是到期日期,先不收尾
                continue
            }
            // 純文字行:上一筆已有名稱+方案+價格/取消狀態時,這行是下一筆名稱
            if draft.name != nil, !draft.planLines.isEmpty,
               draft.hasPrice || draft.isCancelled {
                flush()
            } else if draft.name != nil, draft.planLines.count >= 2 {
                flush()
            }
            draft.addText(line)
        }
        flush()
        return results
    }

    // MARK: 行分類

    /// 網頁 innerText 可能把一張卡的名稱/方案/金額/日期黏成同一行,
    /// 在金額與續訂/到期標記前後切開,還原成逐行格式再解析。
    private static func splitEmbeddedMarkers(_ line: String) -> [String] {
        var text = line
        let breaks: [(String, String)] = [
            (#"(續訂日期\s*:|到期日期\s*:|將於(?=\d))"#, "\n$1"),
            (#"(\d{4}\s*年\s*\d{1,2}\s*月\s*\d{1,2}\s*日(?:到期)?)"#, "$1\n"),
            // 價格連同後面的 /單位 一起切出來($890.00/年、NT$90 / 雙週),
            // 單位不能被切成另一行,否則週期會誤判成預設每月。
            (#"((?:NT\$|US\$|HK\$|\$)\s*[\d,]+(?:\.\d{1,2})?(?:\s*/\s*(?:雙週|雙周|雙月|雙年|三年|半年|天|日|週|周|月|季|年))?)"#, "\n$1\n"),
        ]
        for (pattern, template) in breaks {
            text = text.replacingOccurrences(
                of: pattern, with: template, options: .regularExpression)
        }
        return text.components(separatedBy: .newlines)
    }

    private static func cleanedLines(_ chunk: String) -> [String] {
        // 網頁 innerText 的表格欄位以 Tab 分隔,一併切成行。
        chunk.components(separatedBy: .newlines)
            .flatMap { splitEmbeddedMarkers($0) }
            .flatMap { $0.components(separatedBy: "\t") }
            .map { line in
                var text = line.trimmingCharacters(in: .whitespaces)
                // 去掉行首符號(返回箭頭、勾選、項目符號)
                while let first = text.first,
                      "‹›<>«»•·✓✔☑-–—".contains(first) {
                    text.removeFirst()
                    text = text.trimmingCharacters(in: .whitespaces)
                }
                return text
            }
            .filter { !$0.isEmpty && isMeaningful($0) }
    }

    /// 排除狀態列時間、電量、純數字、純符號行。
    private static func isMeaningful(_ line: String) -> Bool {
        if line.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil {
            return false
        }
        if line.range(of: #"^[\d\s%.,]+$"#, options: .regularExpression) != nil {
            return false
        }
        return line.contains { $0.isLetter || $0.isNumber }
    }

    private static let noiseExact: Set<String> = [
        "訂閱", "管理訂閱", "訂閱項目", "我的訂閱", "訂閱管理", "你的訂閱",
        "取消訂閱", "續訂訂閱", "續訂", "取消", "完成", "繼續", "下一個",
        "上一步", "確定", "關閉", "返回", "設定", "帳號", "帳戶", "帳號設定",
        "媒體與購買項目", "購買項目", "購買記錄", "選項", "其他選項", "方案選項",
        "查看所有方案", "變更方案", "方案", "價格", "名稱", "登入", "登出",
        "續訂日期", "到期日期", "到期日", "下次扣款日", "扣款日",
        "App內購買", "App 內購買", "內購買", "未命名", "未命名訂閱",
        // apps.apple.com 網頁導覽列,不是訂閱名稱
        "Today", "遊戲", "App", "Arcade", "搜尋", "商店", "支援", "裝置",
        "Apple", "Apple Inc.", "Apple ID", "Apple帳號", "Apple 帳號",
        "subscriptions", "manage subscriptions", "cancel subscription",
        "in-app purchases", "in app purchases", "unnamed",
        "options", "settings", "subscribe", "renew", "plan", "price",
        "renewal date", "expires", "account", "NT$", "$", "NT",
    ]

    /// 永遠不能當訂閱名稱的名字(舊版誤產生的垃圾名稱也靠這個清掉)。
    static func isJunkName(_ name: String) -> Bool {
        let compact = name.replacingOccurrences(of: " ", with: "")
        if ["app內購買", "內購買", "未命名", "未命名訂閱", "取消訂閱"]
            .contains(compact.lowercased()) {
            return true
        }
        let key = normalizedKey(name)
        if key.isEmpty { return true }
        // 詳情頁誤解析出的單字母/單數字名稱(N、A、1)是垃圾筆。
        if key.count == 1, let character = key.first,
           character.isASCII, character.isLetter || character.isNumber {
            return true
        }
        // +100、-50 這類純增減數字不是名稱
        return compact.range(
            of: #"^[+\-]\d[\d,]*(\.\d+)?$"#, options: .regularExpression) != nil
    }

    /// 整行跳過的垃圾行:按鈕、取消說明、條款連結等,
    /// 裡面就算有日期/金額/到期字眼也不採信。
    private static func isJunkLine(_ line: String) -> Bool {
        if isJunkName(line) { return true }
        let compact = line.replacingOccurrences(of: " ", with: "")
        let prefixes = [
            "App內購買", "取消訂閱", "續訂訂閱", "若現在取消", "如果現在取消",
            "若您現在取消", "如果您現在取消", "現在取消", "取消後",
            "訂閱條款", "條款與條件", "使用條款", "隱私權政策", "了解更多",
            "自動續訂將", "付款將", "您的訂閱將自動續訂", "訂閱將自動續訂",
        ]
        if prefixes.contains(where: { compact.hasPrefix($0) }) { return true }
        let lower = line.lowercased()
        return lower.hasPrefix("if you cancel")
            || lower.hasPrefix("in-app purchase")
    }

    /// 網頁頁尾:到這裡訂閱內容就結束了,後面不再解析。
    private static func isFooterLine(_ line: String) -> Bool {
        let markers = ["隱私權政策", "條款與條件", "網站地圖", "版權所有",
                       "Copyright", "copyright", "©"]
        return markers.contains { line.contains($0) }
            && extractDate(line) == nil && extractPrice(line) == nil
    }

    private static func isNoise(_ line: String) -> Bool {
        if noiseExact.contains(line) || noiseExact.contains(line.lowercased()) {
            return true
        }
        if isJunkLine(line) || isButtonOrSettingLine(line) { return true }
        if line.contains("@") || line.lowercased().contains("http") {
            return true
        }
        // 說明長句不是名稱/方案
        if line.count > 60 { return true }
        return false
    }

    private static func isButtonOrSettingLine(_ line: String) -> Bool {
        let buttons = ["取消訂閱", "續訂訂閱", "取消免費試用", "取消試用"]
        if buttons.contains(line) { return true }
        let settings = ["自動續訂", "續訂狀態", "管理訂閱", "訂閱項目"]
        return settings.contains { line.hasPrefix($0) && !line.contains(":") }
    }

    private static func isSectionHeader(_ line: String) -> Bool {
        ["有效", "有效訂閱", "訂閱中", "已過期", "未啟用", "active", "expired", "inactive"]
            .contains(line.lowercased())
    }

    /// 未啟用/已過期區標題:這區的訂閱不匯入。
    private static func isInactiveSectionHeader(_ line: String) -> Bool {
        ["未啟用", "已過期", "inactive", "expired"]
            .contains(line.lowercased())
    }

    private static func isExpiredSection(_ line: String) -> Bool {
        isInactiveSectionHeader(line)
    }

    private static func isRenewalStatusLine(_ line: String) -> Bool {
        let lower = line.lowercased()
        return line.contains("續訂日期") || line.contains("到期日")
            || (line.contains("將於") && line.contains("到期"))
            || line.contains("下次扣款")
            || lower.contains("renews") || lower.contains("expires")
    }

    private static func isCancelledLine(_ line: String) -> Bool {
        // 注意:「取消訂閱」是按鈕、「若現在取消...」是說明,都不是已取消狀態。
        // 真正已取消是「將於...到期」。
        if isButtonOrSettingLine(line) || isJunkLine(line) { return false }
        let markers = ["已取消", "不會續訂", "不再續訂", "將到期",
                       "到期後不再", "訂閱已取消"]
        if markers.contains(where: { line.contains($0) }) { return true }
        if line.contains("將於") && line.contains("到期") { return true }
        let lower = line.lowercased()
        return lower.contains("cancelled") || lower.contains("canceled")
            || lower.contains("expires") || lower.contains("will expire")
    }

    private static func isTrialLine(_ line: String) -> Bool {
        if isButtonOrSettingLine(line) { return false }
        return line.contains("免費試用") || line.contains("試用中")
            || line.contains("試用至") || line.lowercased().contains("free trial")
    }

    private static func isIrrelevantDateLine(_ line: String) -> Bool {
        let markers = ["購買日期", "開始日期", "訂閱日期", "加入日期",
                       "上次扣款", "上次續訂", "建立日期"]
        return markers.contains { line.contains($0) }
    }

    /// 整行只有週期單位(價格與單位被 OCR/網頁切成兩行時,
    /// 例如 $890.00 一行、/年 一行;或 $890.00 / 年 帶空白)。
    private static func cycleOnlyLine(_ line: String) -> SubscriptionCycle? {
        let compact = line.replacingOccurrences(of: " ", with: "")
        let english: [String: SubscriptionCycle] = [
            "daily": .daily, "weekly": .weekly, "biweekly": .biweekly,
            "monthly": .monthly, "quarterly": .quarterly,
            "yearly": .yearly, "annually": .yearly,
        ]
        if let cycle = english[compact.lowercased()] { return cycle }
        // 短行且以 / 或 每 開頭、或以 繳 結尾,才當純週期行;
        // 帶金額/數字的行交給 extractPrice,不在這裡攔截。
        guard compact.count <= 6,
              compact.hasPrefix("/") || compact.hasPrefix("每")
                || compact.hasSuffix("繳"),
              !compact.contains(where: { $0.isNumber || $0 == "$" }) else {
            return nil
        }
        return cycleFromText(compact)
    }

    /// 從文字讀週期單位:天、週、雙週、月、雙月、季、半年、年、雙年、三年。
    /// 長單位優先比對(雙週先於週、雙月先於月、半年/雙年/三年先於年),
    /// $890.00/年 讀成每年,不能因為沒比對到就預設每月;
    /// 真的沒有任何單位才回 nil,由呼叫端預設每月。
    private static func cycleFromText(_ text: String) -> SubscriptionCycle? {
        // 去空白後比對,$890.00 / 年、every 2 weeks 都讀得到。
        let compact = text.lowercased().replacingOccurrences(of: " ", with: "")
        let table: [(SubscriptionCycle, [String])] = [
            (.triennial, ["/三年", "每三年", "三年繳", "every3years",
                          "triennial", "/3years"]),
            (.biennial, ["/雙年", "每雙年", "雙年繳", "/兩年", "每兩年",
                         "兩年繳", "every2years", "biennial", "/2years"]),
            (.halfYearly, ["半年", "every6months", "6months", "halfyear",
                           "semiannual", "semi-annual"]),
            (.bimonthly, ["/雙月", "每雙月", "雙月繳", "/兩個月", "每兩個月",
                          "兩個月繳", "every2months", "/2months"]),
            (.quarterly, ["/季", "每季", "季繳", "quarter"]),
            (.biweekly, ["/雙週", "/雙周", "每雙週", "每雙周", "雙週繳",
                         "雙周繳", "/兩週", "/兩周", "每兩週", "每兩周",
                         "兩週繳", "every2weeks", "biweekly", "/2weeks"]),
            (.weekly, ["/週", "/周", "每週", "每周", "每一週", "週繳",
                       "周繳", "week"]),
            (.daily, ["/天", "/日", "每天", "每日", "每一天", "日繳",
                      "天繳", "/day", "daily", "perday"]),
            (.yearly, ["/年", "每年", "每一年", "年繳", "annual", "year",
                       "/yr"]),
            (.monthly, ["/月", "每月", "每個月", "月繳", "month", "/mo"]),
        ]
        for (cycle, markers) in table {
            if markers.contains(where: { compact.contains($0) }) {
                return cycle
            }
        }
        return nil
    }

    private static func cleanNameOrPlan(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespaces)
        // 去掉標籤前綴,例如「訂閱項目:iCloud+」「方案:個人方案」
        let labels = ["訂閱項目", "管理訂閱", "訂閱", "App名稱", "應用程式",
                      "名稱", "服務", "方案"]
        for label in labels where text.hasPrefix(label + ":") {
            text = String(text.dropFirst(label.count + 1))
                .trimmingCharacters(in: .whitespaces)
            break
        }
        text = text.trimmingCharacters(
            in: CharacterSet(charactersIn: " :・-–—"))
        return text
    }

    /// 日期行前段的名稱,例如「iCloud+ 續訂日期:2026年1月1日」取 iCloud+。
    private static func dateLineHead(_ line: String) -> String? {
        let markers = ["續訂日期", "將於", "到期日", "下次扣款"]
        for marker in markers {
            if let range = line.range(of: marker) {
                let head = String(line[..<range.lowerBound])
                    .trimmingCharacters(in: CharacterSet(charactersIn: " :・-–—"))
                if !head.isEmpty, !isNoise(head) { return head }
                return nil
            }
        }
        return nil
    }

    // MARK: 金額

    private struct PriceInfo {
        var amount: Double
        var currency: String?
        var cycle: SubscriptionCycle?
        var head: String?
    }

    private static func extractPrice(_ line: String) -> PriceInfo? {
        let patterns: [(String, Bool)] = [
            // (正規表達式, 第一組是否幣別)
            (#"(NT\$|US\$|HK\$|\$|TWD|NTD|NT|¥|€|£)\s*([\d,]+(?:\.\d{1,2})?)"#, true),
            (#"([\d,]+(?:\.\d{1,2})?)\s*元"#, false),
            (#"([\d,]+(?:\.\d{1,2})?)\s*/\s*(?:雙週|雙周|雙月|雙年|三年|半年|天|日|週|周|月|季|年)"#, false),
        ]
        for (pattern, hasCurrency) in patterns {
            guard let regex = try? NSRegularExpression(
                    pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(
                    in: line, range: NSRange(line.startIndex..., in: line)),
                  let amountRange = Range(
                    match.range(at: hasCurrency ? 2 : 1), in: line),
                  let amount = Double(
                    line[amountRange].replacingOccurrences(of: ",", with: "")),
                  amount > 0, amount <= SubscriptionItem.maxAmount else {
                continue
            }
            var currency: String?
            if hasCurrency, let range = Range(match.range(at: 1), in: line) {
                let symbol = line[range].uppercased()
                currency = ["TWD", "NTD", "NT"].contains(symbol) ? "NT$" : symbol
            } else if pattern.contains("元") {
                currency = "NT$"
            }
            var head: String?
            if let matchRange = Range(match.range, in: line) {
                var prefix = String(line[..<matchRange.lowerBound])
                    .trimmingCharacters(in: CharacterSet(charactersIn: " :・-–—"))
                // 「每年 $3,390.00」「每月 $90」:週期字在金額前面,
                // 它是週期不是名稱/方案,剝掉;「個人方案 每月 $179」則留方案。
                let cycleWords = ["每兩個月", "每雙週", "每雙周", "每雙月",
                                  "每雙年", "每三年", "每半年", "每兩週",
                                  "每兩年", "每週", "每周", "每月", "每季",
                                  "每年", "每天", "每日", "雙週繳", "雙月繳",
                                  "雙年繳", "三年繳", "半年繳", "週繳",
                                  "月繳", "季繳", "年繳", "日繳", "天繳"]
                var stripped = true
                while stripped {
                    stripped = false
                    for word in cycleWords {
                        if prefix.hasPrefix(word) {
                            prefix = String(prefix.dropFirst(word.count))
                                .trimmingCharacters(
                                    in: CharacterSet(charactersIn: " :・-–—"))
                            stripped = true
                        } else if prefix.hasSuffix(word) {
                            prefix = String(prefix.dropLast(word.count))
                                .trimmingCharacters(
                                    in: CharacterSet(charactersIn: " :・-–—"))
                            stripped = true
                        }
                    }
                }
                let labelSuffixes = ["價格", "費用", "金額", "售價"]
                if !prefix.isEmpty, !isNoise(prefix),
                   !labelSuffixes.contains(where: { prefix.hasSuffix($0) }),
                   extractDate(prefix) == nil {
                    head = prefix
                }
            }
            return PriceInfo(amount: amount, currency: currency,
                             cycle: cycleFromText(line), head: head)
        }
        return nil
    }

    // MARK: 日期

    private static func extractDate(_ line: String) -> Date? {
        let calendar = Calendar.current
        func makeDate(year: Int, month: Int, day: Int) -> Date? {
            guard (1...12).contains(month), (1...31).contains(day) else {
                return nil
            }
            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = day
            guard let date = calendar.date(from: components) else { return nil }
            // 擋掉 2月30日 這種被 Calendar 自動進位的日期
            let back = calendar.dateComponents([.year, .month, .day], from: date)
            guard back.year == year, back.month == month, back.day == day else {
                return nil
            }
            return date
        }
        func groups(_ pattern: String) -> [Int]? {
            guard let regex = try? NSRegularExpression(
                    pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(
                    in: line, range: NSRange(line.startIndex..., in: line))
            else { return nil }
            var values: [Int] = []
            for index in 1..<match.numberOfRanges {
                guard let range = Range(match.range(at: index), in: line),
                      let value = Int(line[range]) else { return nil }
                values.append(value)
            }
            return values
        }

        if let values = groups(#"(\d{4})\s*年\s*(\d{1,2})\s*月\s*(\d{1,2})\s*日"#)
            ?? groups(#"(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})"#) {
            return makeDate(year: values[0], month: values[1], day: values[2])
        }
        // 英文月份,例如 Jan 1, 2026
        let months = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5,
                      "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10,
                      "nov": 11, "dec": 12]
        if let regex = try? NSRegularExpression(
            pattern: #"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s+(\d{1,2}),?\s+(\d{4})"#,
            options: [.caseInsensitive]),
           let match = regex.firstMatch(
            in: line, range: NSRange(line.startIndex..., in: line)),
           let monthRange = Range(match.range(at: 1), in: line),
           let dayRange = Range(match.range(at: 2), in: line),
           let yearRange = Range(match.range(at: 3), in: line),
           let month = months[line[monthRange].lowercased()],
           let day = Int(line[dayRange]), let year = Int(line[yearRange]) {
            return makeDate(year: year, month: month, day: day)
        }
        if let values = groups(#"(\d{1,2})\s*月\s*(\d{1,2})\s*日"#) {
            let year = calendar.component(.year, from: Date())
            guard let date = makeDate(year: year, month: values[0],
                                      day: values[1]) else { return nil }
            // 沒寫年份且已過期,多半是明年
            if date < calendar.startOfDay(for: Date()) {
                return calendar.date(byAdding: .year, value: 1, to: date)
            }
            return date
        }
        return nil
    }

    /// 全形英數字與符號轉半形,OCR 偶爾會辨識成全形。
    private static func normalizeFullWidth(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0xFF01...0xFF5E:
                if let half = UnicodeScalar(scalar.value - 0xFEE0) {
                    result.unicodeScalars.append(half)
                }
            case 0x3000:
                result.append(" ")
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        return result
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
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var store = SubscriptionStore.shared
    /// 單一 sheet 狀態:新增/編輯/匯入確認/網頁匯入共用一個 .sheet,
    /// 避免同一畫面掛多個 .sheet 互相擋住;網頁匯入關閉後用
    /// onDismiss 串接跳匯入確認 (見下方 sheet 的 onDismiss)。
    private enum ActiveSheet: Identifiable {
        case new
        case edit(SubscriptionItem)
        case importConfirm
        case webImport
        var id: String {
            switch self {
            case .new: return "new"
            case .edit(let item): return "edit-\(item.id.uuidString)"
            case .importConfirm: return "importConfirm"
            case .webImport: return "webImport"
            }
        }
    }
    @State private var activeSheet: ActiveSheet?
    @State private var pickerItem: PhotosPickerItem?
    @State private var importedPreview: [SubscriptionItem] = []
    /// 網頁匯入新手提示:按「知道了」後不再顯示。
    @AppStorage("noah.subscriptions.webImportHintSeen")
    private var webImportHintSeen = false
    @State private var webImportPreview: [SubscriptionItem] = []
    @State private var importIsWeb = false
    @State private var statusMessage = ""
    /// 總額卡看的月份:0 = 當月,往右切往後月份,不往過去切。
    @State private var summaryMonthOffset = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summaryCard
                updateSection
                if store.items.isEmpty {
                    Text("還沒有訂閱。用上面的網頁登入匯入、截圖匯入,或手動新增。")
                        .foregroundStyle(Theme.muted)
                } else {
                    ForEach(sortedItems) { item in
                        subscriptionRow(item)
                    }
                }
                Button { activeSheet = .new } label: {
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
                  text: "Apple 不開放讀取你的訂閱清單。可以用「網頁登入匯入」在 Apple 官方頁面自行登入後解析此頁,或用截圖匯入。點訂閱卡片就能編輯。扣款前 3 天、試用到期前 2 天會提醒你。")
        .sheet(item: $activeSheet, onDismiss: {
            // 網頁 sheet 完全關閉後才跳確認匯入,避免兩個 sheet 互相擋住。
            if !webImportPreview.isEmpty {
                importedPreview = webImportPreview
                webImportPreview = []
                importIsWeb = true
                activeSheet = .importConfirm
            }
        }) { sheet in
            switch sheet {
            case .new:
                SubscriptionEditorView(item: nil)
            case .edit(let item):
                SubscriptionEditorView(item: item)
            case .importConfirm:
                importConfirm
            case .webImport:
                SubscriptionWebImportView { parsed in
                    webImportPreview = parsed
                }
            }
        }
        .onChange(of: pickerItem) { _, newItem in
            Task { await importScreenshot(newItem) }
        }
    }

    /// 訂閱中在前依扣款日排序,已取消放後面(同樣依到期日)。
    private var sortedItems: [SubscriptionItem] {
        store.items.sorted { lhs, rhs in
            if lhs.isCancelled != rhs.isCancelled {
                return !lhs.isCancelled
            }
            let lhsDate = lhs.hasKnownChargeDate
                ? lhs.nextChargeDate : Date.distantFuture
            let rhsDate = rhs.hasKnownChargeDate
                ? rhs.nextChargeDate : Date.distantFuture
            return lhsDate < rhsDate
        }
    }

    /// 總額卡目前看的月份(當月 + summaryMonthOffset)。
    private var summaryMonth: Date {
        let calendar = Calendar.current
        let thisMonth = calendar.date(
            from: calendar.dateComponents([.year, .month], from: Date()))
            ?? Date()
        return calendar.date(byAdding: .month, value: summaryMonthOffset,
                             to: thisMonth) ?? thisMonth
    }

    private var summaryMonthText: String {
        let components = Calendar.current.dateComponents(
            [.year, .month], from: summaryMonth)
        return "\(components.year ?? 0)年\(components.month ?? 0)月"
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(summaryMonthOffset == 0 ? "當月訂閱總額" : "該月訂閱總額")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                Spacer()
                Button {
                    withAnimation {
                        summaryMonthOffset = max(0, summaryMonthOffset - 1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.bold())
                        .foregroundStyle(summaryMonthOffset == 0
                                         ? Theme.muted.opacity(0.4)
                                         : Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(summaryMonthOffset == 0)
                Text(summaryMonthText)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.text)
                Button {
                    withAnimation { summaryMonthOffset += 1 }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text("NT$ \(String(format: "%.0f", IncomeMoney.clamped(store.totalProrated(inMonthContaining: summaryMonth)).rounded()))")
                .font(.title.bold())
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 8) {
                Text("該月計入 \(store.proratedItemCount(inMonthContaining: summaryMonth)) 筆・共 \(store.items.filter { !$0.isCancelled }.count) 筆訂閱中")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                if summaryMonthOffset > 0 {
                    Button("回到本月") {
                        withAnimation { summaryMonthOffset = 0 }
                    }
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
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
            Button { activeSheet = .webImport } label: {
                PinkButtonLabel(title: "網頁登入匯入", systemImage: "globe")
            }
            if !webImportHintSeen {
                webImportHint
            }
            PhotosPicker(selection: $pickerItem, matching: .images) {
                // 次要按鈕:深色咖色底白字 (和大按鈕一致),淺色維持框線樣式。
                Label("截圖匯入", systemImage: "photo")
                    .font(.subheadline.bold())
                    .foregroundStyle(colorScheme == .dark ? Theme.buttonText : Theme.pink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 12)
                    .background(colorScheme == .dark ? Theme.buttonFill : Theme.cream)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(colorScheme == .dark ? Theme.buttonFill : Theme.pink,
                                    lineWidth: 1.5)
                    }
            }
        }
    }

    /// 新手提示卡(變暗底色):說明網頁登入匯入怎麼用,
    /// 按「知道了」後不再顯示。
    private var webImportHint: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb")
                .foregroundStyle(Theme.muted)
            VStack(alignment: .leading, spacing: 8) {
                Text("第一次用?點「網頁登入匯入」,在 Apple 官方頁面自行登入(Face ID 自動填入),進到訂閱列表或某個訂閱的詳情頁後按「解析此頁」,就會自動讀取頁面文字匯入。密碼只在 Apple 頁面輸入,不經諾雅方舟儲存。")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("知道了") { webImportHintSeen = true }
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
        .padding(12)
        .background(Theme.soft.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func subscriptionRow(_ item: SubscriptionItem) -> some View {
        // 整卡編輯用 Button,「記到天天記帳」是卡片內的獨立按鈕,
        // 兩者分開不疊 onTapGesture,點內層按鈕不會同時跳編輯頁。
        VStack(alignment: .leading, spacing: 6) {
            Button { activeSheet = .edit(item) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.name)
                            .font(.headline)
                            .foregroundStyle(Theme.text)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if item.isTrial {
                            Text("試用中")
                                .font(.caption2.bold())
                                .foregroundStyle(Theme.cream)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Theme.yellowEye)
                                .clipShape(Capsule())
                                .fixedSize()
                        }
                        if item.isCancelled {
                            Text("已取消")
                                .font(.caption2.bold())
                                .foregroundStyle(Theme.cream)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Theme.muted)
                                .clipShape(Capsule())
                                .fixedSize()
                        }
                        Spacer(minLength: 8)
                        Text(item.amount > 0
                             ? "\(item.amountText)/\(item.cycle.unitText)"
                             : item.amountText)
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                    }
                    if let plan = item.plan, !plan.isEmpty {
                        Text(plan)
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Text(subscriptionDateText(item))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if item.recordToExpense && !item.isCancelled {
                if item.hasKnownChargeDate {
                    Button("記到天天記帳") {
                        statusMessage = store.recordChargeToExpense(item)
                            ? "已記到天天記帳"
                            : "這一期已經記過了,不重複記"
                    }
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                } else {
                    Text("扣款日未知,先點卡片補上日期才能記到天天記帳")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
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
                        // 詳情頁誤解析的單字母名:預覽改顯示方案,
                        // 匯入時會合併到同名既有訂閱,不會新增垃圾筆。
                        Text(SubscriptionTextParser.isJunkName(item.name)
                             ? (item.plan ?? item.name) : item.name)
                            .font(.headline)
                            .lineLimit(2)
                        Text(importPreviewText(item))
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            .navigationTitle("確認匯入")
            .tint(Theme.pink)
            .topGlassBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { activeSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("匯入") {
                        let count = importIsWeb
                            ? store.replaceAppleImported(importedPreview)
                            : store.mergeImported(importedPreview)
                        importIsWeb = false
                        statusMessage = "已更新 \(count) 筆訂閱"
                        activeSheet = nil
                    }
                }
            }
        }
    }

    private func subscriptionDateText(_ item: SubscriptionItem) -> String {
        if item.isCancelled {
            return item.hasKnownChargeDate
                ? "\(NoahDate.text(item.nextChargeDate)) 到期,不再扣款"
                : "已取消,不再扣款"
        }
        return item.hasKnownChargeDate
            ? "下次扣款 \(NoahDate.text(item.nextChargeDate))・\(item.paymentMethod)"
            : "下次扣款日期未知・\(item.paymentMethod)"
    }

    private func importPreviewText(_ item: SubscriptionItem) -> String {
        var parts: [String] = []
        if let plan = item.plan, !plan.isEmpty { parts.append(plan) }
        parts.append(item.amount > 0
                     ? "\(item.amountText)/\(item.cycle.unitText)"
                     : item.amountText)
        parts.append(item.hasKnownChargeDate
                     ? NoahDate.text(item.nextChargeDate) : "日期未知")
        if item.isCancelled { parts.append("已取消") }
        return parts.joined(separator: "・")
    }

    private func importScreenshot(_ item: PhotosPickerItem?) async {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        let text = await SubscriptionTextParser.recognizeText(in: image)
        let parsed = SubscriptionTextParser.parse(text)
        await MainActor.run {
            pickerItem = nil
            if parsed.isEmpty {
                statusMessage = "截圖裡讀不到訂閱,請截設定裡的訂閱項目頁再試"
            } else {
                importedPreview = parsed
                importIsWeb = false
            }
        }
        if !parsed.isEmpty {
            // 等相片選擇器 (系統 sheet) 完全關閉再跳確認匯入,
            // 不然兩個 sheet 串接會互相擋住、確認頁跳不出來。
            try? await Task.sleep(nanoseconds: 400_000_000)
            await MainActor.run { activeSheet = .importConfirm }
        }
    }
}

// MARK: 網頁登入匯入 (Apple 官方訂閱頁)
//
// 使用者自己在 Apple 官方頁面登入(密碼由系統 Face ID 自動填入),
// App 不儲存、不讀取密碼,也不注入任何讀密碼的 JS。
// 登入後按「解析此頁」,只用 evaluateJavaScript 讀 document.body.innerText
// 這段頁面顯示文字,交給 SubscriptionTextParser 解析匯入。

private final class SubscriptionWebModel: NSObject, ObservableObject,
    WKNavigationDelegate, WKScriptMessageHandler {
    /// 共用一份並保留整個 App 生命週期:登入狀態(cookie/session)
    /// 不因關閉 sheet 就消失,下次開直接是訂閱列表,不重登。
    static let shared = SubscriptionWebModel()
    let webView: WKWebView
    @Published var isLoading = true
    @Published var canGoBack = false
    @Published var canGoForward = false
    /// 各 frame 回報的頁面文字 (key = frame 網址)。
    /// Apple 訂閱內容可能在跨網域 iframe 裡,主 frame 的
    /// evaluateJavaScript 讀不到;注入所有 frame 的 user script
    /// 各自回報自己那一格的顯示文字,才讀得到。
    private var frameTexts: [String: String] = [:]
    private var frameOrder: [String] = []

    override init() {
        let configuration = WKWebViewConfiguration()
        // 用預設資料儲存,登入狀態(cookie)保留,下次不用重登;
        // 密碼本身不經 App,自動填入由系統處理。
        configuration.websiteDataStore = .default()
        let controller = WKUserContentController()
        // 每個 frame (含跨網域 iframe) 注入收集器:只讀顯示文字,
        // 不讀 input/textarea 的值 (密碼欄位不會被讀)。
        // 載入後與內容變動時回報,App 只留最新一份。
        let collector = """
        (function() {
          if (window.__noahCollector) return;
          window.__noahCollector = true;
          function collect() {
            try {
              var lines = [];
              function walk(root) {
                var els = root.querySelectorAll('*');
                for (var i = 0; i < els.length; i++) {
                  var e = els[i];
                  var tag = (e.tagName || '').toLowerCase();
                  if (tag === 'input' || tag === 'textarea' ||
                      tag === 'script' || tag === 'style' ||
                      tag === 'noscript') continue;
                  if (e.shadowRoot) walk(e.shadowRoot);
                  if (e.children.length === 0) {
                    var t = (e.innerText || e.textContent || '').trim();
                    if (t) lines.push(t);
                  }
                }
              }
              if (document.body) walk(document.body);
              var leaf = lines.join('\\n');
              var whole = document.body ? (document.body.innerText || '') : '';
              var text = leaf.length >= whole.length ? leaf : whole;
              if (window.webkit && window.webkit.messageHandlers &&
                  window.webkit.messageHandlers.noahPageText) {
                window.webkit.messageHandlers.noahPageText.postMessage({
                  href: location.href, text: text
                });
              }
            } catch (err) {}
          }
          var timer = null;
          function schedule() {
            if (timer) clearTimeout(timer);
            timer = setTimeout(collect, 600);
          }
          collect();
          schedule();
          try {
            new MutationObserver(schedule).observe(
              document.documentElement,
              { childList: true, subtree: true, characterData: true });
          } catch (err) {}
          window.__noahCollectNow = collect;
        })()
        """
        controller.addUserScript(WKUserScript(
            source: collector, injectionTime: .atDocumentEnd,
            forMainFrameOnly: false))
        configuration.userContentController = controller
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        controller.add(self, name: "noahPageText")
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        if let url = URL(
            string: "https://apps.apple.com/account/subscriptions") {
            webView.load(URLRequest(url: url))
        }
    }

    deinit {
        webView.configuration.userContentController
            .removeScriptMessageHandler(forName: "noahPageText")
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any],
              let href = body["href"] as? String,
              let text = body["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        if frameTexts[href] == nil { frameOrder.append(href) }
        // 同一 frame 只留最長 (最完整) 的一份,避免變動中途的半成品蓋掉
        if text.count >= (frameTexts[href]?.count ?? 0) {
            frameTexts[href] = text
        }
    }

    func webView(_ webView: WKWebView,
                 didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        refreshNavigationState()
    }

    func webView(_ webView: WKWebView,
                 didFinish navigation: WKNavigation!) {
        isLoading = false
        refreshNavigationState()
    }

    func webView(_ webView: WKWebView,
                 didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
        refreshNavigationState()
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        isLoading = false
        refreshNavigationState()
    }

    private func refreshNavigationState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    /// 收集所有 frame 的顯示文字:先叫主 frame 與同源 iframe
    /// 立即回報一次,等一小段時間收齊,再合併回傳。
    /// 回傳 (各 frame 文字陣列, 診斷說明)。
    func readAllFrameTexts(
        completion: @escaping ([String], String) -> Void
    ) {
        // 主 frame 立即收集;同源 iframe 直接遍歷讀,
        // 跨網域 iframe 靠注入的 user script 自己回報。
        let script = """
        (function() {
          if (window.__noahCollectNow) window.__noahCollectNow();
          var frames = document.querySelectorAll('iframe');
          var sameOrigin = 0;
          for (var i = 0; i < frames.length; i++) {
            try {
              var doc = frames[i].contentDocument;
              if (doc && doc.defaultView &&
                  doc.defaultView.__noahCollectNow) {
                doc.defaultView.__noahCollectNow();
                sameOrigin++;
              }
            } catch (err) {}
          }
          return frames.length + '/' + sameOrigin;
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, error in
            let frameInfo = result as? String ?? "?"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                guard let self else { completion([], "頁面已關閉"); return }
                let texts = self.frameOrder.compactMap { self.frameTexts[$0] }
                let totalChars = texts.reduce(0) { $0 + $1.count }
                var diag = "讀到\(texts.count)格文字共\(totalChars)字"
                if let error {
                    diag += ",主頁讀取錯誤:\(error.localizedDescription)"
                } else {
                    diag += ",iframe \(frameInfo)"
                }
                completion(texts, diag)
            }
        }
    }
}

private struct SubscriptionWebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct SubscriptionWebImportView: View {
    let onParsed: ([SubscriptionItem]) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var model = SubscriptionWebModel.shared
    @State private var statusMessage = ""
    @State private var isParsing = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if model.isLoading {
                    ProgressView()
                        .padding(.bottom, 8)
                }
                SubscriptionWebViewRepresentable(webView: model.webView)
                HStack(spacing: 14) {
                    Button { model.webView.goBack() } label: {
                        Image(systemName: "chevron.backward")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(!model.canGoBack)
                    Button { model.webView.goForward() } label: {
                        Image(systemName: "chevron.forward")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(!model.canGoForward)
                    Button { model.webView.reload() } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    Spacer()
                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.footnote.bold())
                            .foregroundStyle(statusMessage.hasPrefix("讀取成功")
                                             ? Theme.brownMarking : Theme.pink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    Button { parseCurrentPage() } label: {
                        Label("解析此頁", systemImage: "doc.text.magnifyingglass")
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(isParsing)
                }
                .foregroundStyle(Theme.pink)
                .padding()
            }
            .background(Theme.cream.ignoresSafeArea())
            .dimHelpHint(id: "subscriptionWebImport",
                text: "在 Apple 官方頁面自行登入(Face ID 自動填入),登入後進到訂閱列表或某個訂閱的詳情頁,再按下方「解析此頁」。密碼只在 Apple 頁面輸入,不經諾雅方舟儲存;App 只讀取頁面顯示的文字來匯入訂閱。")
            .navigationTitle("網頁登入匯入")
            .navigationBarTitleDisplayMode(.inline)
            .tint(Theme.pink)
            .topGlassBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉") { dismiss() }
                }
            }
        }
    }

    private func parseCurrentPage() {
        isParsing = true
        statusMessage = ""
        model.readAllFrameTexts { texts, diag in
            // 每格文字分開解析再合併去重,避免不同 frame 的
            // 導覽文字黏進訂閱卡片。
            var all: [SubscriptionItem] = []
            for text in texts {
                all.append(contentsOf: SubscriptionTextParser.parse(text))
            }
            // 保險:全部合併成一段再解析一次 (內容被切在兩格時)
            if all.isEmpty, texts.count > 1 {
                all = SubscriptionTextParser.parse(
                    texts.joined(separator: "\n---\n"))
            }
            let parsed = SubscriptionTextParser.deduplicated(all)
            isParsing = false
            if parsed.isEmpty {
                statusMessage = "讀取失敗(\(diag))"
            } else {
                statusMessage = "讀取成功"
                onParsed(parsed)
                dismiss()
            }
        }
    }
}

struct SubscriptionEditorView: View {
    let item: SubscriptionItem?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var planText = ""
    @State private var amountText = ""
    @State private var cycle: SubscriptionCycle = .monthly
    @State private var nextChargeDate = Date()
    /// 是否知道下次扣款日。匯入解析不到日期的筆是未知,
    /// 編輯時不能默默改成今天;使用者打開開關選了日期才算知道。
    @State private var hasChargeDate = true
    @State private var showingDeleteConfirm = false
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
                    TextField("方案,例如個人方案、200 GB(可留空)", text: $planText)
                    TextField("金額", text: $amountText)
                        .keyboardType(.decimalPad)
                    Picker("週期", selection: $cycle) {
                        ForEach(SubscriptionCycle.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    Toggle("知道下次扣款日", isOn: $hasChargeDate)
                        .tint(Theme.pink)
                    if hasChargeDate {
                        // 原生 DatePicker:自訂日期框的奶茶/深色底在 Form 列裡
                        // 會變成一塊黑框,拿掉改用系統列樣式。
                        DatePicker("下次扣款日", selection: $nextChargeDate,
                                   displayedComponents: .date)
                            .tint(Theme.pink)
                    } else {
                        Text("扣款日未知,總額照週期攤算,不會假裝是今天扣款。")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                    TextField("付款方式,例如 Apple、信用卡", text: $paymentMethod)
                }
                .listRowBackground(Theme.card)
                Section("狀態") {
                    Toggle("試用中", isOn: $isTrial)
                        .tint(Theme.pink)
                    if isTrial {
                        DatePicker("試用到期日", selection: $trialEndDate,
                                   displayedComponents: .date)
                            .tint(Theme.pink)
                    }
                    Toggle("已取消 (到期不再扣款)", isOn: $isCancelled)
                        .tint(Theme.pink)
                    Toggle("扣款可記到天天記帳", isOn: $recordToExpense)
                        .tint(Theme.pink)
                }
                .listRowBackground(Theme.card)
                if item != nil {
                    Section {
                        Button("刪除這筆訂閱", role: .destructive) {
                            showingDeleteConfirm = true
                        }
                        .frame(minHeight: 44)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            // 奶茶色底:隱藏 Form 預設灰底,creamPage 疊奶茶底+玻璃頂欄。
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .tint(Theme.pink)
            .creamPage(title: item == nil ? "新增訂閱" : "編輯訂閱")
            .confirmationDialog("確定要刪除這筆訂閱嗎?",
                                isPresented: $showingDeleteConfirm,
                                titleVisibility: .visible) {
                Button("刪除", role: .destructive) {
                    if let item { SubscriptionStore.shared.delete(item) }
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("刪掉後這筆訂閱和它的扣款提醒都會消失。")
            }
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
                planText = item.plan ?? ""
                amountText = item.amount > 0
                    ? IncomeMoney.inputText(item.amount)
                    : ""
                cycle = item.cycle
                hasChargeDate = item.hasKnownChargeDate
                // 未知時日期欄位先放今天當選擇起點,但 hasChargeDate=false,
                // 存檔仍寫回未知,不會把扣款日改成今天。
                nextChargeDate = item.hasKnownChargeDate ? item.nextChargeDate : Date()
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
        let trimmedPlan = planText.trimmingCharacters(in: .whitespaces)
        saved.plan = trimmedPlan.isEmpty ? nil : trimmedPlan
        saved.amount = IncomeMoney.clamped(
            Double(amountText.replacingOccurrences(of: ",", with: "")) ?? 0)
        saved.cycle = cycle
        saved.cycleIsExplicit = true
        saved.nextChargeDate = hasChargeDate
            ? nextChargeDate : SubscriptionItem.unknownChargeDate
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
    static let suiteName = "group.tw.naicha.noahark"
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
            // 不用 Int() 轉換:金額再大也不溢位閃退。
            result["expense"] = [
                "本月結餘 NT$ \(String(format: "%.0f", IncomeMoney.clamped(balance).rounded()))",
                "收入 NT$ \(String(format: "%.0f", IncomeMoney.clamped(income).rounded()))",
                "支出 NT$ \(String(format: "%.0f", IncomeMoney.clamped(spending).rounded()))"]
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
            ["當月 NT$ \(String(format: "%.0f", IncomeMoney.clamped(subscriptions.totalProrated(inMonthContaining: Date())).rounded()))"]
            + active.prefix(4).map {
                $0.hasKnownChargeDate
                    ? "\($0.name) \(NoahDate.text($0.nextChargeDate)) 扣款"
                    : $0.name
            }

        return result
    }
}
