import SwiftUI

// MARK: - 薪水/收入計算 UI (天天記帳內)
//
// 主入口: IncomeHomeView, 由主代理在天天記帳放 NavigationLink 進入,
// 並以 LockGateView 包裝 (IncomeFeature.isLockable == true)。
// 模組預設不啟用: 未啟用時本頁只顯示開啟說明與身分多選, 不影響簡單記帳。

struct IncomeHomeView: View {
    @ObservedObject private var store: IncomeStore
    @State private var monthDate = Date()
    @State private var filterIdentity: IncomeIdentity?
    /// 單一 sheet 狀態:設定/新增/編輯共用一個 .sheet,
    /// 避免同一畫面掛多個 .sheet 互相擋住。
    private enum ActiveSheet: Identifiable {
        case settings
        case newEntry
        case editEntry(IncomeEntry)
        var id: String {
            switch self {
            case .settings: return "settings"
            case .newEntry: return "newEntry"
            case .editEntry(let entry): return "edit-\(entry.id.uuidString)"
            }
        }
    }
    @State private var activeSheet: ActiveSheet?
    /// 長按刪除先跳確認,和編輯頁刪除一致,不直接刪。
    @State private var pendingDeleteEntry: IncomeEntry?
    @State private var reportDimension: IncomeReportDimension = .item

    init(store: IncomeStore = .shared) {
        _store = ObservedObject(wrappedValue: store)
    }

