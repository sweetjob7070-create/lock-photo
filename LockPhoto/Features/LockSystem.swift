import Combine
import Foundation
import LocalAuthentication
import SwiftUI

// MARK: - 鎖定系統 (LockSystem)
//
// 每個可鎖功能可以個別決定要不要上鎖;密碼可以全部功能統一用一組,
// 也可以每個功能各自一組。PIN 只存 PBKDF2 hash + salt (見 SecureStore.swift),
// 不存明文。生物辨識失敗一律 fail closed:拒絕,不放行,只能改輸 PIN。
//
// 整合方式 (主代理參考):
// - 功能畫面外層包 LockGateView(feature: .diary) { DiaryView() }
// - 功能內容加上 .lockPrompt(for: .diary) 做第一次進來的上鎖提示
// - 設定頁放 LockSettingsView()
// 注意 LockGateView 離開畫面 (onDisappear) 就重新上鎖;如果功能內部
// 有 push 子頁面,子頁面返回後會回到鎖定畫面。需要內部導覽不重鎖的話,
// 把 LockGateView 包在包含導覽的那一層外面。

// MARK: - 可鎖功能

enum LockableFeature: String, CaseIterable, Identifiable, Codable {
    case diary
    case vault
    case income

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .diary: return "今日片段"
        case .vault: return "保險箱"
        case .income: return "薪水計算"
        }
    }

    var systemImage: String {
        switch self {
        case .diary: return "book.closed.fill"
        case .vault: return "lock.shield.fill"
        case .income: return "banknote.fill"
        }
    }
}

/// 密碼方式:全部功能統一用一組,或每個功能各自一組。
enum LockPINMode: String, CaseIterable, Identifiable {
    case shared
    case perFeature

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .shared: return "統一密碼"
        case .perFeature: return "各自密碼"
        }
    }
}

enum LockPINRules {
    static let minLength = 4
    static let maxLength = 12
    static let recommendedLength = 6

    static func isValidFormat(_ pin: String) -> Bool {
        pin.count >= minLength && pin.count <= maxLength
            && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    static func digitsOnly(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(maxLength))
    }
}

// MARK: - 鎖定設定儲存

/// 鎖定設定與 PIN 紀錄的儲存層,全部存 UserDefaults,key 前綴 noah.lock.。
/// PIN 只存 PINHashRecord (salt + PBKDF2 hash) 的 JSON,不存明文。
/// 請在 main thread 使用 (SwiftUI 畫面呼叫即可)。
final class LockSettingsStore: ObservableObject {
    static let shared = LockSettingsStore()

    private let defaults: UserDefaults

