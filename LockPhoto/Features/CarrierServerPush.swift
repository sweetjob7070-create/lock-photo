import ActivityKit
import CryptoKit
import Darwin
import Foundation
import Network
import Security
import UIKit

// MARK: - 伺服器定時推送載具條碼 (使用者定案 2026-12-30)
//
// 流程:App 取得 Live Activity push-to-start token,連同裝置編號
// 註冊到 Supabase Edge Function `carrier-push`;伺服器每 3 小時
// (卡片最多留 4 小時)透過 APNs 推送啟動載具卡,失敗排程重試
// 直到 APNs 接受。手機重開後:伺服器排程照常推送,App 第一次
// 回前景時偵測到開機時間變了,立刻重新放卡並重新註冊 token。
// 連網恢復時:網路監聽觸發重新註冊/回報,伺服器端未成功的
// 推送也會在下一個排程點重推。
//
// 平台限制(已查 Apple 文件):push-to-start 推送必須帶 alert,
// 會亮螢幕並在動態島展開,不是靜默推送;需要網路。
// 伺服器真正能推送還需要 APNs 金鑰 (.p8 + Key ID + Team ID)
// 放進 Supabase Edge Function secrets,金鑰不進 App/repo。
//
// 失敗回饋:註冊/關閉的結果都回傳 CarrierPushResult 並存下最後
// 一次狀態,設定頁直接顯示,不再默默失敗讓使用者以為有開成功。
// 裝置密鑰存 Keychain(舊版存在 UserDefaults 的會自動遷移,
// 密鑰本身不換,伺服器上的註冊不會失效)。

/// 伺服器推送註冊/關閉的結果,訊息是給使用者看的白話文。
enum CarrierPushResult: Equatable {
    case success(String)
    case alreadyRegistered
    case disabled
    case failed(String)

    var isSuccess: Bool {
        switch self {
        case .success, .alreadyRegistered: return true
        case .disabled, .failed: return false
        }
    }

    var message: String {
        switch self {
        case .success(let text), .failed(let text): return text
        case .alreadyRegistered: return "已註冊，伺服器會定時推送。"
        case .disabled: return "伺服器定時推送目前是關閉的。"
        }
    }
}

enum CarrierServerPush {
    private static let deviceIDKey = "noah.carrier.push.deviceID"
    // 舊版密鑰位置,只用來遷移到 Keychain,遷移後刪除。
    private static let legacyDeviceSecretKey = "noah.carrier.push.deviceSecret"
    private static let lastBootKey = "noah.carrier.push.lastBootTime"
    private static let lastTokenKey = "noah.carrier.push.lastToken"
    private static let lastRegisterKey = "noah.carrier.push.lastRegisterAt"
    private static let lastRegisteredTokenKey = "noah.carrier.push.lastRegisteredToken"
    private static let lastStatusKey = "noah.carrier.push.lastStatus"
    private static let lastStatusIsErrorKey = "noah.carrier.push.lastStatusIsError"
    private static let lastStatusAtKey = "noah.carrier.push.lastStatusAt"

    private static var started = false
    private static let monitor = NWPathMonitor()
    private static var wasOffline = false

    static var isEnabled: Bool {
        CarrierRefreshSettingsStorage.load().serverPushEnabled
    }

    /// 最後一次註冊/關閉的狀態文字,給設定頁顯示(沒有紀錄回空字串)。
    static var lastStatusMessage: String {
        UserDefaults.standard.string(forKey: lastStatusKey) ?? ""
    }
    static var lastStatusIsError: Bool {
        UserDefaults.standard.bool(forKey: lastStatusIsErrorKey)
    }
    static var lastStatusDate: Date? {
        let interval = UserDefaults.standard.double(forKey: lastStatusAtKey)
        return interval > 0 ? Date(timeIntervalSince1970: interval) : nil
    }

    private static func recordStatus(_ result: CarrierPushResult) {
        UserDefaults.standard.set(result.message, forKey: lastStatusKey)
        UserDefaults.standard.set(!result.isSuccess,
                                  forKey: lastStatusIsErrorKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970,
                                  forKey: lastStatusAtKey)
    }

