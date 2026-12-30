import Foundation
import SwiftUI

// MARK: - 薪水/收入計算 (天天記帳內的可選模組)
//
// 設計原則 (2026-12-26 規格):
// - 預設不啟用, 簡單記帳優先; 使用者開啟並多選身分模式後才顯示。
// - 15 種身分可多選, 各模式分開小計, 再合併總額。
// - 通用 IncomeEntry 承載所有模式共通欄位; 各模式專屬欄位由
//   IncomeIdentity.fieldDefinitions 清單驅動 UI, 值存在 extraNumbers/extraTexts。
// - 淨收入 = 金額 - 抽成 - 不可報銷成本 - 專屬扣款欄位 + 專屬加項欄位 + 違約金。
// - 口頭成交只算「預估」不進本月收入; 已退貨不計; 違約只計違約金。
// - 本功能可上鎖 (isLockable), 由主代理用 LockGateView 包裝 IncomeHomeView, 這裡不實作鎖。

enum IncomeFeature {
    /// 薪水計算可鎖: 主代理整合時以 LockGateView 包裝 IncomeHomeView。
    static let isLockable = true
    static let lockableFeatureID = "income"
    static let lockDescription = "薪水/收入計算可單獨上鎖, 開啟後每次進入都要先通過 Face ID 或密碼, 離開即重新上鎖。"
    static let entriesKey = "noah.income.entries.v1"
    static let settingsKey = "noah.income.identities.v1"
}

// MARK: - 身分模式

