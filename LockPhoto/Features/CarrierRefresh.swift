import SwiftUI
import UIKit
import UserNotifications

// MARK: - 載具卡刷新設定
//
// 載具卡(即時動態)放上鎖定畫面後最多留 4 小時,到期會自己消失。
// 這裡提供三種互相獨立、可以自由同時開啟的刷新方式:
// (a) 伺服器定時推送:每 3 小時由伺服器推送放卡,註冊/關閉失敗會在設定頁顯示原因。
// (b) 捷徑自動化:使用者自己在「捷徑」App 建 8 個每天的自動化,App 只能教學和打勾。
// (c) 消失前通知:本地通知提醒,點通知或按鈕會打開 App 並重新放卡。
//
// 主代理整合時要做的事:
// 1. 在 NoahArkApp 的 init() 裡呼叫 CarrierNotificationDelegate.install(),
//    這樣 App 被結束後點通知進來也接得到(要在 App 啟動完成前掛上 delegate)。
// 2. 每次成功放卡後呼叫 CarrierNotificationScheduler.recordCardStarted(),
//    位置包括 CarrierView 按「上島顯示4小時」成功之後,和 StartLockCardIntent
//    的 perform() 成功之後。不呼叫的話,方式 (c) 不知道上次放卡時間,不會排通知。
// 3. 在載具條碼頁或設定頁放 NavigationLink 到 CarrierRefreshSettingsView()。

// MARK: - 設定資料

struct CarrierRefreshSettings: Codable, Equatable {
    // (a) 伺服器定時推送開關。
    var serverPushEnabled = false
    // (b) 捷徑自動化:只是記錄使用者有沒有在用這個方式,App 無法建立或刪除自動化。
    var shortcutsEnabled = false
    // 第一個自動化時間(時/分),之後每 3 小時一個,共 8 個。
    var shortcutStartHour = 0
    var shortcutStartMinute = 0
    // 已建好的自動化時間,格式 "HH:mm",用來打勾。
    var shortcutDoneTimes: [String] = []
    // (c) 消失前通知
    var notificationEnabled = false
    // 消失前幾分鐘提醒。卡片留 4 小時,提前 15 分鐘就是放卡後約 3 小時 45 分提醒。
    var notificationLeadMinutes = 15
}

enum CarrierRefreshSettingsStorage {
    static let key = "noah.carrier.refresh.v1"

