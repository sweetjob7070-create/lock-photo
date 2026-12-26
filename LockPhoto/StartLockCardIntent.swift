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
    }
}
