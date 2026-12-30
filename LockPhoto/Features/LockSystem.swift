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
// 整合方式:
// - 今日片段、保險箱、薪水計算外層都包 LockGateView,並加 .lockPrompt(...)
//   做第一次進來的上鎖提示;設定頁放 LockSettingsView()。
// - 今日片段/保險箱的舊 PIN(noah.diary.pin.* / noah.vault.pin.*)繼續可用:
//   舊格式與新 PINHashRecord 同為 PBKDF2-HMAC-SHA256(salt 16 bytes、
//   hash 32 bytes、120000 次),可無損轉成新紀錄驗證,不改寫舊 key、
//   不要求重設。更早的 SHA256 舊格式無法轉換,改用 PINStore.matches
//   無副作用驗證,驗證成功後再升級存成新格式(同一組 PIN)。
// - 舊 PIN 只有在使用者明確換密碼、或明確選統一密碼來源時才停用
//   (legacySuperseded),不會因為接上新系統就失效。忘記 PIN 沒有救援
//   流程:不 invent 鎖死/重置路徑,維持 Face ID 或原 PIN 解鎖。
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

    /// 舊系統(ContentView 的 PINStore)留下的 PIN 儲存,沒有就回 nil。
    /// 今日片段與保險箱在舊版是強制上鎖,所以有舊 PIN 就代表原本有鎖。
    var legacyPINStore: PINStore? {
        switch self {
        case .diary: return DiaryPIN
        case .vault: return VaultPIN
        case .income: return nil
        }
    }

    /// 進入時先跳 Face ID、失敗才顯示 PIN 輸入(今日片段/保險箱的既有行為)。
    var prefersFaceIDFirst: Bool {
        self == .diary || self == .vault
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
        Self.migrateLegacyEnablement(defaults: defaults)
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
        static func legacySuperseded(_ feature: LockableFeature) -> String {
            prefix + "legacySuperseded." + feature.rawValue
        }
    }

    /// 舊版今日片段/保險箱是強制上鎖:有舊 PIN、且新系統還沒記錄過
    /// 開關時,把上鎖開關補成開啟,升級後維持原本有鎖的狀態。
    /// 使用者之後在設定頁明確關閉會寫入 false,之後不再自動開啟。
    private static func migrateLegacyEnablement(defaults: UserDefaults) {
        for feature in LockableFeature.allCases {
            guard let legacy = feature.legacyPINStore, legacy.hasPIN,
                  defaults.object(forKey: Keys.enabled(feature)) == nil
            else { continue }
            defaults.set(true, forKey: Keys.enabled(feature))
        }
    }

    /// 重新從 UserDefaults 載入 (例如備份匯入後)。
    func reload() {
        Self.migrateLegacyEnablement(defaults: defaults)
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

    /// 這個功能目前生效的新格式 PIN 紀錄 (依密碼方式決定讀統一或各自的)。
    /// 不含舊 PIN;驗證請用 pinRecords(for:) 加 legacyPINStore。
    func pinRecord(for feature: LockableFeature) -> PINHashRecord? {
        switch pinMode {
        case .shared: return sharedPINRecord()
        case .perFeature: return perFeaturePINRecord(feature)
        }
    }

    /// 舊 PIN 是否還有效:有舊儲存、且使用者還沒明確換掉/選統一密碼停用它。
    func hasLegacyPIN(for feature: LockableFeature) -> Bool {
        guard let legacy = feature.legacyPINStore, legacy.hasPIN else { return false }
        return !defaults.bool(forKey: Keys.legacySuperseded(feature))
    }

    /// 明確停用舊 PIN(換密碼、選統一密碼來源時呼叫)。
    /// 只寫旗標,不刪舊 key:備份欄位與舊資料維持原樣,但不再能解鎖。
    func markLegacyPINSuperseded(for feature: LockableFeature) {
        guard feature.legacyPINStore != nil else { return }
        defaults.set(true, forKey: Keys.legacySuperseded(feature))
        objectWillChange.send()
    }

    func markAllLegacyPINsSuperseded(except kept: LockableFeature?) {
        for feature in LockableFeature.allCases where feature != kept {
            markLegacyPINSuperseded(for: feature)
        }
    }

    /// 驗證時可接受的新格式紀錄:目前模式的紀錄,加上舊 PIN 無損轉換的
    /// 紀錄(舊 PIN 還有效時)。兩者都存在時兩組都可解鎖,直到使用者
    /// 明確換密碼或選統一密碼來源停用舊 PIN 為止,不會突然鎖死。
    func pinRecords(for feature: LockableFeature) -> [PINHashRecord] {
        var records: [PINHashRecord] = []
        if let current = pinRecord(for: feature) {
            records.append(current)
        }
        if hasLegacyPIN(for: feature),
           let converted = feature.legacyPINStore?.convertedRecord,
           !records.contains(converted) {
            records.append(converted)
        }
        return records
    }

    /// 無法轉成新格式的舊 PIN(更早的 SHA256 格式)驗證入口,沒有就回 nil。
    /// 可轉換的舊 PIN 已包含在 pinRecords(for:),不要重複驗證。
    func unconvertedLegacyPINStore(for feature: LockableFeature) -> PINStore? {
        guard hasLegacyPIN(for: feature),
              let legacy = feature.legacyPINStore,
              legacy.convertedRecord == nil
        else { return nil }
        return legacy
    }

    func hasPIN(for feature: LockableFeature) -> Bool {
        pinRecord(for: feature) != nil || hasLegacyPIN(for: feature)
    }

    /// 任一功能或統一密碼有沒有設定過 PIN(含舊 PIN)。
    var hasAnyPIN: Bool {
        sharedPINRecord() != nil
            || LockableFeature.allCases.contains { hasPIN(for: $0) }
    }

    /// 除了這個功能以外,其他地方有沒有現成的密碼
    /// (統一密碼,或別的功能各自的密碼,含舊 PIN)。
    func hasOtherPIN(excluding feature: LockableFeature) -> Bool {
        sharedPINRecord() != nil || otherFeatureWithPIN(excluding: feature) != nil
    }

    func otherFeatureWithPIN(excluding feature: LockableFeature) -> LockableFeature? {
        LockableFeature.allCases.first {
            $0 != feature && hasPIN(for: $0)
        }
    }

    /// 舊 PIN 驗證成功後把同一組 PIN 補存成新格式各自紀錄,
    /// 之後選統一密碼來源時才有紀錄可複製。PIN 本身不變,
    /// 舊 key 不動、不停用;已有各自紀錄時不覆寫。
    func upgradeLegacyPIN(_ pin: String, for feature: LockableFeature) {
        guard hasLegacyPIN(for: feature),
              perFeaturePINRecord(feature) == nil
        else { return }
        try? setPerFeaturePIN(pin, for: feature)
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
        if pinRecords(for: feature).contains(where: {
            PINHasher.verify(pin: pin, record: $0)
        }) {
            return true
        }
        return unconvertedLegacyPINStore(for: feature)?.matches(pin) ?? false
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
        // 移除密碼後不要讓舊 PIN 又冒出來變成有效密碼。
        markLegacyPINSuperseded(for: feature)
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
        // 來源可以是新格式各自紀錄,或舊 PIN 無損轉換的紀錄。
        // 更早的 SHA256 舊格式轉不了:回傳 false,等使用者先用原 PIN
        // 進一次該功能(驗證成功會自動升級存成新格式)再選。
        guard let feature,
              let record = perFeaturePINRecord(feature)
                ?? (hasLegacyPIN(for: feature)
                    ? feature.legacyPINStore?.convertedRecord : nil)
        else {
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

    /// 其他畫面(例如備份驗證)自己呼叫 Face ID 時,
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
    /// fallbackTitle 非空時,系統彈窗會顯示該藍色按鈕(例如「輸入今日片段密碼」),
    /// 點了回傳 false,呼叫端再顯示 PIN 輸入;空字串則不顯示。
    static func authenticate(reason: String, fallbackTitle: String = "") async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = fallbackTitle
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
    /// true 時先跳 Face ID,失敗或點藍色「輸入X密碼」才顯示 PIN 輸入
    /// (今日片段/保險箱既有行為);生物辨識關閉或不可用時直接顯示 PIN。
    var faceIDFirst: Bool
    let onSuccess: () -> Void

    @State private var pin = ""
    @State private var message = ""
    @State private var waitRemaining = 0
    @State private var triedAutoBiometrics = false
    @State private var showPINEntry: Bool
    @State private var lastCountedCandidate: String?
    @State private var verifyToken = UUID()
    @FocusState private var pinFocused: Bool
    @Environment(\.scenePhase) private var scenePhase

    init(feature: LockableFeature,
         store: LockSettingsStore = .shared,
         title: String? = nil,
         subtitle: String? = nil,
         autoBiometrics: Bool = false,
         faceIDFirst: Bool = false,
         onSuccess: @escaping () -> Void) {
        self.feature = feature
        _store = ObservedObject(wrappedValue: store)
        self.title = title
        self.subtitle = subtitle
        self.autoBiometrics = autoBiometrics
        self.faceIDFirst = faceIDFirst
        self.onSuccess = onSuccess
        _showPINEntry = State(initialValue: !faceIDFirst
            || !store.biometricsEnabled
            || !BiometricAuth.canUseBiometrics())
    }

    private var limiter: PINAttemptLimiter {
        store.attemptLimiter(for: feature)
    }

    /// 目前還要等幾秒:新嘗試限制器,和舊系統留下的鎖定(只有舊 PIN
    /// 是唯一可接受密碼時才算,免得擋住新密碼)取較長者。
    private func currentWaitSeconds() -> Int {
        var wait = limiter.remainingWaitSeconds()
        if store.pinRecord(for: feature) == nil,
           store.hasLegacyPIN(for: feature),
           let legacy = feature.legacyPINStore {
            wait = max(wait, legacy.lockoutRemaining)
        }
        return wait
    }

    var body: some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.pink)

                if showPINEntry {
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
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            .padding(.top, 40)
        }
        .lockKeyboardDismissToolbar()
        .onChange(of: scenePhase) { _, phase in
            // 防呆:Face ID 已結束但 PIN 輸入還沒顯示時,回到前景就顯示,
            // 不要停在只有鎖頭圖示、沒得按的畫面。
            if phase == .active && faceIDFirst && !showPINEntry
                && !BiometricAuth.isAuthenticating {
                showPINEntry = true
                if waitRemaining == 0 { pinFocused = true }
            }
        }
        .onAppear {
            waitRemaining = currentWaitSeconds()
            if autoBiometrics && store.biometricsEnabled && !triedAutoBiometrics {
                triedAutoBiometrics = true
                authenticateWithBiometrics()
            } else if waitRemaining == 0 && showPINEntry {
                pinFocused = true
            }
        }
        .task {
            // 鎖定倒數:每 0.5 秒更新剩餘秒數,歸零後恢復輸入。
            var previous = currentWaitSeconds()
            while !Task.isCancelled {
                let remaining = currentWaitSeconds()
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
        // 可接受的紀錄含舊 PIN 轉換紀錄;轉不了的舊格式另外無副作用驗證。
        // 不呼叫舊 PINStore.verify:它每呼叫一次就計一次失敗,
        // 逐字輸入時會把打對的人也計進去。
        let legacyConverted = store.hasLegacyPIN(for: feature)
            ? feature.legacyPINStore?.convertedRecord : nil
        let records = store.pinRecords(for: feature)
            .filter { $0 != legacyConverted }
        let legacy = store.unconvertedLegacyPINStore(for: feature)
        guard !records.isEmpty || legacyConverted != nil || legacy != nil else {
            message = "尚未設定密碼"
            return
        }
        let token = UUID()
        verifyToken = token
        DispatchQueue.global(qos: .userInitiated).async {
            let legacyOK = (legacyConverted.map {
                PINHasher.verify(pin: candidate, record: $0)
            } ?? false) || (legacy?.matches(candidate) ?? false)
            let ok = legacyOK || records.contains {
                PINHasher.verify(pin: candidate, record: $0)
            }
            DispatchQueue.main.async {
                guard verifyToken == token, pin == candidate else { return }
                if ok {
                    if legacyOK {
                        // 舊 PIN 驗證成功:同一組 PIN 補存新格式,之後照常可用。
                        store.upgradeLegacyPIN(candidate, for: feature)
                    }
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
        if faceIDFirst {
            // 跟舊行為一樣:Face ID 期間不顯示 PIN 輸入。
            showPINEntry = false
            pinFocused = false
        }
        Task {
            let ok = await BiometricAuth.authenticate(
                reason: "解鎖\(feature.displayName)",
                fallbackTitle: faceIDFirst ? "輸入\(feature.displayName)密碼" : ""
            )
            await MainActor.run {
                if ok {
                    limiter.recordSuccess()
                    clearPINWithoutCounting()
                    message = ""
                    onSuccess()
                } else {
                    // fail closed:辨識失敗或點藍色「輸入X密碼」都不放行,
                    // 改顯示 PIN 輸入,輸對自動解鎖。
                    showPINEntry = true
                    message = faceIDFirst ? "" : "辨識失敗，請輸入密碼"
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
    @State private var lastUnlockedAt: Date?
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
            if phase == .background {
                lock()
            } else if phase != .active && !BiometricAuth.isAuthenticating {
                // Face ID 成功後 inactive 事件可能晚到:剛解鎖 2 秒內
                // 不因 inactive 重鎖(舊日記鎖也是解鎖後延遲恢復遮罩)。
                let justUnlocked = lastUnlockedAt.map {
                    Date().timeIntervalSince($0) < 2
                } ?? false
                if !justUnlocked {
                    lock()
                }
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
                autoBiometrics: true,
                faceIDFirst: feature.prefersFaceIDFirst
            ) {
                unlocked = true
                lastUnlockedAt = Date()
            }
        } else {
            LockPINSetupView(feature: feature, store: store) {
                unlocked = true
                lastUnlockedAt = Date()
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
    var setsSharedPIN: Bool
    let onComplete: () -> Void

    private enum Step {
        case chooseSource
        case enterExisting
        case enterNew
    }

    @State private var step: Step
    @State private var pin = ""
    @State private var confirmPIN = ""
    @State private var existingPIN = ""
    @State private var existingSource: LockableFeature?
    @State private var message = ""
    @FocusState private var pinFocused: Bool

    init(feature: LockableFeature,
         store: LockSettingsStore = .shared,
         showsSameAsOtherChoice: Bool = true,
         setsSharedPIN: Bool = false,
         onComplete: @escaping () -> Void) {
        self.feature = feature
        _store = ObservedObject(wrappedValue: store)
        self.showsSameAsOtherChoice = showsSameAsOtherChoice
        self.setsSharedPIN = setsSharedPIN
        self.onComplete = onComplete
        let needsChoice = showsSameAsOtherChoice && !setsSharedPIN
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

                    Text(setsSharedPIN ? "設定統一密碼" : "設定\(feature.displayName)密碼")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)

                    switch step {
                    case .chooseSource:
                        chooseSourceContent
                    case .enterExisting:
                        enterExistingContent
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
    private var enterExistingContent: some View {
        Text("輸入其他功能現在的密碼一次，之後這個功能就用同一組，不用重設。")
            .font(.footnote)
            .foregroundStyle(Theme.pink)
            .multilineTextAlignment(.center)

        SecureField("", text: $existingPIN,
                    prompt: Text("其他功能的密碼").foregroundStyle(Theme.pink))
            .keyboardType(.numberPad)
            .font(.headline)
            .foregroundStyle(Theme.pink)
            .multilineTextAlignment(.center)
            .padding()
            .lockPinkBorderBox()
            .focused($pinFocused)
            .onChange(of: existingPIN) { _, newValue in
                let cleaned = LockPINRules.digitsOnly(newValue)
                if cleaned != newValue { existingPIN = cleaned }
            }

        LockPrimaryButton(title: "用這組密碼",
                          systemImage: "lock.open") {
            submitExisting()
        }
        .disabled(existingPIN.count < LockPINRules.minLength)
        .opacity(existingPIN.count < LockPINRules.minLength ? 0.5 : 1)

        Button("回上一步選擇") {
            message = ""
            existingPIN = ""
            step = .chooseSource
        }
        .font(.footnote.bold())
        .foregroundStyle(Theme.pink)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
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
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private func useSameAsOther() {
        let source = store.otherFeatureWithPIN(excluding: feature)
        if store.useSharedPIN(from: source) {
            // 明確選了跟其他功能一樣:這個功能原本的舊 PIN 停用。
            store.markLegacyPINSuperseded(for: feature)
            store.setLockEnabled(true, for: feature)
            store.markSessionUnlocked(feature)
            onComplete()
        } else if let source {
            // 舊格式密碼轉不了 hash 紀錄:請使用者輸入一次現有密碼,
            // 驗證正確就把同一組存成統一密碼,不跳設定新密碼。
            existingSource = source
            message = ""
            step = .enterExisting
            pinFocused = true
        } else {
            message = "找不到其他功能的密碼，請自己重設一組"
            step = .enterNew
        }
    }

    private func submitExisting() {
        guard let source = existingSource else { return }
        let limiter = store.attemptLimiter(for: source)
        let wait = limiter.remainingWaitSeconds()
        guard wait == 0 else {
            message = "密碼錯誤太多次，請等 \(wait) 秒再試"
            return
        }
        guard store.verifyPIN(existingPIN, for: source) else {
            _ = limiter.recordFailure()
            existingPIN = ""
            message = "密碼不對，再試一次"
            return
        }
        limiter.recordSuccess()
        do {
            try store.setSharedPIN(existingPIN)
            store.pinMode = .shared
            store.markAllLegacyPINsSuperseded(except: nil)
            store.setLockEnabled(true, for: feature)
            store.markSessionUnlocked(feature)
            existingPIN = ""
            message = ""
            onComplete()
        } catch {
            message = "設定失敗，請再試一次"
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
            if setsSharedPIN {
                try store.setSharedPIN(pin)
                store.pinMode = .shared
                store.markAllLegacyPINsSuperseded(except: nil)
            } else if showsSameAsOtherChoice
                && store.pinMode == .shared
                && store.hasOtherPIN(excluding: feature) {
                // 自己重設:先保留其他功能的密碼,切成各自密碼再存自己的。
                store.usePerFeaturePINsPreservingExisting()
                try store.setPerFeaturePIN(pin, for: feature)
            } else {
                try store.setPIN(pin, for: feature)
            }
            // 明確設定/更換了新 PIN:舊 PIN 停用,不再兩組都能解鎖。
            if !setsSharedPIN {
                store.markLegacyPINSuperseded(for: feature)
                store.setLockEnabled(true, for: feature)
                store.markSessionUnlocked(feature)
            }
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
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .padding(.bottom, 24)
            }
        }
        .background(Theme.cream.ignoresSafeArea())
    }
}

/// 換密碼流程:先驗證舊 PIN 或 Face ID,通過才設定新 PIN。
/// 忘記 PIN 又無法生物辨識時沒有救援路徑(刻意的 fail closed):
/// 不提供重置/鎖死流程,維持原 PIN 或 Face ID 解鎖,不要 invent。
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
    /// alert 按「現在設定」時先記著,alert 完全關閉後才跳 sheet,
    /// 不然 alert 和 sheet 串接會互相擋住、設定頁跳不出來。
    @State private var pendingSetup = false

    init(feature: LockableFeature, store: LockSettingsStore = .shared) {
        self.feature = feature
        _store = ObservedObject(wrappedValue: store)
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                if store.shouldPrompt(for: feature) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        showPrompt = true
                    }
                }
            }
            .overlay {
                if showPrompt {
                    ZStack {
                        Color.black.opacity(0.5)
                            .ignoresSafeArea()
                        VStack(spacing: 14) {
                            Text(feature.displayName)
                                .font(.headline)
                                .foregroundStyle(Theme.pink)
                            Text("這個功能可以上鎖，要設定嗎？")
                                .font(.subheadline)
                                .foregroundStyle(Theme.text)
                                .multilineTextAlignment(.center)
                            Button("現在設定") {
                                store.markPromptedThisSession(feature)
                                pendingSetup = true
                                showPrompt = false
                            }
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.buttonText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(Theme.buttonFill))
                            .buttonStyle(.plain)
                            Button("以後再說") {
                                store.markPromptedThisSession(feature)
                                showPrompt = false
                            }
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(Theme.unselectedFill))
                            .buttonStyle(.plain)
                            Button("不要再問") {
                                store.markNeverPrompt(feature)
                                showPrompt = false
                            }
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                            .frame(minHeight: 44)
                            .buttonStyle(.plain)
                        }
                        .padding(22)
                        .frame(maxWidth: 320)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
                        .padding(.horizontal, 28)
                    }
                }
            }
            .onChange(of: showPrompt) { _, isShowing in
                if !isShowing, pendingSetup {
                    pendingSetup = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        showSetup = true
                    }
                }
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
                                .frame(minWidth: 44, minHeight: 44)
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

    /// 單一 sheet 狀態:設定/換密碼/驗證/刪除/關閉共用一個 .sheet,
    /// 避免同一畫面掛六個 .sheet 互相擋住。
    private enum ActiveSheet: Identifiable {
        case newSharedPIN
        case setup(LockableFeature)
        case change(LockableFeature)
        case modeVerify(LockableFeature)
        case deletePIN(LockableFeature)
        case disable(LockableFeature)
        var id: String {
            switch self {
            case .newSharedPIN: return "newSharedPIN"
            case .setup(let f): return "setup-\(f.id)"
            case .change(let f): return "change-\(f.id)"
            case .modeVerify(let f): return "modeVerify-\(f.id)"
            case .deletePIN(let f): return "delete-\(f.id)"
            case .disable(let f): return "disable-\(f.id)"
            }
        }
    }
    @State private var activeSheet: ActiveSheet?
    @State private var pendingSharedSources: [LockableFeature] = []
    @State private var pendingMode: LockPINMode?
    @State private var modeChangeVerified = false
    @State private var showSharedSourcePicker = false
    /// 確認對話框按「設定新密碼」先記著,對話框關閉後才跳 sheet 串接。
    @State private var pendingNewSharedPIN = false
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

                if store.pinMode == .shared,
                   let first = LockableFeature.allCases.first(where: { store.hasPIN(for: $0) }) {
                    Button("換統一密碼") { activeSheet = .change(first) }
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                        .listRowBackground(Theme.cream)
                }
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
        .topGlassBar()
        .confirmationDialog(
            "用哪個功能的密碼當統一密碼?",
            isPresented: $showSharedSourcePicker,
            titleVisibility: .visible
        ) {
            Button("設定新密碼") { pendingNewSharedPIN = true }
            ForEach(pendingSharedSources) { source in
                Button("用\(source.displayName)的密碼") {
                    if store.useSharedPIN(from: source) {
                        // 明確選了統一密碼來源:其他功能的舊 PIN 停用。
                        store.markAllLegacyPINsSuperseded(except: source)
                        message = "已改成統一密碼，全部功能都用\(source.displayName)的密碼"
                    } else {
                        message = "這個功能的密碼還是舊格式，先用原密碼進一次\(source.displayName)完成升級，再選一次"
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("改成統一密碼後，其他功能原本的密碼就不能用了。")
        }
        .onChange(of: showSharedSourcePicker) { _, isShowing in
            if !isShowing, pendingNewSharedPIN {
                pendingNewSharedPIN = false
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    activeSheet = .newSharedPIN
                }
            }
        }
        .sheet(item: $activeSheet, onDismiss: {
            // 切換密碼方式驗證通過後,sheet 完全關閉才套用模式變更
            // (可能再跳統一密碼來源對話框,串接不重疊)。
            if modeChangeVerified, let pendingMode {
                modeChangeVerified = false
                self.pendingMode = nil
                applyModeChange(pendingMode)
            }
        }) { sheet in
            NavigationStack {
                sheetContent(sheet)
                    .tint(Theme.pink)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") {
                                if case .modeVerify = sheet {
                                    pendingMode = nil
                                }
                                activeSheet = nil
                            }
                            .foregroundStyle(Theme.pink)
                            .frame(minWidth: 44, minHeight: 44)
                        }
                    }
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: ActiveSheet) -> some View {
        switch sheet {
        case .newSharedPIN:
            LockPINSetupView(
                feature: pendingSharedSources.first ?? .diary,
                store: store,
                showsSameAsOtherChoice: false,
                setsSharedPIN: true
            ) {
                activeSheet = nil
                message = "已改成統一密碼，全部功能都用新密碼"
            }
        case .setup(let feature):
            LockPINSetupView(feature: feature, store: store) {
                activeSheet = nil
            }
        case .change(let feature):
            LockChangePINView(
                feature: feature,
                store: store,
                onComplete: { activeSheet = nil },
                onCancel: { activeSheet = nil }
            )
        case .modeVerify(let feature):
            LockVerifyView(
                feature: feature,
                store: store,
                title: "切換密碼方式前，先驗證密碼",
                onVerified: {
                    modeChangeVerified = true
                    activeSheet = nil
                },
                onCancel: {
                    pendingMode = nil
                    activeSheet = nil
                }
            )
        case .deletePIN(let feature):
            LockVerifyView(
                feature: feature,
                store: store,
                title: "刪除\(feature.displayName)密碼前，先驗證密碼",
                onVerified: {
                    store.removePerFeaturePIN(feature)
                    store.setLockEnabled(false, for: feature)
                    activeSheet = nil
                    message = "已刪除\(feature.displayName)的密碼"
                },
                onCancel: { activeSheet = nil }
            )
        case .disable(let feature):
            LockVerifyView(
                feature: feature,
                store: store,
                title: "關閉\(feature.displayName)上鎖前，先驗證密碼",
                onVerified: {
                    store.setLockEnabled(false, for: feature)
                    activeSheet = nil
                },
                onCancel: { activeSheet = nil }
            )
        }
    }

    @ViewBuilder
    private func featureRow(_ feature: LockableFeature) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: lockBinding(for: feature)) {
                Label(feature.displayName, systemImage: feature.systemImage)
                    .foregroundStyle(Theme.pink)
                    .lineLimit(2)
            }
            .tint(Theme.pink)

            HStack {
                Text(statusText(for: feature))
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if !(store.pinMode == .shared && store.hasPIN(for: feature)) {
                Button(store.hasPIN(for: feature) ? "換密碼" : "設定密碼") {
                    if store.hasPIN(for: feature) {
                        activeSheet = .change(feature)
                    } else {
                        activeSheet = .setup(feature)
                    }
                }
                .font(.footnote.bold())
                .foregroundStyle(Theme.pink)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())

                if store.pinMode == .perFeature && store.hasPIN(for: feature) {
                    Button("刪除密碼") { activeSheet = .deletePIN(feature) }
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.nosePink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                }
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
                    activeSheet = .modeVerify(verifyFeature)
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
                        activeSheet = .setup(feature)
                    }
                } else {
                    // 關閉上鎖前先驗證本人。
                    activeSheet = .disable(feature)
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
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
                .font(.headline.bold())
                .foregroundStyle(Theme.buttonText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.vertical, 16)
                .background(Theme.buttonFill)
                .clipShape(Capsule())
        }
    }
}

private struct LockSecondaryButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            // 次要按鈕:深色咖色 #7A563E 底白字 (Theme.buttonFill/buttonText),
            // 淺色維持米白底咖字框線。
            Label(title, systemImage: systemImage)
                .font(.subheadline.bold())
                .foregroundStyle(colorScheme == .dark ? Theme.buttonText : Theme.pink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.vertical, 14)
                .background(colorScheme == .dark ? Theme.buttonFill : Theme.cream)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(colorScheme == .dark ? Theme.buttonFill : Theme.pink,
                                lineWidth: 1.5)
                }
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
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
