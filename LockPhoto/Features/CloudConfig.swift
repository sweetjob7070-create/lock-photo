import Foundation

// 雲端架構：Supabase 管登入/文字同步/意見箱，照片影片之後用 Supabase Storage 免費空間，
// 之後再評估 Cloudflare R2。Publishable key 是公開鑰匙，可放 App；
// secret/service_role 只放伺服器端，絕不進 App/repo。
enum CloudConfig {
    static let supabaseURLString = "https://bvfdsyxnwsngcfzyiqqq.supabase.co"
    static let supabasePublishableKey = "sb_publishable__gdzsNp2-kDHvTAEAF_C0Q_DVym2kxR"
    static let authRedirectURLString = "noahark://auth-callback"
    static var isConfigured: Bool {
        !supabaseURLString.isEmpty && !supabasePublishableKey.isEmpty
    }
}

// 登入方式：信箱驗證碼 + Apple + Google + LINE，全部可綁同一帳號。
// Google/LINE 的 provider 還沒在 Supabase 後台設定完成（Google client 註冊中、
// LINE channel secret 之後走安全頁面填入後台），設定好把旗標改 true 即可，
// 程式流程已完成。secret 一律只放 Supabase 後台，絕不進 App。
enum AuthConfig {
    static let googleClientID = ""        // 之後提供，僅供紀錄；實際設定在 Supabase 後台
    static let lineChannelID = "2013471664"
    static let googleProviderConfigured = false
    static let lineProviderConfigured = false
    static let lineProviderSlug = "custom:line"
}
