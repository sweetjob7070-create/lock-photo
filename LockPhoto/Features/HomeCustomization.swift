import SwiftUI
import UIKit

// MARK: - 首頁客製化
//
// 設定只存在本機 UserDefaults (key: noah.home.config.v1)，JSON 編碼。
// 原則：隱藏只是首頁不顯示，資料完全不動；「設定」固定顯示，
// 不然使用者把設定藏起來就找不到地方改回來。
// 敏感小卡 (經期/結餘) 預設不顯示，必須由使用者在 HomeEditView 主動打開。

// MARK: 功能清單

/// 首頁全部功能，宣告順序就是預設顯示順序：
/// 習慣養成、姨媽來了、時光手帳、今日片段、天天記帳、購物清單、庫存盤點、載具條碼、整理相簿、設定
enum HomeFeature: String, CaseIterable, Codable, Identifiable {
    case habit
    case period
    case notes
    case diary
    case expense
    case shopping
    case inventory
    case carrier
    case album
    case milestones
    case subscriptions
    case beautify
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .habit: return "習慣養成"
        case .period: return "姨媽來了"
        case .notes: return "時光手帳"
        case .diary: return "今日片段"
        case .expense: return "天天記帳"
        case .shopping: return "購物清單"
        case .inventory: return "庫存盤點"
        case .carrier: return "載具條碼"
        case .album: return "整理相簿"
        case .milestones: return "倒數紀念"
        case .subscriptions: return "訂閱管理"
        case .beautify: return "美化小工具"
        case .settings: return "設定"
        }
    }

    var systemImage: String {
        switch self {
        case .habit: return "checkmark.seal.fill"
        case .period: return "moon.stars.fill"
        case .notes: return "calendar.day.timeline.left"
        case .diary: return "book.pages.fill"
        case .expense: return "wallet.bifold.fill"
        case .shopping: return "basket.fill"
        case .inventory: return "archivebox.fill"
        case .carrier: return "barcode"
        case .album: return "photo.stack.fill"
        case .milestones: return "hourglass"
        case .subscriptions: return "repeat.circle.fill"
        case .beautify: return "wand.and.stars"
        case .settings: return "gearshape.fill"
        }
    }

    /// 第一次啟動挑選頁和編輯頁的一句話說明
    var subtitle: String {
        switch self {
        case .habit: return "每天打卡，慢慢養成"
        case .period: return "經期紀錄與預測"
        case .notes: return "記事、提醒與行事曆"
        case .diary: return "每天一頁，照片和文字"
        case .expense: return "記帳，裡面有薪水計算"
        case .shopping: return "要買的東西先記下來"
        case .inventory: return "家裡有什麼，一看就知道"
        case .carrier: return "發票載具條碼放鎖定畫面"
        case .album: return "整理相簿，找重複和截圖"
        case .milestones: return "紀念日與倒數"
        case .subscriptions: return "訂閱金額與扣款提醒"
        case .beautify: return "鎖屏、動態島、桌布與圖示"
        case .settings: return "調整首頁和 App 設定"
        }
    }

    /// 可以上鎖的功能：今日片段本身可鎖；天天記帳裡面的薪水計算可鎖
    var isLockable: Bool {
        self == .diary || self == .expense
    }

    /// 挑選/編輯頁顯示的「可上鎖」標籤文字，不可鎖時為 nil
    var lockBadgeText: String? {
        isLockable ? "可上鎖" : nil
    }

    /// 設定固定顯示，不可以隱藏 (藏了就找不到地方改回來)
    var canHide: Bool {
        self != .settings
    }

    static var defaultOrder: [HomeFeature] { allCases }
}

// MARK: 首頁卡片大小與樣式

enum HomeCardSize: String, Codable, CaseIterable {
    case tiny
    case small
    case medium
    case xlarge

    var title: String {
        switch self {
        case .tiny: return "特小"
        case .small: return "小"
        case .medium: return "中"
        case .xlarge: return "大"
        }
    }

