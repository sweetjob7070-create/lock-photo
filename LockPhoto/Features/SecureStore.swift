import CommonCrypto
import CryptoKit
import Foundation
import Security

// MARK: - 安全儲存 (SecureStore)
//
// 提供三件事:
// 1. AES-GCM 加密儲存,金鑰放在 Keychain (只限本機、解鎖後才可讀)。
// 2. PIN 慢速衍生 (PBKDF2-HMAC-SHA256),只存 hash + salt,不存明文 PIN。
// 3. PIN 嘗試次數限制 (指數延遲) 與備份匯入白名單 / 檔名 sanitize。
//
// 注意:Keychain 金鑰是 WhenUnlockedThisDeviceOnly,不會跟著 iCloud 鑰匙圈
// 同步到其他裝置,也無法從備份還原。用這把金鑰加密的本機資料,換手機或
// 刪掉 App 後就解不開;需要跨裝置還原的資料 (例如備份檔) 應該用使用者
// 設定的備份碼衍生金鑰,不要用這把金鑰。

enum SecureStoreError: Error {
    case keychain(OSStatus)
    case randomGenerationFailed(OSStatus)
    case invalidCiphertext
    case pbkdf2Failed(Int32)
    case invalidFileName(String)
    case unsupportedExtension(String)
    case fileTooLarge(Int)
}

// MARK: - AES-GCM 加密儲存

enum SecureStore {
    /// Keychain 服務名稱。整合時如果 bundle id 改了,這裡也要一起改,
    /// 否則會找不到舊金鑰、產生新金鑰,舊資料就解不開。
    static let keychainService = "tw.naicha.lockphoto.securestore"
    static let keychainAccount = "aes-gcm-256"

    // MARK: 金鑰

    /// 取得加密金鑰;第一次呼叫時產生 256-bit 隨機金鑰並存入 Keychain。
    /// Keychain 讀取發生非「找不到」的錯誤時直接 throw (fail closed),
    /// 絕不自動產生新金鑰覆蓋,避免舊資料被鎖死。
    static func encryptionKey() throws -> SymmetricKey {
        if let existing = try loadKeyData() {
            guard existing.count == 32 else {
                throw SecureStoreError.invalidCiphertext
            }
            return SymmetricKey(data: existing)
        }
        let fresh = try randomBytes(count: 32)
        try storeKeyData(fresh)
        // 存完再讀一次,確認拿到的是 Keychain 裡那把 (避免競態下兩把不同金鑰)。
        // 讀不回來就 throw,不要用一把沒存進去的金鑰加密,之後會解不開。
        guard let stored = try loadKeyData(), stored.count == 32 else {
            throw SecureStoreError.keychain(errSecItemNotFound)
        }
        return SymmetricKey(data: stored)
    }

