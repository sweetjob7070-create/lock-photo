import SwiftUI
import UIKit

// MARK: - 外觀設定 + 更新提示 + 設定頁 + 分享到 LINE
//
// 主代理整合時要做的事:
// 1. 外觀:在 NoahArkApp / RootView 用 AppearanceStore.shared.colorScheme
//    套 .preferredColorScheme(...),並拿掉各頁 creamPage 裡寫死的 .light,
//    不然選了深色也不會生效。project.yml 的 UIUserInterfaceStyle: Light
//    也要拿掉或改掉,否則整個 App 被鎖在淺色。
// 2. 更新提示目前隱藏(TestFlight 連結未定):RootView 不掛 .updatePrompt(),
//    設定頁也不放檢查更新入口。UpdateChecker / UpdatePromptView 外殼保留,
//    之後連結確定再接回,不要先放死按鈕。
// 3. 設定頁:在首頁或目錄放 NavigationLink 到 SettingsView()。
// 4. 鎖定設定:SettingsView 已接 LockSettingsView()(今日片段/保險箱/薪水計算)。
// 5. 分享到 LINE:project.yml 的 LSApplicationQueriesSchemes 要加 "line",
//    不然 canOpenURL 永遠回 false,會一直走系統分享。
// 6. TestFlight 連結:UpdateChecker.testFlightURLString 目前留空待填,
//    在填入真連結並重新接上更新入口之前,使用者看不到任何更新按鈕。

// MARK: - 外觀模式

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟隨系統"
        case .light: return "淺色"
        case .dark: return "深色"
        }
    }

    var systemImage: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    // 給 .preferredColorScheme(...) 用,跟隨系統就是 nil。
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

final class AppearanceStore: ObservableObject {
    static let shared = AppearanceStore()

    static let storageKey = "noah.appearance"

    @Published var mode: AppearanceMode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: Self.storageKey)
        }
    }

    init() {
        let raw = UserDefaults.standard.string(forKey: Self.storageKey) ?? ""
        mode = AppearanceMode(rawValue: raw) ?? .system
    }

    // 主代理在 RootView 套用:.preferredColorScheme(appearanceStore.colorScheme)
    var colorScheme: ColorScheme? { mode.colorScheme }
}

// MARK: - 更新檢查

struct AppUpdateInfo: Equatable, Identifiable {
    let latestVersion: String
    let storeURL: URL
    let releaseNotes: String?

    var id: String { "\(latestVersion)-\(storeURL.absoluteString)" }

    // 有 TestFlight 連結就先跳 TestFlight,沒有就跳 App Store。
    var preferredURL: URL {
        UpdateChecker.preferredUpdateURL(storeURL: storeURL)
    }
}

enum UpdateCheckerError: LocalizedError {
    case notListed
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notListed:
            return "還查不到 App Store 上的版本(可能還沒上架)。"
        case .invalidResponse:
            return "檢查更新失敗,請稍後再試。"
        }
    }
}

enum UpdateChecker {
    static let bundleID = "tw.naicha.noahark"

    // TestFlight 公開連結待填。不要編造連結,拿到真的連結再填進來,
    // 填了之後更新按鈕優先跳 TestFlight,留空就跳 App Store。
    static let testFlightURLString = ""

    static let ignoredVersionKey = "noah.update.ignoredVersion"

