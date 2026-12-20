import SwiftUI

@main
struct LockPhotoApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var diaryLockState = DiaryLockState.shared

    var body: some View {
        ZStack {
            ContentView()
                .preferredColorScheme(.light)

            // 上滑到 App 背景作業畫面時遮住內容，不讓資訊被看見
            if scenePhase != .active && !diaryLockState.isAuthenticating {
                ZStack {
                    Color(red: 253 / 255, green: 248 / 255, blue: 244 / 255)
                        .ignoresSafeArea()
                    VStack(spacing: 16) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(Color(red: 227 / 255, green: 109 / 255, blue: 133 / 255))
                        Text("諾亞方舟")
                            .font(.headline)
                            .foregroundStyle(Color(red: 227 / 255, green: 109 / 255, blue: 133 / 255))
                    }
                }
            }
        }
    }
}