    /// 目前開啟上鎖的功能。
    @Published private(set) var lockedFeatures: Set<LockableFeature>
    /// 密碼方式。直接改這個值只會切換模式、不搬移 PIN 紀錄;
    /// 切換模式請優先用 useSharedPIN(from:) 或
    /// usePerFeaturePINsPreservingExisting(),它們會保留既有密碼。
    @Published var pinMode: LockPINMode {
        didSet { defaults.set(pinMode.rawValue, forKey: Keys.pinMode) }
    }
    /// 是否允許用 Face ID / Touch ID 解鎖。預設開 (裝置支援的話)。
    @Published var biometricsEnabled: Bool {
        didSet { defaults.set(biometricsEnabled, forKey: Keys.biometricsEnabled) }
    }
    /// 這次開啟 App 期間已經提示過上鎖的功能 (不持久化,
    /// 選「以後再說」下次開啟 App 會再問一次)。
    @Published private(set) var sessionPromptedFeatures: Set<LockableFeature> = []
    /// 剛設定完 PIN 的功能,60 秒內進 LockGateView 不用再輸一次
    /// (避免在功能裡設定完上鎖,立刻被自己的鎖擋在外面)。
    @Published private(set) var sessionUnlockExpiry: [LockableFeature: Date] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.lockedFeatures = Set(
            LockableFeature.allCases.filter { defaults.bool(forKey: Keys.enabled($0)) }
        )
        self.pinMode = LockPINMode(
            rawValue: defaults.string(forKey: Keys.pinMode) ?? ""
        ) ?? .perFeature
        self.biometricsEnabled =
            defaults.object(forKey: Keys.biometricsEnabled) as? Bool ?? true
    }

    private enum Keys {
        static let prefix = "noah.lock."
        static let pinMode = prefix + "pinMode"
        static let biometricsEnabled = prefix + "biometricsEnabled"
        static let sharedPIN = prefix + "pin.shared"
        static func enabled(_ feature: LockableFeature) -> String {
            prefix + "enabled." + feature.rawValue
        }
        static func pin(_ feature: LockableFeature) -> String {
            prefix + "pin." + feature.rawValue
        }
        static func promptNever(_ feature: LockableFeature) -> String {
            prefix + "promptNever." + feature.rawValue
        }
    }

    /// 重新從 UserDefaults 載入 (例如備份匯入後)。
    func reload() {
        lockedFeatures = Set(
            LockableFeature.allCases.filter { defaults.bool(forKey: Keys.enabled($0)) }
        )
        pinMode = LockPINMode(rawValue: defaults.string(forKey: Keys.pinMode) ?? "")
            ?? .perFeature
        biometricsEnabled =
            defaults.object(forKey: Keys.biometricsEnabled) as? Bool ?? true
    }

    // MARK: 上鎖開關

    func isLockEnabled(_ feature: LockableFeature) -> Bool {
        lockedFeatures.contains(feature)
    }

    func setLockEnabled(_ enabled: Bool, for feature: LockableFeature) {
        defaults.set(enabled, forKey: Keys.enabled(feature))
        if enabled {
            lockedFeatures.insert(feature)
        } else {
            lockedFeatures.remove(feature)
        }
    }

    // MARK: PIN 紀錄

    /// 這個功能目前生效的 PIN 紀錄 (依密碼方式決定讀統一或各自的)。
    func pinRecord(for feature: LockableFeature) -> PINHashRecord? {
        switch pinMode {
        case .shared: return sharedPINRecord()
        case .perFeature: return perFeaturePINRecord(feature)
        }
    }

    func hasPIN(for feature: LockableFeature) -> Bool {
        pinRecord(for: feature) != nil
    }

    /// 任一功能或統一密碼有沒有設定過 PIN。
    var hasAnyPIN: Bool {
        sharedPINRecord() != nil
            || LockableFeature.allCases.contains { perFeaturePINRecord($0) != nil }
    }

    /// 除了這個功能以外,其他地方有沒有現成的密碼
    /// (統一密碼,或別的功能各自的密碼)。
    func hasOtherPIN(excluding feature: LockableFeature) -> Bool {
        sharedPINRecord() != nil || otherFeatureWithPIN(excluding: feature) != nil
    }

    func otherFeatureWithPIN(excluding feature: LockableFeature) -> LockableFeature? {
        LockableFeature.allCases.first {
            $0 != feature && perFeaturePINRecord($0) != nil
        }
    }

    /// 設定 PIN,依目前密碼方式存成統一密碼或該功能自己的密碼。
    func setPIN(_ pin: String, for feature: LockableFeature) throws {
        switch pinMode {
        case .shared: try setSharedPIN(pin)
        case .perFeature: try setPerFeaturePIN(pin, for: feature)
        }
    }

    func setSharedPIN(_ pin: String) throws {
        save(try PINHasher.makeRecord(pin: pin), forKey: Keys.sharedPIN)
        objectWillChange.send()
    }

    func setPerFeaturePIN(_ pin: String, for feature: LockableFeature) throws {
        save(try PINHasher.makeRecord(pin: pin), forKey: Keys.pin(feature))
        objectWillChange.send()
    }

    /// 驗證 PIN。沒有紀錄或紀錄損壞一律回傳 false (fail closed)。
    /// PBKDF2 需要一點時間,畫面驗證請用 LockPINEntryView (背景執行),
    /// 不要在 main thread 連續呼叫。
    func verifyPIN(_ pin: String, for feature: LockableFeature) -> Bool {
        guard let record = pinRecord(for: feature) else { return false }
        return PINHasher.verify(pin: pin, record: record)
    }

    func removePIN(for feature: LockableFeature) {
        switch pinMode {
        case .shared: removeSharedPIN()
        case .perFeature: removePerFeaturePIN(feature)
        }
    }

    func removeSharedPIN() {
        defaults.removeObject(forKey: Keys.sharedPIN)
        objectWillChange.send()
    }

    func removePerFeaturePIN(_ feature: LockableFeature) {
        defaults.removeObject(forKey: Keys.pin(feature))
        objectWillChange.send()
    }

    /// 把舊系統 (ContentView 的 PINStore) 已驗證正確的 PIN 搬進新系統。
    /// 呼叫前必須先用舊 PINStore.verify 確認 PIN 正確;
    /// 這支只負責用新格式 (PBKDF2) 重新存 hash。
    func migrateVerifiedPIN(_ pin: String, for feature: LockableFeature) throws {
        try setPIN(pin, for: feature)
    }

    // MARK: 密碼方式切換 (保留既有密碼)

    /// 改成統一密碼:用指定功能現有的密碼當統一密碼
    /// (複製它的 hash 紀錄,同一組 PIN 之後全部功能通用)。
    /// 已有統一密碼時直接切換模式。成功回傳 true。
    @discardableResult
    func useSharedPIN(from feature: LockableFeature?) -> Bool {
        if sharedPINRecord() != nil {
            pinMode = .shared
            return true
        }
        guard let feature, let record = perFeaturePINRecord(feature) else {
            return false
        }
        save(record, forKey: Keys.sharedPIN)
        pinMode = .shared
        return true
    }

    /// 改成各自密碼:原本靠統一密碼上鎖的功能,先把統一密碼複製成
    /// 它自己的紀錄 (密碼不變),再刪除統一紀錄避免日後被誤用。
    func usePerFeaturePINsPreservingExisting() {
        if let shared = sharedPINRecord() {
            for feature in LockableFeature.allCases
            where isLockEnabled(feature) && perFeaturePINRecord(feature) == nil {
                save(shared, forKey: Keys.pin(feature))
            }
            defaults.removeObject(forKey: Keys.sharedPIN)
        }
        pinMode = .perFeature
    }

    // MARK: 嘗試限制

    /// 這個功能的 PIN 嘗試限制器。統一密碼模式下全部功能共用同一個
    /// 計數,避免換功能繼續猜同一組密碼。
    func attemptLimiter(for feature: LockableFeature) -> PINAttemptLimiter {
        PINAttemptLimiter(
            identifier: pinMode == .shared ? "shared" : feature.rawValue,
            defaults: defaults
        )
    }

    // MARK: 設定 PIN 後的短暫免驗證

    func markSessionUnlocked(_ feature: LockableFeature) {
        sessionUnlockExpiry[feature] = Date().addingTimeInterval(60)
    }

    func hasValidSessionUnlock(for feature: LockableFeature) -> Bool {
        guard let expiry = sessionUnlockExpiry[feature] else { return false }
        return expiry > Date()
    }

    func clearSessionUnlock(for feature: LockableFeature) {
        sessionUnlockExpiry.removeValue(forKey: feature)
    }

    // MARK: 第一次提示

    func shouldPrompt(for feature: LockableFeature) -> Bool {
        !isLockEnabled(feature)
            && !hasPIN(for: feature)
            && !defaults.bool(forKey: Keys.promptNever(feature))
            && !sessionPromptedFeatures.contains(feature)
    }

    func markPromptedThisSession(_ feature: LockableFeature) {
        sessionPromptedFeatures.insert(feature)
    }

    func markNeverPrompt(_ feature: LockableFeature) {
        defaults.set(true, forKey: Keys.promptNever(feature))
        sessionPromptedFeatures.insert(feature)
    }

    func resetPromptPreference(for feature: LockableFeature) {
        defaults.removeObject(forKey: Keys.promptNever(feature))
        sessionPromptedFeatures.remove(feature)
    }

    // MARK: 私有儲存

    private func sharedPINRecord() -> PINHashRecord? {
        record(forKey: Keys.sharedPIN)
    }

    private func perFeaturePINRecord(_ feature: LockableFeature) -> PINHashRecord? {
        record(forKey: Keys.pin(feature))
    }

    private func record(forKey key: String) -> PINHashRecord? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PINHashRecord.self, from: data)
    }

    private func save(_ record: PINHashRecord, forKey key: String) {
        if let data = try? JSONEncoder().encode(record) {
            defaults.set(data, forKey: key)
        }
    }
}