    /// App 啟動時呼叫:監聽 push-to-start token 變化並註冊,
    /// 同時監聽網路恢復。開關關閉時只記錄 token,不註冊。
    static func start() {
        guard !started else { return }
        started = true
        if #available(iOS 17.2, *) { observePushToStartToken() }
        Task { @MainActor in LockCardService.observePushedCards() }
        startNetworkMonitor()
    }

    @available(iOS 17.2, *)
    private static func observePushToStartToken() {
        Task {
            for await tokenData in Activity<LockImageAttributes>
                .pushToStartTokenUpdates {
                let token = tokenData.map { String(format: "%02x", $0) }
                    .joined()
                UserDefaults.standard.set(token, forKey: lastTokenKey)
                await registerIfEnabled()
            }
        }
    }

    private static func startNetworkMonitor() {
        monitor.pathUpdateHandler = { path in
            if path.status == .satisfied {
                if wasOffline {
                    wasOffline = false
                    // 連網恢復:重新註冊,讓伺服器知道裝置回來了,
                    // 未成功的推送由伺服器排程重推到成功。
                    Task { await registerIfEnabled(force: true) }
                }
            } else {
                wasOffline = true
            }
        }
        monitor.start(queue: DispatchQueue(label: "noah.carrier.push.net"))
    }

    /// 回前景時呼叫:偵測手機重開(開機時間改變)就立刻重新
    /// 放卡並重新註冊;一般回前景只在 token 沒註冊過時補註冊。
    @MainActor
    static func handleForeground() async {
        let boot = bootTime()
        let lastBoot = UserDefaults.standard.double(forKey: lastBootKey)
        if boot > 0, lastBoot > 0, abs(boot - lastBoot) > 60 {
            // 手機重開過:載具卡一定消失了,立刻重新推送放卡。
            if SharedStore.loadImage() != nil {
                do {
                    try await CarrierNotificationScheduler.refreshCardNow()
                } catch {
                    recordStatus(.failed(
                        "手機重開後重新放卡失敗：\(error.localizedDescription)。到載具條碼頁按「上島顯示4小時」可以手動放回。"))
                }
            }
            await registerIfEnabled(force: true)
        } else {
            await registerIfEnabled()
        }
        if boot > 0 {
            UserDefaults.standard.set(boot, forKey: lastBootKey)
        }
        // 推送可能在背景放了新卡:去重只留一張,計時更新重新 4 小時。
        await LockCardService.dedupePushedCards()
        if LockCardService.hasVisibleCard {
            CarrierNotificationScheduler.recordCardStarted()
        }
        // 回報伺服器:卡片目前在鎖定畫面上,這次推送算成功。
        // ack 失敗不跳狀態,下次回前景/排程會再回報,不嚇使用者。
        if LockCardService.hasVisibleCard {
            _ = await post(action: "ack", extra: [:],
                           successMessage: "", failureHint: "")
        }
    }

    private static func bootTime() -> Double {
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctl(&mib, 2, &tv, &size, nil, 0) == 0 else { return 0 }
        return Double(tv.tv_sec)
    }

