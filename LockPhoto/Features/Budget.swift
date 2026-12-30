import SwiftUI
import UserNotifications

struct BudgetSettings: Codable, Equatable {
    /// 預算金額上限:擋掉打錯多打好幾個 0、貼上天文數字,
    /// 也避免之後 Int(金額) 轉換溢位閃退。
    static let maxAmount: Double = 99_999_999

    /// 任何來源(舊資料/同步/備份)的金額都先夾回 0...上限,
    /// NaN/無限大當 0,不讓壞資料進畫面計算。
    static func sanitized(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), maxAmount)
    }

    var monthlyTotal: Double = 0
    var categoryBudgets: [String: Double] = [:]
    var notifyOverspend: Bool = true

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        monthlyTotal = Self.sanitized(
            (try? c.decodeIfPresent(Double.self, forKey: .monthlyTotal)) ?? 0)
        let rawCategories = (try? c.decodeIfPresent(
            [String: Double].self, forKey: .categoryBudgets)) ?? [:]
        categoryBudgets = rawCategories.mapValues { Self.sanitized($0) }
        notifyOverspend = (try? c.decodeIfPresent(
            Bool.self, forKey: .notifyOverspend)) ?? true
    }
}

final class BudgetStore: ObservableObject {
    static let key = "noah.budget.v1"
    @Published var settings: BudgetSettings { didSet { save() } }
    private var loading = false
    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(BudgetSettings.self, from: data) {
            settings = decoded
        } else { settings = BudgetSettings() }
    }
    private func save() {
        guard !loading else { return }
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

struct BudgetView: View {
    @StateObject private var store = BudgetStore()
    @State private var totalText = ""
    @State private var categoryTexts: [String: String] = [:]
    /// 每列儲存後的提示(成功/打錯),key 是列標題。打錯一定要看得到,
    /// 不能默默把舊預算洗成 0。
    @State private var rowMessages: [String: String] = [:]
    @State private var rowMessageIsError: [String: Bool] = [:]
    private let categories = ["餐飲", "交通", "購物", "娛樂", "醫療", "居住", "其他"]

    private var monthExpenses: [ExpenseItem] {
        let items = (UserDefaults.standard.data(forKey: "noah.expenses.v1")
            .flatMap { try? JSONDecoder().decode([ExpenseItem].self, from: $0) }) ?? []
        return items.filter {
            !$0.isIncome && Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }
    }
    // 記帳金額若被壞資料弄成天文數字/NaN,這裡先夾住再加總,顯示不閃退。
    private func safeAmount(_ value: Double) -> Double {
        BudgetSettings.sanitized(value)
    }
    private var spent: Double {
        monthExpenses.reduce(0) { $0 + safeAmount($1.amount) }
    }
    private func spent(_ category: String) -> Double {
        monthExpenses.filter { $0.category == category }
            .reduce(0) { $0 + safeAmount($1.amount) }
    }
    /// 金額轉整數文字的安全版:先夾範圍再 Int(),永遠不溢位。
    private func amountText(_ value: Double) -> String {
        let clamped = value.isFinite
            ? min(max(value, -999_999_999), 999_999_999) : 0
        return String(Int(clamped.rounded()))
    }

    private enum AmountParse {
        case clear              // 空白 = 清除這個預算
        case value(Double)
        case error(String)      // 打錯:不儲存、不動舊值,只跳提示
    }

    private func parseAmount(_ raw: String) -> AmountParse {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "，", with: "")
        if text.isEmpty { return .clear }
        // 只接受數字與至多一個小數點(小數至多 2 位),負數/字母/多個點都算打錯。
        let pattern = #"^[0-9]+(\.[0-9]{1,2})?$"#
        guard text.range(of: pattern, options: .regularExpression) != nil,
              let value = Double(text) else {
            return .error("金額打錯了，請只輸入數字（例如 5000），沒有儲存，舊預算還在。")
        }
        guard value <= BudgetSettings.maxAmount else {
            return .error("金額太大了，最多 NT$ \(amountText(BudgetSettings.maxAmount))，沒有儲存，舊預算還在。")
        }
        return .value(value)
    }

    private func saveAmount(title: String, text: String,
                            apply: (Double) -> Void) {
        switch parseAmount(text) {
        case .clear:
            apply(0)
            rowMessages[title] = "已清除這個預算。"
            rowMessageIsError[title] = false
        case .value(let value):
            apply(value)
            rowMessages[title] = "已儲存 NT$ \(amountText(value))。"
            rowMessageIsError[title] = false
        case .error(let message):
            rowMessages[title] = message
            rowMessageIsError[title] = true
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                budgetRow(title: "本月總預算", budget: store.settings.monthlyTotal,
                          spent: spent, text: $totalText) {
                    saveAmount(title: "本月總預算", text: totalText) {
                        store.settings.monthlyTotal = $0
                    }
                }
                Toggle("超支提醒", isOn: $store.settings.notifyOverspend)
                    .foregroundStyle(Theme.pink).tint(Theme.buttonFill)
                    .padding().pinkBorderBox()
                Text("分類預算").font(.headline).foregroundStyle(Theme.pink)
                ForEach(categories, id: \.self) { category in
                    budgetRow(title: category,
                              budget: store.settings.categoryBudgets[category] ?? 0,
                              spent: spent(category),
                              text: Binding(
                                get: { categoryTexts[category] ?? "" },
                                set: { categoryTexts[category] = $0 })) {
                        saveAmount(title: category,
                                   text: categoryTexts[category] ?? "") {
                            store.settings.categoryBudgets[category] = $0
                        }
                    }
                }
            }.padding()
        }
        .background(Theme.cream.ignoresSafeArea())
        .creamPage(title: "預算管理")
        .onAppear {
            totalText = store.settings.monthlyTotal > 0
                ? amountText(store.settings.monthlyTotal) : ""
            for c in categories {
                let v = store.settings.categoryBudgets[c] ?? 0
                categoryTexts[c] = v > 0 ? amountText(v) : ""
            }
            checkOverspend()
        }
        .onChange(of: store.settings) { _, _ in checkOverspend() }
    }

    private func budgetRow(title: String, budget: Double, spent: Double,
                           text: Binding<String>, onSave: @escaping () -> Void) -> some View {
        let remaining = budget - spent
        let fraction = budget > 0 ? min(spent / budget, 1) : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.bold()).foregroundStyle(Theme.pink)
                Spacer()
                if budget > 0 {
                    Text(remaining >= 0
                         ? "剩 NT$ \(amountText(remaining))"
                         : "超支 NT$ \(amountText(-remaining))")
                        .font(.footnote.bold())
                        .foregroundStyle(remaining >= 0 ? Theme.pink : Theme.nosePink)
                }
            }
            if budget > 0 {
                ProgressView(value: fraction)
                    .tint(remaining >= 0 ? Theme.buttonFill : Theme.nosePink)
                Text("已花 NT$ \(amountText(spent)) / NT$ \(amountText(budget))")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 10) {
                TextField("", text: text,
                          prompt: Text("每月預算金額").foregroundStyle(Theme.pink))
                    .keyboardType(.decimalPad).foregroundStyle(Theme.pink)
                    .padding(10).pinkBorderBox()
                    .onChange(of: text.wrappedValue) { _, newValue in
                        // 貼上超長數字先截斷,儲存時再驗上限並提示。
                        if newValue.count > 15 {
                            text.wrappedValue = String(newValue.prefix(15))
                        }
                    }
                Button("儲存") { onSave() }
                    .font(.subheadline.bold()).foregroundStyle(Theme.buttonText)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Theme.buttonFill))
            }
            if let message = rowMessages[title] {
                Text(message)
                    .font(.footnote.bold())
                    .foregroundStyle(rowMessageIsError[title] == true
                                     ? Theme.nosePink : Theme.accent)
            }
        }.padding(14).pinkBorderBox()
    }

    private func checkOverspend() {
        guard store.settings.notifyOverspend else { return }
        var messages: [String] = []
        if store.settings.monthlyTotal > 0, spent > store.settings.monthlyTotal {
            messages.append("本月總預算已超支 NT$ \(amountText(spent - store.settings.monthlyTotal))")
        }
        for c in categories {
            let b = store.settings.categoryBudgets[c] ?? 0
            if b > 0, spent(c) > b {
                messages.append("\(c)預算已超支 NT$ \(amountText(spent(c) - b))")
            }
        }
        guard !messages.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "預算超支提醒"
            content.body = messages.joined(separator: "；")
            content.sound = .default
            let key = "noah.budget.notified.\(Calendar.current.component(.year, from: Date()))-\(Calendar.current.component(.month, from: Date()))-\(messages.joined())"
            guard !UserDefaults.standard.bool(forKey: key) else { return }
            UserDefaults.standard.set(true, forKey: key)
            center.add(UNNotificationRequest(
                identifier: key, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)))
        }
    }
}