// MARK: - 生物辨識 (fail closed)

enum BiometricAuth {
    private static let counterLock = NSLock()
    private static var activeCount = 0

    /// 是否正在進行生物辨識。LockGateView 靠它分辨 scenePhase 變
    /// inactive 是 Face ID 彈窗造成的 (不要重鎖) 還是真的離開 App。
    static var isAuthenticating: Bool {
        counterLock.lock()
        defer { counterLock.unlock() }
        return activeCount > 0
    }

    /// 舊畫面 (例如 ContentView 的 DiaryLockView) 自己呼叫 Face ID 時,
    /// 開始/結束各呼叫一次,避免 LockGateView 誤判離開而重鎖。
    static func beginAuthenticationSession() {
        counterLock.lock()
        activeCount += 1
        counterLock.unlock()
    }

    static func endAuthenticationSession() {
        counterLock.lock()
        activeCount = max(0, activeCount - 1)
        counterLock.unlock()
    }

    static func canUseBiometrics() -> Bool {
        LAContext().canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, error: nil
        )
    }

    static func biometryName() -> String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, error: nil
        )
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "生物辨識"
        }
    }

    /// 進行生物辨識。只用 biometrics policy (不接受裝置密碼代替),
    /// 裝置不支援、未設定、辨識失敗、使用者取消,全部回傳 false。
    /// 只有系統明確回報成功才回傳 true (fail closed)。
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        var error: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, error: &error
        ) else {
            return false
        }
        beginAuthenticationSession()
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: reason
            ) { success, _ in
                endAuthenticationSession()
                continuation.resume(returning: success)
            }
        }
    }
}

// MARK: - PIN 輸入畫面 (輸對自動解鎖,無解鎖按鈕)

/// PIN 輸入 + Face ID 按鈕。輸入正確自動呼叫 onSuccess,不用按按鈕。
/// 失敗計數方式:自動解鎖沒辦法知道使用者打完了沒,所以不在每個
/// 前綴都計失敗;使用者把一組打好的候選密碼刪掉/換掉、或打滿
/// 12 位還不對時,才計一次失敗。連續失敗的鎖定規則見 PINAttemptLimiter。
struct LockPINEntryView: View {
    let feature: LockableFeature
    @ObservedObject var store: LockSettingsStore
    var title: String?
    var subtitle: String?
    var autoBiometrics: Bool
    let onSuccess: () -> Void

    @State private var pin = ""
    @State private var message = ""
    @State private var waitRemaining = 0
    @State private var triedAutoBiometrics = false
    @State private var lastCountedCandidate: String?
    @State private var verifyToken = UUID()
    @FocusState private var pinFocused: Bool

    init(feature: LockableFeature,
         store: LockSettingsStore = .shared,
         title: String? = nil,
         subtitle: String? = nil,
         autoBiometrics: Bool = false,
         onSuccess: @escaping () -> Void) {
        self.feature = feature
        _store = ObservedObject(wrappedValue: store)
        self.title = title
        self.subtitle = subtitle
        self.autoBiometrics = autoBiometrics
        self.onSuccess = onSuccess
    }