enum IncomeIdentity: String, Codable, CaseIterable, Identifiable {
    case sales              // 業務
    case freelancer         // 自由業者
    case hourly             // 時薪兼職
    case dailyWage          // 日薪收入
    case monthlySalary      // 一般月薪上班族
    case owner              // 老闆
    case delivery           // 外送員/司機
    case creator            // 創作者/直播主
    case investment         // 投資收租
    case retired            // 退休族
    case student            // 學生
    case homemaker          // 家管
    case publicServant      // 軍公教
    case onePersonCompany   // 一人公司
    case publicRelations    // 公關娛樂 (低調顯示)

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sales: return "業務"
        case .freelancer: return "自由業者"
        case .hourly: return "時薪兼職"
        case .dailyWage: return "日薪收入"
        case .monthlySalary: return "一般月薪上班族"
        case .owner: return "老闆"
        case .delivery: return "外送員/司機"
        case .creator: return "創作者/直播主"
        case .investment: return "投資收租"
        case .retired: return "退休族"
        case .student: return "學生"
        case .homemaker: return "家管"
        case .publicServant: return "軍公教"
        case .onePersonCompany: return "一人公司"
        case .publicRelations: return "公關娛樂"
        }
    }

    var shortDescription: String {
        switch self {
        case .sales: return "每筆成交分開記, 抽成、成本、違約金都算得清"
        case .freelancer: return "以案件計價, 訂金、里程碑、尾款分段收"
        case .hourly: return "時薪乘工時, 加班倍率、夜班津貼分開算"
        case .dailyWage: return "日薪乘天數, 半天、加班、預支都記"
        case .monthlySalary: return "底薪、津貼、加班費、扣款, 看實領多少"
        case .owner: return "營收扣成本看淨利, 提領和利潤分開"
        case .delivery: return "單量、平台抽成、油錢車耗一起算"
        case .creator: return "平台分潤、抖內、業配、訂閱, 各平台結算日不同"
        case .investment: return "股息、租金、利息和到帳日"
        case .retired: return "退休金、勞保年金、利息等多個來源"
        case .student: return "打工、零用錢、獎學金和每月預算"
        case .homemaker: return "家庭預算和生活費的進出"
        case .publicServant: return "薪俸、加給、考績獎金和扣款"
        case .onePersonCompany: return "公司營收支出、稅預留, 和個人錢分開"
        case .publicRelations: return "每班收入、小費、扣款, 顯示低調"
        }
    }

    var systemImage: String {
        switch self {
        case .sales: return "briefcase"
        case .freelancer: return "laptopcomputer"
        case .hourly: return "clock"
        case .dailyWage: return "calendar.day.timeline.left"
        case .monthlySalary: return "building.2"
        case .owner: return "storefront"
        case .delivery: return "scooter"
        case .creator: return "play.rectangle"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .retired: return "leaf"
        case .student: return "graduationcap"
        case .homemaker: return "house"
        case .publicServant: return "shield"
        case .onePersonCompany: return "person.crop.rectangle"
        case .publicRelations: return "moon.stars"
        }
    }

    /// 列表是否低調顯示 (不露標題/客戶/平台/備註)。
    var isDiscreet: Bool { self == .publicRelations }

    var defaultTitle: String {
        switch self {
        case .sales: return "成交"
        case .freelancer: return "案件"
        case .hourly: return "排班"
        case .dailyWage: return "日薪"
        case .monthlySalary: return "薪資"
        case .owner: return "營收"
        case .delivery: return "接單收入"
        case .creator: return "平台收入"
        case .investment: return "投資收入"
        case .retired: return "退休收入"
        case .student: return "收入"
        case .homemaker: return "家庭預算"
        case .publicServant: return "薪資"
        case .onePersonCompany: return "公司營收"
        case .publicRelations: return "每班收入"
        }
    }

    var titlePlaceholder: String {
        switch self {
        case .sales: return "品項, 例如 手環、電腦使用時間"
        case .freelancer: return "案件名稱"
        case .hourly: return "工作名稱, 例如 超商晚班"
        case .dailyWage: return "工作名稱"
        case .monthlySalary: return "例如 12 月薪資"
        case .owner: return "例如 今日營收"
        case .delivery: return "例如 晚餐尖峰時段"
        case .creator: return "例如 直播分潤、業配"
        case .investment: return "例如 股息、房租、定存利息"
        case .retired: return "例如 勞保年金"
        case .student: return "例如 打工薪水、獎學金"
        case .homemaker: return "例如 本月生活費"
        case .publicServant: return "例如 12 月薪資"
        case .onePersonCompany: return "例如 客戶專案款"
        case .publicRelations: return "班別備註 (列表不會顯示)"
        }
    }

    var amountLabel: String {
        switch self {
        case .sales: return "成交金額"
        case .freelancer: return "案件總額"
        case .hourly: return "本班收入"
        case .dailyWage: return "本次收入"
        case .monthlySalary: return "實領金額"
        case .owner: return "營收"
        case .delivery: return "接單收入"
        case .creator: return "平台分潤"
        case .investment: return "收入總額"
        case .retired: return "領取總額"
        case .student: return "收入總額"
        case .homemaker: return "預算總額"
        case .publicServant: return "實領金額"
        case .onePersonCompany: return "公司營收"
        case .publicRelations: return "每班收入"
        }
    }

    var quantityLabel: String {
        switch self {
        case .sales: return "數量"
        case .hourly: return "工時"
        case .dailyWage: return "天數"
        case .delivery: return "單量"
        case .publicRelations: return "班數"
        default: return "數量"
        }
    }

    var defaultUnit: String {
        switch self {
        case .sales: return "個"
        case .hourly: return "小時"
        case .dailyWage: return "天"
        case .delivery: return "單"
        case .creator: return "次"
        case .publicRelations: return "班"
        default: return "筆"
        }
    }

    /// nil 表示該模式不顯示客戶欄位。
    var clientLabel: String? {
        switch self {
        case .sales, .freelancer, .onePersonCompany: return "客戶"
        case .owner: return "客戶/通路"
        case .creator: return "廠商/贊助者"
        case .investment: return "標的/房客"
        case .publicRelations: return nil
        default: return nil
        }
    }

    /// nil 表示該模式不顯示平台/公司欄位。
    var platformLabel: String? {
        switch self {
        case .sales: return "公司/平台"
        case .freelancer: return "接案平台"
        case .hourly, .dailyWage, .monthlySalary: return "公司"
        case .owner: return "店面/通路"
        case .delivery: return "外送平台"
        case .creator: return "平台"
        case .investment: return "銀行/券商"
        case .retired: return "來源單位"
        case .student: return "打工地點/學校"
        case .publicServant: return "單位"
        case .onePersonCompany: return "公司帳戶"
        case .homemaker, .publicRelations: return nil
        }
    }

    /// 到期/結算類日期欄位的名稱, nil 表示不顯示。
    var dueDateLabel: String? {
        switch self {
        case .sales: return "收款/跟進日"
        case .freelancer: return "交案日"
        case .hourly, .dailyWage, .monthlySalary, .publicServant: return "發薪日"
        case .delivery, .creator: return "結算日"
        case .investment, .retired: return "到帳日"
        case .onePersonCompany: return "收款/開票日"
        case .owner, .student, .homemaker, .publicRelations: return nil
        }
    }

    var calculationNote: String {
        switch self {
        case .sales:
            return "淨收入 = 成交金額 - 抽成 - 不可報銷成本 + 獎金 - 退款/抽成追回 (+違約金)。口頭成交只算預估, 不進本月收入。"
        case .freelancer:
            return "淨收入 = 案件總額 - 平台抽成 - 不可報銷成本 - 扣繳預估。訂金/里程碑/尾款是收款進度, 用已收金額追蹤。"
        case .hourly:
            return "本班收入可由時薪、工時、休息扣除和加班倍率試算後套用, 也可直接改金額。"
        case .dailyWage:
            return "本次收入可由日薪、天數、半天、加班和津貼試算, 預支會先扣掉。"
        case .monthlySalary:
            return "實領金額可由底薪、津貼、加班費、獎金扣掉勞健保等扣款試算後套用。"
        case .owner:
            return "淨利 = 營收 - 進貨成本 - 房租 - 人事 - 水電雜支 - 稅預留 - 抽成。老闆提領另外記, 不從淨利再扣一次。"
        case .delivery:
            return "淨收入 = 接單收入 + 尖峰獎勵 - 平台抽成 - 油錢 - 車耗保養。"
        case .creator:
            return "淨收入 = 平台分潤 + 抖內 + 業配 + 訂閱收入 - 平台抽成 - 不可報銷成本。"
        case .investment:
            return "淨收入 = 股息/租金/利息總額 - 預扣稅 - 不可報銷成本。"
        case .retired:
            return "領取總額可由各來源加總試算後套用。"
        case .student:
            return "收入總額可由打工、零用錢、獎學金加總試算; 每月預算是參考, 不算收入。"
        case .homemaker:
            return "淨額 = 預算總額 - 已支出, 代表這個月還剩多少家庭預算。"
        case .publicServant:
            return "實領金額可由薪俸、加給、考績獎金扣掉公保退撫等扣款試算後套用。"
        case .onePersonCompany:
            return "公司淨額 = 公司營收 - 公司支出 - 營業稅預留 - 抽成。給自己薪水/提領另外記, 公司錢和個人錢分開看。"
        case .publicRelations:
            return "淨收入 = 每班收入 + 小費 - 扣款/罰款。列表低調顯示, 不露標題和備註。"
        }
    }

    /// 各模式專屬快速新增欄位 (清單驅動 UI)。
    var fieldDefinitions: [IncomeFieldDefinition] {
        switch self {
        case .sales:
            return [
                .money("bonus", "獎金/達標獎勵", role: .addition),
                .money("refund", "退款金額", role: .deduction),
                .money("clawback", "抽成追回", role: .deduction),
                .text("followUp", "跟進備註", placeholder: "例如 下週再確認報價"),
            ]
        case .freelancer:
            return [
                .money("quote", "報價金額"),
                .money("deposit", "訂金"),
                .money("milestone", "里程碑款"),
                .money("finalPayment", "尾款"),
                .money("revisionExtra", "修改加收"),
                .percent("withholdingRate", "扣繳率預估"),
                .money("withholding", "扣繳金額預估", role: .deduction),
                .text("revisionNote", "修改次數備註", placeholder: "例如 含 2 次修改"),
            ]
        case .hourly:
            return [
                .money("hourlyRate", "時薪"),
                .number("workHours", "工時", unit: "小時"),
                .number("breakHours", "休息扣除", unit: "小時"),
                .number("overtimeHours", "加班工時", unit: "小時"),
                .number("overtimeMultiplier", "加班倍率", placeholder: "例如 1.34"),
                .money("nightAllowance", "夜班/假日津貼"),
                .text("clockNote", "打卡備註", placeholder: "例如 18:00-23:00"),
            ]
        case .dailyWage:
            return [
                .money("dailyRate", "日薪"),
                .number("workDays", "工作天數", unit: "天"),
                .number("halfDays", "半天天數", unit: "天"),
                .money("overtimePay", "加班費"),
                .money("mealTransport", "餐費/交通津貼"),
                .money("advance", "預支扣除"),
                .number("noWorkDays", "天氣/停工天數", unit: "天"),
                .text("payCycle", "發薪週期", placeholder: "週領/雙週領/月領"),
            ]
        case .monthlySalary:
            return [
                .money("baseSalary", "底薪"),
                .money("allowances", "津貼 (伙食/交通/職務)"),
                .money("overtimePay", "加班費"),
                .money("bonus", "績效/年終獎金"),
                .money("deductions", "扣款 (勞健保/勞退自提/請假)"),
                .text("paySlipNote", "薪資單備註"),
            ]
        case .owner:
            return [
                .money("cogs", "進貨成本", role: .deduction),
                .money("rent", "房租", role: .deduction),
                .money("wages", "人事薪資", role: .deduction),
                .money("utilities", "水電雜支", role: .deduction),
                .money("taxReserve", "稅預留", role: .deduction),
                .money("ownerDraw", "老闆提領 (不扣淨利)"),
            ]
        case .delivery:
            return [
                .money("peakBonus", "尖峰獎勵", role: .addition),
                .money("fuel", "油錢/充電", role: .deduction),
                .money("vehicle", "車耗保養", role: .deduction),
                .number("onlineHours", "上線時數", unit: "小時"),
            ]
        case .creator:
            return [
                .money("donations", "抖內/打賞", role: .addition),
                .money("sponsored", "業配收入", role: .addition),
                .money("subscriptions", "訂閱收入", role: .addition),
                .text("contentNote", "內容備註", placeholder: "例如 影片/直播主題"),
            ]
        case .investment:
            return [
                .money("dividend", "股息"),
                .money("rentIncome", "租金"),
                .money("interest", "利息"),
                .money("taxWithheld", "預扣稅", role: .deduction),
                .text("sourceType", "來源類型", placeholder: "股息/租金/利息"),
            ]
        case .retired:
            return [
                .money("pension", "退休金"),
                .money("laborAnnuity", "勞保年金"),
                .money("interest", "利息"),
                .money("otherSource", "其他來源"),
            ]
        case .student:
            return [
                .money("partTime", "打工收入"),
                .money("allowance", "零用錢"),
                .money("scholarship", "獎學金"),
                .money("monthlyBudget", "每月預算 (參考)"),
            ]
        case .homemaker:
            return [
                .money("livingAllowance", "生活費"),
                .money("otherBudget", "其他家庭預算"),
                .money("spent", "已支出", role: .deduction),
                .text("budgetNote", "預算備註", placeholder: "例如 含水電瓦斯"),
            ]
        case .publicServant:
            return [
                .money("baseSalary", "薪俸"),
                .money("allowances", "加給"),
                .money("performanceBonus", "考績獎金"),
                .money("deductions", "扣款 (公保/退撫)"),
                .text("retirementNote", "退休制度備註"),
            ]
        case .onePersonCompany:
            return [
                .money("expenses", "公司支出", role: .deduction),
                .money("taxReserve", "營業稅預留", role: .deduction),
                .money("selfSalary", "給自己薪水/提領 (不扣公司淨額)"),
                .money("invoiceAmount", "開票金額"),
                .text("invoiceNote", "發票備註", placeholder: "例如 已開立/待開立"),
            ]
        case .publicRelations:
            return [
                .money("tips", "小費", role: .addition),
                .money("deductions", "扣款/罰款", role: .deduction),
                .text("payMethod", "收款方式", placeholder: "現金/轉帳/混合"),
            ]
        }
    }

    /// 依專屬欄位試算「金額」欄位的值; 0 表示此模式金額直接輸入, 不試算。
    /// 加項/扣款欄位不含在試算內, 它們在淨收入計算時另外加減, 避免重複計算。
    func suggestedAmount(extra: [String: Double]) -> Double {
        func v(_ key: String) -> Double { IncomeMoney.clamped(extra[key] ?? 0) }
        let raw: Double
        switch self {
        case .freelancer:
            raw = v("quote") + v("revisionExtra")
        case .hourly:
            let multiplier = v("overtimeMultiplier") > 0 ? v("overtimeMultiplier") : 1
            let regular = max(v("workHours") - v("breakHours"), 0)
            raw = v("hourlyRate") * regular
                + v("hourlyRate") * multiplier * v("overtimeHours")
                + v("nightAllowance")
        case .dailyWage:
            raw = v("dailyRate") * v("workDays")
                + v("dailyRate") * 0.5 * v("halfDays")
                + v("overtimePay") + v("mealTransport") - v("advance")
        case .monthlySalary, .publicServant:
            raw = v("baseSalary") + v("allowances")
                + v("overtimePay") + v("performanceBonus") + v("bonus")
                - v("deductions")
        case .investment:
            raw = v("dividend") + v("rentIncome") + v("interest")
        case .retired:
            raw = v("pension") + v("laborAnnuity") + v("interest") + v("otherSource")
        case .student:
            raw = v("partTime") + v("allowance") + v("scholarship")
        case .homemaker:
            raw = v("livingAllowance") + v("otherBudget")
        case .sales, .owner, .delivery, .creator, .onePersonCompany, .publicRelations:
            raw = 0
        }
        return IncomeMoney.clamped(raw)
    }
}

