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

/// 捷徑「更新訂閱」最後一步:接收辨識出的訂閱頁文字,解析後更新訂閱管理。
struct ImportSubscriptionsIntent: AppIntent {
    static var title: LocalizedStringResource = "匯入訂閱"
    static var description = IntentDescription(
        "把訂閱頁截圖辨識出的文字傳進諾雅方舟,更新訂閱清單。"
    )
    static var openAppWhenRun: Bool = true

    @Parameter(title: "訂閱頁文字")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let parsed = SubscriptionTextParser.parse(text)
        let count = SubscriptionStore.shared.mergeImported(parsed)
        return .result(dialog: "已更新 \(count) 筆訂閱")
    }
}

struct LockPhotoShortcuts: AppShortcutsProvider {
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
