import ActivityKit
import CryptoKit
import Darwin
import Foundation
import Network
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

enum CarrierServerPush {
    private static let deviceIDKey = "noah.carrier.push.deviceID"
    private static let deviceSecretKey = "noah.carrier.push.deviceSecret"
    private static let lastBootKey = "noah.carrier.push.lastBootTime"
    private static let lastTokenKey = "noah.carrier.push.lastToken"
    private static let lastRegisterKey = "noah.carrier.push.lastRegisterAt"

    private static var started = false
    private static let monitor = NWPathMonitor()
    private static var wasOffline = false

    static var isEnabled: Bool {
        CarrierRefreshSettingsStorage.load().serverPushEnabled
    }

    /// App 啟動時呼叫:監聽 push-to-start token 變化並註冊,
    /// 同時監聽網路恢復。開關關閉時只記錄 token,不註冊。
    static func start() {
        guard !started else { return }
        started = true
        if #available(iOS 17.2, *) { observePushToStartToken() }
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
                try? await CarrierNotificationScheduler.refreshCardNow()
            }
            await registerIfEnabled(force: true)
        } else {
            await registerIfEnabled()
        }
        if boot > 0 {
            UserDefaults.standard.set(boot, forKey: lastBootKey)
        }
        // 回報伺服器:卡片目前在鎖定畫面上,這次推送算成功。
        if LockCardService.hasVisibleCard {
            await post(action: "ack", extra: [:])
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

    private static func deviceSecret() -> String {
        if let existing = UserDefaults.standard
            .string(forKey: deviceSecretKey) {
            return existing
        }
        let secret = UUID().uuidString + UUID().uuidString
        UserDefaults.standard.set(secret, forKey: deviceSecretKey)
        return secret
    }

    static func registerIfEnabled(force: Bool = false) async {
        guard isEnabled else { return }
        guard let token = UserDefaults.standard
            .string(forKey: lastTokenKey), !token.isEmpty else { return }
        let last = UserDefaults.standard.double(forKey: lastRegisterKey)
        if !force, Date().timeIntervalSince1970 - last < 3600 { return }
        let ok = await post(action: "register", extra: [
            "pushToStartToken": token,
            "enabled": true,
        ])
        if ok {
            UserDefaults.standard.set(
                Date().timeIntervalSince1970, forKey: lastRegisterKey)
        }
    }

    static func unregister() async {
        _ = await post(action: "register", extra: ["enabled": false])
    }

    @discardableResult
    private static func post(action: String,
                             extra: [String: Any]) async -> Bool {
        guard CloudConfig.isConfigured,
              let url = URL(string: CloudConfig.supabaseURLString
                            + "/functions/v1/carrier-push")
        else { return false }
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
            let (_, response) = try await URLSession.shared
                .data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }
}