// MARK: - 專屬欄位定義

enum IncomeFieldKind {
    case money
    case number
    case percent
    case text
}

/// 欄位在淨收入計算中的角色。
enum IncomeFieldRole {
    case info       // 只記錄/試算用, 不直接加減淨收入
    case addition   // 加進淨收入 (例如小費、抖內)
    case deduction  // 從淨收入扣除 (例如油錢、公司支出)
}

struct IncomeFieldDefinition: Identifiable {
    let key: String
    let title: String
    let kind: IncomeFieldKind
    let role: IncomeFieldRole
    let placeholder: String
    let unit: String

    var id: String { key }

    static func money(_ key: String, _ title: String, role: IncomeFieldRole = .info) -> IncomeFieldDefinition {
        IncomeFieldDefinition(key: key, title: title, kind: .money, role: role, placeholder: "NT$", unit: "")
    }

    static func number(_ key: String, _ title: String, unit: String = "", placeholder: String = "") -> IncomeFieldDefinition {
        IncomeFieldDefinition(key: key, title: title, kind: .number, role: .info, placeholder: placeholder, unit: unit)
    }

    static func percent(_ key: String, _ title: String) -> IncomeFieldDefinition {
        IncomeFieldDefinition(key: key, title: title, kind: .percent, role: .info, placeholder: "%", unit: "%")
    }