    private var limiter: PINAttemptLimiter {
        store.attemptLimiter(for: feature)
    }

    var body: some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.pink)

                Text(title ?? "輸入\(feature.displayName)密碼")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .multilineTextAlignment(.center)

                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                        .multilineTextAlignment(.center)
                }

                SecureField("", text: $pin,
                            prompt: Text("\(feature.displayName)密碼")
                                .foregroundStyle(Theme.pink))
                    .keyboardType(.numberPad)
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .multilineTextAlignment(.center)
                    .padding()
                    .lockPinkBorderBox()
                    .focused($pinFocused)
                    .disabled(waitRemaining > 0)
                    .onChange(of: pin) { oldValue, newValue in
                        handlePINChange(old: oldValue, new: newValue)
                    }

                if waitRemaining > 0 {
                    Text("密碼錯誤太多次，請等 \(waitRemaining) 秒再試")
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                        .multilineTextAlignment(.center)
                } else if !message.isEmpty {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                        .multilineTextAlignment(.center)
                }

                if store.biometricsEnabled && BiometricAuth.canUseBiometrics() {
                    LockSecondaryButton(
                        title: "用 \(BiometricAuth.biometryName()) 解鎖",
                        systemImage: "faceid"
                    ) {
                        authenticateWithBiometrics()
                    }
                }

                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            .padding(.top, 40)
        }
        .lockKeyboardDismissToolbar()
        .onAppear {
            waitRemaining = limiter.remainingWaitSeconds()
            if autoBiometrics && store.biometricsEnabled && !triedAutoBiometrics {
                triedAutoBiometrics = true
                authenticateWithBiometrics()
            } else if waitRemaining == 0 {
                pinFocused = true
            }
        }
        .task {
            // 鎖定倒數:每 0.5 秒更新剩餘秒數,歸零後恢復輸入。
            var previous = limiter.remainingWaitSeconds()
            while !Task.isCancelled {
                let remaining = limiter.remainingWaitSeconds()
                if remaining != waitRemaining {
                    waitRemaining = remaining
                }
                if previous > 0 && remaining == 0 {
                    message = ""
                    pinFocused = true
                }
                previous = remaining
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    private func handlePINChange(old: String, new: String) {
        let cleaned = LockPINRules.digitsOnly(new)
        if cleaned != new {
            pin = cleaned
            return
        }
        // 把一組打好的候選密碼刪掉或換掉 = 一次失敗嘗試。
        // (打到一半的前綴不計,否則打對的人也會被鎖。)
        if LockPINRules.isValidFormat(old),
           old != cleaned,
           !cleaned.hasPrefix(old),
           lastCountedCandidate != old {
            registerFailure(candidate: old)
            if waitRemaining > 0 { return }
        }
        guard cleaned.count >= LockPINRules.minLength else {
            verifyToken = UUID()
            return
        }
        verify(candidate: cleaned)
    }

    private func verify(candidate: String) {
        guard waitRemaining == 0 else { return }
        guard let record = store.pinRecord(for: feature) else {
            message = "尚未設定密碼"
            return
        }
        let token = UUID()
        verifyToken = token
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = PINHasher.verify(pin: candidate, record: record)
            DispatchQueue.main.async {
                guard verifyToken == token, pin == candidate else { return }
                if ok {
                    limiter.recordSuccess()
                    clearPINWithoutCounting()
                    message = ""
                    onSuccess()
                } else if candidate.count >= LockPINRules.maxLength {
                    registerFailure(candidate: candidate)
                    if waitRemaining == 0 {
                        pin = ""
                        message = "密碼不對，再試一次"
                    }
                }
                // 還沒打滿:可能還沒打完,不計失敗也不顯示錯誤。
            }
        }
    }

    /// 清掉輸入欄位但不計失敗 (解鎖成功時用;不然 onChange 會把
    /// 「清掉正確密碼」誤判成一次失敗嘗試)。
    private func clearPINWithoutCounting() {
        if pin.count >= LockPINRules.minLength {
            lastCountedCandidate = pin
        }
        pin = ""
    }

    private func registerFailure(candidate: String) {
        lastCountedCandidate = candidate
        let delay = limiter.recordFailure()
        if delay > 0 {
            waitRemaining = limiter.remainingWaitSeconds()
            verifyToken = UUID()
            pin = ""
            message = ""
        } else {
            let attemptsLeft = 5 - limiter.failureCount
            if attemptsLeft <= 2 {
                message = "密碼不對，再錯 \(attemptsLeft) 次會暫時鎖定"
            } else {
                message = "密碼不對，再試一次"
            }
        }
    }

    private func authenticateWithBiometrics() {
        Task {
            let ok = await BiometricAuth.authenticate(
                reason: "解鎖\(feature.displayName)"
            )
            await MainActor.run {
                if ok {
                    limiter.recordSuccess()
                    clearPINWithoutCounting()
                    message = ""
                    onSuccess()
                } else {
                    // fail closed:辨識失敗不放行,改輸 PIN。
                    message = "辨識失敗，請輸入密碼"
                    if waitRemaining == 0 {
                        pinFocused = true
                    }
                }
            }
        }
    }
}

// MARK: - 鎖定閘門