    static func load() -> CarrierRefreshSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let settings = try? JSONDecoder().decode(CarrierRefreshSettings.self, from: data)
        else {
            return CarrierRefreshSettings()
        }
        return settings
    }

    static func save(_ settings: CarrierRefreshSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

final class CarrierRefreshStore: ObservableObject {
    static let shared = CarrierRefreshStore()

    @Published var settings: CarrierRefreshSettings {
        didSet { CarrierRefreshSettingsStorage.save(settings) }
    }

    init() {
        settings = CarrierRefreshSettingsStorage.load()
    }

    // 每 3 小時一個、共 8 個自動化時間,格式 "HH:mm",依時間先後排好。
    var shortcutTimes: [String] {
        let start = settings.shortcutStartHour * 60 + settings.shortcutStartMinute
        return (0..<8).map { index in
            let total = (start + index * 180) % (24 * 60)
            return String(format: "%02d:%02d", total / 60, total % 60)
        }
    }

    func isShortcutDone(_ time: String) -> Bool {
        settings.shortcutDoneTimes.contains(time)
    }

    func toggleShortcutDone(_ time: String) {
        if let index = settings.shortcutDoneTimes.firstIndex(of: time) {
            settings.shortcutDoneTimes.remove(at: index)
        } else {
            settings.shortcutDoneTimes.append(time)
        }
    }
}

// MARK: - 消失前通知排程

enum CarrierNotificationScheduler {
    static let categoryIdentifier = "noah.carrier.refresh"
    static let actionIdentifier = "noah.carrier.refresh.reshow"
    static let requestIdentifier = "noah.carrier.refresh.expiry"
    static let lastStartKey = "noah.carrier.lastStart"

    // 卡片在鎖定畫面最多留 4 小時(和 LockCardService 的 dismissalPolicy 一致)。
    static let cardLifetime: TimeInterval = 4 * 60 * 60

    // 註冊通知分類和「重新顯示」按鈕。和既有分類合併,不覆蓋其他功能之後加的分類。
    static func registerCategory() async {
        let action = UNNotificationAction(
            identifier: actionIdentifier,
            title: "重新顯示",
            options: [.foreground]
        )
        let category = UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [action],
            intentIdentifiers: [],
            options: []
        )
        let center = UNUserNotificationCenter.current()
        var categories = await center.notificationCategories()
        categories = categories.filter { $0.identifier != categoryIdentifier }
        categories.insert(category)
        center.setNotificationCategories(categories)
    }

    // 向使用者要通知權限,回傳有沒有拿到。
    static func requestAuthorization() async -> Bool {
        await registerCategory()
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func remainingSeconds(now: Date = Date()) -> Int {
        guard let last = lastStartDate() else { return 0 }
        return max(0, Int(last.addingTimeInterval(cardLifetime).timeIntervalSince(now)))
    }

    static func lastStartDate() -> Date? {
        let interval = UserDefaults.standard.double(forKey: lastStartKey)
        guard interval > 0 else { return nil }
        return Date(timeIntervalSince1970: interval)
    }

    // 每次成功放卡後呼叫:記下時間,並依設定排下一次消失前通知。
    static func recordCardStarted(at date: Date = Date()) {
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: lastStartKey)
        Task { await rescheduleFromLastStart() }
    }

    // 依上次放卡時間重新排通知。設定關閉、沒有放卡紀錄、或卡片已經消失時,不排。
    static func rescheduleFromLastStart() async {
        let settings = CarrierRefreshSettingsStorage.load()
        guard settings.notificationEnabled, let lastStart = lastStartDate() else {
            cancelScheduled()
            return
        }

        let expiry = lastStart.addingTimeInterval(cardLifetime)
        let now = Date()
        guard now < expiry else {
            // 卡片已經消失,這張通知再跳也沒意義,等下次放卡再排。
            cancelScheduled()
            return
        }

        var fireDate = expiry.addingTimeInterval(-TimeInterval(settings.notificationLeadMinutes * 60))
        if fireDate <= now {
            // 已經過了預定提醒時間但卡片還沒消失(例如剛剛才打開這個開關),10 秒後提醒。
            fireDate = now.addingTimeInterval(10)
        }

        let content = UNMutableNotificationContent()
        content.title = "載具卡快消失了"
        content.body = "點一下重新顯示,讓鎖定畫面繼續有載具卡。"
        content.sound = .default
        content.categoryIdentifier = categoryIdentifier
        content.userInfo = ["noah.carrier.action": "reshow"]

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(fireDate.timeIntervalSinceNow, 1),
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: requestIdentifier,
            content: content,
            trigger: trigger
        )

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [requestIdentifier])
        try? await center.add(request)
    }

    static func cancelScheduled() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [requestIdentifier])
    }

    // 下一次通知預定時間,給設定頁顯示用。沒有排就回傳 nil。
    static func nextNotificationDate() -> Date? {
        let settings = CarrierRefreshSettingsStorage.load()
        guard settings.notificationEnabled, let lastStart = lastStartDate() else { return nil }
        let expiry = lastStart.addingTimeInterval(cardLifetime)
        guard Date() < expiry else { return nil }
        return expiry.addingTimeInterval(-TimeInterval(settings.notificationLeadMinutes * 60))
    }

    // 重新放卡並重新計時。點通知、按「重新顯示」按鈕、載具頁按鈕都走這裡。
    @MainActor
    static func refreshCardNow() async throws {
        try await LockCardService.startLockScreenOnlyCard()
        recordCardStarted()
    }

    /// 覆蓋安裝更新 App 時,系統會結束 Live Activity,鎖屏卡消失但計時還在。
    /// App 回前景時檢查:還在 4 小時內、目前沒有可見的卡,就自動重新放卡,
    /// 消失時間沿用原本的,計時不重置。
    /// 注意不能用 CFBundleVersion 判斷更新:每版 build number 沒變,
    /// 舊寫法永遠判定「沒更新」,恢復從未生效。
    @MainActor
    static func restoreCardAfterUpdateIfNeeded() async {
        guard let lastStart = lastStartDate() else { return }
        let expiry = lastStart.addingTimeInterval(cardLifetime)
        guard Date() < expiry, !LockCardService.hasVisibleCard,
              SharedStore.loadImage() != nil else { return }
        try? await LockCardService.startLockScreenOnlyCard(dismissAfter: expiry)
    }
}