    static func text(_ key: String, _ title: String, placeholder: String = "") -> IncomeFieldDefinition {
        IncomeFieldDefinition(key: key, title: title, kind: .text, role: .info, placeholder: placeholder, unit: "")
    }
}

// MARK: - 狀態列舉

enum IncomeDealStatus: String, Codable, CaseIterable, Identifiable {
    case verbal     // 口頭成交
    case confirmed  // 確定
    case breached   // 違約
    case returned   // 已退貨

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .verbal: return "口頭成交"
        case .confirmed: return "確定"
        case .breached: return "違約"
        case .returned: return "已退貨"
        }
    }
}

enum IncomePaymentStatus: String, Codable, CaseIterable, Identifiable {
    case paid     // 已收款
    case pending  // 待收款
    case partial  // 部分收款

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .paid: return "已收款"
        case .pending: return "待收款"
        case .partial: return "部分收款"
        }
    }
}

/// 抽成方式: 階梯抽成簡化為「百分比+固定」。
enum IncomeCommissionMethod: String, Codable, CaseIterable, Identifiable {
    case none
    case percentage
    case fixed
    case percentagePlusFixed

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .none: return "無抽成"
        case .percentage: return "百分比"
        case .fixed: return "固定金額"
        case .percentagePlusFixed: return "百分比+固定"
        }
    }

    var usesRate: Bool { self == .percentage || self == .percentagePlusFixed }
    var usesFixed: Bool { self == .fixed || self == .percentagePlusFixed }
}