    static var testFlightURL: URL? {
        let trimmed = testFlightURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              url.scheme == "https"
        else { return nil }
        return url
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var currentBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    static func preferredUpdateURL(storeURL: URL) -> URL {
        testFlightURL ?? storeURL
    }

    @MainActor
    static func openUpdatePage(storeURL: URL) {
        UIApplication.shared.open(preferredUpdateURL(storeURL: storeURL))
    }

    // 查 App Store(iTunes lookup API)有沒有新版。
    // 有新版回傳 AppUpdateInfo,已經是最新版回傳 nil,
    // 查不到上架資料丟 UpdateCheckerError.notListed,網路問題丟 URLError。
    // 只用 https,逾時 15 秒,不等網路恢復。
    static func checkForUpdate() async throws -> AppUpdateInfo? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "itunes.apple.com"
        components.path = "/lookup"
        components.queryItems = [
            URLQueryItem(name: "bundleId", value: bundleID),
            URLQueryItem(name: "country", value: "tw"),
        ]
        guard let url = components.url else {
            throw UpdateCheckerError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200
        else {
            throw UpdateCheckerError.invalidResponse
        }

        let lookup = try JSONDecoder().decode(LookupResponse.self, from: data)
        guard let result = lookup.results.first else {
            throw UpdateCheckerError.notListed
        }
        guard let storeURL = URL(string: result.trackViewUrl),
              storeURL.scheme == "https"
        else {
            throw UpdateCheckerError.invalidResponse
        }

        guard isVersion(result.version, newerThan: currentVersion) else {
            return nil
        }
        return AppUpdateInfo(
            latestVersion: result.version,
            storeURL: storeURL,
            releaseNotes: result.releaseNotes
        )
    }

    // 版本號逐段比數字,例如 1.10.0 比 1.9.9 新,1.0 和 1.0.0 一樣新。
    static func isVersion(_ version: String, newerThan other: String) -> Bool {
        let left = version.split(separator: ".").map { Int(String($0.filter { $0.isNumber })) ?? 0 }
        let right = other.split(separator: ".").map { Int(String($0.filter { $0.isNumber })) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let leftPart = index < left.count ? left[index] : 0
            let rightPart = index < right.count ? right[index] : 0
            if leftPart != rightPart {
                return leftPart > rightPart
            }
        }
        return false
    }

    // 「稍後再說」記下忽略的版本,自動提示不再跳這個版本。
    // 使用者自己在設定頁按「檢查更新」時不受影響,照樣會顯示。
    static func ignore(version: String) {
        UserDefaults.standard.set(version, forKey: ignoredVersionKey)
    }

    static func isIgnored(version: String) -> Bool {
        UserDefaults.standard.string(forKey: ignoredVersionKey) == version
    }

    private struct LookupResponse: Decodable {
        struct Result: Decodable {
            let version: String
            let trackViewUrl: String
            let releaseNotes: String?
        }

        let resultCount: Int
        let results: [Result]
    }
}

// MARK: - 更新提示畫面

struct UpdatePromptView: View {
    let info: AppUpdateInfo
    var onLater: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var background: Color { Theme.cream } // 深色統一帶咖黑,不用純黑

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("有新版本", systemImage: "arrow.down.circle")
                .font(.headline)
                .foregroundStyle(Theme.pink)

            Text("諾雅方舟 \(info.latestVersion) 已經推出,你現在用的是 \(UpdateChecker.currentVersion)。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)

            if let releaseNotes = info.releaseNotes, !releaseNotes.isEmpty {
                ScrollView {
                    Text(releaseNotes)
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 160)
            }

            Button {
                UpdateChecker.openUpdatePage(storeURL: info.storeURL)
                dismiss()
            } label: {
                PinkButtonLabel(
                    title: UpdateChecker.testFlightURL == nil ? "去 App Store 更新" : "去 TestFlight 更新",
                    systemImage: "arrow.up.forward.app"
                )
            }

            Button {
                UpdateChecker.ignore(version: info.latestVersion)
                onLater()
                dismiss()
            } label: {
                Text("稍後再說")
                    .font(.headline.bold())
                    .foregroundStyle(Theme.pink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .overlay {
                        Capsule().stroke(Theme.pink, lineWidth: 1.5)
                    }
            }

            Spacer()
        }
        .padding()
        .padding(.top, 24)
        .background(background.ignoresSafeArea())
        .presentationDetents([.medium])
    }
}

// 掛在 RootView 上:App 打開時查一次,有新版且沒被忽略過才跳提示。
// 查不到或沒網路就安靜跳過,不打擾使用者。
struct UpdatePromptModifier: ViewModifier {
    var checkOnAppear = true

