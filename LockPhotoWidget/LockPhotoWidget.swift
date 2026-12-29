import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NoahArkWidgetBundle: WidgetBundle {
    var body: some Widget {
        LockImageWidget()
        NoahCalendarWidget()
        HabitWidget()
        PeriodWidget()
        NotesWidget()
        DiaryWidget()
        ExpenseWidget()
        ShoppingWidget()
        InventoryWidget()
        CarrierSummaryWidget()
        MilestonesWidget()
        SubscriptionsWidget()
        AlbumWidget()
        LockImageLiveActivity()
    }
}

// MARK: - Lock Screen widget (no Dynamic Island involved)

struct LockImageEntry: TimelineEntry {
    let date: Date
    let image: UIImage?
}

struct LockImageProvider: TimelineProvider {
    func placeholder(in context: Context) -> LockImageEntry {
        LockImageEntry(date: Date(), image: SharedStore.loadImage())
    }

    func getSnapshot(in context: Context, completion: @escaping (LockImageEntry) -> Void) {
        completion(LockImageEntry(date: Date(), image: SharedStore.loadImage()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LockImageEntry>) -> Void) {
        let entry = LockImageEntry(date: Date(), image: SharedStore.loadImage())
        // The app reloads timelines whenever the image changes.
        completion(Timeline(entries: [entry],
                            policy: .after(Date().addingTimeInterval(3600))))
    }
}

struct LockImageWidgetView: View {
    var entry: LockImageEntry

    var body: some View {
        Group {
            if let image = entry.image {
                // 不要外框:不加 padding/白底/圓角裁切,圖片本身顯示。
                // renderingMode(.original) + 全彩模式,避免透明/染色模式下
                // 系統把透明 PNG 當 template 染成一片空白。
                Image(uiImage: image)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .carrierImageFullColor()
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "photo")
                    Text("開啟諾雅方舟選載具圖片")
                        .font(.caption2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // 透明容器背景,不要用底色遮住圖片的透明部分
        .containerBackground(.clear, for: .widget)
    }
}

private extension View {
    /// iOS 18 起的染色/透明小工具模式預設會把圖片模板化;
    /// 指定 fullColor 讓載具條碼圖片照原樣顯示。
    @ViewBuilder
    func carrierImageFullColor() -> some View {
        if #available(iOS 18.0, *) {
            self.widgetAccentedRenderingMode(.fullColor)
        } else {
            self
        }
    }
}

struct LockImageWidget: Widget {
    let kind = "LockImageWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LockImageProvider()) { entry in
            LockImageWidgetView(entry: entry)
        }
        .configurationDisplayName("載具條碼(圖片)")
        .description("桌面中號顯示載具條碼圖片,不要外框,透明模式也會顯示圖片。")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

// MARK: - Live Activity large card
//
// Apple requires every Live Activity to support the Dynamic Island
// presentations as well as the Lock Screen presentation, and tapping the
// Dynamic Island opens the app. There is no API to opt out. So the Dynamic
// Island views below are intentionally empty: the island stays as small and
// inconspicuous as the system allows, and the user can swipe inward on it to
// hide it while the Lock Screen card remains.

struct LockImageLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LockImageAttributes.self) { _ in
            // Lock Screen presentation: the large image card (fifth row).
            Group {
                if let image = SharedStore.loadImage() {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 210)
                        .padding(12)
                        .background(Color.white)
                } else {
                    Text("開啟鎖屏圖片選圖")
                        .padding()
                        .background(Color.white)
                }
            }
            .frame(maxWidth: .infinity)
            .background(Color.white)
            .activityBackgroundTint(Color.white)
            .activitySystemActionForegroundColor(Color.black)
        } dynamicIsland: { _ in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    Text(Date(), style: .time)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                }
            } compactLeading: {
                EmptyView()
            } compactTrailing: {
                EmptyView()
            } minimal: {
                EmptyView()
            }
            .keylineTint(.clear)
        }
    }
}


// MARK: - 主頁浮動日曆小工具

struct NoahCalendarEntry: TimelineEntry {
    let date: Date
}