enum IncomeReimbursementStatus: String, Codable, CaseIterable, Identifiable {
    case none         // 無可報銷成本
    case pending      // 待報銷
    case reimbursed   // 已報銷
    case rejected     // 未核准

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .none: return "無"
        case .pending: return "待報銷"
        case .reimbursed: return "已報銷"
        case .rejected: return "未核准"
        }
    }
}

// MARK: - 通用收入紀錄

struct IncomeEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var identity: IncomeIdentity
    var date = Date()
    /// 標題/品項, 例如 手環、電腦使用時間。
    var title: String = ""
    var quantity: Double = 1
    /// 單位, 例如 個/小時/天/單/班。
    var unit: String = "個"
    /// 金額 (成交金額/營收/實領等, 依模式 amountLabel)。
    var amount: Double = 0
    var commissionMethod: IncomeCommissionMethod = .none
    /// 抽成百分比, 10 代表 10%。
    var commissionRate: Double = 0
    var commissionFixed: Double = 0
    /// 手動覆寫抽成金額; nil 時依抽成方式自動計算。
    var commissionAmountOverride: Double?
    /// 可報銷成本 (不扣淨收入, 追蹤報銷狀態)。
    var costReimbursable: Double = 0
    /// 不可報銷成本 (扣淨收入)。
    var costNonReimbursable: Double = 0
    var reimbursementStatus: IncomeReimbursementStatus = .none
    var status: IncomeDealStatus = .confirmed
    /// 違約金 (對方違約時計入收入)。
    var breachPenalty: Double = 0
    var paymentStatus: IncomePaymentStatus = .pending
    /// 已收金額 (部分收款時填; 已收款且為 0 時視同全額收到)。
    var receivedAmount: Double = 0
    var client: String = ""
    /// 平台/公司。
    var platform: String = ""
    var note: String = ""
    /// 收款/跟進/交案/發薪/結算/到帳日 (名稱依模式 dueDateLabel)。
    var dueDate: Date?
    /// 模式專屬數值欄位, key 對應 IncomeFieldDefinition.key。
    var extraNumbers: [String: Double] = [:]
    /// 模式專屬文字欄位。
    var extraTexts: [String: String] = [:]
    var createdAt = Date()
    var updatedAt = Date()

    init(identity: IncomeIdentity) {
        self.identity = identity
        self.unit = identity.defaultUnit
    }

    // MARK: 顯示

    /// 例如「手環*3個」「電腦使用時間*3小時」; 數量為 1 時只顯示標題。
    var displayTitle: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = name.isEmpty ? identity.defaultTitle : name
        if quantity > 0, quantity != 1, !unit.isEmpty {
            return "\(base)*\(IncomeMoney.quantityText(quantity))\(unit)"
        }
        return base
    }

    /// 低調模式在列表用的標題, 不露品項內容。
    var listTitle: String {
        identity.isDiscreet ? identity.defaultTitle : displayTitle
    }

    // MARK: 計算

    /// 抽成金額 (手動覆寫優先)。
    var commissionAmount: Double {
        if let override = commissionAmountOverride { return override }
        var total = 0.0
        if commissionMethod.usesRate { total += amount * commissionRate / 100 }
        if commissionMethod.usesFixed { total += commissionFixed }
        return total
    }

    /// 專屬加項欄位總和 (小費、抖內、尖峰獎勵等)。
    var identityAdditions: Double {
        identity.fieldDefinitions
            .filter { $0.role == .addition }
            .reduce(0) { $0 + (extraNumbers[$1.key] ?? 0) }
    }

    /// 專屬扣款欄位總和 (油錢、公司支出、扣款等)。
    var identityDeductions: Double {
        identity.fieldDefinitions
            .filter { $0.role == .deduction }
            .reduce(0) { $0 + (extraNumbers[$1.key] ?? 0) }
    }

    /// 是否計入本月收入 (口頭成交與已退貨不計; 違約只計違約金)。
    var countsTowardIncome: Bool { status == .confirmed || status == .breached }

    /// 計入收入的總額 (違約時成交金額不計, 只計違約金)。
    var grossIncome: Double {
        switch status {
        case .confirmed: return amount + identityAdditions
        case .breached: return breachPenalty
        case .verbal, .returned: return 0
        }
    }

    /// 口頭成交的預估金額 (不進本月收入, 另外顯示)。
    var verbalEstimate: Double {
        status == .verbal ? amount + identityAdditions : 0
    }

    /// 淨收入 = 金額 - 抽成 - 不可報銷成本 - 專屬扣款 + 專屬加項 + 違約金。
    /// 口頭成交/已退貨回傳 0 (預估看 verbalEstimate)。
    var netIncome: Double {
        switch status {
        case .confirmed:
            return amount + identityAdditions - commissionAmount
                - costNonReimbursable - identityDeductions
        case .breached:
            return breachPenalty - costNonReimbursable - identityDeductions
        case .verbal, .returned:
            return 0
        }
    }

    /// 實際已收金額 (已收款但沒填已收金額時視同全額收到)。
    var effectiveReceived: Double {
        guard countsTowardIncome else { return 0 }
        if paymentStatus == .paid, receivedAmount <= 0 {
            return max(netIncome, 0)
        }
        return receivedAmount
    }

    /// 待收款金額。
    var pendingAmount: Double {
        guard countsTowardIncome, paymentStatus != .paid else { return 0 }
        return max(max(netIncome, 0) - receivedAmount, 0)
    }

    var isOverdue: Bool {
        guard pendingAmount > 0, let dueDate else { return false }
        return dueDate < Calendar.current.startOfDay(for: Date())
    }

    /// 待報銷金額。
    var pendingReimbursement: Double {
        reimbursementStatus == .pending ? costReimbursable : 0
    }

    /// 儲存前把所有數值夾到安全範圍 (見 IncomeMoney.maxAmount),
    /// 避免貼上超大數字或舊資料讓格式化/加總溢位閃退。
    func sanitized() -> IncomeEntry {
        var copy = self
        copy.quantity = IncomeMoney.clamped(quantity)
        copy.amount = IncomeMoney.clamped(amount)
        copy.commissionRate = IncomeMoney.clamped(commissionRate)
        copy.commissionFixed = IncomeMoney.clamped(commissionFixed)
        copy.commissionAmountOverride = commissionAmountOverride.map(IncomeMoney.clamped)
        copy.costReimbursable = IncomeMoney.clamped(costReimbursable)
        copy.costNonReimbursable = IncomeMoney.clamped(costNonReimbursable)
        copy.breachPenalty = IncomeMoney.clamped(breachPenalty)
        copy.receivedAmount = IncomeMoney.clamped(receivedAmount)
        copy.extraNumbers = extraNumbers.mapValues(IncomeMoney.clamped)
        return copy
    }

    func extraNumber(_ key: String) -> Double { extraNumbers[key] ?? 0 }
    func extraText(_ key: String) -> String { extraTexts[key] ?? "" }
}