    /// 格子制:小=1格、中=2格寬、大=4格(2x2)、特小=小卡一半高
    var widthUnits: Int { self == .medium || self == .xlarge ? 2 : 1 }
    var heightUnits: Double {
        switch self {
        case .tiny: return 0.5
        case .small, .medium: return 1
        case .xlarge: return 2
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        // 舊版 large=占整列,對應新版中(2格寬);不要變成新的大(2x2)
        self = raw == "large" ? .medium : (HomeCardSize(rawValue: raw) ?? .small)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

enum HomeCardStyle: String, Codable, CaseIterable {
    case brownFrame
    case white
    var title: String { self == .brownFrame ? "咖色框" : "白底" }
    /// 滿版底色:深色提亮與 App 背景 #171210 區隔,淺色維持原色。
    var fillColor: Color {
        self == .brownFrame ? Theme.homeCardFrameFill : Theme.homeCardWhiteFill
    }
    /// 邊框:咖色框維持 Theme.pink;白底深色改 #6B5540 明顯邊框。
    var borderColor: Color {
        self == .brownFrame ? Theme.pink : Theme.homeCardWhiteBorder
    }
    /// 卡內圖片去背底色 (載具卡):淺色原 cream 不變,深色同卡片填色。
    var imageBackdropColor: Color {
        self == .brownFrame ? Theme.homeCardFrameFill : Theme.homeCardWhiteImageBackdrop
    }
}

struct HomeCardLayout: Codable, Equatable {
    var size: HomeCardSize
    var style: HomeCardStyle

    init(size: HomeCardSize, style: HomeCardStyle) {
        self.size = size
        self.style = style
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        size = try container.decodeIfPresent(HomeCardSize.self, forKey: .size) ?? .small
        style = try container.decodeIfPresent(HomeCardStyle.self, forKey: .style) ?? .white
    }
}

struct HomeCardInstance: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var feature: HomeFeature
    var layout: HomeCardLayout
    /// 自訂空位:占一格不顯示卡,讓卡片位置可自由留空。
    var isSpacer: Bool = false

    init(id: UUID = UUID(), feature: HomeFeature,
         layout: HomeCardLayout, isSpacer: Bool = false) {
        self.id = id
        self.feature = feature
        self.layout = layout
        self.isSpacer = isSpacer
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        feature = try container.decodeIfPresent(
            HomeFeature.self, forKey: .feature) ?? .habit
        layout = try container.decodeIfPresent(
            HomeCardLayout.self, forKey: .layout)
            ?? HomeCardLayout(size: .small, style: .white)
        isSpacer = try container.decodeIfPresent(
            Bool.self, forKey: .isSpacer) ?? false
    }
}

/// 關掉某功能時暫存它的首頁卡(連同原本位置),
/// 重新打開時原樣放回,多張卡/大小樣式/位置都不遺失。
struct HiddenHomeCard: Codable, Equatable {
    var card: HomeCardInstance
    var index: Int

    init(card: HomeCardInstance, index: Int) {
        self.card = card
        self.index = index
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        card = try container.decode(HomeCardInstance.self, forKey: .card)
        index = try container.decodeIfPresent(Int.self, forKey: .index) ?? 0
    }
}

// MARK: 設定 model

struct HomeConfig: Codable, Equatable {
    /// 全部功能的排列順序 (含隱藏的)，陣列順序就是首頁順序
    var orderedFeatures: [HomeFeature] = HomeFeature.defaultOrder
    /// 目前隱藏的功能 (只是不顯示，資料不刪)
    var hiddenFeatures: Set<HomeFeature> = []
    /// 第一次啟動挑選頁是否已完成
    var hasCompletedFirstLaunch: Bool = false
    /// 敏感小卡：經期資訊放首頁。預設關閉，需使用者主動 opt-in
    var showPeriodCardOnHome: Bool = false
    /// 敏感小卡：記帳結餘放首頁。預設關閉，需使用者主動 opt-in
    var showBalanceCardOnHome: Bool = false
    /// 底下快捷列中間三個 (左主頁、右設定固定),使用者自己設定
    var shortcutFeatures: [HomeFeature] = [.habit, .carrier, .expense]
    /// 每個功能的首頁卡大小與樣式,自由組合
    var cardLayouts: [String: HomeCardLayout] = [:]
    /// 底下快捷列「主頁」放中間 (true) 或最左邊 (false)
    var homeShortcutCentered: Bool = false
    /// 首頁卡片實例:同功能可無限張。nil=舊版尚未遷移。
    var cards: [HomeCardInstance]? = nil
    /// 關掉功能時暫存的卡片,重新打開原樣放回(見 HiddenHomeCard)。
    var hiddenCards: [HiddenHomeCard] = []

    init() {}

    init(from decoder: Decoder) throws {
        // 容錯解碼:任何單一欄位壞掉/未知值都用安全預設,絕不整份失敗閃退或遺失設定。
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func lossyFeatures(_ key: CodingKeys) -> [HomeFeature]? {
            guard let raw = try? container.decodeIfPresent([String].self, forKey: key)
            else { return nil }
            return raw.compactMap { HomeFeature(rawValue: $0) }
        }
        orderedFeatures = lossyFeatures(.orderedFeatures) ?? HomeFeature.defaultOrder
        hiddenFeatures = Set(lossyFeatures(.hiddenFeatures) ?? [])
        hasCompletedFirstLaunch = (try? container.decodeIfPresent(
            Bool.self, forKey: .hasCompletedFirstLaunch)) ?? false
        showPeriodCardOnHome = (try? container.decodeIfPresent(
            Bool.self, forKey: .showPeriodCardOnHome)) ?? false
        showBalanceCardOnHome = (try? container.decodeIfPresent(
            Bool.self, forKey: .showBalanceCardOnHome)) ?? false
        shortcutFeatures = lossyFeatures(.shortcutFeatures) ?? [.habit, .carrier, .expense]
        cardLayouts = (try? container.decodeIfPresent(
            [String: HomeCardLayout].self, forKey: .cardLayouts)) ?? [:]
        homeShortcutCentered = (try? container.decodeIfPresent(
            Bool.self, forKey: .homeShortcutCentered)) ?? false
        if let rawCards = try? container.decodeIfPresent(
            [LossyCard].self, forKey: .cards) {
            cards = rawCards.compactMap(\.value)
        } else {
            cards = nil
        }
        if let rawHidden = try? container.decodeIfPresent(
            [LossyHiddenCard].self, forKey: .hiddenCards) {
            hiddenCards = rawHidden.compactMap(\.value)
        } else {
            hiddenCards = []
        }
    }

    private struct LossyCard: Decodable {
        let value: HomeCardInstance?
        init(from decoder: Decoder) throws {
            value = try? HomeCardInstance(from: decoder)
        }
    }

    private struct LossyHiddenCard: Decodable {
        let value: HiddenHomeCard?
        init(from decoder: Decoder) throws {
            value = try? HiddenHomeCard(from: decoder)
        }
    }

    func cardLayout(for feature: HomeFeature) -> HomeCardLayout {
        if let layout = cardLayouts[feature.rawValue] { return layout }
        return feature == .habit
            ? HomeCardLayout(size: .medium, style: .brownFrame)
            : HomeCardLayout(size: .small, style: .white)
    }

    /// 首頁實際要顯示的功能 (已排序、已濾掉隱藏)
    var visibleFeatures: [HomeFeature] {
        // 設定固定在底下快捷列最右邊,首頁不再放設定卡
        orderedFeatures.filter { $0 != .settings && !hiddenFeatures.contains($0) }
    }

    func isVisible(_ feature: HomeFeature) -> Bool {
        !hiddenFeatures.contains(feature)
    }

    /// 讀回舊設定或未來新增功能時自我修復：
    /// 去重複、補上缺少的功能 (排在最後)、設定永遠不隱藏。
    mutating func normalize() {
        var seen = Set<HomeFeature>()
        orderedFeatures = orderedFeatures.filter { seen.insert($0).inserted }
        for feature in HomeFeature.defaultOrder where !seen.contains(feature) {
            orderedFeatures.append(feature)
        }
        hiddenFeatures = hiddenFeatures.filter { $0.canHide }
        // 快捷列固定三個、不重複、不能放設定 (右邊固定是設定)
        var seenShortcuts = Set<HomeFeature>()
        shortcutFeatures = shortcutFeatures.filter {
            $0 != .settings && seenShortcuts.insert($0).inserted
        }
        for feature in HomeFeature.defaultOrder
        where shortcutFeatures.count < 3 && feature != .settings
            && !seenShortcuts.contains(feature) {
            shortcutFeatures.append(feature)
            seenShortcuts.insert(feature)
        }
        shortcutFeatures = Array(shortcutFeatures.prefix(3))
        if cards == nil {
            cards = visibleFeatures.map {
                HomeCardInstance(feature: $0, layout: cardLayout(for: $0))
            }
        }
        var seenCardIDs = Set<UUID>()
        cards = Array((cards ?? []).filter { $0.feature != .settings }
            .map { card -> HomeCardInstance in
                var card = card
                if !seenCardIDs.insert(card.id).inserted { card.id = UUID() }
                return card
            }.prefix(300))
        // 暫存的隱藏卡:只留非設定、非空位的,id 不與現有卡重複。
        hiddenCards = Array(hiddenCards
            .filter { $0.card.feature != .settings && !$0.card.isSpacer }
            .map { entry -> HiddenHomeCard in
                var entry = entry
                if !seenCardIDs.insert(entry.card.id).inserted {
                    entry.card.id = UUID()
                    seenCardIDs.insert(entry.card.id)
                }
                entry.index = max(0, entry.index)
                return entry
            }.prefix(300))
        hiddenFeatures = Set(HomeFeature.allCases.filter { f in
            f.canHide && !(cards ?? []).contains { $0.feature == f && !$0.isSpacer }
        })
    }
}

// MARK: HomeConfigStore

final class HomeConfigStore: ObservableObject {
    /// 首頁、第一次啟動挑選頁、編輯頁共用同一份
    static let shared = HomeConfigStore()
    static let storageKey = "noah.home.config.v1"

    @Published private(set) var config: HomeConfig {
        didSet { save() }
    }

    init() {
        // 啟動保護:上次啟動沒走到清除旗標(閃退),這次先把首頁卡
        // 重置成安全預設(其他設定與資料不動),保證 App 打得開。
        let crashedLastLaunch = UserDefaults.standard.bool(
            forKey: "noah.launch.inProgress")
        UserDefaults.standard.set(true, forKey: "noah.launch.inProgress")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            UserDefaults.standard.set(false, forKey: "noah.launch.inProgress")
        }
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(HomeConfig.self, from: data) {
            var loaded = decoded
            loaded.normalize()
            if crashedLastLaunch {
                loaded.cards = loaded.visibleFeatures.map {
                    HomeCardInstance(
                        feature: $0,
                        layout: HomeCardLayout(size: .tiny, style: .brownFrame))
                }
                loaded.normalize()
            }
            config = loaded
        } else {
            if let data = UserDefaults.standard.data(forKey: Self.storageKey) {
                UserDefaults.standard.set(
                    data, forKey: "noah.home.config.backup-undecodable")
            }
            var fallback = HomeConfig()
            fallback.normalize()
            config = fallback
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    // MARK: 讀取

    var orderedFeatures: [HomeFeature] { config.orderedFeatures }
    var visibleFeatures: [HomeFeature] { config.visibleFeatures }
    var hasCompletedFirstLaunch: Bool { config.hasCompletedFirstLaunch }

    /// 第一次打開 App、還沒挑選過功能時為 true，首頁應先呈現 FirstLaunchPickerView
    var needsFirstLaunchPicker: Bool { !config.hasCompletedFirstLaunch }

    var shortcutFeatures: [HomeFeature] { config.shortcutFeatures }
    var homeShortcutCentered: Bool { config.homeShortcutCentered }

    func setHomeShortcutCentered(_ centered: Bool) {
        config.homeShortcutCentered = centered
    }
    var showPeriodCardOnHome: Bool { config.showPeriodCardOnHome }
    var showBalanceCardOnHome: Bool { config.showBalanceCardOnHome }

    func isVisible(_ feature: HomeFeature) -> Bool {
        config.isVisible(feature)
    }

    func cardLayout(for feature: HomeFeature) -> HomeCardLayout {
        config.cardLayout(for: feature)
    }

    func setCardLayout(_ layout: HomeCardLayout, for feature: HomeFeature) {
        config.cardLayouts[feature.rawValue] = layout
        if let i = config.cards?.firstIndex(where: { $0.feature == feature }) {
            config.cards?[i].layout = layout
        }
    }
    var cards: [HomeCardInstance] { config.cards ?? [] }
    func addCard(feature: HomeFeature, layout: HomeCardLayout) {
        config.cards = (config.cards ?? []) + [HomeCardInstance(feature: feature, layout: layout)]
        config.hiddenFeatures.remove(feature)
    }
    func addSpacer() {
        config.cards = (config.cards ?? []) + [HomeCardInstance(
            feature: .habit,
            layout: HomeCardLayout(size: .small, style: .white),
            isSpacer: true)]
    }
    func removeCard(id: UUID) {
        config.cards?.removeAll { $0.id == id }
        syncHidden()
    }
    func setCardLayout(_ layout: HomeCardLayout, forCard id: UUID) {
        if let i = config.cards?.firstIndex(where: { $0.id == id }) {
            config.cards?[i].layout = layout
        }
    }
    func moveCard(from: Int, to: Int) {
        guard var c = config.cards, c.indices.contains(from) else { return }
        let item = c.remove(at: from)
        c.insert(item, at: max(0, min(to, c.count)))
        config.cards = c
    }
    private func syncHidden() {
        config.hiddenFeatures = Set(HomeFeature.allCases.filter { f in
            f.canHide && !cards.contains { $0.feature == f && !$0.isSpacer }
        })
    }

    // MARK: 修改

    /// 顯示/隱藏某功能。隱藏只影響首頁顯示，不刪任何資料；設定不可隱藏。
    /// 關掉時把該功能全部卡片(多張/大小樣式/位置)暫存起來,
    /// 重新打開原樣放回,不會只剩一張預設卡。
    func setVisible(_ feature: HomeFeature, _ visible: Bool) {
        guard feature.canHide else { return }
        if visible {
            config.hiddenFeatures.remove(feature)
            let stashed = config.hiddenCards
                .filter { $0.card.feature == feature }
                .sorted { $0.index < $1.index }
            if !stashed.isEmpty {
                config.hiddenCards.removeAll { $0.card.feature == feature }
                var restored = cards
                for entry in stashed {
                    restored.insert(entry.card,
                                    at: min(entry.index, restored.count))
                }
                config.cards = restored
            } else if !cards.contains(where: { $0.feature == feature && !$0.isSpacer }) {
                config.cards = cards + [HomeCardInstance(
                    feature: feature, layout: config.cardLayout(for: feature))]
            }
        } else {
            config.hiddenFeatures.insert(feature)
            // 空位卡的 feature 只是佔位值,不屬於任何功能,絕不跟著被收走。
            let removed = cards.enumerated()
                .filter { $0.element.feature == feature && !$0.element.isSpacer }
                .map { HiddenHomeCard(card: $0.element, index: $0.offset) }
            if !removed.isEmpty {
                // 與舊暫存合併(以 id 去重):隱藏期間又手動加了新卡再關掉,
                // 舊暫存的多張卡也不能被新的一張洗掉。
                let stashedIDs = Set(config.hiddenCards.map(\.card.id))
                config.hiddenCards += removed.filter {
                    !stashedIDs.contains($0.card.id)
                }
            }
            config.cards = cards.filter {
                $0.feature != feature || $0.isSpacer
            }
        }
    }

    /// List onMove 直接接這個
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        config.orderedFeatures.move(fromOffsets: source, toOffset: destination)
    }

    /// 編輯頁只列首頁功能 (不含設定),用可見清單的索引搬移。
    /// 卡片跟著新功能順序重排,但自訂空位釘在原本位置不動,
    /// 同功能多張卡保持彼此相對順序,不洗掉使用者排好的版面。
    func moveVisible(fromOffsets source: IndexSet, toOffset destination: Int) {
        var visible = config.orderedFeatures.filter { $0 != .settings }
        visible.move(fromOffsets: source, toOffset: destination)
        config.orderedFeatures = visible + [.settings]
        let order = Dictionary(uniqueKeysWithValues: visible.enumerated().map { ($1, $0) })
        // 只重排非空位卡(穩定排序:同功能多張卡相對順序不變),
        // 再依序填回非空位的格子;空位留在原索引。
        let sortedCards = cards.filter { !$0.isSpacer }.enumerated()
            .sorted {
                let left = order[$0.element.feature] ?? 99
                let right = order[$1.element.feature] ?? 99
                return left == right ? $0.offset < $1.offset : left < right
            }
            .map(\.element)
        var next = 0
        config.cards = cards.map { card in
            guard !card.isSpacer, next < sortedCards.count else { return card }
            defer { next += 1 }
            return sortedCards[next]
        }
    }

    /// 第一次啟動挑選完成：沒選的先隱藏 (資料不刪)，選好的依預設順序排前面。
    func completeFirstLaunch(selected: Set<HomeFeature>) {
        var chosen = selected
        chosen.insert(.settings) // 設定固定保留
        let visible = HomeFeature.defaultOrder.filter { chosen.contains($0) }
        let hidden = HomeFeature.defaultOrder.filter { !chosen.contains($0) }
        config.orderedFeatures = visible + hidden
        config.hiddenFeatures = Set(hidden)
        config.hasCompletedFirstLaunch = true
        config.cards = visible.filter { $0 != .settings }.map {
            HomeCardInstance(feature: $0, layout: config.cardLayout(for: $0))
        }
        config.hiddenCards = []
    }

    /// 回到預設順序與全部顯示 (敏感小卡開關和第一次啟動旗標不動)。
    /// 多張卡/空位/暫存的隱藏卡/卡片大小樣式一併重置,呼叫前必須先讓使用者確認。
    func resetOrderAndVisibility() {
        config.orderedFeatures = HomeFeature.defaultOrder
        config.hiddenFeatures = []
        config.hiddenCards = []
        config.cardLayouts = [:]
        config.cards = HomeFeature.defaultOrder.filter { $0 != .settings }.map {
            HomeCardInstance(feature: $0,
                             layout: HomeCardLayout(size: .tiny, style: .brownFrame))
        }
    }

    /// 設定底下快捷列第 index 個 (0-2)。選到已在別格的功能就兩格交換。
    func setShortcut(_ feature: HomeFeature, at index: Int) {
        guard feature != .settings,
              config.shortcutFeatures.indices.contains(index) else { return }
        if let existing = config.shortcutFeatures.firstIndex(of: feature),
           existing != index {
            config.shortcutFeatures.swapAt(existing, index)
        } else {
            config.shortcutFeatures[index] = feature
        }
    }

    func setShowPeriodCardOnHome(_ show: Bool) {
        config.showPeriodCardOnHome = show
    }

    func setShowBalanceCardOnHome(_ show: Bool) {
        config.showBalanceCardOnHome = show
    }
}

// MARK: - 共用小元件

/// 「可上鎖」標籤
struct HomeLockBadgeView: View {
    var body: some View {
        Text("可上鎖")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Theme.buttonText)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .fixedSize()
            .background(Theme.buttonFill)
            .clipShape(Capsule())
    }
}

/// 功能列的圖示+名稱+說明 (+可上鎖標籤)，挑選頁和編輯頁共用
struct HomeFeatureLabelView: View {
    let feature: HomeFeature
    var showsSubtitle: Bool = true

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: feature.systemImage)
                .font(.title3)
                .foregroundStyle(Theme.pink)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(feature.title)
                        .font(.body.bold())
                        .foregroundStyle(Theme.pink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if feature.isLockable {
                        HomeLockBadgeView()
                    }
                }
                if showsSubtitle {
                    Text(feature.subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.pink.opacity(0.75))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - 第一次啟動挑選頁

/// 第一次打開 App 時選要用哪些功能 (多選)。
/// 完成後存進 HomeConfigStore 並呼叫 onFinish，由首頁決定怎麼收掉這一頁
/// (例如 fullScreenCover 的 isPresented 綁 needsFirstLaunchPicker)。
struct FirstLaunchPickerView: View {
    @ObservedObject private var store: HomeConfigStore
    private let onFinish: (() -> Void)?

    @State private var selected: Set<HomeFeature>

    init(store: HomeConfigStore = .shared, onFinish: (() -> Void)? = nil) {
        _store = ObservedObject(wrappedValue: store)
        self.onFinish = onFinish
        // 預設全部選好，使用者把不想要的取消就好，不會一開始就少東西
        _selected = State(initialValue: Set(HomeFeature.allCases))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("先選你想用的功能")
                            .font(.title2.bold())
                            .foregroundStyle(Theme.pink)
                        Text("選好的會出現在首頁。沒選的只是先收起來，之後隨時可以在「設定」裡打開，資料不會被刪掉。標「可上鎖」的功能可以另外設密碼保護。")
                            .font(.subheadline)
                            .foregroundStyle(Theme.pink.opacity(0.85))
                    }

                    VStack(spacing: 12) {
                        ForEach(HomeFeature.allCases.filter { $0 != .settings }) { feature in
                            pickerRow(feature)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }

            Button {
                store.completeFirstLaunch(selected: selected)
                onFinish?()
            } label: {
                PinkButtonLabel(title: "就這樣開始", systemImage: "checkmark")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(Theme.cream.ignoresSafeArea())
        .tint(Theme.pink)
    }

    private func pickerRow(_ feature: HomeFeature) -> some View {
        let isSelected = selected.contains(feature)
        return Button {
            guard feature.canHide else { return } // 設定固定保留
            if isSelected {
                selected.remove(feature)
            } else {
                selected.insert(feature)
            }
        } label: {
            HStack(spacing: 12) {
                HomeFeatureLabelView(feature: feature)
                Spacer()
                if feature.canHide {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(Theme.pink.opacity(isSelected ? 1 : 0.4))
                } else {
                    Text("固定顯示")
                        .font(.caption)
                        .foregroundStyle(Theme.pink.opacity(0.75))
                }
            }
            .padding(14)
            .pinkBorderBox()
            .opacity(isSelected || !feature.canHide ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(feature.title)\(feature.isLockable ? "，可上鎖" : "")")
        .accessibilityValue(feature.canHide ? (isSelected ? "已選" : "未選") : "固定顯示")
    }
}

// MARK: - 首頁編輯頁

/// 拖曳排序 + 開關顯示/隱藏 + 敏感小卡 opt-in。
/// 放在「設定」裡面連進來即可。
struct HomeEditView: View {
    @ObservedObject private var store: HomeConfigStore
    @AppStorage(HelpTextSettings.showAllKey) private var showAllHints = false
    @State private var hintDismissed = DimHelpHintSettings.hasSeenCurrentVersion("homeEdit")
    @State private var showingResetConfirmation = false
    @State private var expandedFeatures: Set<HomeFeature> = []

    init(store: HomeConfigStore = .shared) {
        _store = ObservedObject(wrappedValue: store)
    }

    var body: some View {
        List {
            // 隱私遮蔽最上面 (2026-12-31 使用者定案)
            Section {
                Toggle(isOn: periodCardBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("在首頁遮蔽經期小卡").foregroundStyle(Theme.pink)
                        Text("例如下次經期預計日期").font(.footnote)
                            .foregroundStyle(Theme.pink.opacity(0.75))
                    }
                }.tint(Theme.buttonFill).listRowBackground(Theme.cream)
                Toggle(isOn: balanceCardBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("在首頁遮蔽結餘小卡").foregroundStyle(Theme.pink)
                        Text("例如本月收支結餘").font(.footnote)
                            .foregroundStyle(Theme.pink.opacity(0.75))
                    }
                }.tint(Theme.buttonFill).listRowBackground(Theme.cream)
            } header: {
                Text("隱私遮蔽").foregroundStyle(Theme.pink)
            } footer: {
                Text("經期和結餘是比較私人的資訊,預設遮蔽、不在首頁顯示數字。關掉遮蔽才會顯示,隨時可以再打開。")
                    .foregroundStyle(Theme.pink.opacity(0.75))
            }

            Section {
                ForEach(store.orderedFeatures.filter { $0 != .settings }) { feature in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            HomeFeatureLabelView(
                                feature: feature,
                                showsSubtitle: showAllHints || !hintDismissed)
                            Spacer()
                            if feature.canHide {
                                Toggle("", isOn: visibilityBinding(for: feature))
                                    .labelsHidden().tint(Theme.buttonFill)
                            }
                        }
                        // 大小與樣式收在該功能列底下,按了才展開
                        Button {
                            withAnimation {
                                if expandedFeatures.contains(feature) {
                                    expandedFeatures.remove(feature)
                                } else { expandedFeatures.insert(feature) }
                            }
                        } label: {
                            HStack {
                                Text("首頁卡片大小與樣式")
                                    .font(.footnote.bold())
                                Spacer()
                                Image(systemName: expandedFeatures.contains(feature)
                                      ? "chevron.up" : "chevron.down")
                            }.foregroundStyle(Theme.pink).frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if expandedFeatures.contains(feature) {
                            HomeCardStylePickerView(feature: feature)
                            Text("點小圖選大小與樣式:特小只顯示名稱,小=1格,中=2格寬,大=4格。")
                                .font(.footnote)
                                .foregroundStyle(Theme.pink.opacity(0.75))
                        }
                    }.listRowBackground(Theme.cream)
                }
                .onMove { source, destination in
                    store.moveVisible(fromOffsets: source, toOffset: destination)
                }
            } header: {
                Text("功能開關設定").foregroundStyle(Theme.pink)
            } footer: {
                Text("按住一列拖曳可以調整順序,只動這裡的顯示順序,自訂空位會留在原本位置。關掉開關只是把功能從首頁收起來,多張卡和大小樣式都會先收好,重新打開原樣放回,裡面的資料完全不會被刪掉。")
                    .foregroundStyle(Theme.pink.opacity(0.75))
            }

            Section {
                Picker("主頁位置", selection: homePositionBinding) {
                    Text("最左邊").tag(false)
                    Text("中間").tag(true)
                }.pickerStyle(.segmented).tint(Theme.buttonFill)
                    .listRowBackground(Theme.cream)
                ForEach(0..<3, id: \.self) { index in
                    Picker("快捷 \(index + 1)", selection: shortcutBinding(index)) {
                        ForEach(HomeFeature.allCases.filter { $0 != .settings }) { feature in
                            Label(feature.title, systemImage: feature.systemImage)
                                .tag(feature)
                        }
                    }.foregroundStyle(Theme.pink).listRowBackground(Theme.cream)
                }
            } header: {
                Text("底下快捷列").foregroundStyle(Theme.pink)
            } footer: {
                Text("最右邊固定是設定。主頁可以放最左邊或正中間,其餘三格在這裡自己選,長按底下快捷列也可以換。")
                    .foregroundStyle(Theme.pink.opacity(0.75))
            }

            Section {
                Button { showingResetConfirmation = true } label: {
                    Label("回到預設順序與顯示", systemImage: "arrow.counterclockwise")
                        .foregroundStyle(Theme.pink)
                }.listRowBackground(Theme.cream)
            }
        }
        .scrollContentBackground(.hidden)
        .confirmationDialog(
            "回到預設順序與顯示？",
            isPresented: $showingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("回到預設", role: .destructive) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                store.resetOrderAndVisibility()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("首頁順序、顯示/隱藏、卡片大小與樣式會回到預設，同功能多張卡和自訂空位也會被清掉。功能裡面的資料不會被刪掉。")
        }
        .creamPage(title: "首頁客製化")
        .dimHelpHint(id: "homeEdit",
            text: "開關決定功能出不出現在首頁,按住一列拖曳調整順序。關掉只是收起來,資料不會被刪掉。卡片大小與樣式點小圖選。")
    }

    private func visibilityBinding(for feature: HomeFeature) -> Binding<Bool> {
        Binding(
            get: { store.isVisible(feature) },
            set: { store.setVisible(feature, $0) }
        )
    }

    private func cardSizeBinding(_ feature: HomeFeature) -> Binding<HomeCardSize> {
        Binding(
            get: { store.cardLayout(for: feature).size },
            set: {
                var layout = store.cardLayout(for: feature)
                layout.size = $0
                store.setCardLayout(layout, for: feature)
            }
        )
    }

    private func cardStyleBinding(_ feature: HomeFeature) -> Binding<HomeCardStyle> {
        Binding(
            get: { store.cardLayout(for: feature).style },
            set: {
                var layout = store.cardLayout(for: feature)
                layout.style = $0
                store.setCardLayout(layout, for: feature)
            }
        )
    }

    private var homePositionBinding: Binding<Bool> {
        Binding(
            get: { store.homeShortcutCentered },
            set: { store.setHomeShortcutCentered($0) }
        )
    }

    private func shortcutBinding(_ index: Int) -> Binding<HomeFeature> {
        Binding(
            get: { store.shortcutFeatures[index] },
            set: { store.setShortcut($0, at: index) }
        )
    }

    private var periodCardBinding: Binding<Bool> {
        Binding(
            get: { !store.showPeriodCardOnHome },
            set: { store.setShowPeriodCardOnHome(!$0) }
        )
    }

    private var balanceCardBinding: Binding<Bool> {
        Binding(
            get: { !store.showBalanceCardOnHome },
            set: { store.setShowBalanceCardOnHome(!$0) }
        )
    }
}

// MARK: - 卡片樣式圖選

/// 四種尺寸 × 咖框/白底,畫成小圖預覽點選,不用文字選單。
struct HomeCardStylePickerView: View {
    let feature: HomeFeature
    @ObservedObject private var store = HomeConfigStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(HomeCardStyle.allCases, id: \.self) { style in
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(HomeCardSize.allCases, id: \.self) { size in
                        thumbnail(size: size, style: style)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func thumbnail(size: HomeCardSize, style: HomeCardStyle) -> some View {
        let layout = store.cardLayout(for: feature)
        let selected = layout.size == size && layout.style == style
        let width: CGFloat = size.widthUnits == 2 ? 76 : 38
        let height: CGFloat = CGFloat(size.heightUnits) * 34
        return Button {
            store.setCardLayout(
                HomeCardLayout(size: size, style: style), for: feature)
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(style.fillColor)
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(style.borderColor,
                                lineWidth: style == .brownFrame ? 1.5 : 1)
                    VStack(spacing: 2) {
                        Image(systemName: feature.systemImage)
                            .font(.system(size: size == .tiny ? 9 : 12))
                            .foregroundStyle(Theme.pink)
                        if size != .tiny {
                            Capsule().fill(Theme.homeCardWhiteBorder)
                                .frame(width: width * 0.55, height: 4)
                        }
                    }
                }
                .frame(width: width, height: height)
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(Theme.pink, lineWidth: 2.5)
                            .padding(-3)
                    }
                }
                Text(size.title)
                    .font(.caption2)
                    .foregroundStyle(selected ? Theme.pink : Theme.muted)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(size.title) \(style.title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - 單張卡 / 待加入卡樣式圖選
struct HomeCardLayoutPickerView: View {
    let feature: HomeFeature
    @Binding var layout: HomeCardLayout
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(HomeCardStyle.allCases, id: \.self) { style in
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(HomeCardSize.allCases, id: \.self) { size in
                        thumbnail(size: size, style: style)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
    private func thumbnail(size: HomeCardSize, style: HomeCardStyle) -> some View {
        let selected = layout.size == size && layout.style == style
        let width: CGFloat = size.widthUnits == 2 ? 76 : 38
        let height: CGFloat = CGFloat(size.heightUnits) * 34
        return Button {
            layout = HomeCardLayout(size: size, style: style)
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(style.fillColor)
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(style.borderColor,
                                lineWidth: style == .brownFrame ? 1.5 : 1)
                    Image(systemName: feature.systemImage)
                        .font(.system(size: size == .tiny ? 9 : 12))
                        .foregroundStyle(Theme.pink)
                }
                .frame(width: width, height: height)
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(Theme.pink, lineWidth: 2.5).padding(-3)
                    }
                }
                Text(size.title).font(.caption2)
                    .foregroundStyle(selected ? Theme.pink : Theme.muted)
            }
        }.buttonStyle(.plain)
    }
}

struct HomeCardInstanceStylePickerView: View {
    let cardID: UUID
    let feature: HomeFeature
    @ObservedObject private var store = HomeConfigStore.shared
    var body: some View {
        HomeCardLayoutPickerView(feature: feature, layout: Binding(
            get: { store.cards.first { $0.id == cardID }?.layout
                ?? HomeCardLayout(size: .small, style: .white) },
            set: { store.setCardLayout($0, forCard: cardID) }))
    }
}