    private static func deviceID() -> String {
        if let existing = UserDefaults.standard.string(forKey: deviceIDKey) {
            return existing
        }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: deviceIDKey)
        return id
    }

    // MARK: 裝置密鑰(Keychain)

    private static let keychainService = "tw.naicha.noahark.carrier-push"
    private static let keychainAccount = "deviceSecret"

    private static func keychainLoadSecret() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    private static func keychainSaveSecret(_ secret: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = Data(secret.utf8)
        attrs[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    private static func deviceSecret() -> String {
        if let existing = keychainLoadSecret(), !existing.isEmpty {
            // Keychain 已有,順手清掉舊版留在 UserDefaults 的副本。
            UserDefaults.standard.removeObject(forKey: legacyDeviceSecretKey)
            return existing
        }
        // 舊版密鑰遷移:同一把密鑰搬進 Keychain,伺服器註冊不失效。
        if let legacy = UserDefaults.standard
            .string(forKey: legacyDeviceSecretKey), !legacy.isEmpty {
            if keychainSaveSecret(legacy) {
                UserDefaults.standard.removeObject(
                    forKey: legacyDeviceSecretKey)
            }
            return legacy
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        let secret: String
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
            == errSecSuccess {
            secret = bytes.map { String(format: "%02x", $0) }.joined()
        } else {
            secret = UUID().uuidString + UUID().uuidString
        }
        if !keychainSaveSecret(secret) {
            // Keychain 寫不進去才退回舊位置,避免每次註冊都換密鑰被伺服器擋。
            UserDefaults.standard.set(secret, forKey: legacyDeviceSecretKey)
        }
        return secret
    }

    // MARK: 註冊 / 關閉

    @discardableResult
    static func registerIfEnabled(force: Bool = false) async -> CarrierPushResult {
        guard isEnabled else { return .disabled }
        guard CloudConfig.isConfigured else {
            let result = CarrierPushResult.failed(
                "伺服器還沒設定好，定時推送還不能用。開關先保持開啟，設定完成後回前景會自動註冊。")
            recordStatus(result)
            return result
        }
        guard let token = UserDefaults.standard
            .string(forKey: lastTokenKey), !token.isEmpty else {
            let result = CarrierPushResult.failed(
                "還沒拿到推送 token（需要 iOS 17.2 以上），伺服器還不能推。開關先保持開啟，拿到 token 後會自動註冊；等一下還不行就重開 App 再試。")
            recordStatus(result)
            return result
        }
        let last = UserDefaults.standard.double(forKey: lastRegisterKey)
        let lastToken = UserDefaults.standard
            .string(forKey: lastRegisteredTokenKey)
        // 一小時內同一個 token 註冊過就不用重送;token 換了一定要重註冊,
        // 不然伺服器拿舊 token 推不到。
        if !force, lastToken == token,
           Date().timeIntervalSince1970 - last < 3600 {
            return .alreadyRegistered
        }
        let result = await post(
            action: "register",
            extra: ["pushToStartToken": token, "enabled": true],
            successMessage: "已註冊，伺服器每 3 小時會推送載具卡。",
            failureHint: "開關先保持開啟，連上網路或回前景會自動重試；也可以關掉再打開立刻重試。")
        if result.isSuccess {
            UserDefaults.standard.set(
                Date().timeIntervalSince1970, forKey: lastRegisterKey)
            UserDefaults.standard.set(token, forKey: lastRegisteredTokenKey)
        }
        recordStatus(result)
        return result
    }

    @discardableResult
    static func unregister() async -> CarrierPushResult {
        guard CloudConfig.isConfigured else {
            let result = CarrierPushResult.success(
                "已關閉（伺服器尚未設定，沒有註冊紀錄）。")
            recordStatus(result)
            return result
        }
        let result = await post(
            action: "register",
            extra: ["enabled": false],
            successMessage: "已關閉，伺服器不會再定時推送。",
            failureHint: "伺服器可能還會繼續推。連上網路後，把開關打開再關掉一次。")
        if result.isSuccess {
            UserDefaults.standard.removeObject(forKey: lastRegisterKey)
            UserDefaults.standard.removeObject(forKey: lastRegisteredTokenKey)
        }
        recordStatus(result)
        return result
    }

    private static func post(action: String, extra: [String: Any],
                             successMessage: String,
                             failureHint: String) async -> CarrierPushResult {
        guard CloudConfig.isConfigured,
              let url = URL(string: CloudConfig.supabaseURLString
                            + "/functions/v1/carrier-push")
        else {
            return .failed("伺服器還沒設定好。\(failureHint)")
        }
        var body: [String: Any] = [
            "action": action,
            "deviceID": deviceID(),
            "deviceSecret": deviceSecret(),
        ]
        for (key, value) in extra { body[key] = value }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json",
                         forHTTPHeaderField: "Content-Type")
        request.setValue(CloudConfig.supabasePublishableKey,
                         forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(CloudConfig.supabasePublishableKey)",
                         forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONSerialization.data(
            withJSONObject: body)
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared
                .data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 {
                return .success(successMessage)
            }
            var detail = ""
            if let obj = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
               let msg = (obj["message"] as? String)
                   ?? (obj["error"] as? String)
                   ?? (obj["error_description"] as? String),
               !msg.isEmpty {
                detail = "：\(String(msg.prefix(120)))"
            }
            return .failed("伺服器回應 \(status)\(detail)。\(failureHint)")
        } catch {
            return .failed(
                "連不上伺服器（\(error.localizedDescription)）。\(failureHint)")
        }
    }
}