/// 包住任意功能內容:沒上鎖直接顯示;上鎖先顯示 PIN / Face ID 畫面,
/// 內容完全不進 view hierarchy (App 切換預覽也看不到)。
/// 離開畫面 (onDisappear) 或 App 不在 active (切換 App、鎖螢幕)
/// 就重新上鎖;Face ID 彈窗造成的 inactive 不重鎖。
/// 上鎖但還沒設定密碼時,強制先走設定流程 (fail closed,不直接放行)。
struct LockGateView<Content: View>: View {
    let feature: LockableFeature
    @ObservedObject var store: LockSettingsStore
    private let content: () -> Content

    @State private var unlocked = false
    @Environment(\.scenePhase) private var scenePhase

    init(feature: LockableFeature,
         store: LockSettingsStore = .shared,
         @ViewBuilder content: @escaping () -> Content) {
        self.feature = feature
        _store = ObservedObject(wrappedValue: store)
        self.content = content
    }

    var body: some View {
        ZStack {
            mainContent
                .accessibilityHidden(
                    store.isLockEnabled(feature) && scenePhase != .active
                )
            if store.isLockEnabled(feature) && scenePhase != .active {
                privacyCover
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background
                || (phase != .active && !BiometricAuth.isAuthenticating) {
                lock()
            }
        }
        .onDisappear {
            lock()
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        if !store.isLockEnabled(feature) || unlocked
            || store.hasValidSessionUnlock(for: feature) {
            content()
        } else if store.hasPIN(for: feature) {
            LockPINEntryView(
                feature: feature,
                store: store,
                autoBiometrics: true
            ) {
                unlocked = true
            }
        } else {
            LockPINSetupView(feature: feature, store: store) {
                unlocked = true
            }
        }
    }

    private var privacyCover: some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            Image(systemName: "lock.fill")
                .font(.system(size: 44))
                .foregroundStyle(Theme.pink)
        }
    }

    private func lock() {
        unlocked = false
        store.clearSessionUnlock(for: feature)
    }
}

// MARK: - 設定 PIN 流程

/// 設定新 PIN:如果其他功能已經有密碼,先問要用同一組還是自己重設;
/// 「用同一組」會改成統一密碼 (複製既有 hash 紀錄);
/// 「自己重設」在統一密碼模式下會先保留其他功能的密碼再切成各自密碼。
/// 設定完成會自動開啟這個功能的上鎖。
struct LockPINSetupView: View {
    let feature: LockableFeature
    @ObservedObject var store: LockSettingsStore
    var showsSameAsOtherChoice: Bool
    let onComplete: () -> Void

    private enum Step {
        case chooseSource
        case enterNew
    }

    @State private var step: Step
    @State private var pin = ""
    @State private var confirmPIN = ""
    @State private var message = ""
    @FocusState private var pinFocused: Bool

    init(feature: LockableFeature,
         store: LockSettingsStore = .shared,
         showsSameAsOtherChoice: Bool = true,
         onComplete: @escaping () -> Void) {
        self.feature = feature
        _store = ObservedObject(wrappedValue: store)
        self.showsSameAsOtherChoice = showsSameAsOtherChoice
        self.onComplete = onComplete
        let needsChoice = showsSameAsOtherChoice
            && store.hasOtherPIN(excluding: feature)
        _step = State(initialValue: needsChoice ? .chooseSource : .enterNew)
    }