    /// 刪除 Keychain 金鑰。刪掉之後所有用它加密的資料都無法再解開,
    /// 只應該在「清除全部資料」這種流程裡呼叫。
    static func deleteEncryptionKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecureStoreError.keychain(status)
        }
    }

    private static func loadKeyData() throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecReturnData as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                throw SecureStoreError.invalidCiphertext
            }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw SecureStoreError.keychain(status)
        }
    }

    private static func storeKeyData(_ data: Data) throws {
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: data
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem {
            // 已有金鑰 (例如競態下別處先存了):不要覆蓋,讓呼叫端讀回既有金鑰。
            return
        }
        guard status == errSecSuccess else {
            throw SecureStoreError.keychain(status)
        }
    }

    // MARK: 加解密 (sealedBox combined 格式: nonce + ciphertext + tag)

    static func encrypt(_ plaintext: Data, authenticating: Data? = nil) throws -> Data {
        let key = try encryptionKey()
        let sealed: AES.GCM.SealedBox
        if let authenticating {
            sealed = try AES.GCM.seal(
                plaintext, using: key, nonce: AES.GCM.Nonce(), authenticating: authenticating
            )
        } else {
            sealed = try AES.GCM.seal(plaintext, using: key)
        }
        guard let combined = sealed.combined else {
            throw SecureStoreError.invalidCiphertext
        }
        return combined
    }

    static func decrypt(_ combined: Data, authenticating: Data? = nil) throws -> Data {
        let key = try encryptionKey()
        let box: AES.GCM.SealedBox
        do {
            box = try AES.GCM.SealedBox(combined: combined)
        } catch {
            throw SecureStoreError.invalidCiphertext
        }
        if let authenticating {
            return try AES.GCM.open(box, using: key, authenticating: authenticating)
        }
        return try AES.GCM.open(box, using: key)
    }

    static func encryptString(_ text: String) throws -> Data {
        try encrypt(Data(text.utf8))
    }

    static func decryptString(_ combined: Data) throws -> String {
        let data = try decrypt(combined)
        guard let text = String(data: data, encoding: .utf8) else {
            throw SecureStoreError.invalidCiphertext
        }
        return text
    }

    // MARK: 檔案寫入 (completeFileProtection)

    /// 以 atomic + completeFileProtection 寫檔,父目錄不存在會自動建立。
    /// completeFileProtection 表示裝置鎖定時檔案內容無法讀取。
    static func writeProtected(_ data: Data, to url: URL) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    /// 加密後寫檔 (combined 格式 + completeFileProtection)。
    static func writeEncrypted(_ plaintext: Data, to url: URL) throws {
        try writeProtected(try encrypt(plaintext), to: url)
    }

    /// 讀取 writeEncrypted 寫出的檔案並解密。
    static func readDecrypted(from url: URL) throws -> Data {
        try decrypt(try Data(contentsOf: url))
    }

    /// 把既有檔案或目錄的保護等級設為 complete。
    static func setCompleteFileProtection(at url: URL) throws {
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path
        )
    }

    // MARK: UserDefaults 加密值 (小量資料用)

    static func saveEncrypted(_ plaintext: Data, forKey key: String,
                              defaults: UserDefaults = .standard) throws {
        defaults.set(try encrypt(plaintext), forKey: key)
    }

    /// 沒有值回傳 nil;有值但解不開會 throw,呼叫端要 fail closed 處理,
    /// 不要把解不開當成「沒有資料」直接覆蓋。
    static func loadDecrypted(forKey key: String,
                              defaults: UserDefaults = .standard) throws -> Data? {
        guard let combined = defaults.data(forKey: key) else { return nil }
        return try decrypt(combined)
    }

    // MARK: 加密資料載入 (fail closed + 一次性明文遷移)

    /// 載入本機加密資料的結果。呼叫端必須分辨「沒有資料」與
    /// 「有資料但解不開」:後者絕不能用範例/空白內容覆蓋原始密文。
    enum LoadOutcome {
        /// 從來沒有存過這個 key,可以顯示範例或空白。
        case missing
        /// 正常解密成功。
        case loaded(Data)
        /// 舊版明文 JSON,已一次性遷移成加密儲存,回傳明文內容。
        case migratedPlaintext(Data)
        /// 有資料但解不開 (例如換手機後 Keychain 金鑰不同),
        /// 或舊明文遷移加密失敗。原始 bytes 保持不動,
        /// 呼叫端要停用儲存並顯示復原畫面 (fail closed)。
        case undecryptable
    }

    /// 載入加密儲存的資料。舊版明文只接受一次:必須先通過呼叫端
    /// 的格式驗證 (isValidPlaintext,例如能 decode 成預期型別),
    /// 並成功重新加密寫回,才回傳內容;之後儲存的都是密文,
    /// 明文退路就此移除。驗證或加密任一步失敗都回傳
    /// .undecryptable,不回傳明文、也不覆寫原始資料。
    static func loadEncryptedOrLegacyPlaintext(
        forKey key: String,
        defaults: UserDefaults = .standard,
        isValidPlaintext: (Data) -> Bool
    ) -> LoadOutcome {
        guard let raw = defaults.data(forKey: key) else { return .missing }
        if let plain = try? decrypt(raw) {
            return .loaded(plain)
        }
        guard isValidPlaintext(raw), let sealed = try? encrypt(raw) else {
            return .undecryptable
        }
        defaults.set(sealed, forKey: key)
        return .migratedPlaintext(raw)
    }

    /// 是否為合法 JSON 容器 (array / object)。用來分辨舊版明文與
    /// 解不開的密文:隨機密文字節幾乎不可能剛好是合法 JSON。
    static func isValidJSONContainer(_ data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            return false
        }
        return object is [Any] || object is [String: Any]
    }

    /// 備份匯出專用:把本機加密資料解密成明文,之後由備份碼加密
    /// 保護。絕不能把本機 Keychain 金鑰的密文直接放進備份檔,
    /// 那把金鑰只存在這支手機,換機還原會永遠解不開。
    /// 舊版明文 JSON 原樣回傳 (匯出時一樣會被備份碼加密);
    /// 解不開又不是明文就 throw,讓整個匯出失敗 (fail closed),
    /// 不要產出一份還原不了的備份假裝成功。
    static func decryptedForBackupExport(_ raw: Data) throws -> Data {
        if let plain = try? decrypt(raw) {
            return plain
        }
        if isValidJSONContainer(raw) {
            return raw
        }
        throw SecureStoreError.invalidCiphertext
    }

    // MARK: 隨機 bytes

    static func randomBytes(count: Int) throws -> Data {
        var data = Data(count: count)
        let status = data.withUnsafeMutableBytes { bytes -> OSStatus in
            guard let base = bytes.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, base)
        }
        guard status == errSecSuccess else {
            throw SecureStoreError.randomGenerationFailed(status)
        }
        return data
    }
}

