import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LockPhotoWidgetBundle: WidgetBundle {
    var body: some Widget {
        LockImageWidget()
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
        completion(Timeline(entries: [entry], policy: .never))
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
                    .padding(8)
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
