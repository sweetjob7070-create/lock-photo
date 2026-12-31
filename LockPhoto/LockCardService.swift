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
    /// 伺服器推送放的新卡:結束所有舊卡只留最新一張(不要兩三四五張
    /// 一樣條碼),最新卡結束並以 4 小時後消失留在鎖屏,計時重新開始。
    @MainActor
    static func dedupePushedCards() async {
        let activities = Activity<LockImageAttributes>.activities
            .filter { $0.activityState == .active || $0.activityState == .ended }
        guard activities.count > 1 else { return }
        let sorted = activities.sorted {
            $0.content.state.updatedAt < $1.content.state.updatedAt
        }
        for old in sorted.dropLast() {
            await old.end(nil, dismissalPolicy: .immediate)
        }
        if let newest = sorted.last, newest.activityState == .active {
            await newest.end(
                newest.content,
                dismissalPolicy: .after(Date().addingTimeInterval(4 * 60 * 60)))
        }
    }

    /// 監聽推送新卡出現:一出現就去重並更新計時。
    @MainActor
    static func observePushedCards() {
        Task {
            for await _ in Activity<LockImageAttributes>.activityUpdates {
                await dedupePushedCards()
                if hasVisibleCard {
                    CarrierNotificationScheduler.recordCardStarted()
                }
            }
        }
    }

    /// 鎖屏卡是否還在:已結束但未到消失時間的 activity 仍列在 activities 裡,
    /// 狀態 ended;被系統清掉或使用者滑掉後是 dismissed 或不在清單。
    @MainActor
    static var hasVisibleCard: Bool {
        Activity<LockImageAttributes>.activities.contains {
            $0.activityState == .active || $0.activityState == .ended
        }
    }
}