// MARK: - PIN 慢速衍生 (PBKDF2-HMAC-SHA256)

/// 一組 PIN 的儲存紀錄:只有 salt、hash 與迭代次數,沒有明文。
/// 可以 JSON encode 後存 UserDefaults。
struct PINHashRecord: Codable, Equatable {
    var salt: Data
    var hash: Data
    var iterations: Int
    /// 演算法標記,之後換演算法時靠它分辨舊紀錄。
    var algorithm: String

    init(salt: Data, hash: Data, iterations: Int,
         algorithm: String = PINHasher.algorithmName) {
        self.salt = salt
        self.hash = hash
        self.iterations = iterations
        self.algorithm = algorithm
    }
}

enum PINHasher {
    static let algorithmName = "PBKDF2-HMAC-SHA256"
    /// 迭代次數。至少 100k;預設 200k (與既有備份加密一致)。
    /// 輸入 PIN 時每打一個字都會驗證一次,驗證請放在背景執行緒,
    /// 不要在 main thread 同步跑 (LockSystem 已這樣處理)。
    static let defaultIterations = 200_000
    static let minimumIterations = 100_000
    /// 驗證時接受的迭代上限,擋掉被竄改成天文數字造成卡死 (DoS)。
    static let maximumIterations = 2_000_000
    static let saltLength = 16
    static let hashLength = 32

    static func makeRecord(pin: String,
                           iterations: Int = defaultIterations) throws -> PINHashRecord {
        let rounds = max(iterations, minimumIterations)
        let salt = try SecureStore.randomBytes(count: saltLength)
        let hash = try derive(pin: pin, salt: salt, iterations: rounds)
        return PINHashRecord(salt: salt, hash: hash, iterations: rounds)
    }

    /// 驗證 PIN。任何異常 (紀錄格式不對、迭代次數不合理、衍生失敗)
    /// 一律回傳 false (fail closed),不 throw、不放行。
    static func verify(pin: String, record: PINHashRecord) -> Bool {
        guard record.algorithm == algorithmName,
              record.salt.count >= 8,
              record.hash.count == hashLength,
              record.iterations >= 1,
              record.iterations <= maximumIterations,
              let derived = try? derive(pin: pin, salt: record.salt,
                                         iterations: record.iterations)
        else {
            return false
        }
        return constantTimeEqual(derived, record.hash)
    }

    static func derive(pin: String, salt: Data, iterations: Int,
                       keyLength: Int = hashLength) throws -> Data {
        let password = Array(pin.utf8)
        var derived = Data(count: keyLength)
        let status: Int32 = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    password, password.count,
                    saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    derivedBytes.bindMemory(to: UInt8.self).baseAddress, keyLength
                )
            }
        }
        guard status == kCCSuccess else {
            throw SecureStoreError.pbkdf2Failed(status)
        }
        return derived
    }

    /// 常數時間比較,避免用回應時間逐 byte 猜 hash。
    /// 長度不同也走完整流程,不提早 return。
    static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        var difference = UInt8(lhs.count == rhs.count ? 0 : 1)
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let left: UInt8 = index < lhs.count ? lhs[lhs.startIndex + index] : 0
            let right: UInt8 = index < rhs.count ? rhs[rhs.startIndex + index] : 0
            difference |= left ^ right
        }
        return difference == 0
    }
}

// MARK: - PIN 嘗試限制 (指數延遲)

/// 記錄某個 PIN 的連續失敗次數與鎖定到期時間,存 UserDefaults。
/// 規則:連續失敗 5 次後鎖 30 秒,之後每次失敗延遲倍增
/// (60、120、240...),上限 30 分鐘。成功一次就全部歸零。
///
/// 注意:UserDefaults 不是防竄改儲存,越獄或能改 App 資料的人可以
/// 把計數清掉。這是「擋住拿著手機亂猜」等級的防護;要更強可以之後
/// 把計數搬進 Keychain。
struct PINAttemptLimiter {
    /// 識別字,例如功能名稱或 "shared"。只保留英數字與 ._-,
    /// 避免組出奇怪的 UserDefaults key。
    let identifier: String
    private let defaults: UserDefaults