// MARK: - 設定 (模組開關 + 多選身分 + 月目標)

struct IncomeSettings: Codable, Equatable {
    /// 模組是否啟用; 預設不啟用, 簡單記帳優先。
    var isEnabled: Bool = false
    /// 已選身分模式 (可多選)。
    var identities: [IncomeIdentity] = []
    /// 本月淨收入目標, 0 表示不設定 (業務達標進度用)。
    var monthlyTarget: Double = 0

    static func load() -> IncomeSettings {
        guard let data = UserDefaults.standard.data(forKey: IncomeFeature.settingsKey),
              let decoded = try? JSONDecoder().decode(IncomeSettings.self, from: data)
        else { return IncomeSettings() }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: IncomeFeature.settingsKey)
        }
    }
}

// MARK: - 彙總

struct IncomeSummary {
    var identity: IncomeIdentity?
    var entryCount: Int = 0
    /// 本月總收入 (計入收入的總額, 含違約金)。
    var gross: Double = 0
    /// 本月淨收入。
    var net: Double = 0
    var received: Double = 0
    /// 待收款總額。
    var pending: Double = 0
    var overdueCount: Int = 0
    /// 口頭成交預估 (不進收入)。
    var verbalEstimate: Double = 0
    var pendingReimbursement: Double = 0
    /// 有收入紀錄的天數。
    var activeDays: Int = 0
    var bestDay: (date: Date, net: Double)?
    var worstDay: (date: Date, net: Double)?