    private var combined: IncomeSummary { store.summary(inMonthOf: monthDate) }
    private var filteredSummary: IncomeSummary {
        store.summary(inMonthOf: monthDate, identity: filterIdentity)
    }
    private var isCurrentMonth: Bool {
        Calendar.current.isDate(monthDate, equalTo: Date(), toGranularity: .month)
    }
    /// 要顯示小計的模式: 已啟用的, 加上本月有紀錄但已被停用的 (避免紀錄消失)。
    private var visibleIdentities: [IncomeIdentity] {
        let withEntries = Set(store.entries(inMonthOf: monthDate).map(\.identity))
        return IncomeIdentity.allCases.filter {
            store.settings.identities.contains($0) || withEntries.contains($0)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.settings.isEnabled {
                    enabledContent
                } else {
                    disabledContent
                }
            }
            .padding()
        }
        .creamPage(title: "薪水/收入計算")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 16) {
                    Button {
                        activeSheet = .settings
                    } label: {
                        Image(systemName: "gearshape").foregroundStyle(Theme.pink)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("薪水/收入計算設定")
                    if store.settings.isEnabled, !store.settings.identities.isEmpty {
                        Button {
                            activeSheet = .newEntry
                        } label: {
                            Image(systemName: "plus").foregroundStyle(Theme.pink)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("新增紀錄")
                    }
                }
            }
        }
        .tint(Theme.pink)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .settings:
                IncomeSettingsView(store: store)
            case .newEntry:
                IncomeEntryEditorView(
                    entry: nil,
                    defaultIdentity: filterIdentity ?? store.settings.identities.first ?? .sales,
                    availableIdentities: store.settings.identities,
                    onSave: { store.add($0) }
                )
            case .editEntry(let entry):
                IncomeEntryEditorView(
                    entry: entry,
                    defaultIdentity: entry.identity,
                    availableIdentities: store.settings.identities,
                    onSave: { store.update($0) },
                    onDelete: { store.delete($0) }
                )
            }
        }
        .confirmationDialog("確定要刪除這筆紀錄嗎?",
                            isPresented: Binding(
                                get: { pendingDeleteEntry != nil },
                                set: { if !$0 { pendingDeleteEntry = nil } }
                            ),
                            titleVisibility: .visible) {
            Button("刪除", role: .destructive) {
                if let entry = pendingDeleteEntry { store.delete(entry) }
                pendingDeleteEntry = nil
            }
            Button("取消", role: .cancel) { pendingDeleteEntry = nil }
        }
    }

    // MARK: 未啟用

    @ViewBuilder
    private var disabledContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("薪水/收入計算還沒開啟", systemImage: "dollarsign.circle")
                .font(.headline.bold())
                .foregroundStyle(Theme.pink)
            Text("天天記帳預設是簡單記帳。開啟後可以依身分模式詳細計算收入, 例如業務的抽成和違約金、時薪的加班倍率、老闆的淨利。可以同時選多種身分, 各自小計再合併總額。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
            Text(IncomeFeature.lockDescription)
                .font(.footnote)
                .foregroundStyle(Theme.pink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .pinkBorderBox()

        Text("先選你的身分 (可多選)")
            .font(.subheadline.bold())
            .foregroundStyle(Theme.pink)
        IncomeIdentityPickerSection(store: store)

        Button {
            store.setEnabled(true)
        } label: {
            PinkButtonLabel(
                title: store.settings.identities.isEmpty ? "先選至少一種身分" : "開啟薪水/收入計算",
                systemImage: "checkmark"
            )
        }
        .disabled(store.settings.identities.isEmpty)
        .opacity(store.settings.identities.isEmpty ? 0.5 : 1)
    }

    // MARK: 已啟用

    @ViewBuilder
    private var enabledContent: some View {
        monthSwitcher
        combinedCard
        if !store.pendingEntries.isEmpty || combined.pendingReimbursement > 0 {
            pendingCard
        }
        if store.settings.identities.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("還沒選身分模式, 選了才能新增紀錄。")
                    .font(.subheadline)
                    .foregroundStyle(Theme.pink)
                Button {
                    activeSheet = .settings
                } label: {
                    PinkButtonLabel(title: "選身分模式", systemImage: "person.2")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .pinkBorderBox()
        } else {
            identitySubtotals
            filterChips
            dailyList
            reportSection
            Button {
                activeSheet = .newEntry
            } label: {
                PinkButtonLabel(title: "新增紀錄", systemImage: "plus")
            }
        }
    }

    private var monthSwitcher: some View {
        HStack {
            Button {
                moveMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left").foregroundStyle(Theme.pink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("上個月")
            Spacer()
            VStack(spacing: 2) {
                Text(monthTitle)
                    .font(.headline.bold())
                    .foregroundStyle(Theme.pink)
                if !isCurrentMonth {
                    Button("回到本月") { monthDate = Date() }
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            Spacer()
            Button {
                moveMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right").foregroundStyle(Theme.pink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("下個月")
        }
        .padding(.horizontal, 4)
    }

    private var monthTitle: String {
        let calendar = Calendar.current
        return NoahDate.monthTitle(
            year: calendar.component(.year, from: monthDate),
            month: calendar.component(.month, from: monthDate)
        )
    }

    private func moveMonth(by value: Int) {
        if let moved = Calendar.current.date(byAdding: .month, value: value, to: monthDate) {
            monthDate = moved
        }
    }

    private var combinedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(isCurrentMonth ? "本月淨收入" : "該月淨收入")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                Spacer()
                Text(IncomeMoney.text(combined.net))
                    .font(.title2.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
            }
            HStack(spacing: 12) {
                statBlock(title: "總收入", value: IncomeMoney.text(combined.gross))
                statBlock(title: "平均日收", value: IncomeMoney.text(combined.averageDailyNet))
                statBlock(title: "待收款", value: IncomeMoney.text(combined.pending))
            }
            if combined.verbalEstimate > 0 {
                Text("口頭成交預估 \(IncomeMoney.text(combined.verbalEstimate)) (還沒確定, 不算進收入)")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
            }
            if let best = combined.bestDay, combined.activeDays > 1 {
                Text("最好的一天 \(NoahDate.text(best.date)) \(IncomeMoney.text(best.net))")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
            }
            if let worst = combined.worstDay, combined.activeDays > 1 {
                Text("最少的一天 \(NoahDate.text(worst.date)) \(IncomeMoney.text(worst.net))")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
            }
            if store.settings.monthlyTarget > 0 {
                targetProgress
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .pinkBorderBox()
    }

    private var targetProgress: some View {
        let target = store.settings.monthlyTarget
        let ratio = target > 0 ? combined.net / target : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("月目標 \(IncomeMoney.text(target))")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                Spacer()
                Text("已達 \(String(format: "%.0f", (min(max(ratio, 0), 999) * 100).rounded()))%")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
            }
            ProgressView(value: min(max(ratio, 0), 1))
                .tint(Theme.pink)
        }
    }

    private func statBlock(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(Theme.pink)
            Text(value)
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    private var pendingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("待收款提醒", systemImage: "bell")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
            ForEach(Array(store.pendingEntries.prefix(5))) { entry in
                Button {
                    activeSheet = .editEntry(entry)
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.listTitle)
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.pink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(pendingDetail(entry))
                                .font(.footnote)
                                .foregroundStyle(entry.isOverdue ? Color.red : Theme.pink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Text(IncomeMoney.text(entry.pendingAmount))
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                    }
                }
            }
            if combined.pendingReimbursement > 0 {
                Text("待報銷成本 \(IncomeMoney.text(combined.pendingReimbursement))")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .pinkBorderBox()
    }

    private func pendingDetail(_ entry: IncomeEntry) -> String {
        var parts = [entry.identity.displayName, entry.paymentStatus.displayName]
        if let dueDate = entry.dueDate, let label = entry.identity.dueDateLabel {
            parts.append("\(label) \(NoahDate.text(dueDate))")
        }
        if entry.isOverdue { parts.append("已逾期") }
        return parts.joined(separator: " · ")
    }

    private var identitySubtotals: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("各模式小計")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
            ForEach(visibleIdentities) { identity in
                let summary = store.summary(inMonthOf: monthDate, identity: identity)
                Button {
                    filterIdentity = filterIdentity == identity ? nil : identity
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: identity.systemImage)
                            .foregroundStyle(filterIdentity == identity ? Theme.buttonText : Theme.pink)
                            .frame(width: 34, height: 34)
                            .background(filterIdentity == identity ? Theme.buttonFill : Theme.cream)
                            .clipShape(Circle())
                            .overlay { Circle().stroke(Theme.pink, lineWidth: 1.5) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(identity.displayName
                                 + (store.settings.identities.contains(identity) ? "" : " (已停用)"))
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.pink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("\(summary.entryCount) 筆 · 總收入 \(IncomeMoney.text(summary.gross))"
                                 + (summary.pending > 0 ? " · 待收 \(IncomeMoney.text(summary.pending))" : ""))
                                .font(.footnote)
                                .foregroundStyle(Theme.pink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Spacer()
                        Text(IncomeMoney.text(summary.net))
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                    }
                    .padding(10)
                    .pinkBorderBox()
                }
            }
            Text("點模式卡片可以只看該模式, 再點一次取消。")
                .font(.caption)
                .foregroundStyle(Theme.pink)
        }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "全部", selected: filterIdentity == nil) { filterIdentity = nil }
                ForEach(visibleIdentities) { identity in
                    chip(title: identity.displayName, selected: filterIdentity == identity) {
                        filterIdentity = identity
                    }
                }
            }
        }
    }

    private func chip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.bold())
                .foregroundStyle(selected ? Theme.buttonText : Theme.pink)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(selected ? Theme.buttonFill : Theme.cream)
                .clipShape(Capsule())
                .overlay { Capsule().stroke(Theme.pink, lineWidth: 1.5) }
        }
    }

    @ViewBuilder
    private var dailyList: some View {
        let days = store.dailyTotals(inMonthOf: monthDate, identity: filterIdentity)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("每日收入")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                Spacer()
                if filterIdentity != nil {
                    Text("淨收入 \(IncomeMoney.text(filteredSummary.net))")
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                }
            }
            if days.isEmpty {
                Text("這個月還沒有紀錄, 點下方新增紀錄。")
                    .font(.subheadline)
                    .foregroundStyle(Theme.pink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .pinkBorderBox()
            } else {
                ForEach(days) { day in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(NoahDate.text(day.date))
                                .font(.footnote.bold())
                                .foregroundStyle(Theme.pink)
                            Spacer()
                            Text(IncomeMoney.text(day.net))
                                .font(.footnote.bold())
                                .foregroundStyle(Theme.pink)
                        }
                        ForEach(day.entries) { entry in
                            entryRow(entry)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .pinkBorderBox()
                }
            }
        }
    }

    private func entryRow(_ entry: IncomeEntry) -> some View {
        Button {
            activeSheet = .editEntry(entry)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.listTitle)
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(entryDetail(entry))
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(entryAmountText(entry))
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(1)
                    if entry.pendingAmount > 0 {
                        Text("待收 \(IncomeMoney.text(entry.pendingAmount))")
                            .font(.caption)
                            .foregroundStyle(entry.isOverdue ? Color.red : Theme.pink)
                    }
                }
            }
        }
        .contextMenu {
            Button(role: .destructive) {
                pendingDeleteEntry = entry
            } label: {
                Label("刪除", systemImage: "trash")
            }
        }
    }

    private func entryDetail(_ entry: IncomeEntry) -> String {
        var parts = [entry.identity.displayName, entry.status.displayName, entry.paymentStatus.displayName]
        if !entry.identity.isDiscreet {
            if !entry.client.isEmpty { parts.append(entry.client) }
            if !entry.platform.isEmpty { parts.append(entry.platform) }
        }
        return parts.joined(separator: " · ")
    }

    private func entryAmountText(_ entry: IncomeEntry) -> String {
        switch entry.status {
        case .verbal: return "預估 \(IncomeMoney.text(entry.verbalEstimate))"
        case .returned: return "已退貨"
        case .confirmed, .breached: return IncomeMoney.text(entry.netIncome)
        }
    }

    @ViewBuilder
    private var reportSection: some View {
        let rows = store.report(inMonthOf: monthDate, by: reportDimension, identity: filterIdentity)
        let maxNet = rows.map { abs($0.net) }.max() ?? 0
        VStack(alignment: .leading, spacing: 10) {
            Text("報表")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
            Picker("報表方式", selection: $reportDimension) {
                ForEach(IncomeReportDimension.allCases) { dimension in
                    Text(dimension.displayName).tag(dimension)
                }
            }
            .pickerStyle(.segmented)
            .tint(Theme.pink)
            if rows.isEmpty {
                Text("這個月還沒有資料可以彙總。")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
            } else {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(row.name)
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.pink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text("\(row.count) 筆 · \(IncomeMoney.text(row.net))")
                                .font(.footnote.bold())
                                .foregroundStyle(Theme.pink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .layoutPriority(1)
                        }
                        GeometryReader { geometry in
                            Capsule()
                                .fill(Theme.pink.opacity(0.35))
                                .frame(width: maxNet > 0
                                       ? geometry.size.width * CGFloat(max(row.net, 0) / maxNet)
                                       : 0)
                        }
                        .frame(height: 6)
                        if row.pending > 0 {
                            Text("待收款 \(IncomeMoney.text(row.pending))")
                                .font(.caption)
                                .foregroundStyle(Theme.pink)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .pinkBorderBox()
    }
}

// MARK: - 身分多選

struct IncomeIdentityPickerSection: View {
    @ObservedObject var store: IncomeStore

    var body: some View {
        VStack(spacing: 10) {
            ForEach(IncomeIdentity.allCases) { identity in
                Button {
                    store.toggleIdentity(identity)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: identity.systemImage)
                            .foregroundStyle(Theme.pink)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(identity.displayName)
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.pink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(identity.shortDescription)
                                .font(.footnote)
                                .foregroundStyle(Theme.pink)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Image(systemName: store.isSelected(identity)
                              ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(Theme.pink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .pinkBorderBox()
                }
            }
        }
    }
}

// MARK: - 設定

struct IncomeSettingsView: View {
    @ObservedObject var store: IncomeStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // 標題固定在導覽列 (creamPage),不跟著內容捲走;
        // creamPage 也帶鍵盤收起鈕,捲動可互動收鍵盤。
        NavigationStack {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {

                Toggle(isOn: Binding(
                    get: { store.settings.isEnabled },
                    set: { store.setEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("開啟薪水/收入計算")
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                        Text("關閉時天天記帳維持簡單記帳, 已記的收入紀錄不會被刪掉。")
                            .font(.footnote)
                            .foregroundStyle(Theme.pink)
                    }
                }
                .tint(Theme.pink)
                .padding()
                .pinkBorderBox()

                IncomeNumberField(
                    title: "本月淨收入目標 (0 表示不設定)",
                    value: Binding(
                        get: { store.settings.monthlyTarget },
                        set: { store.settings.monthlyTarget = IncomeMoney.clamped($0) }
                    ),
                    placeholder: "NT$"
                )

                Label(IncomeFeature.lockDescription, systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .pinkBorderBox()

                Text("身分模式 (可多選)")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                IncomeIdentityPickerSection(store: store)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .tint(Theme.pink)
        .creamPage(title: "薪水/收入計算設定")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { dismiss() }
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        }
    }
}

// MARK: - 新增/編輯紀錄 (依模式顯示專屬欄位)

struct IncomeEntryEditorView: View {
    let entry: IncomeEntry?
    let availableIdentities: [IncomeIdentity]
    let onSave: (IncomeEntry) -> Void
    let onDelete: ((IncomeEntry) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var draft: IncomeEntry
    @State private var showingDeleteConfirm = false

    init(entry: IncomeEntry?,
         defaultIdentity: IncomeIdentity,
         availableIdentities: [IncomeIdentity] = IncomeIdentity.allCases,
         onSave: @escaping (IncomeEntry) -> Void,
         onDelete: ((IncomeEntry) -> Void)? = nil) {
        self.entry = entry
        self.availableIdentities = availableIdentities
        self.onSave = onSave
        self.onDelete = onDelete
        _draft = State(initialValue: entry ?? IncomeEntry(identity: defaultIdentity))
    }

    /// 可選身分: 已啟用的, 加上這筆紀錄原本的身分 (停用後編輯舊紀錄不被迫改身分)。
    private var selectableIdentities: [IncomeIdentity] {
        var list = availableIdentities
        if !list.contains(draft.identity) { list.append(draft.identity) }
        return list.isEmpty ? IncomeIdentity.allCases : list
    }

    private var suggested: Double {
        draft.identity.suggestedAmount(extra: draft.extraNumbers)
    }

    private var canSave: Bool {
        draft.amount > 0 || draft.breachPenalty > 0 || draft.identityAdditions > 0
    }

    var body: some View {
        // 標題固定在導覽列 (creamPage),儲存鈕固定在底部 safe area,
        // 鍵盤跳出來時儲存鈕跟著浮在鍵盤上方,不被蓋住;
        // creamPage 帶鍵盤收起鈕,捲動也可互動收鍵盤。
        NavigationStack {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                identityPicker
                basicSection
                specificSection
                commissionSection
                statusSection
                partySection
                trialCard

                if entry != nil, onDelete != nil {
                    Button(role: .destructive) {
                        showingDeleteConfirm = true
                    } label: {
                        Label("刪除這筆紀錄", systemImage: "trash")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.red)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                    }
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button {
                save()
            } label: {
                PinkButtonLabel(title: "儲存", systemImage: "checkmark")
            }
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.5)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(Theme.cream)
            .overlay(alignment: .top) {
                Rectangle().fill(Theme.pink.opacity(0.25)).frame(height: 1)
            }
        }
        .tint(Theme.pink)
        .creamPage(title: entry == nil ? "新增收入紀錄" : "編輯收入紀錄")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        }
        .confirmationDialog("確定要刪除這筆紀錄嗎?",
                            isPresented: $showingDeleteConfirm,
                            titleVisibility: .visible) {
            Button("刪除", role: .destructive) {
                if let entry { onDelete?(entry) }
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("刪掉後這筆收入紀錄就找不回來了。")
        }
    }

    // MARK: 區塊

    private var identityPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("身分模式")
                .font(.footnote.bold())
                .foregroundStyle(Theme.pink)
            Picker("身分模式", selection: Binding(
                get: { draft.identity },
                set: { newIdentity in
                    if draft.unit == draft.identity.defaultUnit {
                        draft.unit = newIdentity.defaultUnit
                    }
                    draft.identity = newIdentity
                }
            )) {
                ForEach(selectableIdentities) { identity in
                    Label(identity.displayName, systemImage: identity.systemImage)
                        .tag(identity)
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.pink)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .pinkBorderBox()
            Text(draft.identity.calculationNote)
                .font(.caption)
                .foregroundStyle(Theme.pink)
        }
    }

    private var basicSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("基本")
            BilingualDateTimePicker(title: "日期", date: $draft.date, showsTime: false)
            textField(title: "標題/品項",
                      text: $draft.title,
                      placeholder: draft.identity.titlePlaceholder)
            HStack(alignment: .top, spacing: 12) {
                numberField(title: draft.identity.quantityLabel,
                            value: Binding(get: { draft.quantity },
                                           set: { draft.quantity = $0 }),
                            placeholder: "1")
                textField(title: "單位", text: $draft.unit, placeholder: draft.identity.defaultUnit)
            }
            if draft.quantity > 0, draft.quantity != 1, !draft.title.isEmpty {
                Text("顯示為「\(draft.displayTitle)」")
                    .font(.caption)
                    .foregroundStyle(Theme.pink)
            }
            numberField(title: draft.identity.amountLabel,
                        value: Binding(get: { draft.amount },
                                       set: { draft.amount = $0 }),
                        placeholder: "NT$")
            if suggested > 0, abs(suggested - draft.amount) > 0.5 {
                Button {
                    draft.amount = suggested
                } label: {
                    Label("依專屬欄位試算 \(IncomeMoney.text(suggested)), 點按套用",
                          systemImage: "function")
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
        }
    }

    @ViewBuilder
    private var specificSection: some View {
        let fields = draft.identity.fieldDefinitions
        if !fields.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("\(draft.identity.displayName)專屬欄位")
                ForEach(fields) { field in
                    fieldRow(field)
                        .id("\(draft.identity.rawValue)-\(field.key)")
                }
            }
        }
    }

    @ViewBuilder
    private func fieldRow(_ field: IncomeFieldDefinition) -> some View {
        switch field.kind {
        case .text:
            textField(title: field.title,
                      text: Binding(get: { draft.extraTexts[field.key] ?? "" },
                                    set: { draft.extraTexts[field.key] = $0 }),
                      placeholder: field.placeholder)
        case .money, .number, .percent:
            numberField(title: field.unit.isEmpty ? field.title : "\(field.title) (\(field.unit))",
                        value: Binding(get: { draft.extraNumbers[field.key] ?? 0 },
                                       set: { draft.extraNumbers[field.key] = $0 }),
                        placeholder: field.placeholder)
        }
    }

    private var commissionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("抽成與成本")
            // 四個選項用 segmented 會截斷「百分比+固定」,改選單式完整顯示。
            Picker("抽成方式", selection: $draft.commissionMethod) {
                ForEach(IncomeCommissionMethod.allCases) { method in
                    Text(method.displayName).tag(method)
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.pink)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 8)
            .pinkBorderBox()
            if draft.commissionMethod.usesRate {
                numberField(title: "抽成百分比 (%)",
                            value: Binding(get: { draft.commissionRate },
                                           set: { draft.commissionRate = $0 }),
                            placeholder: "例如 10")
            }
            if draft.commissionMethod.usesFixed {
                numberField(title: "固定抽成金額",
                            value: Binding(get: { draft.commissionFixed },
                                           set: { draft.commissionFixed = $0 }),
                            placeholder: "NT$")
            }
            Toggle(isOn: Binding(
                get: { draft.commissionAmountOverride != nil },
                set: { draft.commissionAmountOverride = $0 ? draft.commissionAmount : nil }
            )) {
                Text("手動指定抽成金額")
                    .font(.subheadline)
                    .foregroundStyle(Theme.pink)
            }
            .tint(Theme.pink)
            if draft.commissionAmountOverride != nil {
                numberField(title: "抽成金額",
                            value: Binding(get: { draft.commissionAmountOverride ?? 0 },
                                           set: { draft.commissionAmountOverride = $0 }),
                            placeholder: "NT$")
            } else if draft.commissionMethod != .none {
                Text("抽成金額 \(IncomeMoney.text(draft.commissionAmount))")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
            }
            HStack(alignment: .top, spacing: 12) {
                numberField(title: "可報銷成本",
                            value: Binding(get: { draft.costReimbursable },
                                           set: { draft.costReimbursable = $0 }),
                            placeholder: "NT$")
                numberField(title: "不可報銷成本",
                            value: Binding(get: { draft.costNonReimbursable },
                                           set: { draft.costNonReimbursable = $0 }),
                            placeholder: "NT$")
            }
            if draft.costReimbursable > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("報銷狀態")
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                    Picker("報銷狀態", selection: $draft.reimbursementStatus) {
                        ForEach(IncomeReimbursementStatus.allCases) { status in
                            Text(status.displayName).tag(status)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.pink)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 8)
                    .pinkBorderBox()
                }
            }
        }
    }

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("狀態與收款")
            VStack(alignment: .leading, spacing: 6) {
                Text("成交狀態")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                Picker("成交狀態", selection: $draft.status) {
                    ForEach(IncomeDealStatus.allCases) { status in
                        Text(status.displayName).tag(status)
                    }
                }
                .pickerStyle(.segmented)
                .tint(Theme.pink)
            }
            if draft.status == .verbal {
                Text("口頭成交只算預估, 確定後改成「確定」才會進本月收入。")
                    .font(.caption)
                    .foregroundStyle(Theme.pink)
            }
            if draft.status == .breached {
                numberField(title: "違約金 (計入收入)",
                            value: Binding(get: { draft.breachPenalty },
                                           set: { draft.breachPenalty = $0 }),
                            placeholder: "NT$")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("收款狀態")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                Picker("收款狀態", selection: $draft.paymentStatus) {
                    ForEach(IncomePaymentStatus.allCases) { status in
                        Text(status.displayName).tag(status)
                    }
                }
                .pickerStyle(.segmented)
                .tint(Theme.pink)
            }
            if draft.paymentStatus == .partial {
                numberField(title: "已收金額",
                            value: Binding(get: { draft.receivedAmount },
                                           set: { draft.receivedAmount = $0 }),
                            placeholder: "NT$")
            }
            if let dueLabel = draft.identity.dueDateLabel {
                Toggle(isOn: Binding(
                    get: { draft.dueDate != nil },
                    set: { draft.dueDate = $0 ? (draft.dueDate ?? Date()) : nil }
                )) {
                    Text("設定\(dueLabel)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.pink)
                }
                .tint(Theme.pink)
                if draft.dueDate != nil {
                    BilingualDateTimePicker(
                        title: dueLabel,
                        date: Binding(get: { draft.dueDate ?? Date() },
                                      set: { draft.dueDate = $0 }),
                        showsTime: false
                    )
                }
            }
        }
    }

    private var partySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("對象與備註")
            if let clientLabel = draft.identity.clientLabel {
                textField(title: clientLabel, text: $draft.client, placeholder: clientLabel)
            }
            if let platformLabel = draft.identity.platformLabel {
                textField(title: platformLabel, text: $draft.platform, placeholder: platformLabel)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("備註")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                TextField("", text: $draft.note, prompt: Text("備註").foregroundStyle(Theme.pink),
                          axis: .vertical)
                    .lineLimit(2...5)
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()
            }
            if draft.identity.isDiscreet {
                Text("低調顯示: 列表和報表不會露出標題、客戶和備註。")
                    .font(.caption)
                    .foregroundStyle(Theme.pink)
            }
        }
    }

    private var trialCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("即時試算")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
            trialRow(draft.identity.amountLabel, draft.amount)
            if draft.identityAdditions > 0 {
                trialRow("專屬加項", draft.identityAdditions)
            }
            if draft.commissionAmount > 0 {
                trialRow("抽成", -draft.commissionAmount)
            }
            if draft.costNonReimbursable > 0 {
                trialRow("不可報銷成本", -draft.costNonReimbursable)
            }
            if draft.identityDeductions > 0 {
                trialRow("專屬扣款", -draft.identityDeductions)
            }
            if draft.status == .breached, draft.breachPenalty > 0 {
                trialRow("違約金", draft.breachPenalty)
            }
            Divider().overlay(Theme.pink.opacity(0.4))
            HStack {
                Text(draft.status == .verbal ? "預估金額 (不進收入)" : "淨收入")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(IncomeMoney.text(draft.status == .verbal
                                      ? draft.verbalEstimate : draft.netIncome))
                    .font(.headline.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
            }
            if draft.pendingAmount > 0 {
                HStack {
                    Text("待收款")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                    Spacer()
                    Text(IncomeMoney.text(draft.pendingAmount))
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .pinkBorderBox()
    }

    private func trialRow(_ title: String, _ value: Double) -> some View {
        HStack {
            Text(title)
                .font(.footnote)
                .foregroundStyle(Theme.pink)
                .lineLimit(2)
            Spacer(minLength: 8)
            Text(IncomeMoney.text(value))
                .font(.footnote)
                .foregroundStyle(Theme.pink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
        }
    }

    // MARK: 小元件

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.bold())
            .foregroundStyle(Theme.pink)
    }

    private func textField(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote.bold())
                .foregroundStyle(Theme.pink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            TextField("", text: text, prompt: Text(placeholder).foregroundStyle(Theme.pink))
                .foregroundStyle(Theme.pink)
                .padding()
                .pinkBorderBox()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func numberField(title: String, value: Binding<Double>, placeholder: String) -> some View {
        IncomeNumberField(title: title, value: value, placeholder: placeholder)
    }

    private func save() {
        var saved = draft.sanitized()
        saved.title = saved.title.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.client = saved.client.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.platform = saved.platform.trimmingCharacters(in: .whitespacesAndNewlines)
        if saved.quantity < 0 { saved.quantity = 0 }
        if saved.costReimbursable <= 0 {
            saved.reimbursementStatus = .none
        } else if saved.reimbursementStatus == .none {
            saved.reimbursementStatus = .pending
        }
        if saved.paymentStatus == .paid, saved.receivedAmount <= 0 {
            saved.receivedAmount = max(saved.netIncome, 0)
        }
        if saved.paymentStatus == .pending {
            saved.receivedAmount = 0
        }
        saved.updatedAt = Date()
        onSave(saved)
        dismiss()
    }
}

// MARK: - 數字輸入框

/// 有本地文字狀態的數字輸入框: 打 "7." 或 "0" 時不會被格式化吃掉,
/// 外部套用試算金額時又會同步更新顯示。
struct IncomeNumberField: View {
    let title: String
    @Binding var value: Double
    let placeholder: String
    @State private var text: String

    init(title: String, value: Binding<Double>, placeholder: String) {
        self.title = title
        _value = value
        self.placeholder = placeholder
        _text = State(initialValue: IncomeMoney.inputText(value.wrappedValue))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote.bold())
                .foregroundStyle(Theme.pink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.pink))
                .keyboardType(.decimalPad)
                .foregroundStyle(Theme.pink)
                .padding()
                .pinkBorderBox()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: text) { _, newText in
            // 金額上限:超過 IncomeMoney.maxAmount 夾住,不存天文數字。
            value = IncomeMoney.clamped(
                Double(newText.replacingOccurrences(of: ",", with: "")) ?? 0)
        }
        .onChange(of: value) { _, newValue in
            let parsed = Double(text.replacingOccurrences(of: ",", with: "")) ?? 0
            if parsed != newValue {
                text = IncomeMoney.inputText(newValue)
            }
        }
    }
}