    @State private var updateInfo: AppUpdateInfo?
    @State private var hasChecked = false

    func body(content: Content) -> some View {
        content
            .task {
                guard checkOnAppear, !hasChecked else { return }
                hasChecked = true
                await check()
            }
            .sheet(item: $updateInfo) { info in
                UpdatePromptView(info: info)
            }
    }

    private func check() async {
        do {
            if let info = try await UpdateChecker.checkForUpdate(),
               !UpdateChecker.isIgnored(version: info.latestVersion) {
                updateInfo = info
            }
        } catch {
            // 自動檢查失敗(沒網路、還沒上架)就當沒事,設定頁手動檢查才顯示錯誤。
        }
    }
}

extension View {
    func updatePrompt(checkOnAppear: Bool = true) -> some View {
        modifier(UpdatePromptModifier(checkOnAppear: checkOnAppear))
    }
}

// MARK: - 設定頁

struct SettingsView: View {
    @ObservedObject private var appearanceStore = AppearanceStore.shared
    @Environment(\.colorScheme) private var colorScheme

    private var background: Color { Theme.cream } // 深色統一帶咖黑,不用純黑

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                accountSyncSection
                feedbackSection
                lineRecordSection
                appearanceSection
                helpSection
                backupSection
                lockSection
                milestoneCalendarSection
                carrierRefreshSection
                aboutSection
            }
            .padding()
            .padding(.bottom, 110)
        }
        .background(background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .topGlassBar()
        .toolbar {
            ToolbarItem(placement: .principal) {
                PageTitle(title: "設定")
            }
        }
        .tint(Theme.pink)
    }

    private var accountSyncSection: some View {
        sectionCard {
            NavigationLink {
                AccountSyncView()
            } label: {
                settingsRow(title: "帳號與同步", systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(.plain)
            Text(CloudSyncStore.shared.isLoggedIn
                 ? "已登入，資料自動同步到其他裝置。"
                 : "訪客模式（本機資料）。登入後可多裝置同步。")
                .font(.footnote)
                .foregroundStyle(Theme.pink)
        }
    }

    private var feedbackSection: some View {
        sectionCard {
            NavigationLink {
                ContactDeveloperView()
            } label: {
                settingsRow(title: "聯絡開發者", systemImage: "envelope")
            }
            .buttonStyle(.plain)
            Text("意見箱：登入後可送訊息並看回覆。")
                .font(.footnote).foregroundStyle(Theme.pink)
        }
    }

    private var lineRecordSection: some View {
        sectionCard {
            NavigationLink {
                LineRecordView()
            } label: {
                settingsRow(title: "LINE 記錄", systemImage: "message")
            }
            .buttonStyle(.plain)
            Text("在 LINE 官方帳號傳訊息記錄記帳、購物、打卡。")
                .font(.footnote).foregroundStyle(Theme.pink)
        }
    }

    private var appearanceSection: some View {
        sectionCard {
            Label("外觀", systemImage: "circle.lefthalf.filled")
                .font(.headline)
                .foregroundStyle(Theme.pink)

            Picker("外觀", selection: $appearanceStore.mode) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .tint(Theme.buttonFill)

            Text("跟隨系統就是跟著 iPhone 的淺色/深色走。淺色是貓咪奶茶,深色是夜晚方舟。")
                .font(.footnote)
                .foregroundStyle(Theme.pink)
        }
    }

    private var helpSection: some View {
        sectionCard {
            Toggle(isOn: Binding(
                get: { HelpTextSettings.showAll },
                set: { UserDefaults.standard.set($0, forKey: HelpTextSettings.showAllKey) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("顯示說明文字", systemImage: "lightbulb")
                        .font(.headline)
                        .foregroundStyle(Theme.pink)
                    Text("打開後每個功能頁都會顯示說明;關掉只在第一次進功能時顯示。")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                }
            }
            .tint(Theme.buttonFill)
        }
    }

    private var backupSection: some View {
        sectionCard {
            NavigationLink {
                BackupView()
            } label: {
                settingsRow(title: "備份", systemImage: "externaldrive")
            }
            .buttonStyle(.plain)
            Text("加密匯出和匯入備份,存到你自己的 iCloud 雲碟。")
                .font(.footnote)
                .foregroundStyle(Theme.pink)
        }
    }

    private var lockSection: some View {
        sectionCard {
            // 鎖定設定:今日片段、保險箱、薪水計算的開關與密碼方式。
            NavigationLink {
                LockSettingsView()
            } label: {
                settingsRow(title: "鎖定設定", systemImage: "lock.fill")
            }
            .buttonStyle(.plain)
        }
    }

    private var milestoneCalendarSection: some View {
        sectionCard {
            NavigationLink {
                MilestoneCalendarSettingsView()
            } label: {
                settingsRow(title: "紀念日行事曆", systemImage: "calendar")
            }
            .buttonStyle(.plain)
            Text("紀念日同步到哪個 Apple 行事曆。預設用專屬行事曆,避免寫進家庭共享的行事曆。")
                .font(.footnote)
                .foregroundStyle(Theme.pink)
        }
    }

    private var carrierRefreshSection: some View {
        sectionCard {
            NavigationLink {
                CarrierRefreshSettingsView()
            } label: {
                settingsRow(title: "載具卡刷新", systemImage: "barcode.viewfinder")
            }
            .buttonStyle(.plain)
            Text("三種刷新方式的開關和教學：伺服器定時推送（每 3 小時自動推、需要網路）、捷徑自動化（手機本機執行、自己建 8 個）、消失前通知（快消失前提醒，點通知重新放卡）。三種可以同時開，也可以只開一種。")
                .font(.footnote)
                .foregroundStyle(Theme.pink)
        }
    }

    private var aboutSection: some View {
        sectionCard {
            Label("關於", systemImage: "info.circle")
                .font(.headline)
                .foregroundStyle(Theme.pink)
            Text("諾雅方舟")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
            Text("版本 \(UpdateChecker.currentVersion)(\(UpdateChecker.currentBuild))")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
        }
    }

    private func settingsRow(title: String, systemImage: String) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(Theme.pink)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
        }
        .contentShape(Rectangle())
    }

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
}