    /// 平均日收 (以有紀錄天數計)。
    var averageDailyNet: Double {
        activeDays > 0 ? net / Double(activeDays) : 0
    }
}

enum IncomeReportDimension: String, CaseIterable, Identifiable {
    case item
    case platform
    case client

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .item: return "依品項"
        case .platform: return "依平台/公司"
        case .client: return "依客戶"
        }
    }
}

struct IncomeReportRow: Identifiable {
    let name: String
    var count: Int = 0
    var gross: Double = 0
    var net: Double = 0
    var pending: Double = 0
    var id: String { name }
}

struct IncomeDayTotal: Identifiable {
    let date: Date
    var entries: [IncomeEntry] = []
    var id: Date { date }
    var net: Double { entries.reduce(0) { $0 + $1.netIncome } }
    var gross: Double { entries.reduce(0) { $0 + $1.grossIncome } }
}

// MARK: - Store

final class IncomeStore: ObservableObject {
    static let shared = IncomeStore()

    @Published var entries: [IncomeEntry] = [] { didSet { saveEntries() } }
    @Published var settings: IncomeSettings = IncomeSettings() { didSet { settings.save() } }

    private var isLoading = false

    init() {
        isLoading = true
        settings = IncomeSettings.load()
        if let data = UserDefaults.standard.data(forKey: IncomeFeature.entriesKey),
           let decoded = try? JSONDecoder().decode([IncomeEntry].self, from: data) {
            entries = decoded
        }
        isLoading = false
    }