struct NoahCalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> NoahCalendarEntry {
        NoahCalendarEntry(date: Date())
    }

    func getSnapshot(in context: Context,
                     completion: @escaping (NoahCalendarEntry) -> Void) {
        completion(NoahCalendarEntry(date: Date()))
    }

    func getTimeline(in context: Context,
                     completion: @escaping (Timeline<NoahCalendarEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(
            for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        completion(Timeline(entries: [NoahCalendarEntry(date: now)],
                            policy: .after(tomorrow)))
    }
}

struct NoahCalendarWidgetView: View {
    var entry: NoahCalendarEntry
    @Environment(\.widgetFamily) private var family

    private let cream = Color(red: 0.984, green: 0.965, blue: 0.933)
    private let brown = Color(red: 0.478, green: 0.337, blue: 0.243)
    private let muted = Color(red: 0.604, green: 0.498, blue: 0.427)

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: entry.date)
        let monthStart = calendar.date(
            from: calendar.dateComponents([.year, .month], from: today)) ?? today
        let daysInMonth = calendar.range(of: .day, in: .month, for: today)?.count ?? 30
        // 週一第一天:weekday 1=週日,換算成週一起算的偏移
        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingBlanks = (firstWeekday + 5) % 7
        let cells = leadingBlanks + daysInMonth
        let rows = (cells + 6) / 7

        VStack(alignment: .leading, spacing: family == .systemSmall ? 4 : 6) {
            HStack {
                Text(monthStart, format: .dateTime.year().month())
                    .font(.subheadline.bold())
                    .foregroundStyle(brown)
                Spacer()
                if family != .systemSmall {
                    Text(entry.date, format: .dateTime.month().day().weekday())
                        .font(.caption)
                        .foregroundStyle(muted)
                }
            }
            HStack(spacing: 0) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { day in
                    Text(day)
                        .font(.caption2)
                        .foregroundStyle(muted)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let dayNumber = row * 7 + column - leadingBlanks + 1
                        if dayNumber >= 1 && dayNumber <= daysInMonth {
                            let isToday = dayNumber == calendar.component(.day, from: today)
                            Text("\(dayNumber)")
                                .font(.caption)
                                .foregroundStyle(isToday ? cream : brown)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 2)
                                .background(isToday ? brown : Color.clear)
                                .clipShape(Circle())
                        } else {
                            Text(" ")
                                .font(.caption)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
        .padding(family == .systemSmall ? 10 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(cream, for: .widget)
    }
}

struct NoahCalendarWidget: Widget {
    let kind = "NoahCalendarWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NoahCalendarProvider()) { entry in
            NoahCalendarWidgetView(entry: entry)
        }
        .configurationDisplayName("諾雅方舟日曆")
        .description("浮動日曆，週一第一天，今天有標記。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}


// MARK: - 每個功能桌面小工具 (小/中/大/最大)
// 摘要由 App 寫入 App Group UserDefaults,widget 只讀字串,省記憶體。

struct FeatureSummaryEntry: TimelineEntry {
    let date: Date
    let lines: [String]
}

struct FeatureSummaryProvider: TimelineProvider {
    let featureKey: String

    func placeholder(in context: Context) -> FeatureSummaryEntry {
        FeatureSummaryEntry(date: Date(), lines: loadLines())
    }

    func getSnapshot(in context: Context,
                     completion: @escaping (FeatureSummaryEntry) -> Void) {
        completion(FeatureSummaryEntry(date: Date(), lines: loadLines()))
    }

    func getTimeline(in context: Context,
                     completion: @escaping (Timeline<FeatureSummaryEntry>) -> Void) {
        let entry = FeatureSummaryEntry(date: Date(), lines: loadLines())
        completion(Timeline(entries: [entry],
                            policy: .after(Date().addingTimeInterval(3600))))
    }

    private func loadLines() -> [String] {
        guard let defaults = UserDefaults(suiteName: "group.tw.naicha.noahark"),
              let data = defaults.data(forKey: "noah.widget.summaries.v1"),
              let summaries = try? JSONDecoder().decode(
                [String: [String]].self, from: data),
              let lines = summaries[featureKey], !lines.isEmpty else {
            return ["打開諾雅方舟更新"]
        }
        return lines
    }
}

struct FeatureSummaryView: View {
    let title: String
    let systemImage: String
    var entry: FeatureSummaryEntry
    @Environment(\.widgetFamily) private var family

    private let cream = Color(red: 0.984, green: 0.965, blue: 0.933)
    private let brown = Color(red: 0.478, green: 0.337, blue: 0.243)
    private let text = Color(red: 0.357, green: 0.251, blue: 0.196)
    private let muted = Color(red: 0.604, green: 0.498, blue: 0.427)

    private var visibleLines: [String] {
        switch family {
        case .systemSmall: return Array(entry.lines.prefix(2))
        case .systemMedium: return Array(entry.lines.prefix(4))
        default: return Array(entry.lines.prefix(8))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(family == .systemSmall ? .caption.bold() : .subheadline.bold())
                .foregroundStyle(brown)
                .lineLimit(1)
            ForEach(Array(visibleLines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(index == 0
                          ? (family == .systemSmall ? .subheadline.bold() : .headline.bold())
                          : .caption)
                    .foregroundStyle(index == 0 ? text : muted)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(family == .systemSmall ? 10 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(cream, for: .widget)
    }
}

private let featureFamilies: [WidgetFamily] = [
    .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge
]

struct HabitWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahHabitWidget",
                            provider: FeatureSummaryProvider(featureKey: "habit")) { entry in
            FeatureSummaryView(title: "習慣養成", systemImage: "checkmark.seal.fill", entry: entry)
        }
        .configurationDisplayName("習慣養成")
        .description("今日打卡進度。")
        .supportedFamilies(featureFamilies)
    }
}

struct PeriodWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahPeriodWidget",
                            provider: FeatureSummaryProvider(featureKey: "period")) { entry in
            FeatureSummaryView(title: "姨媽來了", systemImage: "moon.stars.fill", entry: entry)
        }
        .configurationDisplayName("姨媽來了")
        .description("經期預測,需在編輯首頁打開才顯示數字。")
        .supportedFamilies(featureFamilies)
    }
}

struct NotesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahNotesWidget",
                            provider: FeatureSummaryProvider(featureKey: "notes")) { entry in
            FeatureSummaryView(title: "時光手帳", systemImage: "calendar.day.timeline.left", entry: entry)
        }
        .configurationDisplayName("時光手帳")
        .description("記事數量與最近記事。")
        .supportedFamilies(featureFamilies)
    }
}

