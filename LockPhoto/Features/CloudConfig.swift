import Foundation

// 雲端架構(她 2026-12-26 決定)：Supabase 管登入/文字/意見箱，Cloudflare R2 管照片影片。
// 尚未註冊帳號(R2 需綁付款方式，由她處理)。設定值一律留空，
// 之後由設定檔/環境注入，絕不把任何金鑰寫死在程式碼或 repo。
// App 內只可放 Supabase anon/publishable key，service_role 與 R2 secret 只放伺服器端。
enum CloudConfig {
    static let supabaseURLString = ""        // 例 https://<project>.supabase.co，註冊後填
    static let supabaseAnonKey = ""          // anon/publishable key，註冊後填
    static let r2EndpointString = ""         // R2 S3 相容 endpoint，註冊後填
    static let r2Bucket = ""                 // 照片影片 bucket 名，註冊後填
    // R2 存取一律經伺服器簽發短效 signed URL，App 不持有 R2 金鑰。

    static var isConfigured: Bool {
        !supabaseURLString.isEmpty && !supabaseAnonKey.isEmpty
    }
}

// 登入方式(她 2026-12-26 決定)：Apple 登入 + Google 登入 + LINE 登入 + 信箱驗證碼 + 兩步驟驗證。
// 第三方 client ID 之後她註冊後填；secret 只放伺服器端(Supabase Auth 設定)，絕不進 App/repo。
enum AuthConfig {
    static let googleClientID = ""   // Google Cloud Console 註冊後填(iOS client ID)
    static let lineChannelID = ""    // LINE Developers channel 註冊後填
    // Apple 登入用系統 Sign in with Apple，不需 client ID；需在 Apple Developer 開啟 capability。
    // 信箱驗證碼經 Supabase Auth email OTP；兩步驟驗證用 TOTP，註冊後啟用。
    static var isGoogleConfigured: Bool { !googleClientID.isEmpty }
    static var isLineConfigured: Bool { !lineChannelID.isEmpty }
}