    init(identifier: String, defaults: UserDefaults = .standard) {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let cleaned = identifier.unicodeScalars
            .filter { allowed.contains($0) }
            .map { Character($0) }
        self.identifier = cleaned.isEmpty ? "default" : String(cleaned)
        self.defaults = defaults
    }

    private var countKey: String { "noah.secure.attempts.\(identifier).count" }
    private var lockedUntilKey: String { "noah.secure.attempts.\(identifier).lockedUntil" }

    var failureCount: Int {
        defaults.integer(forKey: countKey)
    }

    var lockedUntil: Date? {
        let stamp = defaults.double(forKey: lockedUntilKey)
        return stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
    }

    /// 還要等幾秒才能再試;0 表示現在可以試。
    func remainingWaitSeconds(now: Date = Date()) -> Int {
        guard let until = lockedUntil else { return 0 }
        let remaining = until.timeIntervalSince(now)
        return remaining > 0 ? Int(ceil(remaining)) : 0
    }

    func isLockedOut(now: Date = Date()) -> Bool {
        remainingWaitSeconds(now: now) > 0
    }

    /// 記錄一次失敗,回傳這次施加的等待秒數 (0 表示還沒到鎖定門檻)。
    @discardableResult
    func recordFailure(now: Date = Date()) -> Int {
        let count = failureCount + 1
        defaults.set(count, forKey: countKey)
        let delay = Self.delaySeconds(forFailureCount: count)
        if delay > 0 {
            defaults.set(now.addingTimeInterval(TimeInterval(delay)).timeIntervalSince1970,
                         forKey: lockedUntilKey)
        }
        return delay
    }

    /// 驗證成功後呼叫,失敗計數與鎖定全部清除。
    func recordSuccess() {
        defaults.removeObject(forKey: countKey)
        defaults.removeObject(forKey: lockedUntilKey)
    }

    /// 連續失敗次數對應的延遲秒數:5 次起 30 秒,之後倍增,上限 1800 秒。
    static func delaySeconds(forFailureCount count: Int) -> Int {
        guard count >= 5 else { return 0 }
        let exponent = min(count - 5, 6)
        return min(30 * (1 << exponent), 1800)
    }
}

// MARK: - 備份匯入白名單與檔名 sanitize

