import ActivityKit
import Foundation

enum LockCardError: LocalizedError {
    case liveActivitiesDisabled

    var errorDescription: String? {
        switch self {
        case .liveActivitiesDisabled:
            return "即時動態被關閉了。請到「設定 → App → 鎖屏圖片 → 即時動態」開啟後再試。"
        }
    }
}

enum LockCardService {
    /// Starts a Live Activity and ends it right away with a 4-hour dismissal
    /// policy. Ending removes it from the Dynamic Island immediately, while
    /// the Lock Screen card remains for up to four hours. This is the closest
    /// Apple allows to a Lock-Screen-only large card.
    @MainActor
    static func startLockScreenOnlyCard(dismissAfter: Date? = nil) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw LockCardError.liveActivitiesDisabled
        }

        // End any currently running activity first so cards do not stack up.
        for activity in Activity<LockImageAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        let attributes = LockImageAttributes(title: "鎖屏圖片")
        let state = LockImageAttributes.ContentState(updatedAt: Date().timeIntervalSince1970)
        let content = ActivityContent(state: state, staleDate: nil)

        let activity = try Activity.request(
            attributes: attributes,
            content: content,
            pushType: nil
        )
        // Give the system a brief moment to register the card before ending
        // it. Kept short so the Dynamic Island black block only flashes.
        try? await Task.sleep(nanoseconds: 250_000_000)
        await activity.end(
            content,
            dismissalPolicy: .after(dismissAfter ?? Date().addingTimeInterval(4 * 60 * 60))
        )
    }
}

extension LockCardService {
    /// 鎖屏卡是否還在:已結束但未到消失時間的 activity 仍列在 activities 裡,
    /// 狀態 ended;被系統清掉或使用者滑掉後是 dismissed 或不在清單。
    @MainActor
    static var hasVisibleCard: Bool {
        Activity<LockImageAttributes>.activities.contains {
            $0.activityState == .active || $0.activityState == .ended
        }
    }
}