// MARK: - 分享到 LINE
//
// 用 line://msg/text/ URL scheme 把文字丟給 LINE 選好友/群組分享。
// 不用 LINE Login / LIFF / 官方帳號(那些要先註冊 channel,還沒決定)。
// 用法:ShareToLine.share(text: "要分享的文字")
// 注意:project.yml 的 LSApplicationQueriesSchemes 要加 "line",
// 不然 canOpenURL 永遠回 false。沒裝 LINE 或打不開時,改跳系統分享。

enum ShareToLine {
    static func canShareToLine() -> Bool {
        guard let url = URL(string: "line://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    static func shareURL(text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // 只留不需編碼的字元,其餘(包括中文、空白、換行、&、=)全部 percent-encode。
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: "line://msg/text/\(encoded)")
    }

    @MainActor
    static func share(text: String) {
        share(text: text, from: nil)
    }

    @MainActor
    static func share(text: String, from presenter: UIViewController?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if canShareToLine(), let url = shareURL(text: trimmed) {
            UIApplication.shared.open(url) { success in
                if !success {
                    Task { @MainActor in
                        presentSystemShare(text: trimmed, from: presenter)
                    }
                }
            }
        } else {
            presentSystemShare(text: trimmed, from: presenter)
        }
    }

    @MainActor
    private static func presentSystemShare(text: String, from presenter: UIViewController?) {
        guard let presenter = presenter ?? topViewController() else { return }
        let activityViewController = UIActivityViewController(
            activityItems: [text],
            applicationActivities: nil
        )
        // iPad 需要 popover 錨點,不然會 crash。iPhone 上設定了也沒影響。
        if let popover = activityViewController.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 0,
                height: 0
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(activityViewController, animated: true)
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