    var body: some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Theme.pink)

                    Text("設定\(feature.displayName)密碼")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)

                    switch step {
                    case .chooseSource:
                        chooseSourceContent
                    case .enterNew:
                        enterNewContent
                    }

                    if !message.isEmpty {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(Theme.pink)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .padding(.top, 40)
            }
        }
        .lockKeyboardDismissToolbar()
        .onAppear {
            if step == .enterNew {
                pinFocused = true
            }
        }
    }

    @ViewBuilder
    private var chooseSourceContent: some View {
        Text("其他功能已經有密碼了，要跟其他功能用一樣密碼，還是自己重設一組?")
            .font(.footnote)
            .foregroundStyle(Theme.pink)
            .multilineTextAlignment(.center)

        LockPrimaryButton(title: "跟其他功能用一樣密碼",
                          systemImage: "lock.open") {
            useSameAsOther()
        }

        LockSecondaryButton(title: "自己重設", systemImage: "key.fill") {
            message = ""
            step = .enterNew
            pinFocused = true
        }
    }

    @ViewBuilder
    private var enterNewContent: some View {
        if store.pinMode == .shared && store.hasPIN(for: feature) {
            Text("這是統一密碼，換了之後全部功能都用新密碼。")
                .font(.footnote)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
        }

        Text("建議至少 6 個數字。4 個也可以，但比較容易被猜到。")
            .font(.footnote)
            .foregroundStyle(Theme.pink)
            .multilineTextAlignment(.center)

        SecureField("", text: $pin,
                    prompt: Text("新密碼").foregroundStyle(Theme.pink))
            .keyboardType(.numberPad)
            .font(.headline)
            .foregroundStyle(Theme.pink)
            .multilineTextAlignment(.center)
            .padding()
            .lockPinkBorderBox()
            .focused($pinFocused)
            .onChange(of: pin) { _, newValue in
                let cleaned = LockPINRules.digitsOnly(newValue)
                if cleaned != newValue { pin = cleaned }
            }

        SecureField("", text: $confirmPIN,
                    prompt: Text("再輸入一次").foregroundStyle(Theme.pink))
            .keyboardType(.numberPad)
            .font(.headline)
            .foregroundStyle(Theme.pink)
            .multilineTextAlignment(.center)
            .padding()
            .lockPinkBorderBox()
            .onChange(of: confirmPIN) { _, newValue in
                let cleaned = LockPINRules.digitsOnly(newValue)
                if cleaned != newValue { confirmPIN = cleaned }
            }

        if pin.count >= LockPINRules.minLength
            && pin.count < LockPINRules.recommendedLength {
            Text("這組只有 \(pin.count) 個數字，建議至少 6 個，比較安全。")
                .font(.footnote)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
        }

        LockPrimaryButton(title: "設定密碼並開啟上鎖",
                          systemImage: "lock.open") {
            submit()
        }
        .disabled(pin.count < LockPINRules.minLength || confirmPIN.isEmpty)
        .opacity(pin.count < LockPINRules.minLength || confirmPIN.isEmpty ? 0.5 : 1)

        if showsSameAsOtherChoice && store.hasOtherPIN(excluding: feature) {
            Button("回上一步選擇") {
                message = ""
                step = .chooseSource
            }
            .font(.footnote.bold())
            .foregroundStyle(Theme.pink)
        }
    }

    private func useSameAsOther() {
        let source = store.otherFeatureWithPIN(excluding: feature)
        if store.useSharedPIN(from: source) {
            store.setLockEnabled(true, for: feature)
            store.markSessionUnlocked(feature)
            onComplete()
        } else {
            message = "找不到其他功能的密碼，請自己重設一組"
            step = .enterNew
        }
    }

    private func submit() {
        guard LockPINRules.isValidFormat(pin) else {
            message = "密碼至少要 4 個數字"
            return
        }
        guard pin == confirmPIN else {
            message = "兩次輸入不一樣，再試一次"
            return
        }
        do {
            if showsSameAsOtherChoice
                && store.pinMode == .shared
                && store.hasOtherPIN(excluding: feature) {
                // 自己重設:先保留其他功能的密碼,切成各自密碼再存自己的。
                store.usePerFeaturePINsPreservingExisting()
                try store.setPerFeaturePIN(pin, for: feature)
            } else {
                try store.setPIN(pin, for: feature)
            }
            store.setLockEnabled(true, for: feature)
            store.markSessionUnlocked(feature)
            pin = ""
            confirmPIN = ""
            message = ""
            onComplete()
        } catch {
            message = "設定失敗，請再試一次"
        }
    }
}

// MARK: - 驗證與換密碼

/// 驗證本人 (舊 PIN 或 Face ID),通過才呼叫 onVerified。
/// 換密碼、關閉上鎖之前用。
struct LockVerifyView: View {
    let feature: LockableFeature
    @ObservedObject var store: LockSettingsStore
    var title: String
    let onVerified: () -> Void
    var onCancel: (() -> Void)?

    init(feature: LockableFeature,
         store: LockSettingsStore = .shared,
         title: String,
         onVerified: @escaping () -> Void,
         onCancel: (() -> Void)? = nil) {
        self.feature = feature
        _store = ObservedObject(wrappedValue: store)
        self.title = title
        self.onVerified = onVerified
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(spacing: 0) {
            LockPINEntryView(
                feature: feature,
                store: store,
                title: title,
                subtitle: "輸入密碼，或用 \(BiometricAuth.biometryName()) 確認是你本人",
                autoBiometrics: true,
                onSuccess: onVerified
            )
            if let onCancel {
                Button("取消") { onCancel() }
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .padding(.bottom, 24)
            }
        }
        .background(Theme.cream.ignoresSafeArea())
    }
}

/// 換密碼流程:先驗證舊 PIN 或 Face ID,通過才設定新 PIN。
/// 忘記 PIN 又無法生物辨識時沒有救援路徑 (刻意的 fail closed),
/// 整合時要決定是否提供其他救援方式。
struct LockChangePINView: View {
    let feature: LockableFeature
    @ObservedObject var store: LockSettingsStore
    let onComplete: () -> Void
    var onCancel: (() -> Void)?

    @State private var verified = false

    init(feature: LockableFeature,
         store: LockSettingsStore = .shared,
         onComplete: @escaping () -> Void,
         onCancel: (() -> Void)? = nil) {
        self.feature = feature
        _store = ObservedObject(wrappedValue: store)
        self.onComplete = onComplete
        self.onCancel = onCancel
    }

    var body: some View {
        if verified {
            LockPINSetupView(
                feature: feature,
                store: store,
                showsSameAsOtherChoice: false,
                onComplete: onComplete
            )
        } else {
            LockVerifyView(
                feature: feature,
                store: store,
                title: "換\(feature.displayName)密碼前，先驗證舊密碼",
                onVerified: { verified = true },
                onCancel: onCancel
            )
        }
    }
}

// MARK: - 第一次進可鎖功能的提示

