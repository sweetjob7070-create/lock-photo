import AppIntents
import Foundation

/// Exposes the "Lock Screen card only" action to Shortcuts, Siri and
/// personal automations. Conforming to LiveActivityIntent lets the system
/// start the Live Activity from the background without opening the app,
/// which is what makes a time-based automation possible.
struct StartLockCardIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "鎖屏顯示"
    static var description = IntentDescription(
        "在鎖定畫面顯示圖片大卡最多 4 小時，動態島不會留著。"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        try await LockCardService.startLockScreenOnlyCard()
        CarrierNotificationScheduler.recordCardStarted()
        return .result()
    }
}

/// 捷徑「更新訂閱」最後一步:接收逐個訂閱詳情截圖辨識出的文字
/// (每筆以 --- 分隔),解析名稱/方案/金額/續訂或到期日期/已取消後,
/// 合併更新訂閱管理(同名更新,不重複新增)。
struct ImportSubscriptionsIntent: AppIntent {
    static var title: LocalizedStringResource = "匯入訂閱"
    static var description = IntentDescription(
        "把逐個訂閱詳情截圖辨識出的文字(每筆以 --- 分隔)傳進諾雅方舟,更新訂閱清單。"
    )
    static var openAppWhenRun: Bool = true

    @Parameter(title: "訂閱頁文字")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let parsed = SubscriptionTextParser.parse(text)
        let count = SubscriptionStore.shared.mergeImported(parsed)
        if count == 0 {
            return .result(
                dialog: "讀不到訂閱,請確認有逐個點進訂閱詳情頁,等震動後再返回")
        }
        return .result(dialog: "已更新 \(count) 筆訂閱")
    }
}

struct NoahArkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartLockCardIntent(),
            phrases: [
                "用 \(.applicationName) 鎖屏顯示",
                "在 \(.applicationName) 鎖屏顯示"
            ],
            shortTitle: "鎖屏顯示",
            systemImageName: "lock.rectangle.stack"
        )
        AppShortcut(
            intent: ImportSubscriptionsIntent(),
            phrases: [
                "用 \(.applicationName) 匯入訂閱",
                "在 \(.applicationName) 匯入訂閱"
            ],
            shortTitle: "匯入訂閱",
            systemImageName: "creditcard"
        )
    }
}