// MARK: - 通知 delegate(自包含,主代理只要呼叫 install())

final class CarrierNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = CarrierNotificationDelegate()

    // 在 NoahArkApp 的 init() 裡呼叫一次。
    // 注意:如果之後其他功能也要用 UNUserNotificationCenter delegate,
    // 要改成一個共用 delegate 分派,不要互相覆蓋。
    static func install() {
        UNUserNotificationCenter.current().delegate = shared
        Task { await CarrierNotificationScheduler.registerCategory() }
    }

    // App 在前景時也顯示通知橫幅。
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // 跳通知前先偵測:載具卡還在鎖定畫面就不跳,不在才跳。
        let isCarrier = notification.request.identifier
            == CarrierNotificationScheduler.requestIdentifier
        if isCarrier {
            Task { @MainActor in
                if LockCardService.hasVisibleCard {
                    completionHandler([])
                } else {
                    completionHandler([.banner, .sound, .list])
                }
            }
            return
        }
        completionHandler([.banner, .sound, .list])
    }

    // 點通知本體或「重新顯示」按鈕:打開 App 後重新放卡。
    // 本地通知沒辦法在背景靜默重放卡片,所以一定會打開 App,設定頁有寫明。
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        let isCarrierNotification = request.identifier == CarrierNotificationScheduler.requestIdentifier
            || request.content.categoryIdentifier == CarrierNotificationScheduler.categoryIdentifier
        let isRefreshAction = response.actionIdentifier == UNNotificationDefaultActionIdentifier
            || response.actionIdentifier == CarrierNotificationScheduler.actionIdentifier

        if isCarrierNotification && isRefreshAction {
            Task { @MainActor in
                try? await CarrierNotificationScheduler.refreshCardNow()
            }
        }
        completionHandler()
    }
}

// MARK: - 設定頁

struct CarrierRefreshSettingsView: View {
    @ObservedObject private var store = CarrierRefreshStore.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var notificationStatusText = ""
    @State private var actionStatusText = ""
    @State private var serverPushStatusText = CarrierServerPush.lastStatusMessage
    @State private var serverPushStatusIsError = CarrierServerPush.lastStatusIsError
    @State private var serverPushBusy = false

    // 深色時底色用黑色(貓咪奶茶深色方向),淺色用米白;字一律粉色。
    private var background: Color { Theme.cream } // 深色統一帶咖黑,不用純黑

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("載具卡放上鎖定畫面後最多留 4 小時,到期會自己消失。下面三種刷新方式互相獨立,可以同時開,也可以只開一種。")
                    .font(.subheadline)
                    .foregroundStyle(Theme.pink)

                serverPushSection
                shortcutsSection
                notificationSection

