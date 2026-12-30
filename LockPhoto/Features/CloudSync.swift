import SwiftUI
import AuthenticationServices
import CryptoKit
import Security

// MARK: - 多裝置同步 v1（Supabase）
//
// 登入：信箱驗證碼 / Apple / Google / LINE，四種可綁同一帳號（identity linking）。
// 同步：各功能本機 JSON 以 feature 為單位上傳 sync_records，RLS 保護。
// 今日片段與保險箱是裝置金鑰加密、跨裝置金鑰方案未定，v1 不同步，絕不明文上傳。
// 照片影片 v1 不同步，之後用 Supabase Storage。
// 訪客模式是預設：沒登入就是本機資料照常用，同步失敗不擋本機使用。

struct SyncSession: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userID: String
    var email: String?
}

enum SyncKeychain {
    private static let service = "tw.naicha.noahark.supabase"
    private static let account = "session"

    static func save(_ session: SyncSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func load() -> SyncSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(SyncSession.self, from: data)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

struct SyncAPIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class CloudSyncStore: ObservableObject {
    static let shared = CloudSyncStore()

    @Published private(set) var session: SyncSession?
    @Published private(set) var identities: [String] = []
    @Published private(set) var isSyncing = false
    /// 登入/綁定/登出處理中:擋連點,畫面按鈕同時停用。
    @Published private(set) var isAuthBusy = false
    /// 驗證碼寄到哪個信箱;改了信箱就不能拿舊碼登入新信箱。
    private var codeSentToEmail: String?
    @Published private(set) var lastSyncAt: Date?
    @Published var statusMessage = ""
    @Published var errorMessage = ""

    private var syncTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var started = false

    // feature 名 -> 本機 UserDefaults key。日記/保險箱不在清單（見檔頭）。
    static let syncFeatures: [(feature: String, key: String)] = [
        ("habits", "noah.habits.v1"),
        ("expenses", "noah.expenses.v1"),
        ("budget", "noah.budget.v1"),
        ("shopping", "noah.shopping.v1"),
        ("inventory", "noah.inventory.v1"),
        ("period", "noah.period.v1"),
        ("periodPill", "noah.period.pill.v1"),
        ("periodSex", "noah.period.sex.v1"),
        ("notes", "noah.notes.v1"),
        ("milestones", "noah.milestones.v1"),
        ("subscriptions", "noah.subscriptions.v1"),
        ("homeConfig", "noah.home.config.v1"),
        ("incomeEntries", "noah.income.entries.v1"),
        ("incomeIdentities", "noah.income.identities.v1"),
        ("carrierRefresh", "noah.carrier.refresh.v1"),
    ]

    private let metaKey = "noah.sync.meta.v1"
    private let lastSyncKey = "noah.sync.lastSyncAt"

    private init() {
        session = SyncKeychain.load()
        if let t = UserDefaults.standard.object(forKey: lastSyncKey) as? Date {
            lastSyncAt = t
        }
    }

    var isLoggedIn: Bool { session != nil }

    /// 取得登入處理權;已在處理中回 false 並留下看得見的提示。
    func acquireAuth() -> Bool {
        guard !isAuthBusy else {
            errorMessage = "正在處理中，請等一下，不要連點。"
            return false
        }
        isAuthBusy = true
        return true
    }
    func releaseAuth() { isAuthBusy = false }

    /// 信箱先在本機驗格式,打錯直接提示,不浪費寄信額度。
    private func validatedEmail(_ raw: String) -> String? {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let parts = email.split(separator: "@")
        guard parts.count == 2, !parts[0].isEmpty,
              parts[1].contains("."), !email.contains(" ") else {
            errorMessage = "信箱格式不對，請檢查有沒有打錯（例如 name@example.com）。"
            return nil
        }
        return email
    }

    // App 啟動/回前景呼叫：自動同步 + 監聽本機變更。
    func start() {
        guard !started else {
            Task { await syncNow(manual: false) }
            return
        }
        started = true
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.scheduleSync() }
        }
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                await self?.syncNow(manual: false)
            }
        }
        Task { await syncNow(manual: false) }
    }

    private func scheduleSync() {
        guard isLoggedIn else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.syncNow(manual: false)
        }
    }

    // MARK: HTTP

    private func request(
        _ method: String, path: String, query: [URLQueryItem] = [],
        body: [String: Any]? = nil, authorized: Bool = false,
        extraHeaders: [String: String] = [:]
    ) async throws -> Data {
        var components = URLComponents(string: CloudConfig.supabaseURLString + path)
        if !query.isEmpty { components?.queryItems = query }
        guard let url = components?.url else { throw SyncAPIError(message: "網址錯誤") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue(CloudConfig.supabasePublishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if authorized, let token = session?.accessToken {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch let error as URLError {
            throw SyncAPIError(
                message: "連線失敗（\(error.localizedDescription)），請檢查網路後再試。")
        }
        guard let http = response as? HTTPURLResponse else {
            throw SyncAPIError(message: "連線失敗，請檢查網路")
        }
        if http.statusCode == 401, authorized {
            // token 過期先刷新再重試一次
            if try await refreshSession() {
                return try await request(method, path: path, query: query, body: body,
                                         authorized: authorized, extraHeaders: extraHeaders)
            }
            throw SyncAPIError(message: "登入已過期，請重新登入")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw SyncAPIError(message: Self.friendlyError(data: data, status: http.statusCode))
        }
        return data
    }

    private static func friendlyError(data: Data, status: Int) -> String {
        let raw = String(data: data, encoding: .utf8) ?? ""
        if raw.contains("already linked") || raw.contains("already exists") {
            return "這個帳號已經綁定其他諾雅方舟帳號，不能合併。請改用原本綁定的方式登入。"
        }
        if raw.contains("manual linking") || raw.contains("Manual linking") {
            return "後台尚未開啟帳號綁定，請先到 Supabase 後台開啟 Manual Linking。"
        }
        if raw.contains("provider is not enabled") || raw.contains("Unsupported provider") {
            return "這個登入方式後台還沒設定好。"
        }
        if raw.contains("Token has expired") || raw.contains("invalid") && raw.contains("otp") {
            return "驗證碼不對或已過期，請重新取得。"
        }
        if raw.contains("over_email_send_rate_limit")
            || raw.contains("email rate limit") {
            return "寄信太頻繁，請等一小時再試（免費寄信額度很低）。"
        }
        if raw.contains("email_address_invalid")
            || raw.contains("invalid email") {
            return "信箱格式不對，請檢查有沒有打錯。"
        }
        if raw.contains("otp_expired") {
            return "驗證碼已過期，請重新寄一組。"
        }
        if raw.contains("user_already_exists")
            || raw.contains("already registered") {
            return "這個信箱已經註冊過了，請直接用驗證碼登入。"
        }
        if raw.contains("rate limit") || status == 429 {
            return "寄信太頻繁，請等一小時再試（免費寄信額度很低）。"
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = (obj["msg"] as? String) ?? (obj["message"] as? String) ?? (obj["error_description"] as? String) {
            return msg
        }
        return "同步失敗（\(status)），請稍後再試"
    }

    private func parseSession(_ data: Data) throws -> SyncSession {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = obj["access_token"] as? String,
              let refresh = obj["refresh_token"] as? String,
              let user = obj["user"] as? [String: Any],
              let uid = user["id"] as? String else {
            throw SyncAPIError(message: "登入回應格式不對")
        }
        let expiresIn = (obj["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        return SyncSession(
            accessToken: access, refreshToken: refresh,
            expiresAt: Date().addingTimeInterval(expiresIn),
            userID: uid, email: user["email"] as? String
        )
    }

    private func adoptSession(_ newSession: SyncSession) async {
        session = newSession
        SyncKeychain.save(newSession)
        await refreshIdentities()
        await syncNow(manual: true)
    }

    @discardableResult
    private func refreshSession() async throws -> Bool {
        guard let current = session else { return false }
        do {
            let data = try await request(
                "POST", path: "/auth/v1/token",
                query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
                body: ["refresh_token": current.refreshToken]
            )
            let renewed = try parseSession(data)
            session = renewed
            SyncKeychain.save(renewed)
            return true
        } catch {
            return false
        }
    }

    // MARK: 信箱驗證碼

    func sendEmailCode(email: String) async {
        guard acquireAuth() else { return }
        defer { releaseAuth() }
        errorMessage = ""; statusMessage = ""
        guard let email = validatedEmail(email) else { return }
        do {
            _ = try await request("POST", path: "/auth/v1/otp",
                                  body: ["email": email, "create_user": true])
            codeSentToEmail = email
            statusMessage = "驗證碼已寄到 \(email)，輸入後登入。"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func verifyEmailCode(email: String, code: String) async {
        guard acquireAuth() else { return }
        defer { releaseAuth() }
        errorMessage = ""; statusMessage = ""
        guard let email = validatedEmail(email) else { return }
        // 信箱改過就不能用舊碼:先講清楚,不要讓伺服器回看不懂的錯誤。
        if let sentTo = codeSentToEmail, sentTo != email {
            errorMessage = "信箱改過了，驗證碼是寄到 \(sentTo) 的。請按「重新寄驗證碼」寄到新信箱再登入。"
            codeSentToEmail = nil
            return
        }
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (6...8).contains(code.count), code.allSatisfy(\.isNumber) else {
            errorMessage = "驗證碼不對，請輸入信箱裡收到的數字驗證碼。"
            return
        }
        do {
            let data = try await request("POST", path: "/auth/v1/verify",
                                         body: ["type": "email", "email": email, "token": code])
            codeSentToEmail = nil
            await adoptSession(try parseSession(data))
            statusMessage = "登入成功，資料已同步。"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // 已登入時綁信箱：更新帳號信箱，Supabase 寄確認信。
    func linkEmail(email: String) async {
        guard acquireAuth() else { return }
        defer { releaseAuth() }
        errorMessage = ""; statusMessage = ""
        guard let email = validatedEmail(email) else { return }
        do {
            _ = try await request("PUT", path: "/auth/v1/user",
                                  body: ["email": email], authorized: true)
            statusMessage = "確認信已寄到 \(email)，點信裡的連結完成綁定。"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Apple 登入（native id_token）

    func signInWithApple(idToken: String, nonce: String, linking: Bool,
                         alreadyBusy: Bool = false) async {
        if !alreadyBusy {
            guard acquireAuth() else { return }
        }
        defer { releaseAuth() }
        errorMessage = ""; statusMessage = ""
        do {
            let path = linking ? "/auth/v1/user/identities" : "/auth/v1/token"
            let data = try await request(
                "POST", path: path,
                query: [URLQueryItem(name: "grant_type", value: "id_token")],
                body: ["provider": "apple", "id_token": idToken, "nonce": nonce],
                authorized: linking
            )
            if linking {
                await refreshIdentities()
                statusMessage = "Apple 帳號已綁定。"
            } else {
                await adoptSession(try parseSession(data))
                statusMessage = "登入成功，資料已同步。"
            }
        } catch {
            errorMessage = "Apple \(linking ? "綁定" : "登入")失敗：\(error.localizedDescription)"
        }
    }

    // MARK: Google / LINE（Supabase OAuth 網頁流程 + PKCE）

    func signInWithOAuth(provider: String, linking: Bool) async {
        guard acquireAuth() else { return }
        defer { releaseAuth() }
        errorMessage = ""; statusMessage = ""
        let providerName = provider == AuthConfig.lineProviderSlug
            ? "LINE" : (provider == "google" ? "Google" : provider)
        statusMessage = "正在開啟 \(providerName) \(linking ? "綁定" : "登入")頁面…"
        let verifier = Self.randomURLSafeString(length: 64)
        let challenge = Self.pkceChallenge(verifier: verifier)
        do {
            let authorizeURL: URL
            if linking {
                let data = try await request(
                    "GET", path: "/auth/v1/user/identities/authorize",
                    query: [
                        URLQueryItem(name: "provider", value: provider),
                        URLQueryItem(name: "redirect_to", value: CloudConfig.authRedirectURLString),
                        URLQueryItem(name: "code_challenge", value: challenge),
                        URLQueryItem(name: "code_challenge_method", value: "s256"),
                    ],
                    authorized: true
                )
                guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let urlString = obj["url"] as? String,
                      let url = URL(string: urlString) else {
                    throw SyncAPIError(message: "取得綁定網址失敗")
                }
                authorizeURL = url
            } else {
                var components = URLComponents(string: CloudConfig.supabaseURLString + "/auth/v1/authorize")
                components?.queryItems = [
                    URLQueryItem(name: "provider", value: provider),
                    URLQueryItem(name: "redirect_to", value: CloudConfig.authRedirectURLString),
                    URLQueryItem(name: "code_challenge", value: challenge),
                    URLQueryItem(name: "code_challenge_method", value: "s256"),
                ]
                guard let url = components?.url else { throw SyncAPIError(message: "網址錯誤") }
                authorizeURL = url
            }
            let callback = try await WebAuthSession.shared.start(url: authorizeURL, scheme: "noahark")
            let queryItems = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
                .queryItems ?? []
            // OAuth 失敗會帶 error 回來,把原因講出來,不要只說未完成。
            if let oauthError = queryItems.first(where: {
                $0.name == "error_description" || $0.name == "error"
            })?.value, !oauthError.isEmpty {
                throw SyncAPIError(message: oauthError)
            }
            guard let code = queryItems.first(where: { $0.name == "code" })?.value else {
                throw SyncAPIError(message: "沒有拿到登入授權，請再試一次。")
            }
            let data = try await request(
                "POST", path: "/auth/v1/token",
                query: [URLQueryItem(name: "grant_type", value: "pkce")],
                body: ["auth_code": code, "code_verifier": verifier]
            )
            await adoptSession(try parseSession(data))
            statusMessage = linking
                ? "\(providerName) 綁定完成。"
                : "\(providerName) 登入成功，資料已同步。"
        } catch {
            statusMessage = ""
            errorMessage = "\(providerName) \(linking ? "綁定" : "登入")失敗：\(error.localizedDescription)"
        }
    }

    private static func randomURLSafeString(length: Int) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return String((0..<length).map { _ in chars.randomElement()! })
    }

    private static func pkceChallenge(verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: 帳號資訊

    func refreshIdentities() async {
        guard isLoggedIn else { identities = []; return }
        do {
            let data = try await request("GET", path: "/auth/v1/user", authorized: true)
            if let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let email = obj["email"] as? String, var s = session {
                    s.email = email
                    session = s
                    SyncKeychain.save(s)
                }
                let list = obj["identities"] as? [[String: Any]] ?? []
                identities = list.compactMap { $0["provider"] as? String }
            }
        } catch {
            // 讀不到身分清單不擋同步
        }
    }

    func signOut() async {
        guard acquireAuth() else { return }
        defer { releaseAuth() }
        var serverLogoutFailed = false
        do {
            _ = try await request("POST", path: "/auth/v1/logout", authorized: true)
        } catch {
            serverLogoutFailed = true
        }
        session = nil
        identities = []
        codeSentToEmail = nil
        SyncKeychain.clear()
        statusMessage = serverLogoutFailed
            ? "已在本機登出（伺服器登出沒成功，可能是沒網路），回到訪客模式，本機資料還在。"
            : "已登出，回到訪客模式，本機資料還在。"
        errorMessage = ""
    }

    // MARK: 同步核心

    private struct FeatureMeta: Codable {
        var hash: String
        var version: Int64
        var syncedAt: Date
    }

    private func loadMeta() -> [String: FeatureMeta] {
        guard let data = UserDefaults.standard.data(forKey: metaKey),
              let meta = try? JSONDecoder().decode([String: FeatureMeta].self, from: data)
        else { return [:] }
        return meta
    }

    private func saveMeta(_ meta: [String: FeatureMeta]) {
        if let data = try? JSONEncoder().encode(meta) {
            UserDefaults.standard.set(data, forKey: metaKey)
        }
    }

    private static func hash(of data: Data?) -> String {
        guard let data else { return "missing" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func syncNow(manual: Bool) async {
        guard let current = session else {
            if manual { errorMessage = "還沒登入，訪客模式不用同步，本機資料照常用。" }
            return
        }
        guard !isSyncing else {
            if manual { statusMessage = "正在同步中，等一下就好。" }
            return
        }
        if current.expiresAt < Date().addingTimeInterval(60) {
            _ = try? await refreshSession()
        }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await performSync(userID: current.userID)
            lastSyncAt = Date()
            UserDefaults.standard.set(lastSyncAt, forKey: lastSyncKey)
            if manual { statusMessage = "同步完成。" }
            errorMessage = ""
        } catch {
            if manual { errorMessage = error.localizedDescription }
        }
    }

    private func performSync(userID: String) async throws {
        // 拉雲端全部紀錄
        let data = try await request(
            "GET", path: "/rest/v1/sync_records",
            query: [
                URLQueryItem(name: "user_id", value: "eq.\(userID)"),
                URLQueryItem(name: "select", value: "feature,record_id,content,version,deleted,updated_at"),
            ],
            authorized: true
        )
        let rows = (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
        var remote: [String: [String: Any]] = [:]
        for row in rows {
            if let feature = row["feature"] as? String { remote[feature] = row }
        }

        var meta = loadMeta()
        var conflicts: [String] = []
        let defaults = UserDefaults.standard
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        for (feature, key) in Self.syncFeatures {
            let localData = defaults.data(forKey: key)
            let localHash = Self.hash(of: localData)
            let featureMeta = meta[feature]
            let localChanged = featureMeta == nil ? localData != nil : localHash != featureMeta!.hash
            let row = remote[feature]
            let remoteVersion = (row?["version"] as? NSNumber)?.int64Value ?? 0
            let remoteDeleted = (row?["deleted"] as? Bool) ?? false
            let remoteContent = row?["content"] as? [String: Any]
            let remoteBase64 = remoteContent?["data"] as? String
            let remoteData = remoteBase64.flatMap { Data(base64Encoded: $0) }
            let remoteHash = remoteDeleted ? "missing" : Self.hash(of: remoteData)
            let remoteNewer = featureMeta == nil
                ? row != nil
                : remoteVersion > (featureMeta?.version ?? 0)

            if row != nil, remoteNewer, remoteHash != localHash {
                // 雲端較新：本機也改過就先備份本機，不靜默遺失
                if localChanged, let localData {
                    let backupKey = "noah.sync.conflict.\(feature).\(Int(Date().timeIntervalSince1970))"
                    defaults.set(localData, forKey: backupKey)
                    conflicts.append(feature)
                }
                if remoteDeleted {
                    defaults.removeObject(forKey: key)
                } else if let remoteData {
                    defaults.set(remoteData, forKey: key)
                }
                meta[feature] = FeatureMeta(hash: remoteHash, version: remoteVersion, syncedAt: Date())
                continue
            }

            if localChanged || (row == nil && localData != nil) {
                // 本機較新或雲端沒有：上傳
                let newVersion = max(remoteVersion, featureMeta?.version ?? 0) + 1
                let payload: [String: Any] = [
                    "user_id": userID,
                    "feature": feature,
                    "record_id": "main",
                    "content": ["data": localData?.base64EncodedString() ?? ""],
                    "version": newVersion,
                    "deleted": localData == nil,
                    "updated_at": iso.string(from: Date()),
                ]
                _ = try await request(
                    "POST", path: "/rest/v1/sync_records",
                    query: [URLQueryItem(name: "on_conflict", value: "user_id,feature,record_id")],
                    body: payload, authorized: true,
                    extraHeaders: ["Prefer": "resolution=merge-duplicates"]
                )
                meta[feature] = FeatureMeta(hash: localHash, version: newVersion, syncedAt: Date())
            } else if featureMeta == nil, row == nil {
                // 兩邊都沒有，不用做事
                continue
            } else if featureMeta == nil, let row {
                meta[feature] = FeatureMeta(
                    hash: localHash,
                    version: (row["version"] as? NSNumber)?.int64Value ?? 0,
                    syncedAt: Date()
                )
            }
        }
        saveMeta(meta)
        if !conflicts.isEmpty {
            statusMessage = "有 \(conflicts.count) 項兩邊都改過，已用雲端版本，本機版本有備份保留。"
            MilestoneStore.shared.reload()
            WidgetSummaryWriter.refresh(force: true)
        } else {
            MilestoneStore.shared.reload()
            WidgetSummaryWriter.refresh(force: true)
        }
    }

    /// 給意見箱/LINE 綁定頁用的已登入 REST 呼叫。
    func restData(method: String = "GET", path: String,
                  query: [URLQueryItem] = [], body: [String: Any]? = nil) async throws -> Data {
        try await request(method, path: path, query: query, body: body, authorized: true)
    }

    var conflictBackupCount: Int {
        UserDefaults.standard.dictionaryRepresentation().keys
            .filter { $0.hasPrefix("noah.sync.conflict.") }.count
    }
}

// MARK: - 網頁登入（Google / LINE）

@MainActor
final class WebAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = WebAuthSession()
    private var session: ASWebAuthenticationSession?

    func start(url: URL, scheme: String) async throws -> URL {
        // 連點不能開兩個登入頁面,第二次直接擋下。
        guard session == nil else {
            throw SyncAPIError(message: "登入頁面已經開著了，請先完成或關掉它。")
        }
        return try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            let authSession = ASWebAuthenticationSession(
                url: url, callbackURLScheme: scheme
            ) { [weak self] callbackURL, error in
                self?.session = nil
                guard !resumed else { return }
                resumed = true
                if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else if let authError = error as? ASWebAuthenticationSessionError,
                          authError.code == .canceledLogin {
                    continuation.resume(throwing: SyncAPIError(
                        message: "已取消登入。"))
                } else {
                    continuation.resume(throwing: SyncAPIError(
                        message: error?.localizedDescription ?? "登入已取消"))
                }
            }
            authSession.presentationContextProvider = self
            authSession.prefersEphemeralWebBrowserSession = false
            session = authSession
            if !authSession.start() {
                session = nil
                guard !resumed else { return }
                resumed = true
                continuation.resume(throwing: SyncAPIError(
                    message: "無法開啟登入頁面，請再試一次。"))
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}

// MARK: - Apple 登入按鈕流程

@MainActor
final class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding {
    static let shared = AppleSignInCoordinator()
    private var nonce = ""
    private var linking = false

    func start(linking: Bool) {
        guard CloudSyncStore.shared.acquireAuth() else { return }
        CloudSyncStore.shared.errorMessage = ""
        CloudSyncStore.shared.statusMessage = "正在開啟 Apple 登入…"
        self.linking = linking
        nonce = (0..<32).map { _ in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".randomElement()! }
            .map(String.init).joined()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = SHA256.hash(data: Data(nonce.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken,
              let idToken = String(data: tokenData, encoding: .utf8) else {
            CloudSyncStore.shared.releaseAuth()
            CloudSyncStore.shared.statusMessage = ""
            CloudSyncStore.shared.errorMessage = "Apple 登入失敗：沒有拿到登入憑證，請再試一次。"
            return
        }
        let rawNonce = nonce
        let isLinking = linking
        Task { await CloudSyncStore.shared.signInWithApple(
            idToken: idToken, nonce: rawNonce, linking: isLinking,
            alreadyBusy: true) }
    }

    func authorizationController(
        controller: ASAuthorizationController, didCompleteWithError error: Error
    ) {
        CloudSyncStore.shared.releaseAuth()
        CloudSyncStore.shared.statusMessage = ""
        if let authError = error as? ASAuthorizationError,
           authError.code == .canceled {
            CloudSyncStore.shared.errorMessage = "已取消 Apple 登入。"
        } else {
            CloudSyncStore.shared.errorMessage =
                "Apple 登入失敗：\(error.localizedDescription)（若持續失敗，可能是 App 尚未開啟 Sign in with Apple 權限）"
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}

// MARK: - 帳號與同步設定頁

struct AccountSyncView: View {
    @ObservedObject private var sync = CloudSyncStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var email = ""
    @State private var code = ""
    @State private var codeSent = false
    @State private var linkEmailText = ""
    @State private var showingSignOutConfirmation = false

    private var background: Color { Theme.cream } // 深色統一帶咖黑,不用純黑

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if sync.isAuthBusy {
                    Text("處理中，請等一下…")
                        .font(.subheadline.bold()).foregroundStyle(Theme.pink)
                }
                if !sync.errorMessage.isEmpty {
                    Text(sync.errorMessage)
                        .font(.subheadline.bold()).foregroundStyle(Theme.nosePink)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Theme.nosePink, lineWidth: 1.5)
                        }
                }
                if !sync.statusMessage.isEmpty {
                    Text(sync.statusMessage)
                        .font(.subheadline).foregroundStyle(Theme.pink)
                }
                if sync.isLoggedIn {
                    loggedInSection
                } else {
                    guestSection
                }
                Text("同步範圍：習慣、記帳、購物、庫存、經期、手帳、紀念日、訂閱管理、首頁設定等文字資料。今日片段與保險箱加密方式跨裝置還沒定，先不同步；照片影片之後再同步。")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
                Color.clear.frame(height: 120)
            }
            .padding()
        }
        .background(background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .topGlassBar()
        .toolbar {
            ToolbarItem(placement: .principal) { PageTitle(title: "帳號與同步") }
        }
        .tint(Theme.pink)
        .task { await sync.refreshIdentities() }
    }

    private var guestSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("訪客模式（本機資料）", systemImage: "person")
                .font(.headline).foregroundStyle(Theme.pink)
            Text("現在不用登入，全部本機功能照常用。登入後資料會同步到你的其他裝置，第一次登入會把本機資料上傳合併。")
                .font(.footnote).foregroundStyle(Theme.pink)

            TextField("電子郵件", text: $email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(Theme.pink)
                .padding()
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(Theme.pink, lineWidth: 1.5) }
                .onChange(of: email) { _, _ in
                    // 信箱改了,舊驗證碼作廢,要重新寄到新信箱。
                    if codeSent {
                        codeSent = false
                        code = ""
                    }
                }
            if codeSent {
                TextField("驗證碼", text: $code)
                    .keyboardType(.numberPad)
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .overlay { RoundedRectangle(cornerRadius: 12).stroke(Theme.pink, lineWidth: 1.5) }
                Button {
                    Task { await sync.verifyEmailCode(email: email, code: code) }
                } label: { PinkButtonLabel(title: "驗證碼登入", systemImage: "envelope") }
                .disabled(sync.isAuthBusy)
                .opacity(sync.isAuthBusy ? 0.5 : 1)
            }
            Button {
                Task {
                    await sync.sendEmailCode(email: email)
                    if sync.errorMessage.isEmpty { codeSent = true }
                }
            } label: {
                PinkButtonLabel(title: codeSent ? "重新寄驗證碼" : "寄驗證碼到信箱",
                                systemImage: "paperplane")
            }
            .disabled(sync.isAuthBusy)
            .opacity(sync.isAuthBusy ? 0.5 : 1)

            Button {
                AppleSignInCoordinator.shared.start(linking: false)
            } label: { PinkButtonLabel(title: "使用 Apple 登入", systemImage: "apple.logo") }
            .disabled(sync.isAuthBusy)
            .opacity(sync.isAuthBusy ? 0.5 : 1)

            Button {
                Task { await sync.signInWithOAuth(provider: "google", linking: false) }
            } label: {
                PinkButtonLabel(
                    title: AuthConfig.googleProviderConfigured ? "使用 Google 登入" : "Google 登入（設定中）",
                    systemImage: "g.circle")
            }
            .disabled(!AuthConfig.googleProviderConfigured || sync.isAuthBusy)
            .opacity(AuthConfig.googleProviderConfigured && !sync.isAuthBusy ? 1 : 0.5)

            Button {
                Task { await sync.signInWithOAuth(provider: AuthConfig.lineProviderSlug, linking: false) }
            } label: {
                PinkButtonLabel(
                    title: AuthConfig.lineProviderConfigured ? "使用 LINE 登入" : "LINE 登入（設定中）",
                    systemImage: "message")
            }
            .disabled(!AuthConfig.lineProviderConfigured || sync.isAuthBusy)
            .opacity(AuthConfig.lineProviderConfigured && !sync.isAuthBusy ? 1 : 0.5)
        }
    }

    private var loggedInSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("已登入", systemImage: "person.crop.circle.badge.checkmark")
                .font(.headline).foregroundStyle(Theme.pink)
            if let email = sync.session?.email {
                Text(email).font(.subheadline).foregroundStyle(Theme.pink)
            }
            if let last = sync.lastSyncAt {
                Text("上次同步：\(last.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote).foregroundStyle(Theme.pink)
            }
            Button {
                Task { await sync.syncNow(manual: true) }
            } label: {
                PinkButtonLabel(title: sync.isSyncing ? "同步中…" : "立即同步",
                                systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(sync.isSyncing || sync.isAuthBusy)
            .opacity(sync.isSyncing || sync.isAuthBusy ? 0.5 : 1)

            Divider()
            Text("綁定登入方式").font(.headline).foregroundStyle(Theme.pink)
            Text("綁好之後，用哪一種方式登入都是同一份資料。已經綁其他帳號的不能合併，會跳警告。")
                .font(.footnote).foregroundStyle(Theme.pink)

            identityRow(name: "信箱", provider: "email") {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("要綁定的電子郵件", text: $linkEmailText)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(Theme.pink)
                        .padding()
                        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Theme.pink, lineWidth: 1.5) }
                    Button {
                        Task { await sync.linkEmail(email: linkEmailText) }
                    } label: { PinkButtonLabel(title: "綁定信箱", systemImage: "envelope") }
                    .disabled(sync.isAuthBusy)
                    .opacity(sync.isAuthBusy ? 0.5 : 1)
                }
            }
            identityRow(name: "Apple", provider: "apple") {
                Button {
                    AppleSignInCoordinator.shared.start(linking: true)
                } label: { PinkButtonLabel(title: "綁定 Apple", systemImage: "apple.logo") }
                .disabled(sync.isAuthBusy)
                .opacity(sync.isAuthBusy ? 0.5 : 1)
            }
            identityRow(name: "Google", provider: "google") {
                Button {
                    Task { await sync.signInWithOAuth(provider: "google", linking: true) }
                } label: {
                    PinkButtonLabel(
                        title: AuthConfig.googleProviderConfigured ? "綁定 Google" : "Google（設定中）",
                        systemImage: "g.circle")
                }
                .disabled(!AuthConfig.googleProviderConfigured || sync.isAuthBusy)
                .opacity(AuthConfig.googleProviderConfigured && !sync.isAuthBusy ? 1 : 0.5)
            }
            identityRow(name: "LINE", provider: AuthConfig.lineProviderSlug) {
                Button {
                    Task { await sync.signInWithOAuth(provider: AuthConfig.lineProviderSlug, linking: true) }
                } label: {
                    PinkButtonLabel(
                        title: AuthConfig.lineProviderConfigured ? "綁定 LINE" : "LINE（設定中）",
                        systemImage: "message")
                }
                .disabled(!AuthConfig.lineProviderConfigured || sync.isAuthBusy)
                .opacity(AuthConfig.lineProviderConfigured && !sync.isAuthBusy ? 1 : 0.5)
            }

            if sync.conflictBackupCount > 0 {
                Text("有 \(sync.conflictBackupCount) 份同步衝突的本機備份保留在手機裡。")
                    .font(.footnote).foregroundStyle(Theme.pink)
            }

            Button(role: .destructive) {
                showingSignOutConfirmation = true
            } label: { PinkButtonLabel(title: "登出（回訪客模式）", systemImage: "rectangle.portrait.and.arrow.right") }
            .disabled(sync.isAuthBusy)
            .opacity(sync.isAuthBusy ? 0.5 : 1)
            .confirmationDialog(
                "確定要登出嗎？",
                isPresented: $showingSignOutConfirmation,
                titleVisibility: .visible
            ) {
                Button("登出", role: .destructive) {
                    Task { await sync.signOut() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("登出後回到訪客模式，本機資料還在，不會被刪掉。之後重新登入會再同步。")
            }
        }
    }

    @ViewBuilder
    private func identityRow<Content: View>(
        name: String, provider: String, @ViewBuilder content: () -> Content
    ) -> some View {
        let bound = sync.identities.contains(provider)
            || (provider == "email" && sync.session?.email != nil)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(name).font(.subheadline.bold()).foregroundStyle(Theme.pink)
                Spacer()
                Text(bound ? "已綁定" : "未綁定")
                    .font(.footnote)
                    .foregroundStyle(bound ? Theme.accent : Theme.muted)
            }
            if !bound { content() }
        }
    }
}

// MARK: - 聯絡開發者 / 意見箱

struct FeedbackMessage: Identifiable, Decodable {
    let id: String
    let content: String
    let status: String
    let reply: String?
    let created_at: String
}

struct ContactDeveloperView: View {
    @ObservedObject private var sync = CloudSyncStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var draft = ""
    @State private var messages: [FeedbackMessage] = []
    @State private var localStatus = ""
    @State private var localStatusIsError = false
    @State private var isSending = false

    private var background: Color { Theme.cream } // 深色統一帶咖黑,不用純黑

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !sync.isLoggedIn {
                    Text("訪客模式不能送意見。先到「帳號與同步」登入，再回來聯絡開發者。")
                        .font(.subheadline).foregroundStyle(Theme.pink)
                } else {
                    TextEditor(text: $draft)
                        .frame(minHeight: 110)
                        .padding(8)
                        .foregroundStyle(Theme.pink)
                        .scrollContentBackground(.hidden)
                        .background(Theme.card)
                        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Theme.pink, lineWidth: 1.5) }
                    Button {
                        Task { await send() }
                    } label: {
                        PinkButtonLabel(title: isSending ? "送出中…" : "送出給開發者",
                                        systemImage: "paperplane")
                    }
                    .disabled(isSending)
                    .opacity(isSending ? 0.5 : 1)
                    if !localStatus.isEmpty {
                        Text(localStatus)
                            .font(.footnote.bold())
                            .foregroundStyle(localStatusIsError
                                             ? Theme.nosePink : Theme.accent)
                    }
                    ForEach(messages) { message in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(message.content).font(.subheadline).foregroundStyle(Theme.pink)
                            Text(message.status == "replied" ? "開發者已回覆" : "等待回覆")
                                .font(.caption).foregroundStyle(Theme.muted)
                            if let reply = message.reply, !reply.isEmpty {
                                Text("回覆：\(reply)")
                                    .font(.subheadline).foregroundStyle(Theme.accent)
                            }
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Theme.soft, lineWidth: 1) }
                    }
                }
                Color.clear.frame(height: 120)
            }
            .padding()
        }
        .background(background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .topGlassBar()
        .toolbar { ToolbarItem(placement: .principal) { PageTitle(title: "聯絡開發者") } }
        .tint(Theme.pink)
        .task { await load() }
    }

    private func load() async {
        guard let userID = sync.session?.userID else { return }
        do {
            let data = try await sync.restData(
                path: "/rest/v1/feedback_messages",
                query: [
                    URLQueryItem(name: "user_id", value: "eq.\(userID)"),
                    URLQueryItem(name: "select", value: "id,content,status,reply,created_at"),
                    URLQueryItem(name: "order", value: "created_at.desc"),
                ])
            messages = (try? JSONDecoder().decode([FeedbackMessage].self, from: data)) ?? []
        } catch {
            localStatus = "讀不到之前的意見：\(error.localizedDescription)"
            localStatusIsError = true
        }
    }

    private func send() async {
        guard !isSending else { return }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            localStatus = "還沒寫內容，先寫一點再送出。"
            localStatusIsError = true
            return
        }
        guard let userID = sync.session?.userID else {
            localStatus = "還沒登入，先到「帳號與同步」登入再送意見。"
            localStatusIsError = true
            return
        }
        isSending = true
        defer { isSending = false }
        do {
            _ = try await sync.restData(
                method: "POST", path: "/rest/v1/feedback_messages",
                body: ["user_id": userID, "content": trimmed, "status": "open"])
            draft = ""
            localStatus = "已送出，開發者回覆會顯示在這裡。"
            localStatusIsError = false
            await load()
        } catch {
            localStatus = "送出失敗，內容還在，沒有被清掉：\(error.localizedDescription)"
            localStatusIsError = true
        }
    }
}

// MARK: - LINE 記錄綁定

struct LineRecordView: View {
    @ObservedObject private var sync = CloudSyncStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var code = ""
    @State private var bound = false
    @State private var localStatus = ""
    @State private var localStatusIsError = false
    @State private var isMakingCode = false

    private var background: Color { Theme.cream } // 深色統一帶咖黑,不用純黑

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("把 LINE 官方帳號「諾雅方舟」加為好友，傳訊息就能記錄：\n・「午餐 120」進天天記帳\n・「買牛奶」進購物清單\n・傳習慣名稱（例如「喝水」）打卡\n・其他文字進時光手帳\n群組裡預設要 @ 官方帳號才記錄；只有自己的個人群組可設成自動記錄。")
                    .font(.subheadline).foregroundStyle(Theme.pink)
                if !sync.isLoggedIn {
                    Text("先到「帳號與同步」登入，才能綁定 LINE。")
                        .font(.subheadline).foregroundStyle(Theme.pink)
                } else if bound {
                    Label("LINE 已綁定", systemImage: "checkmark.circle")
                        .font(.headline).foregroundStyle(Theme.accent)
                } else {
                    Button {
                        Task { await makeCode() }
                    } label: {
                        PinkButtonLabel(title: isMakingCode ? "產生中…" : "產生綁定碼",
                                        systemImage: "number")
                    }
                    .disabled(isMakingCode)
                    .opacity(isMakingCode ? 0.5 : 1)
                    if !code.isEmpty {
                        Text("在 LINE 官方帳號聊天室傳：綁定 \(code)\n綁定碼 10 分鐘內有效。")
                            .font(.headline).foregroundStyle(Theme.pink)
                    }
                }
                if !localStatus.isEmpty {
                    Text(localStatus)
                        .font(.footnote.bold())
                        .foregroundStyle(localStatusIsError
                                         ? Theme.nosePink : Theme.accent)
                }
                Color.clear.frame(height: 120)
            }
            .padding()
        }
        .background(background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .topGlassBar()
        .toolbar { ToolbarItem(placement: .principal) { PageTitle(title: "LINE 記錄") } }
        .tint(Theme.pink)
        .task { await checkBound() }
    }

    private func checkBound() async {
        guard let userID = sync.session?.userID else { return }
        do {
            let data = try await sync.restData(
                path: "/rest/v1/line_bindings",
                query: [URLQueryItem(name: "user_id", value: "eq.\(userID)"),
                        URLQueryItem(name: "select", value: "user_id")])
            let rows = (try? JSONSerialization.jsonObject(with: data)
                as? [[String: Any]]) ?? []
            bound = !rows.isEmpty
        } catch {
            localStatus = "查不到 LINE 綁定狀態：\(error.localizedDescription)。網路恢復後重新進這一頁再看。"
            localStatusIsError = true
        }
    }

    private func makeCode() async {
        guard !isMakingCode else { return }
        guard let userID = sync.session?.userID else {
            localStatus = "還沒登入，先到「帳號與同步」登入才能綁定 LINE。"
            localStatusIsError = true
            return
        }
        isMakingCode = true
        defer { isMakingCode = false }
        let newCode = String(format: "%06d", Int.random(in: 0...999999))
        let expiry = ISO8601DateFormatter().string(from: Date().addingTimeInterval(600))
        do {
            _ = try await sync.restData(
                method: "POST", path: "/rest/v1/line_link_codes",
                body: ["code": newCode, "user_id": userID, "expires_at": expiry])
            code = newCode
            localStatus = "綁定碼已產生，10 分鐘內在 LINE 傳「綁定 \(newCode)」。"
            localStatusIsError = false
        } catch {
            code = ""
            localStatus = "綁定碼產生失敗：\(error.localizedDescription)。請檢查網路後再按一次。"
            localStatusIsError = true
        }
    }
}
