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
// Google provider 已在 Supabase 後台啟用、manual linking 已開。
// LINE channel secret 之後走安全頁面填入後台，設定好把旗標改 true 即可，
// 程式流程已完成。secret 一律只放 Supabase 後台，絕不進 App。
enum AuthConfig {
    static let googleClientID = "791124882823-oj90jrti2lhn7kvmvrbb0146q980jcvq.apps.googleusercontent.com"
    static let googleWebClientID = "791124882823-juhu9p5eibl4gobtdris959tk1u5agp3.apps.googleusercontent.com"
    static let lineChannelID = "2013471664"
    static let googleProviderConfigured = true
    static let lineProviderConfigured = false
    static let lineProviderSlug = "custom:line"
}