struct DiaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahDiaryWidget",
                            provider: FeatureSummaryProvider(featureKey: "diary")) { entry in
            FeatureSummaryView(title: "今日片段", systemImage: "book.pages.fill", entry: entry)
        }
        .configurationDisplayName("今日片段")
        .description("今天寫了沒,不顯示內容。")
        .supportedFamilies(featureFamilies)
    }
}

struct ExpenseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahExpenseWidget",
                            provider: FeatureSummaryProvider(featureKey: "expense")) { entry in
            FeatureSummaryView(title: "天天記帳", systemImage: "wallet.bifold.fill", entry: entry)
        }
        .configurationDisplayName("天天記帳")
        .description("本月記帳狀態,結餘需在編輯首頁打開才顯示。")
        .supportedFamilies(featureFamilies)
    }
}

struct ShoppingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahShoppingWidget",
                            provider: FeatureSummaryProvider(featureKey: "shopping")) { entry in
            FeatureSummaryView(title: "購物清單", systemImage: "basket.fill", entry: entry)
        }
        .configurationDisplayName("購物清單")
        .description("還沒買的東西。")
        .supportedFamilies(featureFamilies)
    }
}

struct InventoryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahInventoryWidget",
                            provider: FeatureSummaryProvider(featureKey: "inventory")) { entry in
            FeatureSummaryView(title: "庫存盤點", systemImage: "archivebox.fill", entry: entry)
        }
        .configurationDisplayName("庫存盤點")
        .description("快沒了的庫存。")
        .supportedFamilies(featureFamilies)
    }
}

struct CarrierSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahCarrierWidget",
                            provider: FeatureSummaryProvider(featureKey: "carrier")) { entry in
            FeatureSummaryView(title: "載具條碼", systemImage: "barcode", entry: entry)
        }
        .configurationDisplayName("載具條碼")
        .description("鎖屏卡狀態與剩餘時間,桌面中號。")
        .supportedFamilies([.systemMedium])
    }
}

struct MilestonesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahMilestonesWidget",
                            provider: FeatureSummaryProvider(featureKey: "milestones")) { entry in
            FeatureSummaryView(title: "倒數紀念", systemImage: "hourglass", entry: entry)
        }
        .configurationDisplayName("倒數紀念")
        .description("最近的倒數紀念。")
        .supportedFamilies(featureFamilies)
    }
}

struct SubscriptionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahSubscriptionsWidget",
                            provider: FeatureSummaryProvider(featureKey: "subscriptions")) { entry in
            FeatureSummaryView(title: "訂閱管理", systemImage: "repeat.circle.fill", entry: entry)
        }
        .configurationDisplayName("訂閱管理")
        .description("每月訂閱總額與下次扣款。")
        .supportedFamilies(featureFamilies)
    }
}

struct AlbumWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NoahAlbumWidget",
                            provider: FeatureSummaryProvider(featureKey: "album")) { entry in
            FeatureSummaryView(title: "整理相簿", systemImage: "photo.stack.fill", entry: entry)
        }
        .configurationDisplayName("整理相簿")
        .description("整理相簿入口。")
        .supportedFamilies(featureFamilies)
    }
}