/// 備份匯入的防線:只接受白名單副檔名、限制檔案大小、檔名取
/// lastPathComponent 並拒絕路徑穿越字元,UserDefaults key 只准白名單
/// 且永遠不准覆寫 PIN / 鎖定相關 key。
/// 常數與既有 BackupView 對齊 (備份檔 .json、上限 512MB;
/// 內嵌圖檔/影片副檔名與 200MB 上限)。
enum BackupImportGuard {
    /// 備份檔本身允許的副檔名 (小寫)。
    static let allowedBackupExtensions: Set<String> = ["json"]
    /// 備份裡內嵌檔案 (日記照片/影片) 允許的副檔名 (小寫)。
    static let allowedEmbeddedFileExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "mov", "mp4", "gif"
    ]
    static let maxBackupFileBytes = 512 * 1024 * 1024
    static let maxEmbeddedFileBytes = 200 * 1024 * 1024
    /// 內嵌檔案總量與數量上限,擋掉大量小檔案塞爆儲存空間。
    static let maxTotalEmbeddedBytes = 512 * 1024 * 1024
    static let maxEmbeddedFileCount = 5000
    /// 單一 UserDefaults 資料值上限 (日記/記事 JSON 不該超過這個量級)。
    static let maxDefaultsValueBytes = 64 * 1024 * 1024
    /// 載具圖片上限。
    static let maxCarrierImageBytes = 50 * 1024 * 1024

    /// UserDefaults key 裡只要出現這些片段就永遠不准匯入覆寫,
    /// 避免備份檔把 PIN hash / 鎖定設定換掉。
    static let forbiddenDefaultsKeyFragments: [String] = [
        ".pin.", "pin.hash", "pin.salt", "noah.lock.", "noah.secure."
    ]

    /// 清洗檔名:只取 lastPathComponent,拒絕空名、隱藏檔、路徑分隔
    /// 字元與不在白名單的副檔名。通過回傳安全檔名,不通過回傳 nil。
    static func sanitizedFileName(_ raw: String,
                                  allowedExtensions: Set<String>) -> String? {
        let base = (raw as NSString).lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty,
              base != ".", base != "..",
              !base.hasPrefix("."),
              !base.contains("/"), !base.contains("\\"),
              !base.contains("\0")
        else {
            return nil
        }
        let ext = (base as NSString).pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else { return nil }
        let stem = (base as NSString).deletingPathExtension
        guard !stem.isEmpty, !stem.hasPrefix(".") else { return nil }
        return base
    }

    static func sanitizedBackupFileName(_ raw: String) -> String? {
        sanitizedFileName(raw, allowedExtensions: allowedBackupExtensions)
    }

    static func sanitizedEmbeddedFileName(_ raw: String) -> String? {
        sanitizedFileName(raw, allowedExtensions: allowedEmbeddedFileExtensions)
    }

    static func isSizeAllowed(_ byteCount: Int, maxBytes: Int) -> Bool {
        byteCount >= 0 && byteCount <= maxBytes
    }

    /// 驗證備份檔:檔名要通過 sanitize、大小要在上限內。
    /// 通過回傳檔案大小,不通過 throw。
    /// security-scoped URL 要先 startAccessingSecurityScopedResource。
    @discardableResult
    static func validateBackupFile(at url: URL,
                                   maxBytes: Int = maxBackupFileBytes) throws -> Int {
        guard sanitizedBackupFileName(url.lastPathComponent) != nil else {
            let ext = url.pathExtension.lowercased()
            if !ext.isEmpty && !allowedBackupExtensions.contains(ext) {
                throw SecureStoreError.unsupportedExtension(ext)
            }
            throw SecureStoreError.invalidFileName(url.lastPathComponent)
        }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize else {
            throw SecureStoreError.invalidFileName(url.lastPathComponent)
        }
        guard isSizeAllowed(size, maxBytes: maxBytes) else {
            throw SecureStoreError.fileTooLarge(size)
        }
        return size
    }

    /// 驗證已讀入記憶體的備份資料大小 (讀檔前先用 validateBackupFile
    /// 擋掉超大檔案,不要先把整個檔案讀進來才檢查)。
    static func validateBackupData(_ data: Data,
                                   maxBytes: Int = maxBackupFileBytes) throws {
        guard isSizeAllowed(data.count, maxBytes: maxBytes) else {
            throw SecureStoreError.fileTooLarge(data.count)
        }
    }

    /// UserDefaults key 是否可以被備份匯入覆寫:
    /// 必須在呼叫端給的白名單內,且不含禁止片段。
    static func isImportableDefaultsKey(_ key: String,
                                        allowedKeys: Set<String>) -> Bool {
        guard allowedKeys.contains(key) else { return false }
        let lowered = key.lowercased()
        return !forbiddenDefaultsKeyFragments.contains { lowered.contains($0) }
    }

    /// 檔名本身是否就是安全的內嵌檔名 (沒有路徑成分、副檔名在
    /// 白名單)。資料 decode 時用來拒絕 ../ 之類的路徑穿越字串,
    /// 而不是默默把它們改寫成別的檔案。
    static func isExactSafeEmbeddedFileName(_ raw: String) -> Bool {
        sanitizedEmbeddedFileName(raw) == raw
    }

    /// 全部驗證備份內嵌檔案後才回傳,呼叫端驗證通過前不要寫入
    /// 任何檔案:任一檔名含路徑成分/副檔名不在白名單、單檔或
    /// 總量超限、數量超限、清洗後重名,一律 throw 讓整個匯入
    /// 失敗,避免部分匯入。
    static func validateEmbeddedFiles(
        _ files: [String: Data]
    ) throws -> [String: Data] {
        guard files.count <= maxEmbeddedFileCount else {
            throw SecureStoreError.fileTooLarge(files.count)
        }
        var totalBytes = 0
        var validated: [String: Data] = [:]
        for (name, data) in files {
            guard let safe = sanitizedEmbeddedFileName(name), safe == name else {
                throw SecureStoreError.invalidFileName(name)
            }
            guard isSizeAllowed(data.count, maxBytes: maxEmbeddedFileBytes) else {
                throw SecureStoreError.fileTooLarge(data.count)
            }
            totalBytes += data.count
            guard totalBytes <= maxTotalEmbeddedBytes else {
                throw SecureStoreError.fileTooLarge(totalBytes)
            }
            guard validated[safe] == nil else {
                throw SecureStoreError.invalidFileName(name)
            }
            validated[safe] = data
        }
        return validated
    }
}