/// 第一次顯示可鎖功能時提示可以上鎖。
/// 現在設定:跳設定流程 (含跟其他功能用一樣密碼的選項)。
/// 以後再說:這次開啟 App 不再問,下次開啟再問。
/// 不要再問:永久不再提示這個功能。
struct LockPromptModifier: ViewModifier {
    let feature: LockableFeature
    @ObservedObject var store: LockSettingsStore

    @State private var showPrompt = false
    @State private var showSetup = false

    init(feature: LockableFeature, store: LockSettingsStore = .shared) {
        self.feature = feature
        _store = ObservedObject(wrappedValue: store)
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                if store.shouldPrompt(for: feature) {
                    showPrompt = true
                }
            }
            .alert(feature.displayName, isPresented: $showPrompt) {
                Button("現在設定") {
                    store.markPromptedThisSession(feature)
                    showSetup = true
                }
                Button("以後再說", role: .cancel) {
                    store.markPromptedThisSession(feature)
                }
                Button("不要再問", role: .destructive) {
                    store.markNeverPrompt(feature)
                }
            } message: {
                Text("這個功能可以上鎖，要設定嗎?")
            }
            .sheet(isPresented: $showSetup) {
                NavigationStack {
                    LockPINSetupView(feature: feature, store: store) {
                        showSetup = false
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showSetup = false }
                                .foregroundStyle(Theme.pink)
                        }
                    }
                }
            }
    }
}

extension View {
    /// 第一次進這個可鎖功能時,提示要不要設定上鎖。
    func lockPrompt(for feature: LockableFeature,
                    store: LockSettingsStore = .shared) -> some View {
        modifier(LockPromptModifier(feature: feature, store: store))
    }
}

// MARK: - 鎖定設定頁

/// 全部可鎖功能的開關、密碼方式、生物辨識開關。
/// 開啟上鎖但還沒密碼會先跳設定流程;關閉上鎖與換密碼前都要先驗證
/// 舊 PIN 或 Face ID。請放在 NavigationStack 裡面顯示。
struct LockSettingsView: View {
    @ObservedObject var store: LockSettingsStore

    @State private var setupFeature: LockableFeature?
    @State private var changeFeature: LockableFeature?
    @State private var disableFeature: LockableFeature?
    @State private var pendingSharedSources: [LockableFeature] = []
    @State private var pendingMode: LockPINMode?
    @State private var modeVerifyFeature: LockableFeature?
    @State private var modeChangeVerified = false
    @State private var showSharedSourcePicker = false
    @State private var message = ""

    init(store: LockSettingsStore = .shared) {
        _store = ObservedObject(wrappedValue: store)
    }

