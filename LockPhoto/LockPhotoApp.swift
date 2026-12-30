import SwiftUI
import UIKit

@main
struct NoahArkApp: App {
    init() {
        CarrierNotificationDelegate.install()
        CarrierServerPush.start()
        // 捲動灰線不要貼著右邊字:全 App 隱藏捲動指示器
        UIScrollView.appearance().showsVerticalScrollIndicator = false
        UIScrollView.appearance().showsHorizontalScrollIndicator = false
    }
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var diaryLockState = DiaryLockState.shared
    @ObservedObject private var appearance = AppearanceStore.shared

    var body: some View {
        ZStack {
            ContentView()
                .scrollIndicators(.hidden)
                .preferredColorScheme(appearance.colorScheme)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        CloudSyncStore.shared.start()
                        Task { await CarrierNotificationScheduler.restoreCardAfterUpdateIfNeeded() }
                        Task { await CarrierServerPush.handleForeground() }
                        WidgetSummaryWriter.refresh(force: true)
                    }
                }
            // 更新提示目前隱藏(TestFlight 連結未定):不掛 .updatePrompt(),
            // UpdateChecker 外殼保留在 AppSettings.swift,使用者看不到也點不到。

            // 上滑到 App 背景作業畫面時遮住內容，不讓資訊被看見
            // Face ID 彈窗造成的 inactive 不遮:舊備份驗證看 DiaryLockState,
            // 新鎖定系統看 BiometricAuth,兩邊都要排除。
            if scenePhase != .active && !diaryLockState.isAuthenticating
                && !BiometricAuth.isAuthenticating {
                ZStack {
                    Theme.cream
                        .ignoresSafeArea()
                    VStack(spacing: 16) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(Theme.pink)
                        Text("諾雅方舟")
                            .font(.headline)
                            .foregroundStyle(Theme.pink)
                    }
                }
            }
        }
    }
}
