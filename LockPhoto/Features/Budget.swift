import SwiftUI
import UserNotifications

struct BudgetSettings: Codable, Equatable {
    var monthlyTotal: Double = 0
    var categoryBudgets: [String: Double] = [:]
    var notifyOverspend: Bool = true

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        monthlyTotal = (try? c.decodeIfPresent(Double.self, forKey: .monthlyTotal)) ?? 0
        categoryBudgets = (try? c.decodeIfPresent(
            [String: Double].self, forKey: .categoryBudgets)) ?? [:]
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
    private let categories = ["餐飲", "交通", "購物", "娛樂", "醫療", "居住", "其他"]

    private var monthExpenses: [ExpenseItem] {
        let items = (UserDefaults.standard.data(forKey: "noah.expenses.v1")
            .flatMap { try? JSONDecoder().decode([ExpenseItem].self, from: $0) }) ?? []
        return items.filter {
            !$0.isIncome && Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }
    }
    private var spent: Double { monthExpenses.reduce(0) { $0 + $1.amount } }
    private func spent(_ category: String) -> Double {
        monthExpenses.filter { $0.category == category }.reduce(0) { $0 + $1.amount }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                budgetRow(title: "本月總預算", budget: store.settings.monthlyTotal,
                          spent: spent, text: $totalText) {
                    store.settings.monthlyTotal = Double(totalText) ?? 0
                }
                Toggle("超支提醒", isOn: $store.settings.notifyOverspend)
                    .foregroundStyle(Theme.pink).tint(Theme.pink)
                    .padding().pinkBorderBox()
                Text("分類預算").font(.headline).foregroundStyle(Theme.pink)
                ForEach(categories, id: \.self) { category in
                    budgetRow(title: category,
                              budget: store.settings.categoryBudgets[category] ?? 0,
                              spent: spent(category),
                              text: Binding(
                                get: { categoryTexts[category] ?? "" },
                                set: { categoryTexts[category] = $0 })) {
                        store.settings.categoryBudgets[category] =
                            Double(categoryTexts[category] ?? "") ?? 0
                    }
                }
            }.padding()
        }
        .background(Theme.cream.ignoresSafeArea())
        .creamPage(title: "預算管理")
        .onAppear {
            totalText = store.settings.monthlyTotal > 0
                ? String(Int(store.settings.monthlyTotal)) : ""
            for c in categories {
                let v = store.settings.categoryBudgets[c] ?? 0
                categoryTexts[c] = v > 0 ? String(Int(v)) : ""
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
                         ? "剩 NT$ \(Int(remaining.rounded()))"
                         : "超支 NT$ \(Int(-remaining.rounded()))")
                        .font(.footnote.bold())
                        .foregroundStyle(remaining >= 0 ? Theme.pink : Theme.nosePink)
                }
            }
            if budget > 0 {
                ProgressView(value: fraction)
                    .tint(remaining >= 0 ? Theme.pink : Theme.nosePink)
                Text("已花 NT$ \(Int(spent.rounded())) / NT$ \(Int(budget.rounded()))")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 10) {
                TextField("", text: text,
                          prompt: Text("每月預算金額").foregroundStyle(Theme.pink))
                    .keyboardType(.decimalPad).foregroundStyle(Theme.pink)
                    .padding(10).pinkBorderBox()
                Button("儲存") { onSave() }
                    .font(.subheadline.bold()).foregroundStyle(Theme.buttonText)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Theme.buttonFill))
            }
        }.padding(14).pinkBorderBox()
    }

    private func checkOverspend() {
        guard store.settings.notifyOverspend else { return }
        var messages: [String] = []
        if store.settings.monthlyTotal > 0, spent > store.settings.monthlyTotal {
            messages.append("本月總預算已超支 NT$ \(Int((spent - store.settings.monthlyTotal).rounded()))")
        }
        for c in categories {
            let b = store.settings.categoryBudgets[c] ?? 0
            if b > 0, spent(c) > b {
                messages.append("\(c)預算已超支 NT$ \(Int((spent(c) - b).rounded()))")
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