    private func saveEntries() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: IncomeFeature.entriesKey)
        }
    }

    // MARK: 設定操作

    func setEnabled(_ enabled: Bool) {
        settings.isEnabled = enabled
    }

    func toggleIdentity(_ identity: IncomeIdentity) {
        if let index = settings.identities.firstIndex(of: identity) {
            settings.identities.remove(at: index)
        } else {
            settings.identities.append(identity)
            // 保持 IncomeIdentity.allCases 的順序, 顯示穩定。
            settings.identities.sort {
                (IncomeIdentity.allCases.firstIndex(of: $0) ?? 0)
                    < (IncomeIdentity.allCases.firstIndex(of: $1) ?? 0)
            }
        }
    }

    func isSelected(_ identity: IncomeIdentity) -> Bool {
        settings.identities.contains(identity)
    }

    // MARK: 紀錄操作

    func add(_ entry: IncomeEntry) {
        entries.append(entry.sanitized())
    }

    func update(_ entry: IncomeEntry) {
        var updated = entry.sanitized()
        updated.updatedAt = Date()
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = updated
        } else {
            entries.append(updated)
        }
    }

    func delete(_ entry: IncomeEntry) {
        entries.removeAll { $0.id == entry.id }
    }

    // MARK: 查詢與計算

    func entries(inMonthOf month: Date, identity: IncomeIdentity? = nil) -> [IncomeEntry] {
        let calendar = Calendar.current
        return entries
            .filter { calendar.isDate($0.date, equalTo: month, toGranularity: .month) }
            .filter { identity == nil || $0.identity == identity }
            .sorted { $0.date > $1.date }
    }

    /// 某模式 (identity 為 nil 時為全部合併) 在某月的彙總:
    /// 本月總收入/淨收入/平均日收/待收款總額都在 IncomeSummary 裡。
    func summary(inMonthOf month: Date, identity: IncomeIdentity? = nil) -> IncomeSummary {
        let monthEntries = entries(inMonthOf: month, identity: identity)
        var result = IncomeSummary(identity: identity)
        result.entryCount = monthEntries.count
        result.gross = monthEntries.reduce(0) { $0 + $1.grossIncome }
        result.net = monthEntries.reduce(0) { $0 + $1.netIncome }
        result.received = monthEntries.reduce(0) { $0 + $1.effectiveReceived }
        result.pending = monthEntries.reduce(0) { $0 + $1.pendingAmount }
        result.overdueCount = monthEntries.filter(\.isOverdue).count
        result.verbalEstimate = monthEntries.reduce(0) { $0 + $1.verbalEstimate }
        result.pendingReimbursement = monthEntries.reduce(0) { $0 + $1.pendingReimbursement }

        let days = dailyTotals(inMonthOf: month, identity: identity)
            .filter { day in day.entries.contains { $0.countsTowardIncome } }
        result.activeDays = days.count
        result.bestDay = days.max { $0.net < $1.net }.map { (date: $0.date, net: $0.net) }
        result.worstDay = days.min { $0.net < $1.net }.map { (date: $0.date, net: $0.net) }
        return result
    }

    /// 每日收入 (依日期由新到舊分組)。
    func dailyTotals(inMonthOf month: Date, identity: IncomeIdentity? = nil) -> [IncomeDayTotal] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: entries(inMonthOf: month, identity: identity)) {
            calendar.startOfDay(for: $0.date)
        }
        return grouped
            .map { IncomeDayTotal(date: $0.key, entries: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.date > $1.date }
    }

    /// 報表: 依品項/平台/客戶彙總 (低調模式不露品項與客戶名)。
    func report(inMonthOf month: Date, by dimension: IncomeReportDimension,
                identity: IncomeIdentity? = nil) -> [IncomeReportRow] {
        var rows: [String: IncomeReportRow] = [:]
        for entry in entries(inMonthOf: month, identity: identity) {
            let rawName: String
            switch dimension {
            case .item:
                rawName = entry.identity.isDiscreet ? entry.identity.defaultTitle : entry.displayTitle
            case .platform:
                rawName = entry.platform.trimmingCharacters(in: .whitespacesAndNewlines)
            case .client:
                rawName = entry.identity.isDiscreet
                    ? "" : entry.client.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let name = rawName.isEmpty ? "(未填)" : rawName
            var row = rows[name] ?? IncomeReportRow(name: name)
            row.count += 1
            row.gross += entry.grossIncome
            row.net += entry.netIncome
            row.pending += entry.pendingAmount
            rows[name] = row
        }
        return rows.values.sorted { $0.net > $1.net }
    }

    /// 全部待收款 (不限月份, 逾期的排前面)。
    var pendingEntries: [IncomeEntry] {
        entries
            .filter { $0.pendingAmount > 0 }
            .sorted {
                if $0.isOverdue != $1.isOverdue { return $0.isOverdue }
                return ($0.dueDate ?? $0.date) < ($1.dueDate ?? $1.date)
            }
    }
}

// MARK: - 金額格式化

enum IncomeMoney {
    /// 單筆金額上限: NT$ 9,999 億。超過視為誤輸入夾住,
    /// 避免超大數字讓 Int 轉換/加總溢位閃退;正常收入遠低於此。
    static let maxAmount: Double = 999_999_999_999

    /// 非有限值 (inf/nan) 回 0,其餘夾在 -maxAmount...maxAmount。
    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, -maxAmount), maxAmount)
    }

    /// NT$ 千分位, 整數不顯示小數, 負數顯示 -NT$。
    static func text(_ value: Double) -> String {
        let safe = clamped(value)
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        formatter.maximumFractionDigits = safe == safe.rounded() ? 0 : 2
        formatter.minimumFractionDigits = 0
        let number = formatter.string(from: NSNumber(value: abs(safe))) ?? "0"
        return safe < 0 ? "-NT$\(number)" : "NT$\(number)"
    }

    /// 數量顯示: 3 -> "3", 2.5 -> "2.5"。不用 Int() 轉換,大數字不閃退。
    static func quantityText(_ value: Double) -> String {
        let safe = clamped(value)
        if safe == safe.rounded() {
            return String(format: "%.0f", safe)
        }
        var text = String(format: "%.2f", safe)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// 輸入框用的數字文字: 0 顯示空白, 讓 placeholder 露出來。
    static func inputText(_ value: Double) -> String {
        value == 0 ? "" : quantityText(value)
    }
}