                if !actionStatusText.isEmpty {
                    Text(actionStatusText)
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                }
            }
            .padding()
        }
        .background(background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .topGlassBar()
        .toolbar {
            ToolbarItem(placement: .principal) {
                PageTitle(title: "載具卡刷新")
            }
        }
        .tint(Theme.pink)
        .task { await refreshNotificationStatusText() }
    }

    // MARK: (a) 伺服器定時推送

    private var serverPushSection: some View {
        sectionCard {
            HStack {
                Label("伺服器定時推送", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                Spacer()
                Toggle("", isOn: $store.settings.serverPushEnabled)
                    .labelsHidden()
                    .tint(Theme.buttonFill)
                    .disabled(serverPushBusy)
                    .onChange(of: store.settings.serverPushEnabled) { _, enabled in
                        handleServerPushToggle(enabled)
                    }
            }
            Text("伺服器每 3 小時推送一次載具條碼到鎖定畫面,手機重開後也會自動推送;推送失敗會在連上網路後重推,直到成功。需要網路;Apple 規定這種推送會亮螢幕並在動態島展開一下,不是完全靜默。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
            if serverPushBusy {
                Text("處理中…")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
            } else if !serverPushStatusText.isEmpty {
                Text(serverPushStatusText)
                    .font(.footnote.bold())
                    .foregroundStyle(serverPushStatusIsError
                                     ? Theme.nosePink : Theme.accent)
            }
        }
    }

    // MARK: (b) 捷徑自動化教學

    private var shortcutsSection: some View {
        sectionCard {
            HStack {
                Label("捷徑自動化", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                Spacer()
                Toggle("", isOn: $store.settings.shortcutsEnabled)
                    .labelsHidden()
                    .tint(Theme.buttonFill)
            }
            Text("在手機本機執行,不需要網路,也不會跳提醒。App 沒辦法幫你建立自動化,要自己在「捷徑」App 建 8 個。關掉這個開關不會刪除已經建好的自動化,要刪要去「捷徑」App 刪。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)

            if store.settings.shortcutsEnabled {
                DatePicker(
                    "第一個時間",
                    selection: shortcutStartBinding,
                    displayedComponents: .hourAndMinute
                )
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
                .tint(Theme.buttonFill)

                Text("之後每 3 小時一個,共 8 個時間。建好一個就打勾一個,目前完成 \(doneCount)/8。改第一個時間會把打勾清掉,要重新確認。")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)

                VStack(spacing: 0) {
                    ForEach(Array(store.shortcutTimes.enumerated()), id: \.offset) { index, time in
                        Button {
                            store.toggleShortcutDone(time)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: store.isShortcutDone(time) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Theme.pink)
                                Text(time)
                                    .font(.body.monospacedDigit())
                                    .foregroundStyle(Theme.pink)
                                Text("第 \(index + 1) 個")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.pink.opacity(0.8))
                                Spacer()
                                if store.isShortcutDone(time) {
                                    Text("已建好")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.pink)
                                }
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < store.shortcutTimes.count - 1 {
                            Divider().background(Theme.pink.opacity(0.3))
                        }
                    }
                }

                Text("每個時間都這樣建一次:")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                VStack(alignment: .leading, spacing: 6) {
                    stepText(1, "打開「捷徑」App,點下方「自動化」。")
                    stepText(2, "點右上角「+」,選「特定時間」。")
                    stepText(3, "時間選上面列表的一個時間,重複選「每天」,點「下一步」。")
                    stepText(4, "搜尋並加入諾雅方舟的「鎖屏顯示」動作。")
                    stepText(5, "點「下一步」,關閉「執行前先詢問」,點「完成」。")
                    stepText(6, "回到這一頁把這個時間打勾,再建下一個,共 8 個。")
                }
                Text("捷徑 App > 自動化 > + > 特定時間 > 每天 > 執行「鎖屏顯示」> 關閉執行前先詢問")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink.opacity(0.8))

                Button {
                    openShortcutsApp()
                } label: {
                    PinkButtonLabel(title: "開啟捷徑 App", systemImage: "arrow.up.forward.app")
                }
            }
        }
    }

    private var doneCount: Int {
        store.shortcutTimes.filter { store.isShortcutDone($0) }.count
    }

    private var shortcutStartBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: store.settings.shortcutStartHour,
                    minute: store.settings.shortcutStartMinute,
                    second: 0,
                    of: Date()
                ) ?? Date()
            },
            set: { newDate in
                let components = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                let hour = components.hour ?? 0
                let minute = components.minute ?? 0
                guard hour != store.settings.shortcutStartHour
                        || minute != store.settings.shortcutStartMinute else { return }
                store.settings.shortcutStartHour = hour
                store.settings.shortcutStartMinute = minute
                store.settings.shortcutDoneTimes = []
            }
        )
    }

    private func openShortcutsApp() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url) { success in
            if !success {
                actionStatusText = "打不開「捷徑」App,請自己從主畫面打開。"
            }
        }
    }

    // MARK: (c) 消失前通知

    private var notificationSection: some View {
        sectionCard {
            HStack {
                Label("消失前通知", systemImage: "bell.badge")
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                Spacer()
                Toggle("", isOn: $store.settings.notificationEnabled)
                    .labelsHidden()
                    .tint(Theme.buttonFill)
                    .onChange(of: store.settings.notificationEnabled) { _, enabled in
                        handleNotificationToggle(enabled)
                    }
            }
            Text("每次放卡後開始計時,卡片快消失前跳通知「載具卡快消失了,點一下重新顯示」。點通知或通知上的「重新顯示」按鈕,會打開 App 並重新放卡,再計時 4 小時。需要允許通知。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)

            if store.settings.notificationEnabled {
                Picker("提前提醒", selection: $store.settings.notificationLeadMinutes) {
                    ForEach([5, 10, 15, 30, 45], id: \.self) { minutes in
                        Text("消失前 \(minutes) 分鐘(放卡後約 \(afterStartText(leadMinutes: minutes)))")
                            .font(.caption)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true)
                            .tag(minutes)
                    }
                }
                .pickerStyle(.menu)
                .font(.caption.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(minHeight: 44)
                .foregroundStyle(Theme.pink)
                .tint(Theme.buttonFill)
                .onChange(of: store.settings.notificationLeadMinutes) { _, _ in
                    Task { await CarrierNotificationScheduler.rescheduleFromLastStart() }
                }

                if let nextDate = CarrierNotificationScheduler.nextNotificationDate() {
                    Text("下一次提醒:\(timeText(nextDate))")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                } else if CarrierNotificationScheduler.lastStartDate() == nil {
                    Text("還沒有放卡紀錄。到載具條碼頁按「上島計時提醒」,之後就會自動計時。")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                } else {
                    Text("上次的卡片已經消失,下次放卡後會重新計時。")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                }
            }

            if !notificationStatusText.isEmpty {
                Text(notificationStatusText)
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
            }

        }
    }

    // 放卡後多久提醒的文字,例如提前 15 分鐘就是「3 小時 45 分」。
    private func afterStartText(leadMinutes: Int) -> String {
        let totalMinutes = 4 * 60 - leadMinutes
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if minutes == 0 { return "\(hours) 小時" }
        return "\(hours) 小時 \(minutes) 分"
    }

    private func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func handleServerPushToggle(_ enabled: Bool) {
        guard !serverPushBusy else { return }
        serverPushBusy = true
        Task {
            let result: CarrierPushResult
            if enabled {
                let granted = await CarrierNotificationScheduler
                    .requestAuthorization()
                result = await CarrierServerPush.registerIfEnabled(force: true)
                await MainActor.run {
                    serverPushBusy = false
                    if result.isSuccess && !granted {
                        serverPushStatusText =
                            "已註冊，但通知沒有被允許，推送可能不會顯示。請到 iPhone「設定 > 通知 > 諾雅方舟」開啟通知。"
                        serverPushStatusIsError = true
                    } else {
                        serverPushStatusText = result.message
                        serverPushStatusIsError = !result.isSuccess
                    }
                }
            } else {
                result = await CarrierServerPush.unregister()
                await MainActor.run {
                    serverPushBusy = false
                    serverPushStatusText = result.message
                    serverPushStatusIsError = !result.isSuccess
                }
            }
        }
    }

    private func handleNotificationToggle(_ enabled: Bool) {
        if enabled {
            Task {
                let granted = await CarrierNotificationScheduler.requestAuthorization()
                await MainActor.run {
                    if granted {
                        notificationStatusText = ""
                    } else {
                        store.settings.notificationEnabled = false
                        notificationStatusText = "通知沒有被允許。請到 iPhone「設定 > 通知 > 諾雅方舟」開啟通知,再回來打開這個開關。"
                    }
                }
                if granted {
                    await CarrierNotificationScheduler.rescheduleFromLastStart()
                }
            }
        } else {
            CarrierNotificationScheduler.cancelScheduled()
            notificationStatusText = ""
        }
    }

    private func refreshNotificationStatusText() async {
        let status = await CarrierNotificationScheduler.authorizationStatus()
        await MainActor.run {
            // 回到這一頁時,伺服器推送狀態以最後一次註冊/關閉結果為準。
            if !serverPushBusy {
                serverPushStatusText = CarrierServerPush.lastStatusMessage
                serverPushStatusIsError = CarrierServerPush.lastStatusIsError
            }
            if status == .denied && store.settings.notificationEnabled {
                notificationStatusText = "通知目前被關閉,提醒不會跳。請到 iPhone「設定 > 通知 > 諾雅方舟」開啟通知。"
            }
        }
    }

    @MainActor
    private func refreshCardFromSettings() async {
        do {
            try await CarrierNotificationScheduler.refreshCardNow()
            actionStatusText = "已設定,開始計時。"
        } catch {
            actionStatusText = "設定失敗:\(error.localizedDescription)"
        }
    }

    // MARK: 共用小元件

    private func sectionCard<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(Theme.pink, lineWidth: 1.5)
        }
    }

    private func stepText(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number).")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
        }
    }
}