    var body: some View {
        List {
            Section {
                Picker("密碼方式", selection: pinModeBinding) {
                    ForEach(LockPINMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Theme.cream)

                Text(store.pinMode == .shared
                     ? "全部功能用同一組密碼，換密碼時一起換。"
                     : "每個功能各用各的密碼，互不影響。")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
                    .listRowBackground(Theme.cream)
            } header: {
                Text("密碼方式").foregroundStyle(Theme.pink)
            }

            Section {
                ForEach(LockableFeature.allCases) { feature in
                    featureRow(feature)
                        .listRowBackground(Theme.cream)
                }
            } header: {
                Text("可鎖功能").foregroundStyle(Theme.pink)
            }

            Section {
                Toggle("用 \(BiometricAuth.biometryName()) 解鎖",
                       isOn: biometricsBinding)
                    .foregroundStyle(Theme.pink)
                    .disabled(!BiometricAuth.canUseBiometrics())
                    .listRowBackground(Theme.cream)

                Text(BiometricAuth.canUseBiometrics()
                     ? "辨識失敗時還是可以輸入密碼，不會直接放行。"
                     : "這台裝置無法使用生物辨識，只能輸入密碼。")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
                    .listRowBackground(Theme.cream)
            } header: {
                Text("生物辨識").foregroundStyle(Theme.pink)
            }

            if !message.isEmpty {
                Section {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                        .listRowBackground(Theme.cream)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.cream.ignoresSafeArea())
        .tint(Theme.pink)
        .navigationTitle("鎖定設定")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.cream, for: .navigationBar)
        .confirmationDialog(
            "用哪個功能的密碼當統一密碼?",
            isPresented: $showSharedSourcePicker,
            titleVisibility: .visible
        ) {
            ForEach(pendingSharedSources) { source in
                Button("用\(source.displayName)的密碼") {
                    if store.useSharedPIN(from: source) {
                        message = "已改成統一密碼，全部功能都用\(source.displayName)的密碼"
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("改成統一密碼後，其他功能原本的密碼就不能用了。")
        }
        .sheet(item: $setupFeature) { feature in
            NavigationStack {
                LockPINSetupView(feature: feature, store: store) {
                    setupFeature = nil
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { setupFeature = nil }
                            .foregroundStyle(Theme.pink)
                    }
                }
            }
        }
        .sheet(item: $changeFeature) { feature in
            NavigationStack {
                LockChangePINView(
                    feature: feature,
                    store: store,
                    onComplete: { changeFeature = nil },
                    onCancel: { changeFeature = nil }
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { changeFeature = nil }
                            .foregroundStyle(Theme.pink)
                    }
                }
            }
        }
        .sheet(item: $modeVerifyFeature, onDismiss: {
            if modeChangeVerified, let pendingMode {
                modeChangeVerified = false
                self.pendingMode = nil
                applyModeChange(pendingMode)
            }
        }) { feature in
            NavigationStack {
                LockVerifyView(
                    feature: feature,
                    store: store,
                    title: "切換密碼方式前，先驗證密碼",
                    onVerified: {
                        modeChangeVerified = true
                        modeVerifyFeature = nil
                    },
                    onCancel: {
                        pendingMode = nil
                        modeVerifyFeature = nil
                    }
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            pendingMode = nil
                            modeVerifyFeature = nil
                        }
                        .foregroundStyle(Theme.pink)
                    }
                }
            }
        }
        .sheet(item: $disableFeature) { feature in
            NavigationStack {
                LockVerifyView(
                    feature: feature,
                    store: store,
                    title: "關閉\(feature.displayName)上鎖前，先驗證密碼",
                    onVerified: {
                        store.setLockEnabled(false, for: feature)
                        disableFeature = nil
                    },
                    onCancel: { disableFeature = nil }
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { disableFeature = nil }
                            .foregroundStyle(Theme.pink)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func featureRow(_ feature: LockableFeature) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: lockBinding(for: feature)) {
                Label(feature.displayName, systemImage: feature.systemImage)
                    .foregroundStyle(Theme.pink)
            }

            HStack {
                Text(statusText(for: feature))
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
                Spacer()
                Button(store.hasPIN(for: feature) ? "換密碼" : "設定密碼") {
                    if store.hasPIN(for: feature) {
                        changeFeature = feature
                    } else {
                        setupFeature = feature
                    }
                }
                .font(.footnote.bold())
                .foregroundStyle(Theme.pink)
            }
        }
    }

    private func statusText(for feature: LockableFeature) -> String {
        if store.isLockEnabled(feature) {
            return store.pinMode == .shared ? "已上鎖 (統一密碼)" : "已上鎖"
        }
        if store.hasPIN(for: feature) {
            return "有密碼，目前沒上鎖"
        }
        return "尚未設定密碼"
    }

    private var pinModeBinding: Binding<LockPINMode> {
        Binding(
            get: { store.pinMode },
            set: { newMode in
                guard newMode != store.pinMode else { return }
                if store.hasAnyPIN,
                   let verifyFeature = LockableFeature.allCases.first(
                       where: { store.hasPIN(for: $0) }
                   ) {
                    // 切換密碼方式會影響全部功能的密碼,先驗證本人,
                    // 也避免用切換模式繞過 PIN 嘗試限制的計數。
                    pendingMode = newMode
                    modeChangeVerified = false
                    modeVerifyFeature = verifyFeature
                } else {
                    applyModeChange(newMode)
                }
            }
        )
    }

    private func applyModeChange(_ newMode: LockPINMode) {
        switch newMode {
        case .perFeature:
            store.usePerFeaturePINsPreservingExisting()
            message = "已改成各自密碼，原本的密碼不變"
        case .shared:
            let sources = LockableFeature.allCases.filter {
                store.hasPIN(for: $0)
            }
            if sources.isEmpty {
                store.pinMode = .shared
                message = "已改成統一密碼，設定密碼後全部功能共用"
            } else {
                pendingSharedSources = sources
                showSharedSourcePicker = true
            }
        }
    }

    private func lockBinding(for feature: LockableFeature) -> Binding<Bool> {
        Binding(
            get: { store.isLockEnabled(feature) },
            set: { newValue in
                if newValue {
                    if store.hasPIN(for: feature) {
                        store.setLockEnabled(true, for: feature)
                    } else {
                        // 先設定密碼,設定完成會自動開啟上鎖。
                        setupFeature = feature
                    }
                } else {
                    // 關閉上鎖前先驗證本人。
                    disableFeature = feature
                }
            }
        )
    }

    private var biometricsBinding: Binding<Bool> {
        Binding(
            get: { store.biometricsEnabled },
            set: { newValue in
                if newValue {
                    guard BiometricAuth.canUseBiometrics() else {
                        message = "這台裝置無法使用生物辨識"
                        return
                    }
                    Task {
                        let ok = await BiometricAuth.authenticate(
                            reason: "開啟\(BiometricAuth.biometryName())解鎖"
                        )
                        await MainActor.run {
                            if ok {
                                store.biometricsEnabled = true
                                message = ""
                            } else {
                                message = "辨識失敗，沒有開啟生物辨識"
                            }
                        }
                    }
                } else {
                    store.biometricsEnabled = false
                }
            }
        )
    }
}

// MARK: - 共用小元件 (自包含,不依賴 ContentView 的 helper)

private struct LockPrimaryButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .font(.headline.bold())
                .foregroundStyle(Theme.cream)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Theme.pink)
                .clipShape(Capsule())
                .shadow(color: Theme.pink.opacity(0.45), radius: 12, x: 0, y: 8)
        }
    }
}

private struct LockSecondaryButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .lockPinkBorderBox()
        }
    }
}

private extension View {
    func lockPinkBorderBox() -> some View {
        background(Theme.cream)
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Theme.pink, lineWidth: 1.5)
            }
    }

    func lockKeyboardDismissToolbar() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil, from: nil, for: nil
                    )
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .foregroundStyle(Theme.pink)
                }
            }
        }
    }
}
