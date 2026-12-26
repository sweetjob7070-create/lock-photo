import SwiftUI

@main
struct LockPhotoApp: App {
    init() {
        CarrierNotificationDelegate.install()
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
                .preferredColorScheme(appearance.colorScheme)
                .updatePrompt()

            // 上滑到 App 背景作業畫面時遮住內容，不讓資訊被看見
            if scenePhase != .active && !diaryLockState.isAuthenticating {
                ZStack {
                    Color(red: 253 / 255, green: 248 / 255, blue: 244 / 255)
                        .ignoresSafeArea()
                    VStack(spacing: 16) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(Color(red: 227 / 255, green: 109 / 255, blue: 133 / 255))
                        Text("諾雅方舟")
                            .font(.headline)
                            .foregroundStyle(Color(red: 227 / 255, green: 109 / 255, blue: 133 / 255))
                    }
                }
            }
        }
    }
}
