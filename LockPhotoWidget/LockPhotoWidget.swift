import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LockPhotoWidgetBundle: WidgetBundle {
    var body: some Widget {
        LockImageWidget()
        NoahCalendarWidget()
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
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(4)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "photo")
                    Text("開啟鎖屏圖片選圖")
                        .font(.caption2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .containerBackground(.clear, for: .widget)
    }
}

struct LockImageWidget: Widget {
    let kind = "LockImageWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LockImageProvider()) { entry in
            LockImageWidgetView(entry: entry)
        }
        .configurationDisplayName("鎖屏圖片")
        .description("在鎖定畫面顯示你選的圖片，不會出現在動態島。")
        .supportedFamilies([.accessoryRectangular, .systemSmall, .systemMedium])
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
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
