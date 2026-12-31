import AVFoundation
import CommonCrypto
import CoreLocation
import Darwin
import CryptoKit
import MapKit
import EventKit
import HealthKit
import LocalAuthentication
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

// 兩隻貓配色：布偶貓米白底、褐色斑紋、藍眼睛；黑白貓白色底、
// 黑色斑紋在光下呈巧克力色、黃眼睛。粉色只保留給鼻子肉球與經期標記。
// cream/pink 為相容舊名：cream=底色，pink=主要文字/按鈕色，隨系統淺深自動切換。
enum Theme {
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { trait in
            let v = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255,
                           green: CGFloat((v >> 8) & 0xFF) / 255,
                           blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
    static let cream = dynamic(light: 0xFBF6EE, dark: 0x171210)   // 布偶米白底 / 深色巧克力黑底
    static let pink = dynamic(light: 0x7A563E, dark: 0xFBF6EE)    // 黑白貓斑紋巧克力黑 / 深色米白字
    static let accent = dynamic(light: 0x6F9BB8, dark: 0x9DBBD2)  // 布偶藍眼睛
    static let blueEye = accent
    static let yellowEye = dynamic(light: 0xB98A2F, dark: 0xD8AE55) // 黑白貓黃眼睛
    static let nosePink = dynamic(light: 0xC47B92, dark: 0xD98FA3)  // 鼻子肉球粉，只作小標記
    static let brownMarking = dynamic(light: 0x9A7F6D, dark: 0xB7A48E) // 布偶褐色斑紋
    static let card = dynamic(light: 0xFFFFFF, dark: 0x261D18)    // 黑白貓白底 / 深色卡片
    static let soft = dynamic(light: 0xF3E7D8, dark: 0x33271F)
    static let text = dynamic(light: 0x5B4032, dark: 0xFBF6EE)
    static let muted = dynamic(light: 0x9A7F6D, dark: 0xB7A48E)
    static let onPink = dynamic(light: 0xFFFFFF, dark: 0x211711)
    // 首頁卡兩種樣式分清楚 (2026-12-29 使用者定案,截圖深色只改深色):
    // 白框卡 (咖色框樣式,深色邊框是米白):填色還原成跟設定頁
    // 白框卡一樣的黑底 (同 App 深色底 #171210),不要改咖色。
    // 無白框滿版卡 (白底樣式):深色填色調淺為 #453325,
    // 之前 #261D18 太深,跟背景黏在一起看著累。
    static let homeCardFrameFill = dynamic(light: 0xFBF6EE, dark: 0x171210)
    static let homeCardWhiteFill = dynamic(light: 0xFFFFFF, dark: 0x453325)
    static let homeCardWhiteBorder = dynamic(light: 0xF3E7D8, dark: 0x5C4633)
    // 大按鈕固定咖色白字 (像薪水計算鈕):深色不再變大白鈕。
    static let buttonFill = hex(0x7A563E)
    static let buttonText = Color.white
    // 次要按鈕:深色咖色底白字,不再黑底(#171210)白框;
    // 淺色維持米白底咖字咖框。未選中切換鈕也用這組。
    static let secondaryFill = dynamic(light: 0xFBF6EE, dark: 0x7A563E)
    static let secondaryBorder = dynamic(light: 0x7A563E, dark: 0x7A563E)
    static let secondaryText = dynamic(light: 0x7A563E, dark: 0xFFFFFF)
    // 切換鈕未選中:深色用較深咖 #453325,跟選中 #7A563E 分得出來,
    // 一樣不是黑底白框。
    static let unselectedFill = dynamic(light: 0xFBF6EE, dark: 0x6B4A34)
    // 載具卡圖片去背底:不動,維持原值 (淺色 cream / 深色原填色)
    static let homeCardWhiteImageBackdrop = dynamic(light: 0xFBF6EE, dark: 0x453325)

    static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    // 手寫體（包進 App 的霞鶩文楷 TC 子集，中英文都套用）
    static func handwriting(size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "LXGWWenKaiTC-Medium" : "LXGWWenKaiTC-Regular", size: size)
    }
}

// 全 App 日期格式：「2026.12.29」（使用者定案,不要英文尾巴）
enum NoahDate {
    static let monthShort = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                             "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    static let monthFull = ["January", "February", "March", "April", "May", "June",
                            "July", "August", "September", "October", "November", "December"]

    static func text(_ date: Date) -> String {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        return String(format: "%04d.%02d.%02d", year, month, day)
    }

    static func textWithTime(_ date: Date, seconds: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = seconds ? "HH:mm:ss" : "HH:mm"
        return "\(text(date)) \(formatter.string(from: date))"
    }

    // 月份標題也用同格式:「2026.12」
    static func monthTitle(year: Int, month: Int) -> String {
        String(format: "%04d.%02d", year, month)
    }
}

/// 金額 Double 轉 Int 安全上限:超大/NaN/inf 直接 Int() 會閃退,
/// 一律先夾在安全範圍再轉;顯示與編輯初始值都走這裡。
enum NoahMoney {
    /// 可輸入/儲存的金額上限(小於 1 兆),超過視為無效輸入。
    static let maxAmount: Double = 999_999_999_999
    static func safeInt(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(min(max(value.rounded(), -9_000_000_000_000_000),
                       9_000_000_000_000_000))
    }
    static func text(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        if value == value.rounded() && abs(value) <= 9_000_000_000_000_000 {
            return String(safeInt(value))
        }
        return String(format: "%.2f", value)
    }
    /// 解析使用者輸入金額:容忍千分位逗號與空白,超上限回 nil。
    static func parse(_ text: String) -> Double? {
        let cleaned = text
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(cleaned), value.isFinite,
              value > 0, value <= maxAmount else { return nil }
        return value
    }
}

struct PinkButtonLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
            .font(.headline.bold())
            .foregroundStyle(Theme.buttonText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.buttonFill)
            .clipShape(Capsule())
    }
}

struct PageTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.subheadline.bold())
            .foregroundStyle(Theme.pink)
    }
}

/// 頂部玻璃條背景:很透很透的霧面(使用者定案)。
/// ultraThinMaterial 本身是霧面,再降到 0.3 不透明度,
/// 下面的標題列按鈕和內容都看得清楚,不會被蓋住消失。
/// 不加底線,上方一整段不分段。
/// 上方玻璃捲動狀態:開始上滑隔離線消失,回原位回來。
final class TopGlassState: ObservableObject {
    static let shared = TopGlassState()
    @Published var scrolled = false
}

struct GlassBarBackground: View {
    @ObservedObject private var glassState = TopGlassState.shared
    var body: some View {
        // 原生材質不調色:跟底下快捷列同材質,底色一樣時透色一樣。
        // 下緣接縫漸層淡出,肉眼看不見;底部極細隔離線。
        ZStack(alignment: .bottom) {
            Rectangle().fill(.regularMaterial)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.92),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom)
                }
            Rectangle()
                .fill(Theme.muted.opacity(0.45))
                .frame(height: 0.5)
                .opacity(glassState.scrolled ? 0 : 1)
                .animation(.easeInOut(duration: 0.2),
                           value: glassState.scrolled)
        }
    }
}

/// 固定在畫面最上方的玻璃條:蓋住狀態列+標題列範圍,
/// 內容捲到標題下方時透出模糊玻璃。標題/返回/右上按鈕在
/// 系統 navigationBar 層,畫在這條玻璃上面,所以文字保持清晰。
/// 不吃觸控,捲動與按鈕都不受影響。
struct GlassTopBarOverlay: View {
    /// 上方一整段霧面玻璃:所有頁面都 2.2 公分(使用者定案,
    /// 有按鈕列也一樣,個別頁之後再調),不分段。
    static let heightCM: CGFloat = 2.2
    static var heightPoints: CGFloat { heightCM * 58 }
    var body: some View {
        VStack(spacing: 0) {
            GlassBarBackground()
                .frame(height: Self.heightPoints)
            Spacer(minLength: 0)
        }
        .ignoresSafeArea(.container, edges: .top)
        .allowsHitTesting(false)
    }
}

/// 頁面左右滑切快捷頁的閘門:推入子頁(薪水計算/預算管理)時關閉,
/// 滑回上一頁走系統返回,回到天天記帳,不誤切快捷頁。
final class TabSwipeGate: ObservableObject {
    static let shared = TabSwipeGate()
    @Published var blocked = false
    /// 原生快捷列各格在 window 的中心點與尺寸(左右滑泡泡對齊用),
    /// 由 TabBarLongPressInstaller 量測實際按鈕後寫入。
    @Published var tabButtonCenters: [CGPoint] = []
    @Published var tabButtonSize: CGSize = .zero
}

enum NoahHaptics {
    static func tap() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
    }
}

/// 浮動日曆(時光手帳/姨媽來了共用):今天這一週在第二排,共 5 排。
enum NoahFloatingCalendar {
    static func monday(of day: Date) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        let weekday = calendar.component(.weekday, from: start)
        let offsetFromMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -offsetFromMonday,
                             to: start) ?? start
    }

    /// 讓指定日期落在第二排所需的 weekOffset(今天那週 = 0)。
    static func weekOffset(toShow day: Date) -> Int {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day], from: monday(of: Date()), to: monday(of: day)).day ?? 0
        return days / 7
    }

    static func gridDays(weekOffset: Int) -> [Date] {
        let calendar = Calendar.current
        let safeOffset = min(max(weekOffset, -520), 520)
        let thisMonday = calendar.date(
            byAdding: .day, value: safeOffset * 7,
            to: monday(of: Date())) ?? Date()
        let firstDay = calendar.date(byAdding: .day, value: -7,
                                     to: thisMonday) ?? thisMonday
        return (0..<35).compactMap {
            calendar.date(byAdding: .day, value: $0, to: firstDay)
        }
    }

    /// 跳到指定年月(該月 1 號),回傳新的 selectedDay 與 weekOffset。
    static func jump(year: Int, month: Int) -> (day: Date, weekOffset: Int) {
        let calendar = Calendar.current
        let day = calendar.date(
            from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        return (day, weekOffset(toShow: day))
    }

    /// 以月為單位移動 selectedDay,並算出對應 weekOffset。
    static func shifted(_ day: Date, byMonths months: Int)
        -> (day: Date, weekOffset: Int) {
        let calendar = Calendar.current
        let moved = calendar.date(byAdding: .month, value: months,
                                  to: calendar.startOfDay(for: day)) ?? day
        return (moved, weekOffset(toShow: moved))
    }
}


/// 浮動日曆 (全 App 共用,使用者定案):浮起來的卡片樣式,
/// 只顯示 3 週,無限上下滑看前後週 (像 Apple 行事曆)。
/// anchorDay 那一週在中間排;resetToken 改變捲回 anchor 週。
struct NoahInfiniteCalendar<DayContent: View>: View {
    let anchorDay: Date
    var resetToken: Int = 0
    var height: CGFloat = 140
    /// 嵌在整頁捲動(List/ScrollView)裡時開啟:內層不再自己捲,
    /// 改用上下鈕換週,避免同方向巢狀捲動把整頁卡住。
    var embeddedInPageScroll: Bool = false
    var weekdayLabels: [String] = ["一", "二", "三", "四", "五", "六", "日"]
    @ViewBuilder let dayContent: (Date) -> DayContent

    @State private var scrolledWeek: Int? = 0

    private var anchorMonday: Date { NoahFloatingCalendar.monday(of: anchorDay) }

    private func monday(offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset * 7,
                              to: anchorMonday) ?? anchorMonday
    }

    private var visibleMonthTitle: String {
        let calendar = Calendar.current
        // 以中間排那週的週四定月份 (跨月週歸多數天那個月)
        let thursday = calendar.date(
            byAdding: .day, value: 3,
            to: monday(offset: scrolledWeek ?? 0)) ?? anchorDay
        return NoahDate.monthTitle(
            year: calendar.component(.year, from: thursday),
            month: calendar.component(.month, from: thursday))
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                Text(visibleMonthTitle)
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                if embeddedInPageScroll {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scrolledWeek = (scrolledWeek ?? 0) - 1
                        }
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.caption.bold())
                            .foregroundStyle(Theme.pink)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("看前一週")
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scrolledWeek = (scrolledWeek ?? 0) + 1
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.caption.bold())
                            .foregroundStyle(Theme.pink)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("看後一週")
                }
            }
            .frame(minHeight: embeddedInPageScroll ? 44 : 0)
            HStack(spacing: 0) {
                ForEach(weekdayLabels, id: \.self) { label in
                    Text(label)
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
            }
            calendarScrollView
            .onChange(of: resetToken) { _, _ in
                withAnimation(.easeInOut(duration: 0.25)) {
                    scrolledWeek = 0
                }
            }
        }
        .padding(10)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(Theme.soft, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)
    }

    @ViewBuilder
    private var calendarScrollView: some View {
        let scrollView = ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 4) {
                ForEach(-2600...2600, id: \.self) { offset in
                    weekRow(offset: offset)
                        .id(offset)
                }
            }
            .scrollTargetLayout()
        }
        .scrollPosition(id: $scrolledWeek, anchor: .center)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        // 44pt 列高 x 3 週 = 140;呼叫端傳更大的 height
        // (習慣頁 320)以前被寫死的 122 忽略,維持三週高度不暴增。
        .frame(height: min(height, 140))
        if embeddedInPageScroll {
            scrollView.scrollDisabled(true)
        } else {
            scrollView
        }
    }

    private func weekRow(offset: Int) -> some View {
        let calendar = Calendar.current
        let monday = monday(offset: offset)
        return HStack(spacing: 2) {
            ForEach(0..<7, id: \.self) { index in
                let day = calendar.date(byAdding: .day, value: index,
                                        to: monday) ?? monday
                dayContent(day)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 44)
    }
}

/// 點日曆標題年月時跳出的年月滾輪選單。
struct MonthYearPickerSheet: View {
    let onPick: (Int, Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pickedYear: Int
    @State private var pickedMonth: Int

    init(year: Int, month: Int, onPick: @escaping (Int, Int) -> Void) {
        self.onPick = onPick
        _pickedYear = State(initialValue: year)
        _pickedMonth = State(initialValue: month)
    }

    var body: some View {
        VStack(spacing: 16) {
            PageTitle(title: "選擇年月")
                .font(.headline)
            HStack(spacing: 0) {
                Picker("年 Year", selection: $pickedYear) {
                    ForEach(Array(1900...2100), id: \.self) { year in
                        Text(String(year)).tag(year)
                    }
                }
                .pickerStyle(.wheel)
                Picker("月 Month", selection: $pickedMonth) {
                    ForEach(Array(1...12), id: \.self) { month in
                        Text("\(month)月").tag(month)
                    }
                }
                .pickerStyle(.wheel)
            }
            .frame(height: 200)
            Button {
                onPick(pickedYear, pickedMonth)
                dismiss()
            } label: {
                PinkButtonLabel(title: "確定", systemImage: "checkmark")
            }
            Button("取消") { dismiss() }
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .padding()
        .background(Theme.cream.ignoresSafeArea())
        .presentationDetents([.medium])
    }
}

extension View {
    /// 往上捲時上方玻璃透透效果:iOS 26 用系統 scroll edge,
    /// 較舊版本靠 creamPage 的 navigationBar 毛玻璃材質。
    // 不用系統 scroll edge:它會在上方玻璃下再疊一層,
    // 造成整片分兩層(使用者 2026-12-30 回報)。只留一層霧面。
    func glassScrollEdge() -> some View { self }

    /// 上方透明玻璃(跟下方快捷列一樣透):系統 navigationBar 背景
    /// 隱藏,改疊一條固定在頂部的玻璃 overlay。之前只靠
    /// scrollEdgeEffectStyle + toolbarBackground 實測沒有效果:
    /// 標題是自訂 principal item、頁面底色又是實色 cream,
    /// 內容捲到標題下不會透。overlay 玻璃條保證透出模糊,
    /// 且不吃觸控,標題/返回/右上按鈕仍在它上面清晰可按。
    /// 上方留 2.2 公分:內容從 2.2 公分以下開始放(初始位置),
    /// 往上捲時內容滑進霧面玻璃下方透出。buttonRow 參數保留相容,
    /// 高度一律 2.2 公分。hasNavBar=false 用在首頁(無導覽列)。
    func topGlassBar(buttonRow: Bool = false,
                     hasNavBar: Bool = true,
                     contentGap: CGFloat = 29) -> some View {
        // buttonRow 頁的按鈕列放在導覽列 principal 位置,
        // 直接進 2.2 公分單層玻璃裡,不另外加高玻璃;
        // 內容一律從玻璃下緣 + 28pt 開始。
        _ = buttonRow
        let safeTop = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.top ?? 59
        let reserved = safeTop + (hasNavBar ? 54 : 0)
        let extra = max(0, GlassTopBarOverlay.heightPoints - reserved) + contentGap
        return self
            .glassScrollEdge()
            .toolbarBackground(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: extra)
            }
            .overlay(alignment: .top) {
                GlassTopBarOverlay()
            }
    }

    func creamPage(title: String, buttonRow: Bool = false,
                   hideTitle: Bool = false) -> some View {
        self
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .topGlassBar(buttonRow: buttonRow)
            .keyboardDismissToolbar()
            .toolbar {
                if !hideTitle {
                    ToolbarItem(placement: .principal) {
                        PageTitle(title: title)
                    }
                }
            }
    }

    /// 次要按鈕外框:深色咖底白字(標籤文字用 Theme.secondaryText),
    /// 不用 pinkBorderBox 的黑底白框。輸入框/卡片仍用 pinkBorderBox。
    func secondaryButtonBox(cornerRadius: CGFloat = 16) -> some View {
        self
            .background(Theme.secondaryFill)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Theme.secondaryBorder, lineWidth: 1.5)
            }
    }

    /// 小圖示按鈕最小點擊面積 44x44(視覺尺寸不變)。
    func minTapTarget() -> some View {
        self
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    /// 新手引導:整頁變暗 + 中央提示卡突出。
    /// 開發期每次更新 (CFBundleVersion 改變) 後,第一次進該功能就跳;
    /// 設定裡打開「顯示全部說明」時每次進都跳。
    func dimHelpHint(id: String, text: String) -> some View {
        modifier(DimHelpHintModifier(id: id, text: text))
    }

    func keyboardDismissToolbar() -> some View {
        self.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
                    )
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
            }
        }
    }

    /// 快捷列改為佔版面空間(VStack),內容區在快捷列上方結束,
    /// 不會被蓋住;這裡只留一點呼吸空間。
    func shortcutBarClearance() -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: 84)
                .allowsHitTesting(false)
        }
    }

    func pinkBorderBox() -> some View {
        self
            .background(Theme.cream)
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Theme.pink, lineWidth: 1.5)
            }
    }
}

// MARK: - 新手引導 (變暗突出提示卡)

enum DimHelpHintSettings {
    private static let seenVersionKey = "noah.help.dimSeenVersion.v1"

    static var currentBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")
            as? String ?? "0"
    }

    static func hasSeenCurrentVersion(_ id: String) -> Bool {
        let seen = UserDefaults.standard.dictionary(forKey: seenVersionKey)
            as? [String: String] ?? [:]
        return seen[id] == currentBuild
    }

    static func markSeenCurrentVersion(_ id: String) {
        var seen = UserDefaults.standard.dictionary(forKey: seenVersionKey)
            as? [String: String] ?? [:]
        seen[id] = currentBuild
        UserDefaults.standard.set(seen, forKey: seenVersionKey)
        HelpTextSettings.markSeen(id)
    }
}

struct DimHelpHintModifier: ViewModifier {
    let id: String
    let text: String
    @AppStorage(HelpTextSettings.showAllKey) private var showAll = false
    @State private var showing = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if showing {
                    ZStack {
                        Color.black.opacity(0.5)
                            .ignoresSafeArea()
                            .onTapGesture { dismiss() }
                        VStack(spacing: 14) {
                            Image(systemName: "lightbulb.fill")
                                .font(.title2)
                                .foregroundStyle(Theme.yellowEye)
                            Text(text)
                                .font(.subheadline)
                                .foregroundStyle(Theme.text)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                            Button("知道了") { dismiss() }
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.buttonText)
                                .padding(.horizontal, 28)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(Theme.buttonFill))
                                .buttonStyle(.plain)
                        }
                        .padding(22)
                        .frame(maxWidth: 320)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
                        .padding(.horizontal, 28)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: showing)
            .onAppear {
                if showAll || !DimHelpHintSettings.hasSeenCurrentVersion(id) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        showing = true
                    }
                }
            }
    }

    private func dismiss() {
        DimHelpHintSettings.markSeenCurrentVersion(id)
        showing = false
    }
}

// MARK: - 原生 TabBar 長按

/// 把靜止長按辨識器掛在原生 UITabBar 上:cancelsTouchesInView=false
/// 且與系統手勢同時辨識,滑動放大鏡完全交給原生列,只有靜止長按
/// 0.45 秒才回報格子位置(由左到右),用來跳更改快捷選單。
struct TabBarLongPressInstaller: UIViewRepresentable {
    var onLongPress: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onLongPress: onLongPress) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        context.coordinator.attach(from: view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onLongPress = onLongPress
        context.coordinator.attach(from: view)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onLongPress: (Int) -> Void
        private weak var installedBar: UITabBar?

        init(onLongPress: @escaping (Int) -> Void) {
            self.onLongPress = onLongPress
        }

        func attach(from view: UIView) {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view,
                      let bar = Self.findTabBar(from: view) else { return }
                // 奶茶色:選中暖棕、未選中褐色(深色模式自動調整)
                bar.tintColor = UIColor { trait in
                    trait.userInterfaceStyle == .dark
                        ? UIColor(red: 0xFB / 255, green: 0xF6 / 255,
                                  blue: 0xEE / 255, alpha: 1)
                        : UIColor(red: 0x7A / 255, green: 0x56 / 255,
                                  blue: 0x3E / 255, alpha: 1)
                }
                let appearance = UITabBarAppearance()
                appearance.configureWithDefaultBackground()
                let titleAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 12, weight: .semibold)
                ]
                appearance.stackedLayoutAppearance.normal.titleTextAttributes = titleAttrs
                appearance.stackedLayoutAppearance.selected.titleTextAttributes = titleAttrs
                bar.standardAppearance = appearance
                bar.scrollEdgeAppearance = appearance
                bar.unselectedItemTintColor = UIColor { trait in
                    trait.userInterfaceStyle == .dark
                        ? UIColor(red: 0xB7 / 255, green: 0xA4 / 255,
                                  blue: 0x8E / 255, alpha: 1)
                        : UIColor(red: 0x9A / 255, green: 0x7F / 255,
                                  blue: 0x6D / 255, alpha: 1)
                }
                // 量測實際格子位置給左右滑泡泡對齊(浮動列有邊距,
                // 不能用螢幕寬/5 推算)
                let buttons = bar.subviews
                    .filter { $0 is UIControl && $0.frame.width > 20 }
                    .sorted { $0.frame.minX < $1.frame.minX }
                if buttons.count >= 5 {
                    let centers = buttons.map {
                        bar.convert(CGPoint(x: $0.frame.midX,
                                            y: $0.frame.midY), to: nil)
                    }
                    let size = buttons[0].frame.size
                    if TabSwipeGate.shared.tabButtonCenters != centers {
                        TabSwipeGate.shared.tabButtonCenters = centers
                    }
                    if TabSwipeGate.shared.tabButtonSize != size {
                        TabSwipeGate.shared.tabButtonSize = size
                    }
                }
                guard self.installedBar !== bar else { return }
                self.installedBar = bar
                let recognizer = UILongPressGestureRecognizer(
                    target: self, action: #selector(self.handle(_:)))
                recognizer.minimumPressDuration = 0.45
                recognizer.allowableMovement = 10
                // 長按成立就取消底下觸控:跳選單前不先切到那一頁。
                // 滑動放大鏡 allowableMovement 10 擋住,不受影響。
                recognizer.cancelsTouchesInView = true
                recognizer.delegate = self
                bar.addGestureRecognizer(recognizer)
            }
        }

        private static func findTabBar(from view: UIView) -> UITabBar? {
            var root: UIView? = view
            while let parent = root?.superview { root = parent }
            guard let root else { return nil }
            var queue = [root]
            while !queue.isEmpty {
                let current = queue.removeFirst()
                if let bar = current as? UITabBar { return bar }
                queue.append(contentsOf: current.subviews)
            }
            return nil
        }

        @objc private func handle(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began,
                  let bar = recognizer.view as? UITabBar else { return }
            let x = recognizer.location(in: bar).x
            // 用實際按鈕子檢視定位格子(iOS 26 浮動列有左右邊距)
            let buttons = bar.subviews
                .filter { $0 is UIControl && $0.frame.width > 20 }
                .sorted { $0.frame.minX < $1.frame.minX }
            let index: Int
            if buttons.count >= 5 {
                index = buttons.enumerated().min {
                    abs($0.element.frame.midX - x)
                        < abs($1.element.frame.midX - x)
                }?.offset ?? 0
            } else {
                let slot = bar.bounds.width / 5
                index = min(max(Int(x / slot), 0), 4)
            }
            onLongPress(index)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}


/// 頁面左右滑切頁:UIKit 平移辨識器掛在 window,
/// cancelsTouchesInView=false 且同時辨識,不攔截按鈕/捲動
/// (之前 SwiftUI DragGesture 掛 TabView 會吃掉編輯首頁等按鈕,
/// 左右滑也沒反應,使用者 2026-12-30 回報)。
struct PageSwipeInstaller: UIViewRepresentable {
    var onChanged: (CGFloat, CGFloat, CGFloat) -> Void
    var onEnded: (CGFloat, CGFloat, CGFloat) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onChanged: onChanged, onEnded: onEnded) }
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        context.coordinator.attach(from: view)
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
        context.coordinator.attach(from: view)
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChanged: (CGFloat, CGFloat, CGFloat) -> Void
        var onEnded: (CGFloat, CGFloat, CGFloat) -> Void
        private weak var installedWindow: UIWindow?
        private var startX: CGFloat = 0
        private var blockedForTouch = false
        init(onChanged: @escaping (CGFloat, CGFloat, CGFloat) -> Void,
             onEnded: @escaping (CGFloat, CGFloat, CGFloat) -> Void) {
            self.onChanged = onChanged
            self.onEnded = onEnded
        }
        func attach(from view: UIView) {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view, let window = view.window,
                      self.installedWindow !== window else { return }
                self.installedWindow = window
                let pan = UIPanGestureRecognizer(
                    target: self, action: #selector(self.handle(_:)))
                pan.cancelsTouchesInView = false
                pan.delegate = self
                window.addGestureRecognizer(pan)
            }
        }
        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            guard let window = pan.view as? UIWindow else { return }
            let location = pan.location(in: window)
            let t = pan.translation(in: window)
            switch pan.state {
            case .began:
                startX = location.x - t.x
                let start = CGPoint(x: startX, y: location.y - t.y)
                blockedForTouch = Self.shouldBlock(
                    start: start, window: window)
                // 底下快捷列區交給原生放大鏡,不切頁
                if start.y > window.bounds.height - 110 {
                    blockedForTouch = true
                }
            case .changed:
                if !blockedForTouch { onChanged(t.x, t.y, startX) }
            case .ended:
                if blockedForTouch {
                    onEnded(0, 0, startX)
                } else {
                    onEnded(t.x, t.y, startX)
                }
                blockedForTouch = false
            case .cancelled, .failed:
                onEnded(0, 0, startX)
                blockedForTouch = false
            default:
                break
            }
        }

        /// 排除區:有 sheet/alert/選單呈現中、推入子頁、
        /// 起滑點在橫向捲動區(橫向 ScrollView/翻頁/滑桿等)時不切頁。
        private static func shouldBlock(start: CGPoint,
                                        window: UIWindow) -> Bool {
            guard let root = window.rootViewController else { return true }
            // sheet / fullScreenCover / alert / confirmationDialog:
            // 呈現者可能是子 hosting controller,整棵樹都要找
            if hasPresentedController(from: root) { return true }
            // 推入子頁:看目前可見的導覽堆疊深度
            if let nav = visibleNavigationController(from: root),
               nav.viewControllers.count > 1 {
                return true
            }
            // 橫滑區:起滑點往上找祖先檢視
            var view = window.hitTest(start, with: nil)
            while let current = view {
                if current is UISlider || current is UISegmentedControl
                    || current is UISwitch {
                    return true
                }
                if let scroll = current as? UIScrollView,
                   !(scroll is UITextView),
                   scroll.contentSize.width > scroll.bounds.width + 1 {
                    return true
                }
                let name = String(describing: type(of: current))
                if name.contains("PageView") || name.contains("Paging")
                    || name.contains("Curl") {
                    return true
                }
                view = current.superview
            }
            return false
        }

        private static func hasPresentedController(
            from controller: UIViewController
        ) -> Bool {
            if let presented = controller.presentedViewController,
               !presented.isBeingDismissed {
                return true
            }
            return controller.children.contains {
                hasPresentedController(from: $0)
            }
        }

        private static func visibleNavigationController(
            from controller: UIViewController
        ) -> UINavigationController? {
            if let presented = controller.presentedViewController {
                return visibleNavigationController(from: presented)
            }
            if let tab = controller as? UITabBarController,
               let selected = tab.selectedViewController {
                return visibleNavigationController(from: selected)
            }
            if let nav = controller as? UINavigationController {
                return nav
            }
            for child in controller.children {
                if let nav = visibleNavigationController(from: child) {
                    return nav
                }
            }
            return nil
        }
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

struct HomeScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - 目錄首頁

struct ContentView: View {
    @ObservedObject private var homeConfig = HomeConfigStore.shared
    @State private var showFirstLaunch = false
    @State private var selectedTab = 0
    // 每格導航堆疊的重置序號:點快捷格就 +1 重建該格 NavigationStack,
    // 清掉推入頁面,保證點主頁一定回主頁、其他格回功能根頁。
    @State private var stackReset: [Int: Int] = [:]
    // 桌面式編輯首頁:抖動、減號移除、+ 加入、拖曳排序
    @State private var editingHome = false
    @State private var showingAddCard = false
    @State private var stylingCard: HomeCardInstance?
    @State private var draggingCardID: UUID?
    @State private var pushedFeature: HomeFeature?
    @ObservedObject private var tabSwipeGate = TabSwipeGate.shared
    // 頁面左右滑時,底下快捷區玻璃泡泡跟著滑的位置(0...4 格)
    @State private var swipeDragOffset: CGFloat = 0

    private func goToTab(_ tag: Int) {
        // 左右滑切頁保留該頁狀態(推入頁/捲動位置),不重建堆疊。
        selectedTab = tag
    }

    var body: some View {
        // 原生 TabView(iOS 液態玻璃列與滑動放大鏡由系統提供),
        // tint 奶茶暖棕;長按更改由掛在原生列上的手勢辨識器處理,
        // 不攔截滑動,放大鏡效果完整保留。
        TabView(selection: Binding(
            get: { selectedTab },
            set: { tag in
                // 切到別格保留狀態;再點目前這格才回該功能根頁
                // (主頁點兩下回主頁),不每次切換就清掉推入頁。
                if tag == selectedTab {
                    stackReset[tag, default: 0] += 1
                } else {
                    selectedTab = tag
                }
            }
        )) {
            ForEach(shortcutItems, id: \.identity) { item in
                tabContent(tag: item.tag)
                    .id(stackReset[item.tag] ?? 0)
                    .shortcutBarClearance()
                    .tabItem {
                        Label(item.title, systemImage: item.systemImage)
                    }
                    .tag(item.tag)
            }
        }
        .tint(Theme.pink)
        .scrollIndicators(.hidden)
        .background(Theme.cream.ignoresSafeArea())
        // 頁面左右滑像一張紙跟手指:旁邊頁同時露出,兩頁間直虛線。
        // 咖色圈圈已刪,底下泡泡放開才跳(原生)。
        .overlay {
            if swipeDragOffset != 0 {
                GeometryReader { geo in
                    let tags = shortcutItems.map(\.tag)
                    let index = tags.firstIndex(of: selectedTab) ?? 0
                    let neighbor = swipeDragOffset < 0 ? index + 1 : index - 1
                    if tags.indices.contains(neighbor) {
                        ZStack(alignment: .topLeading) {
                            tabContent(tag: tags[neighbor])
                                .frame(width: geo.size.width,
                                       height: geo.size.height)
                                .offset(x: (swipeDragOffset < 0
                                            ? geo.size.width
                                            : -geo.size.width)
                                        + swipeDragOffset)
                            // 兩頁間直虛線,同上方極細分隔線樣式
                            Path { path in
                                let x = swipeDragOffset < 0
                                    ? geo.size.width + swipeDragOffset
                                    : swipeDragOffset
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(
                                    x: x, y: geo.size.height))
                            }
                            .stroke(Theme.muted.opacity(0.45),
                                    style: StrokeStyle(lineWidth: 0.5,
                                                       dash: [4, 4]))
                        }
                    }
                }
                .allowsHitTesting(false)
                .clipped()
            }
        }
        // 頁面左右滑切換快捷列頁面:水平位移夠大且明顯大於垂直
        // 才切,不擋上下滑與按鈕;從螢幕邊緣起滑不切 (保留返回手勢);
        // 推入子頁(薪水/預算)時不切,滑回上一頁回天天記帳。
        .background(
            PageSwipeInstaller(
                onChanged: { dx, dy, startX in
                    guard !tabSwipeGate.blocked,
                          abs(dx) > 12, abs(dx) > abs(dy) * 1.5,
                          startX > 40 else {
                        swipeDragOffset = 0
                        return
                    }
                    swipeDragOffset = dx
                },
                onEnded: { dx, dy, startX in
                    defer {
                        withAnimation(.easeOut(duration: 0.25)) {
                            swipeDragOffset = 0
                        }
                    }
                    guard !tabSwipeGate.blocked,
                          abs(dx) > 60, abs(dx) > abs(dy) * 2,
                          startX > 40 else { return }
                    let tags = shortcutItems.map(\.tag)
                    guard let index = tags.firstIndex(of: selectedTab)
                    else { return }
                    let next = dx < 0 ? index + 1 : index - 1
                    guard tags.indices.contains(next) else { return }
                    goToTab(tags[next])
                })
            .frame(width: 0, height: 0)
        )
        .background(
            TabBarLongPressInstaller { index in
                guard shortcutItems.indices.contains(index) else { return }
                let item = shortcutItems[index]
                if item.shortcutIndex != nil || item.tag == 0 {
                    menuIndex = index
                }
            }
            .frame(width: 0, height: 0)
        )
        // 長按選單:往上移不遮快捷列,箭頭指被更動格,
        // 箭頭尖尖離快捷列上邊線 0.3cm (17.4pt)。
        .overlay {
            if let menuIndex, shortcutItems.indices.contains(menuIndex) {
                GeometryReader { geo in
                    let item = shortcutItems[menuIndex]
                    let centers = tabSwipeGate.tabButtonCenters
                    let centerX = centers.count >= 5
                        ? centers[menuIndex].x
                        : geo.size.width / 5 * (CGFloat(menuIndex) + 0.5)
                    let barTop = centers.count >= 5
                        ? centers[menuIndex].y
                            - tabSwipeGate.tabButtonSize.height / 2
                        : geo.size.height - 84
                    ZStack {
                        Color.black.opacity(0.25).ignoresSafeArea()
                            .onTapGesture { self.menuIndex = nil }
                        VStack(spacing: 0) {
                            VStack(spacing: 0) {
                                if let shortcutIndex = item.shortcutIndex {
                                    ForEach(HomeFeature.allCases.filter {
                                            $0 != .settings
                                                && !homeConfig.shortcutFeatures.contains($0)
                                        }) { option in
                                        Button(option.title) {
                                            homeConfig.setShortcut(
                                                option, at: shortcutIndex)
                                            self.menuIndex = nil
                                        }
                                        .frame(maxWidth: .infinity,
                                               minHeight: 44)
                                        .foregroundStyle(Theme.pink)
                                    }
                                } else if item.tag == 0 {
                                    Button(homeConfig.homeShortcutCentered
                                           ? "主頁移到最左邊" : "主頁移到中間") {
                                        homeConfig.setHomeShortcutCentered(
                                            !homeConfig.homeShortcutCentered)
                                        self.menuIndex = nil
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(Theme.pink)
                                }
                                Button("取消", role: .cancel) {
                                    self.menuIndex = nil
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(Theme.muted)
                            }
                            .frame(width: 220)
                            .background(Theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.25),
                                    radius: 12, y: 4)
                            // 箭頭指向被更動格
                            Triangle()
                                .fill(Theme.card)
                                .frame(width: 18, height: 10)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: .bottom)
                        .padding(.bottom, max(0, geo.size.height - barTop)
                                 + 17.4)
                        .offset(x: min(max(centerX, 120),
                                       geo.size.width - 120)
                                - geo.size.width / 2)
                    }
                }
                .ignoresSafeArea(.container, edges: .bottom)
            }
        }
        .onAppear { WidgetSummaryWriter.refresh(force: true) }
        .onReceive(NotificationCenter.default.publisher(
            for: UserDefaults.didChangeNotification)) { _ in
            WidgetSummaryWriter.refresh()
        }
    }

    @ViewBuilder
    private func tabContent(tag: Int) -> some View {
        if tag == 0 {
            homeView
        } else if tag == 4 {
            NavigationStack { SettingsView() }
        } else if homeConfig.shortcutFeatures.indices.contains(tag - 1) {
            NavigationStack {
                destination(for: homeConfig.shortcutFeatures[tag - 1])
            }
        }
    }

    /// 長按選單對應的格子位置(原生列由左到右 0...4)。
    @State private var menuIndex: Int? = nil

    /// 五格排法:主頁在最左 = 主頁、快捷1、快捷2、快捷3、設定
    /// 主頁在中間 = 快捷1、快捷2、主頁、快捷3、設定 (設定永遠最右)
    private var shortcutItems: [(title: String, systemImage: String, tag: Int,
                                 shortcutIndex: Int?, identity: String)] {
        let home = (title: "主頁", systemImage: "house.fill", tag: 0,
                    shortcutIndex: Int?.none, identity: "0-主頁-house.fill")
        let settings = (title: "設定", systemImage: "gearshape.fill", tag: 4,
                        shortcutIndex: Int?.none, identity: "4-設定-gearshape.fill")
        let customs = homeConfig.shortcutFeatures.enumerated().map {
            (title: $0.element.title, systemImage: $0.element.systemImage,
             tag: $0.offset + 1, shortcutIndex: Int?.some($0.offset),
             identity: "\($0.offset + 1)-\($0.element.title)-\($0.element.systemImage)")
        }
        if homeConfig.homeShortcutCentered, customs.count == 3 {
            return [customs[0], customs[1], home, customs[2], settings]
        }
        return [home] + customs + [settings]
    }

    private var homeView: some View {
        NavigationStack {
            GeometryReader { geo in
                let unit = max(1, (geo.size.width - 69.6 - 17.4) / 2) // 左右0.6cm,卡間0.3cm (58pt/cm)
                ScrollView {
                    VStack(alignment: .leading, spacing: 17.4) {
                        ForEach(Array(homeRows.enumerated()), id: \.offset) { _, row in
                            HStack(alignment: .top, spacing: 17.4) {
                                ForEach(row) { card in
                                    homeCardCell(card, unit: unit)
                                }
                                let used = row.reduce(0) { $0 + $1.layout.size.widthUnits }
                                if used < 2 {
                                    Color.clear.frame(width: unit)
                                }
                            }
                        }
                        if editingHome {
                            LazyVGrid(
                                columns: [GridItem(.flexible()),
                                          GridItem(.flexible())],
                                spacing: 17.4
                            ) {
                                Button { showingAddCard = true } label: {
                                    Label("加入", systemImage: "plus.circle.fill")
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                        .font(.subheadline.bold()).foregroundStyle(Theme.pink)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(Capsule().fill(Theme.soft.opacity(0.6)))
                                        .contentShape(Capsule())
                                }.buttonStyle(.plain)
                                NavigationLink { HomeEditView() } label: {
                                    Label("設定", systemImage: "slider.horizontal.3")
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                        .font(.subheadline.bold()).foregroundStyle(Theme.pink)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(Capsule().fill(Theme.soft.opacity(0.6)))
                                        .contentShape(Capsule())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 34.8)
                    .padding(.top, 0)
                    .padding(.bottom, 52.2) // 最後卡離快捷列0.9cm
                }
                .glassScrollEdge()
                .background(
                    GeometryReader { scrollGeo in
                        Color.clear.preference(
                            key: HomeScrollOffsetKey.self,
                            value: scrollGeo.frame(in: .named("homeScroll")).minY)
                    })
                .coordinateSpace(name: "homeScroll")
                .onPreferenceChange(HomeScrollOffsetKey.self) { minY in
                    TopGlassState.shared.scrolled = minY < -2
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if editingHome { withAnimation { editingHome = false } }
                }
            }
            .background(Theme.cream.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .topGlassBar(hasNavBar: false, contentGap: 34.8)
            .navigationDestination(item: $pushedFeature) { feature in
                destination(for: feature)
            }
            .sheet(isPresented: $showingAddCard) {
                AddHomeCardView { showingAddCard = false }
            }
            .sheet(item: $stylingCard) { card in
                VStack(alignment: .leading, spacing: 16) {
                    Text(card.feature.title).font(.headline).foregroundStyle(Theme.pink)
                    HomeCardInstanceStylePickerView(cardID: card.id, feature: card.feature)
                    Button("完成") { stylingCard = nil }
                        .font(.subheadline.bold()).foregroundStyle(Theme.pink)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.cream.ignoresSafeArea())
                .presentationDetents([.height(340)])
                .presentationBackground(Theme.cream)
            }
        }
        .tint(Theme.pink)
        .keyboardDismissToolbar()
        .onAppear {
            let hasData = ["noah.diary.v1", "noah.expenses.v1", "noah.notes.v1"]
                .contains { UserDefaults.standard.data(forKey: $0) != nil }
            if hasData && homeConfig.needsFirstLaunchPicker {
                homeConfig.completeFirstLaunch(selected: Set(HomeFeature.allCases))
            }
            showFirstLaunch = homeConfig.needsFirstLaunchPicker
        }
        .fullScreenCover(isPresented: $showFirstLaunch) {
            FirstLaunchPickerView { showFirstLaunch = false }
        }
    }

    @ViewBuilder
    private func homeCardCell(_ card: HomeCardInstance, unit: CGFloat) -> some View {
        let width = max(1, card.layout.size.widthUnits == 2 ? unit * 2 + 17.4 : unit)
        if card.isSpacer {
            // 自訂空位:平常完全透明占格,編輯時顯示虛線框可拖可刪
            let spacer = Color.clear
                .frame(width: width, height: 96)
                .overlay {
                    if editingHome {
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Theme.muted,
                                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        Text("空位")
                            .font(.caption.bold())
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            if editingHome {
                // 減號在最上層,點擊不跟拖曳區疊在一起
                return AnyView(
                    ZStack(alignment: .topLeading) {
                        spacer
                        removeButton(card: card, label: "移除空位")
                    }
                    .contentShape(Rectangle())
                    .onDrag {
                        draggingCardID = card.id
                        return NSItemProvider(object: card.id.uuidString as NSString)
                    }
                    .onDrop(of: [.text], delegate: HomeCardDropDelegate(
                        targetID: card.id, store: homeConfig,
                        dragging: $draggingCardID)))
            }
            return AnyView(spacer)
        }
        let base = HomeFeatureCardView(feature: card.feature, layout: card.layout)
            .frame(width: width)
            .modifier(JiggleModifier(active: editingHome,
                                     phase: Double(card.id.uuidString.count)))
        if editingHome {
            // 整卡點按改樣式用透明按鈕鋪底,減號疊在最上層,
            // 點減號只刪卡,不會同時跳出樣式選單。
            return AnyView(
                ZStack(alignment: .topLeading) {
                    base
                    Button { stylingCard = card } label: {
                        Color.clear
                            .frame(width: width,
                                   height: card.layout.size == .tiny ? 48
                                       : (card.layout.size == .xlarge
                                          ? 209.4 : 96))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("改\(card.feature.title)卡樣式")
                    removeButton(card: card,
                                 label: "移除\(card.feature.title)")
                }
                .onDrag {
                    draggingCardID = card.id
                    return NSItemProvider(object: card.id.uuidString as NSString)
                }
                .onDrop(of: [.text], delegate: HomeCardDropDelegate(
                    targetID: card.id, store: homeConfig, dragging: $draggingCardID)))
        } else if card.feature == .carrier && card.layout.size == .xlarge {
            // 載具大卡:上半(標題/圖片)點按進載具頁,
            // 底部「上島計時提醒」按鈕留在連結範圍外,不互相疊觸發。
            return AnyView(
                ZStack(alignment: .top) {
                    base
                    Button { openFeature(card.feature) } label: {
                        Color.clear
                            .frame(width: width, height: 148)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("進載具條碼")
                })
        } else {
            return AnyView(Button { openFeature(card.feature) } label: {
                    base.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5)
                    .onEnded { _ in
                        withAnimation { editingHome = true }
                    }))
        }
    }

    private func openFeature(_ feature: HomeFeature) {
        if feature == .settings {
            goToTab(4)
        } else if let index = homeConfig.shortcutFeatures.firstIndex(of: feature) {
            goToTab(index + 1)
        } else {
            pushedFeature = feature
        }
    }

    private func removeButton(card: HomeCardInstance, label: String) -> some View {
        Button {
            withAnimation { homeConfig.removeCard(id: card.id) }
        } label: {
            Image(systemName: "minus.circle.fill")
                .font(.title3)
                .foregroundStyle(Theme.onPink, Theme.nosePink)
                .background(Circle().fill(Theme.cream))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: -15, y: -15)
        .accessibilityLabel(label)
    }

    private var homeRows: [[HomeCardInstance]] {
        var rows: [[HomeCardInstance]] = []
        var row: [HomeCardInstance] = []
        var used = 0
        for card in homeConfig.cards {
            let width = card.layout.size.widthUnits
            if used + width > 2 {
                rows.append(row); row = []; used = 0
            }
            row.append(card); used += width
            if used == 2 { rows.append(row); row = []; used = 0 }
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }

    @ViewBuilder
    private func destination(for feature: HomeFeature) -> some View {
        switch feature {
        case .habit:
            HabitView().dimHelpHint(id: "habit",
                text: "點圓圈打卡,連續天數慢慢累積,斷了也不會懲罰你。")
        case .period:
            PeriodView().dimHelpHint(id: "period",
                text: "記錄經期開始和結束,App 會預測下次日期,並可同步 Apple 健康。")
        case .notes:
            NotesView().dimHelpHint(id: "notes",
                text: "記事、提醒和行事曆在這裡,和 Apple 提醒事項、行事曆雙向同步。")
        case .diary:
            // 鎖定系統閘門:有舊 PIN 時自動維持上鎖,進去先 Face ID、
            // 失敗點藍色「輸入今日片段密碼」才輸 PIN,輸對自動解鎖。
            LockGateView(feature: .diary) { DiaryView() }
                .lockPrompt(for: .diary)
        case .expense:
            ExpenseView().dimHelpHint(id: "expense",
                text: "記支出和收入,薪水計算在這個功能裡面。")
        case .shopping:
            ShoppingListView().dimHelpHint(id: "shopping",
                text: "要買的先記下來,買了打勾,消耗品可以設定重複提醒。")
        case .inventory:
            InventoryView().dimHelpHint(id: "inventory",
                text: "記家裡庫存數量,低於門檻會提醒快沒了。")
        case .carrier:
            CarrierView().dimHelpHint(id: "carrier",
                text: "選好載具圖片按「上島顯示4小時」,條碼會出現在鎖定畫面大卡。")
        case .album:
            AlbumOrganizerView().dimHelpHint(id: "album",
                text: "App 只是媒介,不儲存你的照片影片,刪除會跳系統確認。")
        case .milestones:
            MilestonesView()
        case .subscriptions:
            SubscriptionsView()
        case .beautify:
            BeautifyToolsView()
        case .settings: SettingsView()
        }
    }
}


// MARK: - 每個功能專屬主頁小卡

/// 每張卡顯示該功能現在的狀態,點卡進功能。
/// 經期與結餘是私人資訊:只有使用者在編輯首頁打開小卡開關才顯示數字,
/// 不然只顯示一般說明。今日片段只顯示今天寫了沒,不顯示內容。
struct HomeFeatureCardView: View {
    let feature: HomeFeature
    var layout: HomeCardLayout? = nil
    @ObservedObject private var homeConfig = HomeConfigStore.shared

    private var effectiveLayout: HomeCardLayout {
        layout ?? homeConfig.cardLayout(for: feature)
    }

    /// 固定高度:同尺寸卡片一樣大對齊,文字再長也不撐大。
    /// 特小 48、小/中 96、大 204 (2 格 + 列距 12)。
    private var fixedHeight: CGFloat {
        switch effectiveLayout.size {
        case .tiny: return 48
        case .small, .medium: return 96
        case .xlarge: return 209.4
        }
    }

    var body: some View {
        let size = effectiveLayout.size
        cardContent(size: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .topLeading)
            .padding(size == .tiny ? 12 : 14)
            .frame(height: fixedHeight)
            .background(effectiveLayout.style.fillColor)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(effectiveLayout.style.borderColor,
                            lineWidth: effectiveLayout.style == .brownFrame
                            ? 1.5 : 1)
            }
    }

    private func titleRow(trailing: String? = nil) -> some View {
        HStack(spacing: 6) {
            Image(systemName: feature.systemImage)
                .foregroundStyle(accentColor)
                .frame(width: 24, alignment: .center)
            Text(feature.title)
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.tail)
            if let trailing {
                Spacer(minLength: 4)
                Text(trailing)
                    .font(.footnote.bold().monospacedDigit())
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(height: 20)
    }

    @ViewBuilder
    private func cardContent(size: HomeCardSize) -> some View {
        if size == .tiny {
            titleRow()
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .leading)
        } else if feature == .carrier {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                carrierCardContent(size: size)
            }
        } else if feature == .period {
            periodCardContent(size: size)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                titleRow()
                ForEach(Array(summaryLines.prefix(size == .xlarge ? 4 : 2)
                    .enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(size == .xlarge ? 2 : 1)
                        .minimumScaleFactor(0.75)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func carrierCardContent(size: HomeCardSize) -> some View {
        let shown = LockCardService.hasVisibleCard
        let remaining = CarrierNotificationScheduler.remainingSeconds()
        if size == .small {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: feature.systemImage)
                        .foregroundStyle(accentColor)
                    Text(feature.title)
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Text(shown ? "已顯示" : "未顯示")
                    .font(.footnote.bold()).foregroundStyle(Theme.muted)
                Text(Self.hms(remaining))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .topLeading)
        } else if size == .medium {
            // 中卡拿掉「載具條碼」標題,只留圖片;去背背景填卡片底色。
            // 圖片大小以大卡為準,兩卡一致:同寬 (卡內寬)、同高 92。
            // 中卡高 96、外層 padding 14,內容高 68,上下往外擴 12
            // 讓圖片框高 92,跟大卡的 maxHeight 92 相同。
            if let image = SharedStore.loadImage() {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 92)
                    .background(effectiveLayout.style.imageBackdropColor)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .padding(.vertical, -12)
            } else {
                Text("還沒設定圖片")
                    .font(.footnote).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if size == .xlarge {
            VStack(alignment: .leading, spacing: 8) {
                // 「已顯示 + 剩餘時間」放標題列靠右
                titleRow(trailing: "\(shown ? "已顯示" : "未顯示") \(Self.hms(remaining))")
                if let image = SharedStore.loadImage() {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 92)
                        .background(effectiveLayout.style.imageBackdropColor)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                Spacer(minLength: 0)
                Button {
                    Task { try? await CarrierNotificationScheduler.refreshCardNow() }
                } label: {
                    Label("上島計時提醒", systemImage: "bell.badge")
                        .font(.footnote.bold()).foregroundStyle(Theme.buttonText)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                        .background(Capsule().fill(Theme.buttonFill))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    // MARK: 姨媽來了首頁卡 (小/中沒標題插畫、大有標題插畫)

    @ViewBuilder
    private func periodCardContent(size: HomeCardSize) -> some View {
        let info = homeConfig.showPeriodCardOnHome
            ? PeriodCycleInfo.make(
                records: decode([PeriodRecord].self, key: "noah.period.v1") ?? [])
            : nil
        if size == .small {
            // 小卡:不放插圖,文字置中
            ZStack {
                VStack(spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: feature.systemImage)
                            .foregroundStyle(accentColor)
                        Text(feature.title)
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    ForEach(periodCardLines(info), id: \.self) { line in
                        Text(line)
                            .font(.footnote.bold())
                            .foregroundStyle(Theme.text)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if size == .medium {
            // 中卡:內容同小卡,右邊沒標題插畫
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    titleRow()
                    ForEach(periodCardLines(info), id: \.self) { line in
                        Text(line)
                            .font(.footnote.bold())
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let info {
                    Image(info.phase.cardImageName)
                        .resizable().scaledToFill()
                        .frame(width: 118, height: 68)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        } else if size == .xlarge {
            // 大卡:文字同一行放標題右邊靠右 (兩種狀態都顯示平均週期),
            // 下方有標題插畫縮小完整顯示 (scaledToFit 不裁切)
            VStack(alignment: .leading, spacing: 8) {
                titleRow(trailing: periodLargeTrailing(info))
                if let info {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay {
                            Image(info.phase.titledImageName)
                                .resizable().scaledToFit()
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(.top, 4)
                }
            }
        }
    }

    /// 經期/濾泡前期:還有幾天走 (7 - 週期天數) + 平均週期;
    /// 其他時期:預計幾天後來 + 目前什麼期。
    private func periodCardLines(_ info: PeriodCycleInfo?) -> [String] {
        guard homeConfig.showPeriodCardOnHome else {
            return ["經期紀錄與預測"]
        }
        guard let info else { return ["還沒有紀錄"] }
        if info.phase == .menstrual || info.phase == .follicularEarly {
            let left = 7 - info.cycleDay
            let first = left > 0 ? "還有 \(left) 天走" : "預計今天走"
            return [first, "平均週期 \(info.averageCycle) 天"]
        }
        let days = info.daysUntilNext
        let first: String
        if days > 0 {
            first = "預計 \(days) 天後來"
        } else if days == 0 {
            first = "預計今天來"
        } else {
            first = "已晚 \(abs(days)) 天"
        }
        return [first, "目前\(info.phase.title)"]
    }

    /// 大卡標題列右邊一行,格式如「預計4天後來，平均28.8天」
    /// (全形逗號、平均一位小數);經期/濾泡前期改顯示還有幾天走。
    private func periodLargeTrailing(_ info: PeriodCycleInfo?) -> String? {
        guard homeConfig.showPeriodCardOnHome, let info else { return nil }
        let avg = String(format: "平均%.1f天", locale: Locale(identifier: "en_US_POSIX"),
                         info.averageCycleValue)
        if info.phase == .menstrual || info.phase == .follicularEarly {
            let left = 7 - info.cycleDay
            let first = left > 0 ? "還有\(left)天走" : "預計今天走"
            return "\(first)，\(avg)"
        }
        let days = info.daysUntilNext
        let first = days > 0 ? "預計\(days)天後來"
            : (days == 0 ? "預計今天來" : "已晚\(abs(days))天")
        return "\(first)，\(avg)"
    }

    static func hms(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    private var accentColor: Color {
        switch feature {
        case .period: return Theme.nosePink
        case .diary, .carrier: return Theme.blueEye
        case .inventory: return Theme.yellowEye
        default: return Theme.pink
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private var summaryLines: [String] {
        let calendar = Calendar.current
        switch feature {
        case .habit:
            let store = HabitStore.shared
            if store.habits.isEmpty { return ["還沒有習慣，點進來加一個小小的"] }
            return ["今日完成 \(store.todayDoneCount)/\(store.todayTotalCount)"]
        case .period:
            guard homeConfig.showPeriodCardOnHome else {
                return ["經期紀錄與預測"]
            }
            let records = decode([PeriodRecord].self, key: "noah.period.v1") ?? []
            guard let last = records.map(\.startDate).max() else {
                return ["還沒有紀錄"]
            }
            let starts = records.map(\.startDate).sorted()
            var cycle = 28
            if starts.count >= 2 {
                let gaps = zip(starts.dropFirst(), starts).map {
                    calendar.dateComponents([.day], from: $1, to: $0).day ?? 28
                }.filter { $0 > 0 }
                if !gaps.isEmpty {
                    cycle = Int((Double(gaps.reduce(0, +)) / Double(gaps.count)).rounded())
                }
            }
            let next = calendar.date(byAdding: .day, value: cycle, to: last) ?? last
            let days = calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: Date()),
                to: calendar.startOfDay(for: next)).day ?? 0
            if days > 0 { return ["預計 \(days) 天後來"] }
            if days == 0 { return ["預計今天來"] }
            return ["已晚 \(abs(days)) 天"]
        case .notes:
            let notes = decode([NoteItem].self, key: "noah.notes.v1") ?? []
            return notes.isEmpty ? ["記事、提醒與行事曆"]
                : ["共 \(notes.count) 篇記事"]
        case .diary:
            switch SecureStore.loadEncryptedOrLegacyPlaintext(
                forKey: "noah.diary.v1",
                isValidPlaintext: {
                    (try? JSONDecoder().decode([DiaryEntry].self, from: $0)) != nil
                }) {
            case .loaded(let data), .migratedPlaintext(let data):
                let entries = (try? JSONDecoder().decode([DiaryEntry].self, from: data)) ?? []
                let wroteToday = entries.contains {
                    calendar.isDateInToday($0.date)
                        && (!$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || !$0.imageFiles.isEmpty)
                }
                return [wroteToday ? "今天已寫" : "今天還沒寫"]
            case .undecryptable, .missing:
                return ["每天一頁，照片和文字"]
            }
        case .expense:
            let items = decode([ExpenseItem].self, key: "noah.expenses.v1") ?? []
            let monthItems = items.filter {
                calendar.isDate($0.date, equalTo: Date(), toGranularity: .month)
            }
            guard homeConfig.showBalanceCardOnHome else {
                return ["本月記了 \(monthItems.count) 筆"]
            }
            let balance = monthItems.reduce(0.0) {
                $0 + ($1.isIncome ? $1.amount : -$1.amount)
            }
            return ["本月結餘 NT$ \(NoahMoney.safeInt(balance))"]
        case .shopping:
            let items = decode([ShoppingItem].self, key: "noah.shopping.v1") ?? []
            let pending = items.filter { !$0.isBought }
            if pending.isEmpty { return ["都買完了"] }
            return ["還有 \(pending.count) 樣沒買",
                    pending.prefix(2).map(\.name).joined(separator: "、")]
        case .inventory:
            let items = decode([InventoryItem].self, key: "noah.inventory.v1") ?? []
            let low = items.filter { $0.quantity <= $0.lowThreshold }
            if low.isEmpty { return ["庫存都夠"] }
            return ["\(low.count) 樣快沒了",
                    low.prefix(2).map(\.name).joined(separator: "、")]
        case .carrier:
            return [LockCardService.hasVisibleCard ? "已顯示" : "未顯示", Self.hms(CarrierNotificationScheduler.remainingSeconds())]
        case .album:
            return ["找重複、截圖、大檔案"]
        case .milestones:
            let items = MilestoneStore.shared.items.sorted {
                $0.nextOccurrence(onOrAfter: Date())
                    < $1.nextOccurrence(onOrAfter: Date())
            }
            guard let first = items.first else { return ["還沒有紀念日"] }
            return ["\(first.name) \(first.displayText(on: Date()))"]
        case .subscriptions:
            let store = SubscriptionStore.shared
            let active = store.items.filter { !$0.isCancelled }
            if active.isEmpty { return ["還沒有訂閱"] }
            return ["當月 NT$ \(NoahMoney.safeInt(store.totalProrated(inMonthContaining: Date())))"]
        case .beautify:
            return ["鎖屏、動態島、桌布、圖示捷徑、提醒"]
        case .settings:
            return ["首頁、鎖定、備份"]
        }
    }
}

// MARK: - 備份匯出 / 匯入

struct BackupFile: Codable {
    var defaults: [String: Data]
    var strings: [String: String]
    var files: [String: Data]
    var carrierImage: Data?
    /// defaults 裡哪些 key 在本機是 SecureStore 加密儲存 (日記/保險箱)。
    /// 備份檔裡存的是解密後的明文 (由備份碼加密保護整個備份檔),
    /// 匯入時要用新手機的 Keychain 金鑰重新加密再存。
    /// 舊備份沒有這個欄位 (nil):那時的日記/保險箱是舊手機金鑰的
    /// 密文,匯入時另外處理,解不開就略過那兩項,不覆蓋現有資料。
    var encryptedDefaults: [String]?
}

struct EncryptedBackupFile: Codable {
    var magic: String
    var salt: Data
    var sealed: Data
}

enum BackupCrypto {
    static func key(code: String, salt: Data) throws -> SymmetricKey {
        // 空/過短 salt(壞檔或被竄改)直接報錯,不讓 PBKDF
        // 拿到 nil baseAddress 或 precondition 閃退。
        guard (8...64).contains(salt.count), !code.isEmpty else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var derived = Data(count: 32)
        let password = Array(code.utf8)
        let status = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    password, password.count,
                    saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    200_000,
                    derivedBytes.bindMemory(to: UInt8.self).baseAddress, 32
                )
            }
        }
        guard status == kCCSuccess else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return SymmetricKey(data: derived)
    }

    static func encrypt(_ data: Data, code: String) throws -> Data {
        var salt = Data(count: 16)
        let randomStatus = salt.withUnsafeMutableBytes { bytes in
            SecRandomCopyBytes(kSecRandomDefault, 16, bytes.baseAddress!)
        }
        guard randomStatus == errSecSuccess else {
            throw CocoaError(.fileWriteUnknown)
        }
        let sealed = try AES.GCM.seal(
            data, using: try key(code: code, salt: salt))
        guard let combined = sealed.combined else { throw CocoaError(.fileWriteUnknown) }
        return try JSONEncoder().encode(
            EncryptedBackupFile(magic: "NoahArkEncryptedBackupV1", salt: salt, sealed: combined)
        )
    }

    static func decrypt(_ data: Data, code: String) throws -> Data {
        let envelope = try JSONDecoder().decode(EncryptedBackupFile.self, from: data)
        guard envelope.magic == "NoahArkEncryptedBackupV1" else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let box = try AES.GCM.SealedBox(combined: envelope.sealed)
        return try AES.GCM.open(box, using: try key(code: code, salt: envelope.salt))
    }
}

struct BackupView: View {
    @State private var status = ""
    @State private var exportURL: URL?
    @State private var showImporter = false
    @State private var backupCode = ""
    @State private var confirmCode = ""
    @State private var showExportCode = false
    @State private var showImportCode = false
    @State private var pendingImportURL: URL?

    private let dataKeys = ["noah.notes.v1", "noah.vault.v1", "noah.diary.v1", "noah.expenses.v1", "noah.shopping.v1", "noah.inventory.v1", "noah.period.v1", "noah.period.pill.v1", "noah.period.sex.v1", "noah.milestones.v1", "noah.habits.v1", "noah.home.config.v1", "noah.income.entries.v1", "noah.income.identities.v1", "noah.feedback.drafts.v1", "noah.carrier.refresh.v1", "noah.subscriptions.v1", "noah.budget.v1"]
    /// 本機以 SecureStore 加密儲存的 key。匯出先解密再用備份碼加密,
    /// 匯入用這支手機的金鑰重新加密;絕不把本機密文原樣搬進備份,
    /// 否則換手機還原永遠解不開。
    private let encryptedDataKeys: Set<String> = ["noah.vault.v1", "noah.diary.v1"]
    // PIN hash/salt 不進備份:匯入本來就禁止覆寫 PIN,匯出只會讓
    // 短 PIN 的 hash 被拿去離線猜。換手機還原後重新設定 PIN 即可。

    var body: some View {
        VStack(spacing: 24) {
            Text("備份包含今日片段、保險箱、時光手帳記事、天天記帳、購物清單、庫存盤點、姨媽來了、倒數紀念、載具圖片和密碼。匯出前先設定備份碼，檔案會加密；回復時要輸入同一組備份碼，忘記就打不開。存到 iCloud 雲碟。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
            Button {
                authenticate {
                    backupCode = ""; confirmCode = ""; showExportCode = true
                }
            } label: {
                PinkButtonLabel(title: "匯出備份", systemImage: "square.and.arrow.up")
            }
            Button {
                authenticate { showImporter = true }
            } label: {
                PinkButtonLabel(title: "匯入備份", systemImage: "square.and.arrow.down")
            }
            if !status.isEmpty {
                Text(status).font(.subheadline).foregroundStyle(Theme.pink)
            }
            Spacer()
        }
        .padding()
        .creamPage(title: "備份")
        .sheet(item: $exportURL, onDismiss: {
            // 分享結束就刪掉暫存的加密備份檔,不留在 tmp 裡
            if let exportURL { try? FileManager.default.removeItem(at: exportURL) }
            exportURL = nil
        }) { url in
            ShareSheet(items: [url], onComplete: {
                try? FileManager.default.removeItem(at: url)
            })
        }
        .sheet(isPresented: $showExportCode) {
            codeSheet(title: "設定備份碼", confirm: true) {
                showExportCode = false
                // 等這個 sheet 收完再呈現分享 sheet,
                // 同一刻連續觸發第二個 sheet 會被系統吞掉。
                let code = backupCode
                backupCode = ""; confirmCode = ""
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    exportBackup(code: code)
                }
            }
        }
        .sheet(isPresented: $showImportCode) {
            codeSheet(title: "輸入備份碼", confirm: false) {
                showImportCode = false
                if let pendingImportURL { importBackup(from: pendingImportURL, code: backupCode) }
                backupCode = ""; confirmCode = ""
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                pendingImportURL = url
                backupCode = ""; confirmCode = ""
                // fileImporter 收完再跳備份碼 sheet,不連續觸發
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    showImportCode = true
                }
            case .failure: status = "匯入失敗"
            }
        }
    }

    private func codeSheet(title: String, confirm: Bool, action: @escaping () -> Void) -> some View {
        VStack(spacing: 20) {
            PageTitle(title: title).font(.headline)
            SecureField("備份碼", text: $backupCode)
                .font(.headline)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
                .padding()
                .pinkBorderBox()
            if confirm {
                SecureField("再輸入一次備份碼", text: $confirmCode)
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .multilineTextAlignment(.center)
                    .padding()
                    .pinkBorderBox()
                Text("回復時要輸入同一組備份碼，忘記就打不開。")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
            }
            Button {
                if backupCode.count < 8 {
                    status = "備份碼至少 8 個字"
                } else if confirm && backupCode != confirmCode {
                    status = "兩次備份碼不一樣"
                } else {
                    action()
                }
            } label: {
                PinkButtonLabel(title: "確定", systemImage: "checkmark")
            }
            if !status.isEmpty {
                Text(status).font(.footnote).foregroundStyle(Theme.pink)
            }
            Spacer()
        }
        .padding()
        .padding(.top, 40)
        .background(Theme.cream.ignoresSafeArea())
        .keyboardDismissToolbar()
        .presentationDetents([.medium])
    }

    private func authenticate(_ action: @escaping () -> Void) {
        let context = LAContext()
        var error: NSError?
        // 失敗即拒絕：生物辨識不可用時改用裝置密碼，絕不直接放行
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            status = "無法驗證身分，備份已取消"; return
        }
        DiaryLockState.shared.isAuthenticating = true
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "確認是你本人再備份") { success, _ in
            DispatchQueue.main.async {
                DiaryLockState.shared.isAuthenticating = false
                if success { action() } else { status = "Face ID 沒通過" }
            }
        }
    }

    // 清掉之前匯出留在 tmp 的備份檔(只刪自己檔名前綴的)
    private func removeStaleExportFiles() {
        let tmp = FileManager.default.temporaryDirectory
        let names = (try? FileManager.default.contentsOfDirectory(atPath: tmp.path)) ?? []
        for name in names where name.hasPrefix("NoahArk-backup-") && name.hasSuffix(".json") {
            try? FileManager.default.removeItem(at: tmp.appendingPathComponent(name))
        }
    }

    private func exportBackup(code: String) {
        removeStaleExportFiles()
        do {
            var defaults: [String: Data] = [:]
            var encryptedKeys: [String] = []
            for key in dataKeys {
                guard let data = UserDefaults.standard.data(forKey: key) else { continue }
                if encryptedDataKeys.contains(key) {
                    // 先用本機金鑰解密,備份檔裡存明文,由備份碼加密保護整個
                    // 備份檔。解不開就整個匯出失敗,不產出換機還原不了的備份。
                    defaults[key] = try SecureStore.decryptedForBackupExport(data)
                    encryptedKeys.append(key)
                } else {
                    defaults[key] = data
                }
            }
            var files: [String: Data] = [:]
            let folder = DiaryImageFiles.directory
            if let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
                for name in names where BackupImportGuard.isExactSafeEmbeddedFileName(name) {
                    // 只匯出白名單檔名,確保自己的備份一定能通過匯入驗證
                    if let data = try? Data(contentsOf: folder.appendingPathComponent(name)) {
                        files[name] = data
                    }
                }
            }
            // 匯出前先驗總量/數量,超過匯入上限就不要產出還原不了的備份
            _ = try BackupImportGuard.validateEmbeddedFiles(files)
            var carrier: Data?
            if let url = SharedStore.sharedImageURL {
                carrier = try? Data(contentsOf: url)
            }
            let backup = BackupFile(defaults: defaults, strings: [:], files: files,
                                    carrierImage: carrier, encryptedDefaults: encryptedKeys)
            let plain = try JSONEncoder().encode(backup)
            let data = try BackupCrypto.encrypt(plain, code: code)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmm"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("NoahArk-backup-\(formatter.string(from: Date())).json")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            exportURL = url
            status = "加密備份檔做好了，存到 iCloud 雲碟"
        } catch {
            status = "匯出失敗，沒有產生備份檔(日記/保險箱解不開，或照片太多太大)"
        }
    }

    private func importBackup(from url: URL, code: String) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            // 先用檔案屬性驗副檔名與大小,再把檔案讀進記憶體
            try BackupImportGuard.validateBackupFile(at: url)
            let data = try Data(contentsOf: url)
            try BackupImportGuard.validateBackupData(data)
            // 只接受加密備份，不再接受明文備份
            let plain = try BackupCrypto.decrypt(data, code: code)
            let backup = try JSONDecoder().decode(BackupFile.self, from: plain)

            // ---- 全部驗證完、準備好要寫的內容,才開始寫入 ----
            guard backup.defaults.count <= dataKeys.count,
                  backup.strings.count <= 16 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let declaredEncrypted = Set(backup.encryptedDefaults ?? [])
            guard declaredEncrypted.isSubset(of: encryptedDataKeys) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            var preparedDefaults: [String: Data] = [:]
            var skippedEncrypted: [String] = []
            for (key, value) in backup.defaults {
                // 白名單:未知 key 或超大值一律拒絕整個匯入,不默默略過。
                // PIN/鎖定相關 key 永遠不准被備份覆寫。
                guard BackupImportGuard.isImportableDefaultsKey(key, allowedKeys: Set(dataKeys)),
                      value.count <= BackupImportGuard.maxDefaultsValueBytes else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                if encryptedDataKeys.contains(key) {
                    let plaintext: Data?
                    if declaredEncrypted.contains(key) {
                        // 新格式:備份裡是明文 JSON
                        plaintext = SecureStore.isValidJSONContainer(value) ? value : nil
                        guard plaintext != nil else {
                            throw CocoaError(.fileReadCorruptFile)
                        }
                    } else {
                        // 舊格式:同手機密文解得開、或舊明文,才拿得到明文;
                        // 換機的舊密文解不開就略過這一項,保留現有資料,
                        // 其他資料照常匯入,最後在狀態訊息明說。
                        plaintext = try? SecureStore.decryptedForBackupExport(value)
                    }
                    if let plaintext {
                        guard Self.isValidEncryptedPayload(plaintext, forKey: key) else {
                            throw CocoaError(.fileReadCorruptFile)
                        }
                        // 用這支手機的 Keychain 金鑰重新加密再存
                        preparedDefaults[key] = try SecureStore.encrypt(plaintext)
                    } else {
                        skippedEncrypted.append(key)
                    }
                } else {
                    if key == "noah.notes.v1",
                       (try? JSONDecoder().decode([NoteItem].self, from: value)) == nil {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    preparedDefaults[key] = value
                }
            }
            // strings 不匯入:PIN 永遠不被備份覆寫 (上面只驗數量上限)
            let preparedFiles = try BackupImportGuard.validateEmbeddedFiles(backup.files)
            var carrierImage: UIImage?
            if let carrier = backup.carrierImage {
                guard carrier.count <= BackupImportGuard.maxCarrierImageBytes,
                      let image = UIImage(data: carrier) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                carrierImage = image
            }

            // ---- 寫入,失敗就回復原狀 (原子匯入) ----
            try applyImport(defaults: preparedDefaults, files: preparedFiles)
            if let carrierImage {
                _ = SharedStore.save(carrierImage)
                WidgetCenter.shared.reloadAllTimelines()
            }
            MilestoneStore.shared.reload()
            if skippedEncrypted.isEmpty {
                status = "匯入完成，重新打開 App 看資料"
            } else {
                status = "匯入完成，但舊備份的日記/保險箱在這支手機解不開，已保留原本資料；重新打開 App 看資料"
            }
        } catch {
            status = "匯入失敗，備份碼不對或檔案不對，原本資料沒有被更動"
        }
    }

    /// 日記/保險箱明文必須能 decode 成預期型別,才准匯入,
    /// 避免把壞資料加密存進去之後每次開啟都解不開。
    private static func isValidEncryptedPayload(_ data: Data, forKey key: String) -> Bool {
        switch key {
        case "noah.diary.v1":
            return (try? JSONDecoder().decode([DiaryEntry].self, from: data)) != nil
        case "noah.vault.v1":
            return (try? JSONDecoder().decode([NoteItem].self, from: data)) != nil
        default:
            return false
        }
    }

    /// 原子寫入匯入內容:先備份會被覆寫的 defaults 與檔案,
    /// 任一步失敗就全部回復,不留部分匯入。
    private func applyImport(defaults: [String: Data], files: [String: Data]) throws {
        let standard = UserDefaults.standard
        var previousDefaults: [String: Data] = [:]
        for key in defaults.keys {
            if let previous = standard.data(forKey: key) {
                previousDefaults[key] = previous
            }
        }
        let folder = DiaryImageFiles.directory
        let rollbackFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("NoahArk-import-rollback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: rollbackFolder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        defer { try? FileManager.default.removeItem(at: rollbackFolder) }
        var overwrittenFiles: [String] = []
        var createdFiles: [String] = []
        do {
            for (key, value) in defaults {
                standard.set(value, forKey: key)
            }
            for (name, fileData) in files {
                let destination = folder.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.copyItem(
                        at: destination,
                        to: rollbackFolder.appendingPathComponent(name)
                    )
                    overwrittenFiles.append(name)
                } else {
                    createdFiles.append(name)
                }
                try fileData.write(to: destination,
                                   options: [.atomic, .completeFileProtection])
            }
        } catch {
            for key in defaults.keys {
                if let previous = previousDefaults[key] {
                    standard.set(previous, forKey: key)
                } else {
                    standard.removeObject(forKey: key)
                }
            }
            for name in createdFiles {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
            for name in overwrittenFiles {
                let destination = folder.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: destination)
                try? FileManager.default.copyItem(
                    at: rollbackFolder.appendingPathComponent(name), to: destination
                )
                try? SecureStore.setCompleteFileProtection(at: destination)
            }
            throw error
        }
    }

}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var onComplete: (() -> Void)? = nil
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in onComplete?() }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Apple 提醒 / 行事曆同步

@MainActor
final class EventKitService: ObservableObject {
    @Published var reminders: [EKReminder] = []
    @Published var events: [EKEvent] = []
    @Published var reminderAccess = false
    @Published var eventAccess = false
    @Published var errorMessage = ""

    private let store = EKEventStore()

    init() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.reload()
            }
        }
    }

    func requestAndLoad() async {
        do {
            reminderAccess = try await store.requestFullAccessToReminders()
        } catch {
            reminderAccess = false
        }
        do {
            eventAccess = try await store.requestFullAccessToEvents()
        } catch {
            eventAccess = false
        }
        await reload()
    }

    func reload() async {
        if reminderAccess {
            let predicate = store.predicateForReminders(in: nil)
            let fetched: [EKReminder] = await withCheckedContinuation { continuation in
                store.fetchReminders(matching: predicate) { reminders in
                    continuation.resume(returning: reminders ?? [])
                }
            }
            reminders = fetched.sorted {
                if $0.isCompleted != $1.isCompleted { return !$0.isCompleted }
                let lhs = $0.dueDateComponents?.date ?? .distantFuture
                let rhs = $1.dueDateComponents?.date ?? .distantFuture
                return lhs < rhs
            }
        }
        if eventAccess {
            let start = Date().addingTimeInterval(-180 * 24 * 60 * 60)
            let end = Date().addingTimeInterval(365 * 24 * 60 * 60)
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
            await MilestoneCalendarSync.importFromApple()
        }
    }

    func findReminder(withID id: String) -> EKReminder? {
        reminders.first { $0.calendarItemIdentifier == id }
    }

    func findEvent(withID id: String) -> EKEvent? {
        events.first { $0.calendarItemIdentifier == id }
    }

    func toggleReminder(_ reminder: EKReminder) async {
        reminder.isCompleted.toggle()
        save(reminder)
        await reload()
    }

    func saveReminder(id: String?, title: String, notes: String, hasDue: Bool, dueDate: Date) async {
        let reminder: EKReminder
        if let id, let existing = findReminder(withID: id) {
            reminder = existing
        } else {
            reminder = EKReminder(eventStore: store)
            reminder.calendar = store.defaultCalendarForNewReminders()
        }
        reminder.title = title
        reminder.notes = notes.isEmpty ? nil : notes
        reminder.dueDateComponents = hasDue
            ? Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: dueDate)
            : nil
        save(reminder)
        await reload()
    }

    func deleteReminder(_ reminder: EKReminder) async {
        do {
            try store.remove(reminder, commit: true)
        } catch {
            errorMessage = "刪除提醒失敗：\(error.localizedDescription)"
        }
        await reload()
    }

    private func save(_ reminder: EKReminder) {
        do {
            try store.save(reminder, commit: true)
        } catch {
            errorMessage = "儲存提醒失敗：\(error.localizedDescription)"
        }
    }

    func saveEvent(id: String?, title: String, location: String, coordinate: CLLocationCoordinate2D?, alarmMinutes: Int?, start: Date, end: Date, isAllDay: Bool) async {
        let event: EKEvent
        if let id, let existing = findEvent(withID: id) {
            event = existing
        } else {
            event = EKEvent(eventStore: store)
            event.calendar = store.defaultCalendarForNewEvents
        }
        event.title = title
        event.location = location.isEmpty ? nil : location
        if !location.isEmpty {
            let structured = EKStructuredLocation(title: location)
            if let coordinate {
                structured.geoLocation = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            }
            event.structuredLocation = structured
        } else {
            event.structuredLocation = nil
        }
        if let alarms = event.alarms {
            for alarm in alarms { event.removeAlarm(alarm) }
        }
        if let alarmMinutes {
            event.addAlarm(EKAlarm(relativeOffset: TimeInterval(-alarmMinutes * 60)))
        }
        event.startDate = start
        event.endDate = max(end, start.addingTimeInterval(60))
        event.isAllDay = isAllDay
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            errorMessage = "儲存行程失敗：\(error.localizedDescription)"
        }
        await reload()
    }

    func deleteEvent(_ event: EKEvent) async {
        do {
            try store.remove(event, span: .thisEvent, commit: true)
        } catch {
            errorMessage = "刪除行程失敗：\(error.localizedDescription)"
        }
        await reload()
    }
}

// MARK: - 記事本

struct NoteItem: Identifiable, Codable {
    var id = UUID()
    var title: String
    var body: String
    var updatedAt = Date()
    var imageFiles: [String] = []
    var liveVideoFiles: [String: String] = [:]
    var linkURLs: [String] = []

    init(id: UUID = UUID(), title: String, body: String) {
        self.id = id
        self.title = title
        self.body = body
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        // 檔名只接受安全的單一檔名 (無路徑成分、副檔名白名單),
        // 拒絕備份/資料裡植入的 ../ 路徑穿越字串
        imageFiles = (try container.decodeIfPresent([String].self, forKey: .imageFiles) ?? [])
            .filter { BackupImportGuard.isExactSafeEmbeddedFileName($0) }
        liveVideoFiles = (try container.decodeIfPresent([String: String].self, forKey: .liveVideoFiles) ?? [:])
            .filter {
                BackupImportGuard.isExactSafeEmbeddedFileName($0.key)
                    && BackupImportGuard.isExactSafeEmbeddedFileName($0.value)
            }
        linkURLs = try container.decodeIfPresent([String].self, forKey: .linkURLs) ?? []
    }
}

final class NotesStore: ObservableObject {
    @Published var notes: [NoteItem] = [] {
        didSet { save() }
    }
    /// 保險箱資料存在但解不開 (或加密儲存失敗):停用儲存,原始
    /// 資料保持不動,畫面顯示復原提示,不用範例/空白覆蓋它。
    @Published private(set) var isLoadFailed = false

    private let key: String
    private var isLoading = false
    private var isEncrypted: Bool { key == "noah.vault.v1" }

    init(key: String = "noah.notes.v1", presets: [NoteItem]? = nil) {
        self.key = key
        if isEncrypted {
            // 保險箱:加密載入,舊明文只做一次性遷移,解不開 fail closed
            switch SecureStore.loadEncryptedOrLegacyPlaintext(forKey: key, isValidPlaintext: {
                (try? JSONDecoder().decode([NoteItem].self, from: $0)) != nil
            }) {
            case .missing:
                notes = presets ?? []
            case .loaded(let data), .migratedPlaintext(let data):
                if let decoded = try? JSONDecoder().decode([NoteItem].self, from: data) {
                    isLoading = true
                    notes = decoded
                    isLoading = false
                } else {
                    isLoadFailed = true
                    notes = []
                }
            case .undecryptable:
                isLoadFailed = true
                notes = []
            }
        } else if let raw = UserDefaults.standard.data(forKey: key),
                  let decoded = try? JSONDecoder().decode([NoteItem].self, from: raw) {
            isLoading = true
            notes = decoded
            isLoading = false
        } else if let presets {
            notes = presets
        } else {
            notes = [
                NoteItem(
                    title: "歡迎使用記事本",
                    body: "這裡可以隨手記下想記的事情。\n\n點右上角的 + 可以新增一則記事，點進來就能編輯，往左滑可以刪除。寫好的內容會自動存在手機裡。"
                ),
                NoteItem(
                    title: "待辦事項範例",
                    body: "☐ 要買的東西\n☐ 要打的電話\n☐ 要繳的費用\n\n完成一項就把 ☐ 改成 ☑，或直接把那一行刪掉。"
                )
            ]
        }
    }

    private func save() {
        guard !isLoading, !isLoadFailed else { return }
        guard let data = try? JSONEncoder().encode(notes) else { return }
        if isEncrypted {
            // 保險箱加密儲存;加密失敗就停用儲存 (fail closed),
            // 絕不退回明文寫入
            guard let sealed = try? SecureStore.encrypt(data) else {
                DispatchQueue.main.async { self.isLoadFailed = true }
                return
            }
            UserDefaults.standard.set(sealed, forKey: key)
        } else {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// 加密資料解不開時的復原畫面:說明資料還在、已停用儲存,
/// 引導用加密備份還原,不提供會覆蓋原始資料的操作。
struct SecureLoadRecoveryView: View {
    let name: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.shield")
                .font(.largeTitle)
                .foregroundStyle(Theme.pink)
            Text("\(name)資料解不開")
                .font(.headline)
                .foregroundStyle(Theme.pink)
            Text("這支手機上有一份\(name)資料，但用這支手機的金鑰解不開(換手機或重新安裝後可能發生)。為了不覆蓋它，現在先停用儲存，原本資料還在。\n\n請回首頁點備份圖示，匯入你之前匯出的加密備份檔來還原；如果沒有備份，這份資料無法復原。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum NotesTab: String, CaseIterable {
    case mine = "我的記事"
    case reminders = "提醒"
    case events = "行事曆"
}

struct NotesView: View {
    @StateObject private var store = NotesStore()
    @StateObject private var eventKit = EventKitService()
    @State private var tab: NotesTab = .mine
    @State private var editingReminderID: String?
    @State private var showingNewReminder = false
    @State private var editingEventID: String?
    @State private var showingNewEvent = false
    @State private var showingNewMilestone = false
    @State private var showingEventKindChoice = false
    @State private var editingMilestone: MilestoneItem?

    var body: some View {
        // 分頁列固定在頂部玻璃條裡(safeAreaInset),列表內容
        // 捲動時會透到分頁列和標題玻璃下方,不再被實色擋住。
        Group {
            switch tab {
            case .mine:
                myNotesList
            case .reminders:
                remindersList
            case .events:
                eventsList
            }
        }
        // 按鈕列放導覽列 principal,進 2.2 公分單層玻璃裡,
        // 不再用 safeAreaInset 把按鈕列推到玻璃下方。
        .creamPage(title: "時光手帳")
        .safeAreaInset(edge: .top, spacing: 0) {
            tabBar
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.cream.opacity(0.85))
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    switch tab {
                    case .mine:
                        store.notes.insert(NoteItem(title: "", body: ""), at: 0)
                    case .reminders:
                        showingNewReminder = true
                    case .events:
                        showingEventKindChoice = true
                    }
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .task {
            await eventKit.requestAndLoad()
        }
        .sheet(isPresented: $showingNewReminder) {
            ReminderEditorView(eventKit: eventKit, reminderID: nil)
        }
        .sheet(item: Binding(
            get: { editingReminderID.map { IdentifiedString(value: $0) } },
            set: { editingReminderID = $0?.value }
        )) { item in
            ReminderEditorView(eventKit: eventKit, reminderID: item.value)
        }
        .confirmationDialog("新增什麼？", isPresented: $showingEventKindChoice, titleVisibility: .visible) {
            // 選單收完再呈現 sheet,連續觸發會被系統吞掉
            Button("新增行程") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    showingNewEvent = true
                }
            }
            Button("新增倒數紀念") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    showingNewMilestone = true
                }
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showingNewEvent) {
            EventEditorView(eventKit: eventKit, eventID: nil)
        }
        .sheet(isPresented: $showingNewMilestone) {
            MilestoneEditorView(item: nil, defaultDay: Date())
        }
        .sheet(item: $editingMilestone) { item in
            MilestoneEditorView(item: item, defaultDay: item.date)
        }
        .sheet(item: Binding(
            get: { editingEventID.map { IdentifiedString(value: $0) } },
            set: { editingEventID = $0?.value }
        )) { item in
            EventEditorView(eventKit: eventKit, eventID: item.value)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            ForEach(NotesTab.allCases, id: \.self) { item in
                Button {
                    tab = item
                } label: {
                    Text(item.rawValue)
                        .font(.footnote.bold())
                        .foregroundStyle(tab == item ? Theme.buttonText
                                         : Theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(tab == item ? Theme.buttonFill
                                    : Theme.unselectedFill)
                        .clipShape(Capsule())
                        .overlay {
                            Capsule().stroke(tab == item ? Theme.buttonFill
                                             : Theme.secondaryBorder,
                                             lineWidth: 1.5)
                        }
                        .contentShape(Capsule())
                }
            }
        }
    }

    private var myNotesList: some View {
        List {
            NavigationLink {
                LockGateView(feature: .vault) { VaultView() }
                    .lockPrompt(for: .vault)
            } label: {
                Label("保險箱", systemImage: "lock.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
            }
            .listRowBackground(Theme.card)
            .listRowSeparator(.hidden)

            ForEach(store.notes) { note in
                NavigationLink {
                    NoteEditorView(note: binding(for: note))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.title.isEmpty ? "未命名記事" : note.title)
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                            .lineLimit(2)
                        if !note.body.isEmpty {
                            Text(note.body)
                                .font(.footnote)
                                .foregroundStyle(Theme.pink)
                                .lineLimit(2)
                        }
                    }
                }
                .listRowBackground(Theme.card)
                .listRowSeparator(.hidden)
            }
            .onDelete { offsets in
                store.notes.remove(atOffsets: offsets)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
    }

    private var remindersList: some View {
        Group {
            if !eventKit.reminderAccess {
                permissionView(text: "還沒有允許讀取 Apple 提醒。按下面的按鈕允許後，這裡就會自動顯示你的提醒事項，在這裡新增、打勾、刪除也會同步回 Apple 提醒。")
            } else if eventKit.reminders.isEmpty {
                emptyView(text: "Apple 提醒目前沒有事項。點右上角 + 新增一則，會同步到 Apple 提醒。")
            } else {
                List {
                    ForEach(eventKit.reminders, id: \.calendarItemIdentifier) { reminder in
                        HStack(alignment: .top, spacing: 17.4) {
                            Button {
                                Task { await eventKit.toggleReminder(reminder) }
                            } label: {
                                Image(systemName: reminder.isCompleted ? "checkmark.circle.fill" : "circle")
                                    .font(.headline)
                                    .foregroundStyle(Theme.pink)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                editingReminderID = reminder.calendarItemIdentifier
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(reminder.title ?? "未命名提醒")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(Theme.pink)
                                        .lineLimit(2)
                                        .strikethrough(reminder.isCompleted, color: Theme.pink)
                                    if let due = reminder.dueDateComponents?.date {
                                        Text(NoahDate.textWithTime(due))
                                            .font(.footnote)
                                            .foregroundStyle(Theme.pink)
                                    }
                                    if let notes = reminder.notes, !notes.isEmpty {
                                        Text(notes)
                                            .font(.footnote)
                                            .foregroundStyle(Theme.pink)
                                            .lineLimit(2)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                        .listRowBackground(Theme.card)
                        .listRowSeparator(.hidden)
                    }
                    .onDelete { offsets in
                        let targets = offsets.map { eventKit.reminders[$0] }
                        Task {
                            for reminder in targets {
                                await eventKit.deleteReminder(reminder)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .refreshable {
                    await eventKit.reload()
                }
            }
        }
    }

    private var eventsList: some View {
        Group {
            if !eventKit.eventAccess {
                permissionView(text: "還沒有允許讀取 Apple 行事曆。按下面的按鈕允許後，這裡就會自動顯示你的行程，在這裡新增、修改、刪除也會同步回 Apple 行事曆。")
            } else {
                EventsCalendarView(eventKit: eventKit) { eventID in
                    if let event = eventKit.findEvent(withID: eventID),
                       let parsed = MilestoneCalendarSync.parse(event),
                       let local = MilestoneStore.shared.items.first(where: { $0.id == parsed.id }) {
                        editingMilestone = local
                    } else {
                        editingEventID = eventID
                    }
                }
            }
        }
    }

    private func permissionView(text: String) -> some View {
        VStack(spacing: 20) {
            Text(text)
                .foregroundStyle(Theme.pink)
            Button {
                Task { await eventKit.requestAndLoad() }
            } label: {
                PinkButtonLabel(title: "允許存取", systemImage: "checkmark.shield")
            }
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("到設定開啟權限")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func emptyView(text: String) -> some View {
        Text(text)
            .foregroundStyle(Theme.pink)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func binding(for note: NoteItem) -> Binding<NoteItem> {
        Binding(
            get: { store.notes.first(where: { $0.id == note.id }) ?? note },
            set: { newValue in
                if let index = store.notes.firstIndex(where: { $0.id == note.id }) {
                    var updated = newValue
                    updated.updatedAt = Date()
                    store.notes[index] = updated
                }
            }
        )
    }
}

struct IdentifiedString: Identifiable {
    let value: String
    var id: String { value }
}

struct NoteEditorView: View {
    @Binding var note: NoteItem
    @State private var showingPhotoPicker = false
    @State private var viewingImage: String?
    @State private var showingLinkPrompt = false
    @State private var linkText = ""
    @State private var linkError = ""
    @State private var showingCalculator = false

    private var detectedLinks: [URL] {
        note.linkURLs.compactMap { URL(string: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("", text: $note.title, prompt: Text("標題").foregroundStyle(Theme.pink))
                .font(.headline)
                .foregroundStyle(Theme.pink)
                .padding()
                .pinkBorderBox()

            HStack(spacing: 8) {
                toolButton(title: "連結", systemImage: "link") { showingLinkPrompt = true }
                toolButton(title: "圖片", systemImage: "photo.badge.plus") { showingPhotoPicker = true }
                toolButton(title: "序號", systemImage: "list.number") { insertNumber() }
                toolButton(title: "計算機", systemImage: "plus.forwardslash.minus") { showingCalculator = true }
            }

            if !note.imageFiles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(note.imageFiles, id: \.self) { file in
                            ZStack(alignment: .topTrailing) {
                                Button {
                                    viewingImage = file
                                } label: {
                                    DiaryImageThumbnail(file: file)
                                }
                                Button {
                                    // 配對影片一起刪,不留孤兒檔
                                    if let video = note.liveVideoFiles[file] {
                                        DiaryImageFiles.delete(video)
                                    }
                                    note.imageFiles.removeAll { $0 == file }
                                    note.liveVideoFiles[file] = nil
                                    DiaryImageFiles.delete(file)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(Theme.pink)
                                        .background(Theme.cream)
                                        .clipShape(Circle())
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .offset(x: 16, y: -16)
                                .accessibilityLabel("刪除這張圖片")
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
            }

            TextEditor(text: $note.body)
                .foregroundStyle(Theme.pink)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .padding(8)
                .pinkBorderBox()
                .onChange(of: note.body) { _, newBody in
                    extractPastedLinks(from: newBody)
                }

            if !linkError.isEmpty {
                Text(linkError)
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.nosePink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !detectedLinks.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(detectedLinks, id: \.absoluteString) { url in
                        LinkPreviewCard(url: url)
                            .contextMenu {
                                Button(role: .destructive) {
                                    note.linkURLs.removeAll { $0 == url.absoluteString }
                                } label: {
                                    Label("刪除這個連結", systemImage: "trash")
                                }
                            }
                    }
                }
            }
        }
        .padding()
        .creamPage(title: "時光手帳")
        .alert("插入連結", isPresented: $showingLinkPrompt) {
            TextField("https://", text: $linkText)
                .keyboardType(.URL)
                .autocorrectionDisabled()
            Button("插入") {
                let trimmed = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
                let url = URL(string: trimmed)
                let scheme = url?.scheme?.lowercased()
                if trimmed.isEmpty || url?.host == nil
                    || (scheme != "https" && scheme != "http") {
                    linkError = "連結格式不對，要是 https:// 開頭的完整網址，沒有加入"
                } else if note.linkURLs.contains(trimmed) {
                    linkError = "這個連結已經加過了"
                } else {
                    note.linkURLs.append(trimmed)
                    linkError = ""
                }
                linkText = ""
            }
            Button("取消", role: .cancel) { linkText = "" }
        }
        .sheet(isPresented: $showingPhotoPicker) {
            DiaryPhotoPicker { picked in
                for item in picked {
                    note.imageFiles.append(item.imageFile)
                    if let videoFile = item.videoFile {
                        note.liveVideoFiles[item.imageFile] = videoFile
                    }
                }
            }
        }
        .sheet(item: $viewingImage) { file in
            DiaryImageViewer(imageFile: file, videoFile: note.liveVideoFiles[file])
        }
        .sheet(isPresented: $showingCalculator) {
            CalculatorView { text in
                appendToBody(text)
            }
        }
    }

    private func toolButton(
        title: String, systemImage: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.footnote.bold())
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .secondaryButtonBox()
                .contentShape(Rectangle())
        }
    }

    private func extractPastedLinks(from body: String) {
        // 直接貼進內文的長連結，自動收起來變成預覽卡片，版面保持乾淨
        guard let last = body.last, last.isWhitespace,
              let detector = try? NSDataDetector(
                  types: NSTextCheckingResult.CheckingType.link.rawValue
              ) else { return }
        let range = NSRange(body.startIndex..., in: body)
        let matches = detector.matches(in: body, range: range)
            .filter { $0.url?.absoluteString.contains("://") == true }
        guard !matches.isEmpty else { return }
        var cleaned = body
        for match in matches.reversed() {
            if let url = match.url, !note.linkURLs.contains(url.absoluteString) {
                note.linkURLs.append(url.absoluteString)
            }
            if let matchRange = Range(match.range, in: cleaned) {
                cleaned.removeSubrange(matchRange)
            }
        }
        note.body = cleaned
            .replacingOccurrences(of: "\n\n\n", with: "\n\n")
    }

    private func appendToBody(_ text: String) {
        if note.body.isEmpty {
            note.body = text
        } else if note.body.hasSuffix("\n") {
            note.body += text
        } else {
            note.body += "\n" + text
        }
    }

    private func insertNumber() {
        let numberedLines = note.body
            .components(separatedBy: "\n")
            .filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard let dotIndex = trimmed.firstIndex(of: ".") else { return false }
                let prefix = trimmed[..<dotIndex]
                return !prefix.isEmpty && prefix.allSatisfy(\.isNumber)
            }
        appendToBody("\(numberedLines.count + 1). ")
    }
}

struct CalculatorView: View {
    let onInsert: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var expression = ""
    @State private var resultText = ""
    @State private var calcError = ""

    private let rows: [[String]] = [
        ["7", "8", "9", "÷"],
        ["4", "5", "6", "×"],
        ["1", "2", "3", "-"],
        ["0", ".", "⌫", "+"]
    ]

    var body: some View {
        VStack(spacing: 16) {
            PageTitle(title: "計算機")
                .font(.headline)

            VStack(alignment: .trailing, spacing: 8) {
                Text(expression.isEmpty ? "0" : expression)
                    .font(.title2.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(2)
                Text(resultText.isEmpty ? " " : "= \(resultText)")
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !calcError.isEmpty {
                    Text(calcError)
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.nosePink)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding()
            .pinkBorderBox()

            ForEach(rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(row, id: \.self) { key in
                        Button {
                            tap(key)
                        } label: {
                            Text(key)
                                .font(.title3.bold())
                                .foregroundStyle(Theme.secondaryText)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .padding(.vertical, 16)
                                .secondaryButtonBox()
                                .contentShape(Rectangle())
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                Button {
                    expression = ""
                    resultText = ""
                    calcError = ""
                } label: {
                    Text("清除")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.vertical, 14)
                        .secondaryButtonBox()
                        .contentShape(Rectangle())
                }
                Button {
                    calculate()
                } label: {
                    Text("=")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.buttonText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.buttonFill)
                        .clipShape(Capsule())
                }
            }

            Button {
                calculate()
                if !resultText.isEmpty {
                    onInsert("\(expression)=\(resultText)")
                    dismiss()
                }
            } label: {
                PinkButtonLabel(title: "算式貼到內文", systemImage: "doc.on.doc")
            }

            Button {
                calculate()
                if !resultText.isEmpty {
                    onInsert(resultText)
                    dismiss()
                }
            } label: {
                Text("只貼結果")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 14)
                    .secondaryButtonBox()
                    .contentShape(Rectangle())
            }

            Spacer()
        }
        .padding()
        .background(Theme.cream.ignoresSafeArea())
    }

    private func tap(_ key: String) {
        if key == "⌫" {
            if !expression.isEmpty { expression.removeLast() }
        } else {
            expression += key
        }
        resultText = ""
        calcError = ""
    }

    private func calculate() {
        var parser = ExpressionParser(expression)
        guard let number = parser.parse(), number.isFinite else {
            resultText = ""
            calcError = expression.isEmpty
                ? "先輸入算式" : "算式不完整或除以 0，檢查一下再算"
            return
        }
        calcError = ""

        if number == number.rounded() && abs(number) < 1e15 {
            resultText = String(Int(number))
        } else {
            resultText = String(format: "%.10g", number)
        }
    }
}

struct ExpressionParser {
    private let characters: [Character]
    private var index = 0

    init(_ text: String) {
        characters = Array(text.replacingOccurrences(of: " ", with: ""))
    }

    mutating func parse() -> Double? {
        guard !characters.isEmpty, let value = parseExpression(), index == characters.count else {
            return nil
        }
        return value
    }

    private mutating func parseExpression() -> Double? {
        guard var value = parseTerm() else { return nil }
        while index < characters.count && (characters[index] == "+" || characters[index] == "-") {
            let operation = characters[index]
            index += 1
            guard let next = parseTerm() else { return nil }
            value = operation == "+" ? value + next : value - next
        }
        return value
    }

    private mutating func parseTerm() -> Double? {
        guard var value = parseFactor() else { return nil }
        while index < characters.count && (characters[index] == "×" || characters[index] == "÷") {
            let operation = characters[index]
            index += 1
            guard let next = parseFactor() else { return nil }
            if operation == "÷" {
                guard next != 0 else { return nil }
                value /= next
            } else {
                value *= next
            }
        }
        return value
    }

    private mutating func parseFactor() -> Double? {
        guard index < characters.count else { return nil }
        if characters[index] == "-" {
            index += 1
            guard let value = parseFactor() else { return nil }
            return -value
        }
        var text = ""
        var sawDot = false
        while index < characters.count {
            let character = characters[index]
            if character.isNumber {
                text.append(character)
                index += 1
            } else if character == "." && !sawDot {
                sawDot = true
                text.append(character)
                index += 1
            } else {
                break
            }
        }
        return Double(text)
    }
}



struct LinkPreviewData: Equatable {
    var title: String
    /// 預覽圖直接存下載好的資料 (已通過 SSRF 檢查與大小上限),
    /// 不讓 AsyncImage 自己去抓未檢查的 og:image 網址。
    var imageData: Data?
}

enum LinkPreviewService {
    // 多個預覽卡同時 fetch 會並行讀寫 cache,加鎖保護。
    private static var cache: [String: LinkPreviewData] = [:]
    private static let cacheLock = NSLock()
    private static func cachedValue(for key: String) -> LinkPreviewData? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cache[key]
    }
    private static func storeInCache(_ value: LinkPreviewData, for key: String) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cache.count > 100 { cache.removeAll() }
        cache[key] = value
    }
    private static let maxHTMLBytes = 2 * 1024 * 1024
    private static let maxImageBytes = 5 * 1024 * 1024
    private static let maxOEmbedBytes = 512 * 1024

    // MARK: URL 檢查 (SSRF 防護)

    /// 同步檢查:https、無帳密、只准 443 port、主機名合法,
    /// IP literal (含整數/hex/octal/短寫法與 IPv6) 必須是公開位址。
    /// 一般主機名還要再過 isAllowedResolved 的 DNS 檢查。
    static func isAllowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil,
              url.port == nil || url.port == 443,
              var host = url.host?.lowercased(), !host.isEmpty,
              !host.contains("%") else { return false }
        if host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty else { return false }
        if host == "localhost" || host.hasSuffix(".localhost")
            || host.hasSuffix(".local") || host.hasSuffix(".internal")
            || host.hasSuffix(".home.arpa") { return false }
        if host.contains(":") {
            guard let bytes = ipv6Bytes(host) else { return false }
            return isPublicIPv6(bytes)
        }
        if let ipv4 = parseNumericIPv4(host) {
            return isPublicIPv4(ipv4)
        }
        if looksLikeNumericHost(host) { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        for label in labels {
            guard !label.isEmpty, label.count <= 63,
                  label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }),
                  !label.hasPrefix("-"), !label.hasSuffix("-") else { return false }
        }
        guard let tld = labels.last, !tld.allSatisfy({ $0.isNumber }) else { return false }
        return true
    }

    /// 主機名解析後全部位址都必須是公開 IP,才准連線。
    /// 已知殘餘風險:檢查與實際連線是兩次 DNS 解析,擋不住
    /// DNS rebinding 的 TOCTOU (攻擊者域名第二次解析回內網);
    /// URLSession 無法釘住 IP 又保留 TLS SNI/憑證驗證。
    static func isAllowedResolved(_ url: URL) async -> Bool {
        guard isAllowed(url), var host = url.host?.lowercased() else { return false }
        if host.hasSuffix(".") { host.removeLast() }
        if host.contains(":") || parseNumericIPv4(host) != nil {
            return true // IP literal 已在 isAllowed 檢查過
        }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: resolvesOnlyToPublicAddresses(host))
            }
        }
    }

    private static func resolvesOnlyToPublicAddresses(_ host: String) -> Bool {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var results: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, "443", &hints, &results) == 0,
              let first = results else { return false }
        defer { freeaddrinfo(first) }
        var sawAddress = false
        var current: UnsafeMutablePointer<addrinfo>? = first
        while let info = current {
            defer { current = info.pointee.ai_next }
            guard let sockaddr = info.pointee.ai_addr else { continue }
            switch Int32(sockaddr.pointee.sa_family) {
            case AF_INET:
                sawAddress = true
                let address = sockaddr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
                }
                guard isPublicIPv4(address) else { return false }
            case AF_INET6:
                sawAddress = true
                var sin6 = sockaddr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                    $0.pointee
                }
                let bytes = withUnsafeBytes(of: &sin6.sin6_addr) { Array($0) }
                guard isPublicIPv6(bytes) else { return false }
            default:
                continue
            }
        }
        return sawAddress
    }

    /// 解析 inet_aton 接受的 IPv4 寫法:1~4 段,每段可為十進位、
    /// 0x 十六進位、0 開頭八進位 (2130706433、0x7f000001、
    /// 0177.0.0.1、127.1 全都是 127.0.0.1)。非數字形式回傳 nil。
    static func parseNumericIPv4(_ host: String) -> UInt32? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var values: [UInt64] = []
        for part in parts {
            guard let value = parseNumericPart(part) else { return nil }
            values.append(value)
        }
        for value in values.dropLast() {
            guard value <= 255 else { return nil }
        }
        let lastBits = 8 * (5 - values.count)
        guard let last = values.last, last < (UInt64(1) << lastBits) else { return nil }
        var address: UInt32 = 0
        for (index, value) in values.dropLast().enumerated() {
            address |= UInt32(value) << (24 - 8 * index)
        }
        address |= UInt32(last)
        return address
    }

    private static func parseNumericPart(_ part: Substring) -> UInt64? {
        guard !part.isEmpty else { return nil }
        let text = String(part)
        if text.hasPrefix("0x") || text.hasPrefix("0X") {
            let digits = text.dropFirst(2)
            guard !digits.isEmpty, digits.allSatisfy({ $0.isHexDigit }) else { return nil }
            return UInt64(digits, radix: 16)
        }
        guard text.allSatisfy({ $0.isNumber }) else { return nil }
        if text.count > 1 && text.hasPrefix("0") {
            guard text.allSatisfy({ ("0"..."7").contains($0) }) else { return nil }
            return UInt64(text, radix: 8)
        }
        return UInt64(text, radix: 10)
    }

    /// 全部標籤都是數字/0x 形式卻解析失敗 (999.1.1.1、08.0.0.1):
    /// 當成可疑 IP 寫法直接擋,不送去 DNS 解析。
    private static func looksLikeNumericHost(_ host: String) -> Bool {
        host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && (part.allSatisfy { $0.isNumber }
                || part.lowercased().hasPrefix("0x"))
        }
    }

    static func isPublicIPv4(_ address: UInt32) -> Bool {
        let a = UInt8(address >> 24)
        let b = UInt8((address >> 16) & 0xFF)
        let c = UInt8((address >> 8) & 0xFF)
        switch a {
        case 0, 10, 127:
            return false
        case 100:
            return !(64...127).contains(b) // CGNAT 100.64/10
        case 169:
            return b != 254 // link-local
        case 172:
            return !(16...31).contains(b)
        case 192:
            if b == 168 { return false }
            if b == 0 { return c != 0 && c != 2 } // 192.0.0.0/24、TEST-NET-1
            if b == 88 { return c != 99 } // 6to4 relay (已棄用)
            return true
        case 198:
            if (18...19).contains(b) { return false } // benchmark
            if b == 51 { return c != 100 } // TEST-NET-2
            return true
        case 203:
            if b == 0 { return c != 113 } // TEST-NET-3
            return true
        case 224...255:
            return false // multicast、保留、broadcast
        default:
            return true
        }
    }

    private static func ipv6Bytes(_ host: String) -> [UInt8]? {
        var address = in6_addr()
        let result = host.withCString { inet_pton(AF_INET6, $0, &address) }
        guard result == 1 else { return nil }
        return withUnsafeBytes(of: &address) { Array($0) }
    }

    static func isPublicIPv6(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 16 else { return false }
        if bytes.allSatisfy({ $0 == 0 }) { return false } // ::
        if bytes[..<15].allSatisfy({ $0 == 0 }) && bytes[15] == 1 { return false } // ::1
        if bytes[0] == 0xFF { return false } // multicast
        if bytes[0] & 0xFE == 0xFC { return false } // ULA fc00::/7
        if bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80 { return false } // link-local fe80::/10
        if bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] == 0x0D && bytes[3] == 0xB8 {
            return false // 文件範例 2001:db8::/32
        }
        // IPv4-mapped ::ffff:a.b.c.d 與 NAT64 64:ff9b::/96:檢查內嵌 IPv4
        let mapped = bytes[..<10].allSatisfy({ $0 == 0 })
            && bytes[10] == 0xFF && bytes[11] == 0xFF
        let nat64 = bytes[0] == 0x00 && bytes[1] == 0x64
            && bytes[2] == 0xFF && bytes[3] == 0x9B
            && bytes[4..<12].allSatisfy({ $0 == 0 })
        if mapped || nat64 {
            let ipv4 = (UInt32(bytes[12]) << 24) | (UInt32(bytes[13]) << 16)
                | (UInt32(bytes[14]) << 8) | UInt32(bytes[15])
            return isPublicIPv4(ipv4)
        }
        // 6to4 / Teredo 轉換前綴可內嵌任意 IPv4,直接擋
        if bytes[0] == 0x20 && bytes[1] == 0x02 { return false }
        if bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] == 0 && bytes[3] == 0 {
            return false
        }
        return true
    }

    // MARK: 下載 (串流上限 + redirect 逐跳檢查)

    private static func download(
        _ url: URL, maxBytes: Int
    ) async -> (Data, HTTPURLResponse)? {
        guard await isAllowedResolved(url) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        guard let (data, response) = try? await LinkPreviewFetcher(
            maxBytes: maxBytes
        ).fetch(request), response.statusCode == 200 else { return nil }
        return (data, response)
    }

    private static func downloadImage(_ url: URL) async -> Data? {
        guard let (data, response) = await download(url, maxBytes: maxImageBytes),
              response.mimeType == nil
                || (response.mimeType ?? "").hasPrefix("image/"),
              UIImage(data: data) != nil else { return nil }
        return data
    }

    static func fetch(_ url: URL) async -> LinkPreviewData {
        var result = LinkPreviewData(title: url.host ?? url.absoluteString, imageData: nil)
        guard isAllowed(url) else { return result }
        if let cached = cachedValue(for: url.absoluteString) {
            return cached
        }

        // Instagram 先試 oEmbed，拿不到再抓網頁
        if let host = url.host?.lowercased(),
           host == "instagram.com" || host.hasSuffix(".instagram.com") {
            if let oembed = await fetchInstagramOEmbed(url) {
                result = oembed
                storeInCache(result, for: url.absoluteString)
                return result
            }
        }

        if let (data, _) = await download(url, maxBytes: maxHTMLBytes),
           let html = String(data: data, encoding: .utf8) {
            if let title = metaContent(html, property: "og:title")
                ?? metaContent(html, property: "twitter:title")
                ?? pageTitle(html) {
                result.title = title
            }
            if let image = metaContent(html, property: "og:image")
                ?? metaContent(html, property: "twitter:image"),
               let imageURL = URL(string: image, relativeTo: url)?.absoluteURL {
                // og:image 一樣要過 SSRF 檢查與大小上限才下載
                result.imageData = await downloadImage(imageURL)
            }
        }
        storeInCache(result, for: url.absoluteString)
        return result
    }

    private static func fetchInstagramOEmbed(_ url: URL) async -> LinkPreviewData? {
        var components = URLComponents(string: "https://api.instagram.com/oembed/")
        components?.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        guard let oembedURL = components?.url,
              let (data, _) = await download(oembedURL, maxBytes: maxOEmbedBytes),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let title = (json["title"] as? String)
            ?? (json["author_name"] as? String)
            ?? "Instagram"
        var imageData: Data?
        if let image = (json["thumbnail_url"] as? String).flatMap({ URL(string: $0) }) {
            imageData = await downloadImage(image)
        }
        return LinkPreviewData(title: title, imageData: imageData)
    }

    private static func metaContent(_ html: String, property: String) -> String? {
        let patterns = [
            "<meta[^>]+property=[\"']\(property)[\"'][^>]+content=[\"']([^\"']+)[\"']",
            "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+property=[\"']\(property)[\"']",
            "<meta[^>]+name=[\"']\(property)[\"'][^>]+content=[\"']([^\"']+)[\"']"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(
                   in: html, range: NSRange(html.startIndex..., in: html)
               ),
               let range = Range(match.range(at: 1), in: html) {
                return decodeEntities(String(html[range]))
            }
        }
        return nil
    }

    private static func pageTitle(_ html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "<title[^>]*>([^<]+)</title>", options: [.caseInsensitive]
        ),
        let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
        let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return decodeEntities(String(html[range]).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func decodeEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}

/// 串流下載:超過大小上限立刻取消,不先把整個 body 下載完才檢查。
/// 每一跳 redirect 都重新做 SSRF 檢查 (含 DNS 解析);不帶
/// cookie/憑證 (ephemeral session)。
private final class LinkPreviewFetcher: NSObject, URLSessionDataDelegate {
    private let maxBytes: Int
    private var data = Data()
    private var response: HTTPURLResponse?
    private var redirectCount = 0
    private var continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>?
    private var session: URLSession?

    init(maxBytes: Int) {
        self.maxBytes = maxBytes
    }

    func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 10
            configuration.timeoutIntervalForResource = 20
            configuration.waitsForConnectivity = false
            configuration.httpCookieStorage = nil
            configuration.urlCredentialStorage = nil
            let session = URLSession(
                configuration: configuration, delegate: self, delegateQueue: nil
            )
            self.session = session
            session.dataTask(with: request).resume()
        }
    }

    private func finish(_ result: Result<(Data, HTTPURLResponse), Error>) {
        guard let continuation else { return }
        self.continuation = nil
        session?.invalidateAndCancel()
        session = nil
        continuation.resume(with: result)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        redirectCount += 1
        guard redirectCount <= 5, let url = request.url,
              LinkPreviewService.isAllowed(url) else {
            completionHandler(nil)
            return
        }
        Task {
            let allowed = await LinkPreviewService.isAllowedResolved(url)
            completionHandler(allowed ? request : nil)
        }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            finish(.failure(URLError(.badServerResponse)))
            return
        }
        self.response = http
        if response.expectedContentLength > Int64(maxBytes) {
            completionHandler(.cancel)
            finish(.failure(URLError(.dataLengthExceedsMaximum)))
            return
        }
        completionHandler(.allow)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data
    ) {
        self.data.append(data)
        if self.data.count > maxBytes {
            dataTask.cancel()
            finish(.failure(URLError(.dataLengthExceedsMaximum)))
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error {
            finish(.failure(error))
        } else if let response {
            finish(.success((data, response)))
        } else {
            finish(.failure(URLError(.badServerResponse)))
        }
    }
}

struct LinkPreviewCard: View {
    let url: URL
    @State private var preview: LinkPreviewData?

    private var domainName: String {
        let host = (url.host ?? "").lowercased()
        let known: [(String, String)] = [
            ("instagram.com", "Instagram"),
            ("youtube.com", "YouTube"),
            ("youtu.be", "YouTube"),
            ("facebook.com", "Facebook"),
            ("fb.watch", "Facebook"),
            ("threads.net", "Threads"),
            ("threads.com", "Threads"),
            ("tiktok.com", "TikTok"),
            ("twitter.com", "X"),
            ("x.com", "X"),
            ("line.me", "LINE"),
            ("google.", "Google"),
            ("apple.com", "Apple"),
            ("shopee.", "蝦皮"),
            ("pchome.", "PChome"),
            ("momoshop.", "momo"),
            ("ruten.", "露天"),
            ("books.com.tw", "博客來"),
            ("wikipedia.org", "維基百科"),
            ("github.com", "GitHub"),
            ("netflix.com", "Netflix"),
            ("spotify.com", "Spotify"),
            ("twitch.tv", "Twitch"),
            ("dcard.tw", "Dcard"),
            ("ptt.cc", "PTT"),
            ("yahoo.", "Yahoo")
        ]
        for (pattern, name) in known where host.contains(pattern) {
            return name
        }
        return url.host ?? "網站"
    }

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                if let imageData = preview?.imageData,
                   let uiImage = UIImage(data: imageData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    Image(systemName: "link")
                        .font(.title3)
                        .foregroundStyle(Theme.pink)
                        .frame(width: 72, height: 72)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(preview?.title ?? "\(domainName)連結")
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("\(domainName)連結 · \(url.host ?? "")")
                        .font(.caption2)
                        .foregroundStyle(Theme.pink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(10)
            .pinkBorderBox()
        }
        .task {
            preview = await LinkPreviewService.fetch(url)
        }
    }
}

// MARK: - 保險箱（我的記事裡的密碼記事本）

struct VaultView: View {
    // 上鎖由外層 LockGateView(feature: .vault) 負責:離開/切換 App
    // 就重新上鎖,內容不進 view hierarchy,預覽看不到。這裡只放內容。
    @StateObject private var store = NotesStore(key: "noah.vault.v1", presets: [])
    @ObservedObject private var lockStore = LockSettingsStore.shared
    @State private var showingChangePIN = false

    var body: some View {
        Group {
            if store.isLoadFailed {
                // 保險箱解不開:顯示復原提示,不覆蓋原始密文
                SecureLoadRecoveryView(name: "保險箱")
            } else {
                vaultList
            }
        }
        .creamPage(title: "保險箱")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 16) {
                    if lockStore.hasPIN(for: .vault) {
                        Button {
                            showingChangePIN = true
                        } label: {
                            Image(systemName: "key")
                                .foregroundStyle(Theme.pink)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                    }
                    if !store.isLoadFailed {
                        Button {
                            store.notes.insert(NoteItem(title: "", body: ""), at: 0)
                        } label: {
                            Image(systemName: "plus")
                                .foregroundStyle(Theme.pink)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingChangePIN) {
            NavigationStack {
                LockChangePINView(
                    feature: .vault,
                    onComplete: { showingChangePIN = false },
                    onCancel: { showingChangePIN = false }
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showingChangePIN = false }
                            .foregroundStyle(Theme.pink)
                    }
                }
            }
        }
    }

    private var vaultList: some View {
        List {
            ForEach(store.notes) { note in
                NavigationLink {
                    NoteEditorView(note: binding(for: note))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.title.isEmpty ? "未命名記事" : note.title)
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                            .lineLimit(2)
                        if !note.body.isEmpty {
                            Text(note.body)
                                .font(.footnote)
                                .foregroundStyle(Theme.pink)
                                .lineLimit(2)
                        }
                    }
                }
                .listRowBackground(Theme.card)
                .listRowSeparator(.hidden)
            }
            .onDelete { offsets in
                store.notes.remove(atOffsets: offsets)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
    }

    private func binding(for note: NoteItem) -> Binding<NoteItem> {
        Binding(
            get: { store.notes.first(where: { $0.id == note.id }) ?? note },
            set: { newValue in
                if let index = store.notes.firstIndex(where: { $0.id == note.id }) {
                    var updated = newValue
                    updated.updatedAt = Date()
                    store.notes[index] = updated
                }
            }
        )
    }
}

// MARK: - 行事曆日曆視圖（週一為第一天，無限上下滑）

struct EventsCalendarView: View {
    @ObservedObject var eventKit: EventKitService
    let onEditEvent: (String) -> Void

    @State private var selectedDay: Date
    @State private var calendarResetToken = 0

    init(eventKit: EventKitService, onEditEvent: @escaping (String) -> Void) {
        self.eventKit = eventKit
        self.onEditEvent = onEditEvent
        _selectedDay = State(
            initialValue: Calendar.current.startOfDay(for: Date()))
    }

    private func goToday() {
        NoahHaptics.tap()
        selectedDay = Calendar.current.startOfDay(for: Date())
        calendarResetToken += 1
    }

    private var selectedDayEvents: [EKEvent] {
        eventKit.events.filter {
            Calendar.current.isDate($0.startDate, inSameDayAs: selectedDay)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            calendarCard

            if selectedDayEvents.isEmpty {
                Text("這天沒有行程")
                    .foregroundStyle(Theme.pink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                Spacer()
            } else {
                List {
                    ForEach(selectedDayEvents, id: \.calendarItemIdentifier) { event in
                        Button {
                            onEditEvent(event.calendarItemIdentifier)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(event.title ?? "未命名行程")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                                    .lineLimit(2)
                                Spacer()
                                if !event.isAllDay {
                                    Text("\(Self.timeText(event.startDate))~\(Self.timeText(event.endDate))")
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(Theme.pink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.card)
                        .listRowSeparator(.hidden)
                    }
                    .onDelete { offsets in
                        let targets = offsets.map { selectedDayEvents[$0] }
                        Task {
                            for event in targets {
                                if let parsed = MilestoneCalendarSync.parse(event),
                                   let local = MilestoneStore.shared.items.first(where: { $0.id == parsed.id }) {
                                    MilestoneStore.shared.delete(local)
                                } else {
                                    await eventKit.deleteEvent(event)
                                }
                            }
                            await eventKit.reload()
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .padding(.top, 4)
    }

    private static func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private var calendarCard: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())

        return VStack(spacing: 6) {
            HStack {
                Text("上下滑看前後月份")
                    .font(.caption2)
                    .foregroundStyle(Theme.muted)
                Spacer()
                Button { goToday() } label: {
                    Text("今天")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.buttonText)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Theme.buttonFill)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            NoahInfiniteCalendar(anchorDay: today,
                                 resetToken: calendarResetToken,
                                 height: 140) { day in
                let isToday = calendar.isDate(day, inSameDayAs: today)
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                let hasEvent = eventKit.events.contains {
                    calendar.isDate($0.startDate, inSameDayAs: day)
                }
                Button {
                    selectedDay = day
                } label: {
                    VStack(spacing: 2) {
                        Text("\(calendar.component(.day, from: day))")
                            .font(.subheadline)
                            .foregroundStyle(isToday ? Theme.buttonText : Theme.pink)
                        Circle()
                            .fill(hasEvent ? (isToday ? Theme.buttonText : Theme.pink) : Color.clear)
                            .frame(width: 5, height: 5)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(isToday ? Theme.buttonFill : Theme.cream)
                    .clipShape(Circle())
                    .overlay {
                        if isSelected && !isToday {
                            Circle().stroke(Theme.pink, lineWidth: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal)
    }
}


// MARK: - 中英文日期時間選擇（時間可選到秒）

struct BilingualDateTimePicker: View {
    let title: String
    @Binding var date: Date
    var showsTime: Bool = true
    var compactEventFormat: Bool = false
    @State private var showingPicker = false

    private var dateText: String {
        NoahDate.text(date)
    }

    private var compactText: String {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                          "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return String(format: "%04d.%02d.%02d %@ %@ %d", year, month, day, timeText, monthNames[month - 1], day)
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    var body: some View {
        Button {
            showingPicker = true
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(compactEventFormat ? compactText : (showsTime ? "\(dateText)  \(timeText)" : dateText))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .truncationMode(.tail)
            }
            .padding()
            .frame(minHeight: 44)
            .secondaryButtonBox()
            .contentShape(Rectangle())
        }
        .sheet(isPresented: $showingPicker) {
            BilingualDateTimeSheet(date: $date, showsTime: showsTime)
        }
    }
}

struct BilingualDateTimeSheet: View {
    @Binding var date: Date
    let showsTime: Bool
    @Environment(\.dismiss) private var dismiss

    @State private var pickedDay: Date
    @State private var displayedMonth: Date
    @State private var hour: Int
    @State private var minute: Int
    @State private var second: Int
    @State private var showingMonthYearWheels = false
    @State private var calendarResetToken = 0

    init(date: Binding<Date>, showsTime: Bool) {
        _date = date
        self.showsTime = showsTime
        let calendar = Calendar.current
        let value = date.wrappedValue
        _pickedDay = State(initialValue: calendar.startOfDay(for: value))
        let comps = calendar.dateComponents([.year, .month], from: value)
        _displayedMonth = State(initialValue: calendar.date(from: comps) ?? value)
        _hour = State(initialValue: calendar.component(.hour, from: value))
        _minute = State(initialValue: calendar.component(.minute, from: value))
        _second = State(initialValue: calendar.component(.second, from: value))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                PageTitle(title: "選擇日期\(showsTime ? "時間" : "")")

                monthCalendar

                if showsTime {
                    HStack(spacing: 0) {
                        wheel(title: "時 Hour", selection: $hour, values: Array(0...23)) {
                            String(format: "%02d", $0)
                        }
                        wheel(title: "分 Minute", selection: $minute, values: Array(0...59)) {
                            String(format: "%02d", $0)
                        }
                        wheel(title: "秒 Second", selection: $second, values: Array(0...59)) {
                            String(format: "%02d", $0)
                        }
                    }
                    .frame(height: 200)
                }

                Button {
                    let calendar = Calendar.current
                    var components = calendar.dateComponents([.year, .month, .day], from: pickedDay)
                    components.hour = showsTime ? hour : 0
                    components.minute = showsTime ? minute : 0
                    components.second = showsTime ? second : 0
                    if let picked = calendar.date(from: components) {
                        date = picked
                    }
                    dismiss()
                } label: {
                    PinkButtonLabel(title: "確定", systemImage: "checkmark")
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
        .presentationDetents([.large])
    }

    // 自製月曆：標題「12 December 2026」，星期小字分兩行寫完整
    private var monthCalendar: some View {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: displayedMonth)
        let month = calendar.component(.month, from: displayedMonth)
        let today = calendar.startOfDay(for: Date())

        return VStack(spacing: 8) {
            HStack {
                Button {
                    withAnimation { showingMonthYearWheels.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(NoahDate.monthTitle(year: year, month: month))
                            .font(.headline.bold()).foregroundStyle(Theme.pink)
                        Image(systemName: showingMonthYearWheels
                              ? "chevron.up" : "chevron.down")
                            .font(.caption.bold()).foregroundStyle(Theme.pink)
                    }
                }.buttonStyle(.plain)
                Spacer()
                Button {
                    displayedMonth = calendar.date(byAdding: .month, value: -1, to: displayedMonth) ?? displayedMonth
                    calendarResetToken += 1
                } label: {
                    Image(systemName: "chevron.left").foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上個月")
                Button {
                    displayedMonth = calendar.date(byAdding: .month, value: 1, to: displayedMonth) ?? displayedMonth
                    calendarResetToken += 1
                } label: {
                    Image(systemName: "chevron.right").foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("下個月")
            }

            if showingMonthYearWheels {
                HStack(spacing: 0) {
                    wheel(title: "月 Month", selection: Binding(
                        get: { month },
                        set: { newMonth in
                            displayedMonth = calendar.date(
                                from: DateComponents(year: year, month: newMonth, day: 1))
                                ?? displayedMonth
                            calendarResetToken += 1
                        }), values: Array(1...12)) {
                        "\($0)月"
                    }
                    wheel(title: "年 Year", selection: Binding(
                        get: { year },
                        set: { newYear in
                            displayedMonth = calendar.date(
                                from: DateComponents(year: newYear, month: month, day: 1))
                                ?? displayedMonth
                            calendarResetToken += 1
                        }), values: Array(1900...2100)) {
                        String($0)
                    }
                }
                .frame(height: 260)
            }

            // 選年月時日曆先收起來蓋住,選完 (收起滾輪) 再展開;
            // 日曆本身無限上下滑看前後月份。
            if !showingMonthYearWheels {
                NoahInfiniteCalendar(
                    anchorDay: displayedMonth,
                    resetToken: calendarResetToken,
                    height: 140,
                    embeddedInPageScroll: true,
                    weekdayLabels: ["Mon", "Tue", "Wed", "Thu",
                                    "Fri", "Sat", "Sun"]) { day in
                    let isPicked = calendar.isDate(day, inSameDayAs: pickedDay)
                    let isToday = calendar.isDate(day, inSameDayAs: today)
                    Button {
                        pickedDay = calendar.startOfDay(for: day)
                    } label: {
                        Text("\(calendar.component(.day, from: day))")
                            .font(.subheadline)
                            .foregroundStyle(isPicked ? Theme.buttonText : Theme.pink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(isPicked ? Theme.buttonFill : Theme.cream)
                            .clipShape(Circle())
                            .overlay {
                                if isToday && !isPicked {
                                    Circle().stroke(Theme.pink, lineWidth: 1.5)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func wheel(
        title: String,
        selection: Binding<Int>,
        values: [Int],
        label: @escaping (Int) -> String
    ) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(Theme.pink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Picker(title, selection: selection) {
                ForEach(values, id: \.self) { value in
                    Text(label(value))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.pink)
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 170)
            .clipped()
        }
        .frame(maxWidth: .infinity)
    }
}

struct ReminderEditorView: View {
    @ObservedObject var eventKit: EventKitService
    let reminderID: String?
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var hasDue = false
    @State private var dueDate = Date().addingTimeInterval(60 * 60)
    @State private var saveError = ""


    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageTitle(title: reminderID == nil ? "新增提醒" : "編輯提醒")
                .font(.headline)

            TextField("提醒標題", text: $title)
                .font(.headline)
                .foregroundStyle(Theme.pink)
                .padding()
                .pinkBorderBox()

            Toggle("設定時間", isOn: $hasDue)
                .foregroundStyle(Theme.secondaryText)
                .tint(Theme.pink)
                .padding()
                .frame(minHeight: 44)
                .secondaryButtonBox()

            if hasDue {
                BilingualDateTimePicker(title: "時間", date: $dueDate)
            }

            TextEditor(text: $notes)
                .foregroundStyle(Theme.pink)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .padding(8)
                .frame(minHeight: 120)
                .pinkBorderBox()

            if !saveError.isEmpty {
                Text(saveError)
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.nosePink)
            }

            Button {
                let trimmed = title.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    saveError = "提醒標題不能空白，先寫要提醒什麼"
                    return
                }
                saveError = ""
                Task {
                    await eventKit.saveReminder(
                        id: reminderID,
                        title: trimmed,
                        notes: notes,
                        hasDue: hasDue,
                        dueDate: dueDate
                    )
                    dismiss()
                }
            } label: {
                PinkButtonLabel(title: "儲存到 Apple 提醒", systemImage: "checkmark")
            }

            if let reminderID, let reminder = eventKit.findReminder(withID: reminderID) {
                Button {
                    Task {
                        await eventKit.deleteReminder(reminder)
                        dismiss()
                    }
                } label: {
                    Text("刪除這則提醒")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.vertical, 14)
                        .secondaryButtonBox()
                        .contentShape(Rectangle())
                }
            }

            Spacer()
        }
        .padding()
        .background(Theme.cream.ignoresSafeArea())
        .keyboardDismissToolbar()
        .onAppear {
            if let reminderID, let reminder = eventKit.findReminder(withID: reminderID) {
                title = reminder.title ?? ""
                notes = reminder.notes ?? ""
                if let due = reminder.dueDateComponents?.date {
                    hasDue = true
                    dueDate = due
                }
            }
        }
    }
}

final class LocationSearchModel: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func search(_ query: String) {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            results = []
        } else {
            completer.queryFragment = query
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = Array(completer.results.prefix(6))
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        results = []
    }
}

struct EventEditorView: View {
    @ObservedObject var eventKit: EventKitService
    let eventID: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var locationSearch = LocationSearchModel()
    @State private var title = ""
    @State private var location = ""
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var alarmMinutes: Int?
    @State private var start = Date().addingTimeInterval(60 * 60)
    @State private var end = Date().addingTimeInterval(2 * 60 * 60)
    @State private var isAllDay = false
    @State private var saveError = ""

    private let alarmOptions: [(String, Int?)] = [
        ("不通知", nil), ("開始時", 0), ("5 分鐘前", 5), ("15 分鐘前", 15),
        ("30 分鐘前", 30), ("1 小時前", 60), ("1 天前", 1440)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle(title: eventID == nil ? "新增行程" : "編輯行程")
                    .font(.headline)

                TextField("行程標題", text: $title)
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                Toggle("整天", isOn: $isAllDay)
                    .foregroundStyle(Theme.secondaryText)
                    .tint(Theme.pink)
                    .padding()
                    .frame(minHeight: 44)
                    .secondaryButtonBox()

                BilingualDateTimePicker(title: "開始", date: $start, showsTime: !isAllDay, compactEventFormat: true)

                BilingualDateTimePicker(title: "結束", date: $end, showsTime: !isAllDay, compactEventFormat: true)

                VStack(alignment: .leading, spacing: 10) {
                    TextField("地點：輸入店家名稱搜尋", text: $location)
                        .font(.subheadline)
                        .foregroundStyle(Theme.pink)
                        .onChange(of: location) { _, newValue in
                            locationSearch.search(newValue)
                        }

                    ForEach(Array(locationSearch.results.enumerated()), id: \.offset) { _, result in
                        Button {
                            pickLocation(result)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.title)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                                    .lineLimit(2)
                                if !result.subtitle.isEmpty {
                                    Text(result.subtitle)
                                        .font(.footnote)
                                        .foregroundStyle(Theme.pink)
                                        .lineLimit(2)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44,
                                   alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if !location.isEmpty {
                        Button {
                            openGoogleMaps()
                        } label: {
                            Label("在 Google 地圖開啟", systemImage: "map")
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.pink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                    }

                    HStack {
                        Text("通知")
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                        Spacer()
                        Picker("通知", selection: $alarmMinutes) {
                            ForEach(Array(alarmOptions.enumerated()), id: \.offset) { _, option in
                                Text(option.0).tag(option.1)
                            }
                        }
                        .tint(Theme.pink)
                    }
                }
                .padding()
                .pinkBorderBox()

                if !saveError.isEmpty {
                    Text(saveError)
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.nosePink)
                }

                Button {
                    let trimmed = title.trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        saveError = "行程標題不能空白，先寫行程名稱"
                        return
                    }
                    // 整天行程同日結束是正常用法,只擋結束日早於開始日
                    let endValid = isAllDay
                        ? Calendar.current.startOfDay(for: end)
                            >= Calendar.current.startOfDay(for: start)
                        : end > start
                    guard endValid else {
                        saveError = "結束時間要比開始時間晚，檢查一下時間"
                        return
                    }
                    saveError = ""
                    Task {
                        await eventKit.saveEvent(
                            id: eventID,
                            title: trimmed,
                            location: location,
                            coordinate: coordinate,
                            alarmMinutes: alarmMinutes,
                            start: start,
                            end: end,
                            isAllDay: isAllDay
                        )
                        dismiss()
                    }
                } label: {
                    PinkButtonLabel(title: "儲存到 Apple 行事曆", systemImage: "checkmark")
                }

                if let eventID, let event = eventKit.findEvent(withID: eventID) {
                    Button {
                        Task {
                            await eventKit.deleteEvent(event)
                            dismiss()
                        }
                    } label: {
                        Text("刪除這則行程")
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.vertical, 14)
                            .secondaryButtonBox()
                            .contentShape(Rectangle())
                    }
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
        .keyboardDismissToolbar()
        .onAppear {
            if let eventID, let event = eventKit.findEvent(withID: eventID) {
                title = event.title ?? ""
                location = event.location ?? event.structuredLocation?.title ?? ""
                coordinate = event.structuredLocation?.geoLocation?.coordinate
                if let alarm = event.alarms?.first {
                    alarmMinutes = Int(-alarm.relativeOffset / 60)
                }
                start = event.startDate
                end = event.endDate
                isAllDay = event.isAllDay
            }
        }
    }

    private func pickLocation(_ result: MKLocalSearchCompletion) {
        let request = MKLocalSearch.Request(completion: result)
        MKLocalSearch(request: request).start { response, _ in
            DispatchQueue.main.async {
                if let item = response?.mapItems.first {
                    let address = item.placemark.title ?? result.subtitle
                    location = [item.name ?? result.title, address]
                        .filter { !$0.isEmpty }
                        .joined(separator: " ")
                    coordinate = item.placemark.coordinate
                } else {
                    location = [result.title, result.subtitle]
                        .filter { !$0.isEmpty }
                        .joined(separator: " ")
                }
                locationSearch.results = []
            }
        }
    }

    private func openGoogleMaps() {
        let query = location.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let appURL = URL(string: "comgooglemaps://?q=\(query)"),
           UIApplication.shared.canOpenURL(appURL) {
            openURL(appURL)
        } else if let webURL = URL(string: "https://www.google.com/maps/search/?api=1&query=\(query)") {
            openURL(webURL)
        }
    }
}

// MARK: - 日記密碼鎖

struct PINStore {
    let hashKey: String
    let saltKey: String

    var hasPIN: Bool { UserDefaults.standard.string(forKey: hashKey) != nil }
    private var failKey: String { hashKey + ".fails" }
    private var lockUntilKey: String { hashKey + ".lockUntil" }

    // 還要等幾秒才能再試，0 表示可以試
    var lockoutRemaining: Int {
        let until = UserDefaults.standard.double(forKey: lockUntilKey)
        return max(0, Int(until - Date().timeIntervalSince1970))
    }

    func set(_ pin: String) {
        var salt = Data(count: 16)
        salt.withUnsafeMutableBytes { _ = SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        UserDefaults.standard.set(salt.base64EncodedString(), forKey: saltKey)
        UserDefaults.standard.set(Self.derive(pin, salt: salt).base64EncodedString(), forKey: hashKey)
        UserDefaults.standard.removeObject(forKey: failKey)
        UserDefaults.standard.removeObject(forKey: lockUntilKey)
    }

    func verify(_ pin: String) -> Bool {
        guard lockoutRemaining == 0,
              let saltString = UserDefaults.standard.string(forKey: saltKey),
              let stored = UserDefaults.standard.string(forKey: hashKey) else { return false }
        var ok = false
        if let salt = Data(base64Encoded: saltString), salt.count == 16,
           let storedData = Data(base64Encoded: stored), storedData.count == 32 {
            ok = Self.constantTimeEqual(Self.derive(pin, salt: salt), storedData)
        }
        if !ok, Self.digest(pin + saltString) == stored {
            // 舊版 SHA256 格式(舊 salt 也可能剛好是 16 bytes 的 base64,
            // 不能只靠格式判斷):驗證通過就升級成慢速衍生
            set(pin)
            return true
        }
        if ok {
            UserDefaults.standard.removeObject(forKey: failKey)
        } else if pin.count >= 4 {
            let fails = UserDefaults.standard.integer(forKey: failKey) + 1
            UserDefaults.standard.set(fails, forKey: failKey)
            if fails >= 5 {
                let delay = min(3600.0, 30.0 * pow(2.0, Double(fails - 5)))
                UserDefaults.standard.set(Date().timeIntervalSince1970 + delay, forKey: lockUntilKey)
            }
        }
        return ok
    }

    /// 無副作用驗證:只比對,不計失敗次數、不改寫儲存。
    /// 新鎖定系統逐字輸入時用這個(舊 verify 每呼叫一次就計一次失敗,
    /// 逐字呼叫會把打對的人也計進去);失敗限制改由 PINAttemptLimiter 管。
    func matches(_ pin: String) -> Bool {
        guard let saltString = UserDefaults.standard.string(forKey: saltKey),
              let stored = UserDefaults.standard.string(forKey: hashKey)
        else { return false }
        if let salt = Data(base64Encoded: saltString), salt.count == 16,
           let storedData = Data(base64Encoded: stored), storedData.count == 32 {
            return Self.constantTimeEqual(Self.derive(pin, salt: salt), storedData)
        }
        // 更早的 SHA256 格式:只比對,不在這裡升級改寫。
        return Self.digest(pin + saltString) == stored
    }

    /// 舊格式與新 PINHashRecord 同為 PBKDF2-HMAC-SHA256(salt 16 bytes、
    /// hash 32 bytes、120000 次),可無損轉成新紀錄,同一組 PIN 照常驗證,
    /// 不改寫舊 key。更早的 SHA256 格式轉不了,回傳 nil 改走 matches。
    var convertedRecord: PINHashRecord? {
        guard let saltString = UserDefaults.standard.string(forKey: saltKey),
              let stored = UserDefaults.standard.string(forKey: hashKey),
              let salt = Data(base64Encoded: saltString), salt.count == 16,
              let hash = Data(base64Encoded: stored), hash.count == 32
        else { return nil }
        return PINHashRecord(salt: salt, hash: hash, iterations: 120_000)
    }

    static func derive(_ pin: String, salt: Data) -> Data {
        // 空 salt 不送 PBKDF(呼叫端已驗 16 bytes,這裡再擋一次)
        guard !salt.isEmpty, !pin.isEmpty else { return Data(count: 32) }
        var derived = Data(count: 32)
        let password = Array(pin.utf8)
        _ = derived.withUnsafeMutableBytes { d in
            salt.withUnsafeBytes { sb in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.count,
                    sb.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 120_000,
                    d.bindMemory(to: UInt8.self).baseAddress, 32)
            }
        }
        return derived
    }

    static func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in a.indices { diff |= a[i] ^ b[i] }
        return diff == 0
    }

    private static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

let DiaryPIN = PINStore(hashKey: "noah.diary.pin.hash", saltKey: "noah.diary.pin.salt")
let VaultPIN = PINStore(hashKey: "noah.vault.pin.hash", saltKey: "noah.vault.pin.salt")

final class DiaryLockState: ObservableObject {
    static let shared = DiaryLockState()
    @Published var isAuthenticating = false
}

// MARK: - 日記

struct DiaryEntry: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var title: String
    var body: String
    var firstTypedAt: Date?
    var imageFiles: [String] = []
    var liveVideoFiles: [String: String] = [:]

    init(id: UUID = UUID(), date: Date = Date(), title: String, body: String) {
        self.id = id
        self.date = date
        self.title = title
        self.body = body
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        date = try container.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        firstTypedAt = try container.decodeIfPresent(Date.self, forKey: .firstTypedAt)
        // 檔名只接受安全的單一檔名 (無路徑成分、副檔名白名單),
        // 拒絕備份/資料裡植入的 ../ 路徑穿越字串
        imageFiles = (try container.decodeIfPresent([String].self, forKey: .imageFiles) ?? [])
            .filter { BackupImportGuard.isExactSafeEmbeddedFileName($0) }
        liveVideoFiles = (try container.decodeIfPresent([String: String].self, forKey: .liveVideoFiles) ?? [:])
            .filter {
                BackupImportGuard.isExactSafeEmbeddedFileName($0.key)
                    && BackupImportGuard.isExactSafeEmbeddedFileName($0.value)
            }
    }
}

final class DiaryStore: ObservableObject {
    @Published var entries: [DiaryEntry] = [] {
        didSet { save() }
    }
    /// 日記資料存在但解不開 (或加密儲存失敗):停用儲存,原始
    /// 密文保持不動,畫面顯示復原提示,不用範例內容覆蓋它。
    @Published private(set) var isLoadFailed = false

    private let key = "noah.diary.v1"
    private var isLoading = false

    init() {
        // 加密載入,舊明文只做一次性遷移,解不開 fail closed
        switch SecureStore.loadEncryptedOrLegacyPlaintext(forKey: key, isValidPlaintext: {
            (try? JSONDecoder().decode([DiaryEntry].self, from: $0)) != nil
        }) {
        case .loaded(let data), .migratedPlaintext(let data):
            if let decoded = try? JSONDecoder().decode([DiaryEntry].self, from: data) {
                isLoading = true
                entries = Self.mergedByDay(decoded)
                isLoading = false
            } else {
                isLoadFailed = true
                entries = []
            }
        case .undecryptable:
            isLoadFailed = true
            entries = []
        case .missing:
            entries = [
                DiaryEntry(
                    title: "今天開始寫日記",
                    body: "今天開始使用日記了。\n\n天氣：\n心情：\n今天發生了什麼事：\n\n不用寫很多，一兩句也可以，之後回頭看會很有趣。"
                ),
                DiaryEntry(
                    title: "心情紀錄範例",
                    body: "心情：開心 / 普通 / 累累的\n睡眠：幾點睡、幾點起床\n吃到了什麼好吃的：\n想記住的一件小事："
                )
            ]
        }
    }

    private static func mergedByDay(_ decoded: [DiaryEntry]) -> [DiaryEntry] {
        var byDay: [Date: DiaryEntry] = [:]
        for entry in decoded {
            let day = Calendar.current.startOfDay(for: entry.date)
            if var existing = byDay[day] {
                let extra = entry.title.isEmpty ? entry.body : "\(entry.title)\n\(entry.body)"
                existing.body = [existing.body, extra].filter { !$0.isEmpty }.joined(separator: "\n\n")
                existing.imageFiles += entry.imageFiles
                existing.liveVideoFiles.merge(entry.liveVideoFiles) { current, _ in current }
                if existing.firstTypedAt == nil { existing.firstTypedAt = entry.firstTypedAt }
                byDay[day] = existing
            } else {
                var copy = entry
                copy.date = day
                if !copy.title.isEmpty {
                    copy.body = [copy.title, copy.body].filter { !$0.isEmpty }.joined(separator: "\n\n")
                    copy.title = ""
                }
                byDay[day] = copy
            }
        }
        return byDay.values.sorted { $0.date > $1.date }
    }

    func entry(for day: Date) -> DiaryEntry? {
        let target = Calendar.current.startOfDay(for: day)
        return entries.first { Calendar.current.isDate($0.date, inSameDayAs: target) }
    }

    func upsert(_ entry: DiaryEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else if let index = entries.firstIndex(where: {
            Calendar.current.isDate($0.date, inSameDayAs: entry.date)
        }) {
            var copy = entry
            copy.id = entries[index].id
            entries[index] = copy
        } else {
            entries.append(entry)
        }
    }

    private func save() {
        guard !isLoading, !isLoadFailed else { return }
        guard let data = try? JSONEncoder().encode(entries) else { return }
        // 日記加密儲存 (AES-GCM,Keychain 金鑰);加密失敗就停用
        // 儲存 (fail closed),絕不退回明文寫入
        guard let sealed = try? SecureStore.encrypt(data) else {
            DispatchQueue.main.async { self.isLoadFailed = true }
            return
        }
        UserDefaults.standard.set(sealed, forKey: key)
    }
}

// MARK: - 日記書本（每一季一本，四季集齊合成一本）

struct SeasonBook: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date // 不含當天

    var coverYear: Int { Calendar.current.component(.year, from: start) }

    var zodiacEmoji: String {
        let animals = ["🐵", "🐔", "🐶", "🐷", "🐭", "🐮", "🐯", "🐰", "🐲", "🐍", "🐴", "🐑"]
        return animals[((coverYear % 12) + 12) % 12]
    }

    private var lastDay: Date {
        Calendar.current.date(byAdding: .day, value: -1, to: end) ?? end
    }

    var westernRange: String {
        let calendar = Calendar.current
        let startYear = calendar.component(.year, from: start)
        let startMonth = calendar.component(.month, from: start)
        let endYear = calendar.component(.year, from: lastDay)
        let endMonth = calendar.component(.month, from: lastDay)
        return "西元\(startYear)年\(String(format: "%02d", startMonth))月~\(endYear)年\(String(format: "%02d", endMonth))月"
    }

    var rocRange: String {
        let calendar = Calendar.current
        let startYear = calendar.component(.year, from: start)
        let startMonth = calendar.component(.month, from: start)
        let endYear = calendar.component(.year, from: lastDay)
        let endMonth = calendar.component(.month, from: lastDay)
        return "民國\(startYear - 1911)年(\(Self.zodiacName(startYear)))\(String(format: "%02d", startMonth))月~\(endYear - 1911)年(\(Self.zodiacName(endYear)))\(String(format: "%02d", endMonth))月"
    }

    var zodiacImageName: String {
        let names = ["monkey", "rooster", "dog", "pig", "rat", "ox", "tiger", "rabbit", "dragon", "snake", "horse", "goat"]
        return "zodiac-\(names[((coverYear % 12) + 12) % 12])"
    }

    // 封面字色（使用者指定的 12 生肖色碼）
    var coverTextColor: Color {
        let hexes: [UInt32] = [
            0x4C3159, // 猴
            0x8A7E00, // 雞
            0x8A6E00, // 狗
            0x7D200D, // 豬
            0x78113E, // 鼠
            0x875B03, // 牛
            0x834907, // 虎
            0x095581, // 兔
            0x2A6053, // 龍
            0x6A7317, // 蛇
            0x454545, // 馬
            0x1E3E6C  // 羊
        ]
        return Theme.hex(hexes[((coverYear % 12) + 12) % 12])
    }

    var fullTitle: String {
        "\(String(coverYear))　\(title)"
    }

    // 此季總天數（2026 冬季 = 90）
    var totalDays: Int {
        Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0
    }

    // 已過百分比（算今天）
    var elapsedPercent: Int {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard totalDays > 0 else { return 0 }
        if today < start { return 0 }
        if today >= end { return 100 }
        let elapsed = (calendar.dateComponents([.day], from: start, to: today).day ?? 0) + 1
        return Int((Double(elapsed) / Double(totalDays) * 100).rounded())
    }

    var coverLines: [String] {
        let calendar = Calendar.current
        let startYear = calendar.component(.year, from: start)
        let startMonth = calendar.component(.month, from: start)
        let endYear = calendar.component(.year, from: lastDay)
        let endMonth = calendar.component(.month, from: lastDay)
        return [
            "西元",
            "\(startYear)年\(String(format: "%02d", startMonth))月",
            "~",
            "\(endYear)年\(String(format: "%02d", endMonth))月",
            "民國",
            "\(startYear - 1911)年(\(Self.zodiacName(startYear)))\(String(format: "%02d", startMonth))月",
            "~",
            "\(endYear - 1911)年(\(Self.zodiacName(endYear)))\(String(format: "%02d", endMonth))月"
        ]
    }

    static func zodiacName(_ year: Int) -> String {
        let names = ["猴", "雞", "狗", "豬", "鼠", "牛", "虎", "兔", "龍", "蛇", "馬", "羊"]
        return names[((year % 12) + 12) % 12]
    }

    static func books(earliestEntry: Date?, today: Date = Date()) -> [SeasonBook] {
        let calendar = Calendar.current
        let anchor = min(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)) ?? today,
            earliestEntry ?? today
        )
        // 產生從最早一季到當季的每一季
        var periods: [(title: String, start: Date, end: Date, cycle: Int)] = []
        var cursor = seasonStart(of: anchor)
        let currentStart = seasonStart(of: today)
        while cursor <= currentStart {
            let end = calendar.date(byAdding: .month, value: 3, to: cursor) ?? cursor
            let month = calendar.component(.month, from: cursor)
            let year = calendar.component(.year, from: cursor)
            let title: String
            switch month {
            case 3: title = "春季"
            case 6: title = "夏季"
            case 9: title = "秋季"
            default: title = "冬季"
            }
            // 一年從 3 月到隔年 2 月
            let cycleYear = month >= 3 ? year : year - 1
            periods.append((title, cursor, end, cycleYear))
            cursor = end
        }

        var books: [SeasonBook] = []
        let cycles = Dictionary(grouping: periods, by: { $0.cycle })
        for cycle in cycles.keys.sorted() {
            let group = (cycles[cycle] ?? []).sorted { $0.start < $1.start }
            let cycleEnd = calendar.date(
                from: DateComponents(year: cycle + 1, month: 3, day: 1)
            ) ?? today
            if group.count == 4 && today >= cycleEnd {
                // 春夏秋冬四季集齊，合成一本
                if let first = group.first, let last = group.last {
                    books.append(SeasonBook(
                        id: "year-\(cycle)", title: "四季",
                        start: first.start, end: last.end
                    ))
                }
            } else {
                for period in group {
                    books.append(SeasonBook(
                        id: "\(period.title)-\(period.start.timeIntervalSince1970)",
                        title: period.title, start: period.start, end: period.end
                    ))
                }
            }
        }
        // 當季在最左邊，越往右年代越久遠
        return books.sorted { $0.start > $1.start }
    }

    static func seasonStart(of date: Date) -> Date {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        switch month {
        case 3...5:
            return calendar.date(from: DateComponents(year: year, month: 3, day: 1)) ?? date
        case 6...8:
            return calendar.date(from: DateComponents(year: year, month: 6, day: 1)) ?? date
        case 9...11:
            return calendar.date(from: DateComponents(year: year, month: 9, day: 1)) ?? date
        case 12:
            return calendar.date(from: DateComponents(year: year, month: 12, day: 1)) ?? date
        default:
            return calendar.date(from: DateComponents(year: year - 1, month: 12, day: 1)) ?? date
        }
    }
}

struct DiaryView: View {
    // 上鎖由外層 LockGateView(feature: .diary) 負責:進去先 Face ID、
    // 失敗點藍色「輸入今日片段密碼」才輸 PIN、輸對自動解鎖,離開或
    // 切換 App 就重新上鎖且內容不進預覽。這裡只放內容。
    @StateObject private var store = DiaryStore()
    @ObservedObject private var lockStore = LockSettingsStore.shared
    @State private var selectedBook: SeasonBook?
    @State private var showingChangePIN = false
    @Environment(\.scenePhase) private var scenePhase

    private var books: [SeasonBook] {
        SeasonBook.books(earliestEntry: store.entries.map(\.date).min())
    }

    var body: some View {
        Group {
            if store.isLoadFailed {
                // 日記解不開:顯示復原提示,不顯示範例、不覆蓋原始密文
                SecureLoadRecoveryView(name: "日記")
            } else if let selectedBook {
                DiaryBookView(store: store, book: selectedBook) {
                    self.selectedBook = nil
                }
            } else {
                bookshelf
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.cream.ignoresSafeArea())
        // 開書時月曆/內頁按鈕列進玻璃 principal,標題先讓位;
        // 書櫃時顯示標題。玻璃一律 2.2 公分單層。
        .creamPage(title: "今日片段", buttonRow: selectedBook != nil,
                   hideTitle: selectedBook != nil)
        .navigationBarBackButtonHidden(selectedBook != nil)
        .toolbar {
            if selectedBook == nil && lockStore.hasPIN(for: .diary) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingChangePIN = true
                    } label: {
                        Image(systemName: "key")
                            .foregroundStyle(Theme.pink)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
        .sheet(isPresented: $showingChangePIN) {
            NavigationStack {
                LockChangePINView(
                    feature: .diary,
                    onComplete: { showingChangePIN = false },
                    onCancel: { showingChangePIN = false }
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showingChangePIN = false }
                            .foregroundStyle(Theme.pink)
                    }
                }
            }
        }
        .onDisappear {
            selectedBook = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                selectedBook = nil
            }
        }
    }

    private var bookshelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 24) {
                ForEach(books) { book in
                    Button {
                        selectedBook = book
                    } label: {
                        BookCoverView(book: book)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.cream.ignoresSafeArea())
    }
}

struct BookCoverView: View {
    let book: SeasonBook

    var body: some View {
        // 書本比例跟著封面圖走 1414x2000，整張圖不裁切
        // 圖本身已有書脊縫頁線，不再疊加
        let width: CGFloat = 260
        let height: CGFloat = width * 2000 / 1414
        // 文字以使用者標的兩條紅線之間置中 (中心約在寬度的 52%)
        let centerX: CGFloat = width * 0.52
        let titleSize: CGFloat = width * 110 / 1414
        let subSize: CGFloat = width * 52 / 1414
        let daysSize: CGFloat = width * 48 / 1414
        // 民國那行的寬度，用來讓「天」跟最後的「月」右邊對齊
        let rocFont = UIFont(name: "LXGWWenKaiTC-Regular", size: subSize)
            ?? UIFont.systemFont(ofSize: subSize)
        let rocWidth = (book.rocRange as NSString)
            .size(withAttributes: [.font: rocFont]).width
        let rightEdge: CGFloat = centerX + rocWidth / 2

        ZStack(alignment: .topLeading) {
            if let path = Bundle.main.path(forResource: book.zodiacImageName, ofType: "jpg"),
               let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
            } else {
                Theme.pink
                    .frame(width: width, height: height)
                Text(book.zodiacEmoji)
                    .font(.system(size: 72))
                    .position(x: centerX, y: height * 0.65)
            }

            // 封面字:手寫體 (霞鶩文楷 TC，字型已包進 App)
            // 整體往下移半個標題字後的位置，跟模擬圖一致
            Text(book.fullTitle)
                .font(Theme.handwriting(size: titleSize, bold: true))
                .foregroundStyle(book.coverTextColor)
                .lineLimit(1)
                .fixedSize()
                .position(x: centerX, y: height * 235 / 2000)
            Text(book.westernRange)
                .font(Theme.handwriting(size: subSize))
                .foregroundStyle(book.coverTextColor)
                .lineLimit(1)
                .fixedSize()
                .position(x: centerX, y: height * 485 / 2000)
            Text(book.rocRange)
                .font(Theme.handwriting(size: subSize))
                .foregroundStyle(book.coverTextColor)
                .lineLimit(1)
                .fixedSize()
                .position(x: centerX, y: height * 585 / 2000)

            // 天數與百分比:貓頭上方右邊，「天」跟民國行最後的「月」對齊
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(book.totalDays)天")
                    .font(Theme.handwriting(size: daysSize, bold: true))
                Text("\(book.elapsedPercent)%")
                    .font(Theme.handwriting(size: daysSize))
            }
            .foregroundStyle(book.coverTextColor)
            .fixedSize()
            .position(
                x: rightEdge - daysSize * 1.1,
                y: height * 790 / 2000
            )
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: Color.black.opacity(0.28), radius: 22, x: 6, y: 14)
        .shadow(color: Color.black.opacity(0.14), radius: 8, x: 2, y: 4)
        .shadow(color: Theme.pink.opacity(0.20), radius: 10, x: 0, y: 6)
    }
}

struct DiaryBookView: View {
    @ObservedObject var store: DiaryStore
    let book: SeasonBook
    let onBack: () -> Void

    @State private var showingCalendar = false
    @State private var selectedDay: Date

    init(store: DiaryStore, book: SeasonBook, onBack: @escaping () -> Void) {
        self.store = store
        self.book = book
        self.onBack = onBack
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let lastDay = calendar.date(byAdding: .day, value: -1, to: book.end) ?? book.start
        _selectedDay = State(initialValue: min(max(today, book.start), lastDay))
    }

    private var days: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let lastDay = calendar.date(byAdding: .day, value: -1, to: book.end) ?? book.start
        let end = min(lastDay, today)
        guard book.start <= end else { return [book.start] }
        var result: [Date] = []
        var day = book.start
        while day <= end {
            result.append(day)
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? end.addingTimeInterval(86400)
        }
        return result
    }

    private var lastWrittenDay: Date? {
        store.entries
            .filter {
                $0.date >= book.start && $0.date < book.end
                    && (!$0.body.isEmpty || !$0.imageFiles.isEmpty)
            }
            .map { Calendar.current.startOfDay(for: $0.date) }
            .max()
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    onBack()
                } label: {
                    Label("書櫃", systemImage: "chevron.left")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                Spacer()
                Text(book.fullTitle)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                Color.clear.frame(width: 60, height: 1)
            }

            if showingCalendar {
                DiaryCalendarView(store: store, book: book, selectedDay: $selectedDay) {
                    showingCalendar = false
                }
            } else {
                DiaryPageCurlView(store: store, days: days, selectedDay: $selectedDay)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    modeButton(title: "月曆", isSelected: showingCalendar) {
                        showingCalendar = true
                    }
                    modeButton(title: "內頁", isSelected: !showingCalendar) {
                        showingCalendar = false
                    }
                }
                .frame(width: 176)
            }
        }
    }

    private func modeButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(isSelected ? Theme.buttonText
                                 : Theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isSelected ? Theme.buttonFill
                            : Theme.unselectedFill)
                .clipShape(Capsule())
                .overlay {
                    Capsule().stroke(isSelected ? Theme.buttonFill
                                     : Theme.secondaryBorder, lineWidth: 1.5)
                }
                .contentShape(Capsule())
        }
    }
}

struct DiaryCalendarView: View {
    @ObservedObject var store: DiaryStore
    let book: SeasonBook
    @Binding var selectedDay: Date
    let onPickDay: () -> Void

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        NoahInfiniteCalendar(anchorDay: selectedDay) { day in
            let isFuture = day > today
            let hasContent = store.entry(for: day).map {
                !$0.body.isEmpty || !$0.imageFiles.isEmpty
            } ?? false
            let isToday = calendar.isDate(day, inSameDayAs: today)
            let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
            Button {
                selectedDay = day
                onPickDay()
            } label: {
                VStack(spacing: 2) {
                    Text("\(calendar.component(.day, from: day))")
                        .font(.subheadline)
                        .foregroundStyle(isToday ? Theme.buttonText : Theme.pink)
                    Circle()
                        .fill(hasContent ? (isToday ? Theme.buttonText : Theme.pink) : Color.clear)
                        .frame(width: 5, height: 5)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(isToday ? Theme.buttonFill : Theme.cream)
                .clipShape(Circle())
                .overlay {
                    if isSelected && !isToday {
                        Circle().stroke(Theme.pink, lineWidth: 2)
                    }
                }
                .opacity(isFuture ? 0.35 : 1)
            }
            .buttonStyle(.plain)
            .disabled(isFuture)
        }
    }
}

// MARK: - 紀念日 / 倒數日

struct MilestoneItem: Identifiable, Codable {
    var id = UUID()
    var name: String
    var date: Date
    var isCountdown: Bool
    var repeatUnit: String = "months"
    var repeatCount: Int = 1
    var hasTime: Bool = false
    var imageFile: String?
    var eventIdentifier: String?

    init(id: UUID = UUID(), name: String, date: Date, isCountdown: Bool,
         repeatUnit: String = "months", repeatCount: Int = 1, imageFile: String? = nil) {
        self.id = id
        self.name = name
        self.date = date
        self.isCountdown = isCountdown
        self.repeatUnit = repeatUnit
        self.repeatCount = repeatCount
        self.imageFile = imageFile
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        date = try container.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        isCountdown = try container.decodeIfPresent(Bool.self, forKey: .isCountdown) ?? false
        repeatUnit = try container.decodeIfPresent(String.self, forKey: .repeatUnit) ?? "months"
        repeatCount = try container.decodeIfPresent(Int.self, forKey: .repeatCount) ?? 1
        hasTime = try container.decodeIfPresent(Bool.self, forKey: .hasTime) ?? false
        imageFile = try container.decodeIfPresent(String.self, forKey: .imageFile)
        eventIdentifier = try container.decodeIfPresent(String.self, forKey: .eventIdentifier)
    }

    static let repeatOptions: [(String, String)] = [
        ("days", "日"), ("weeks", "週"), ("biweekly", "雙週"), ("months", "月"),
        ("bimonthly", "雙月"), ("quarterly", "季"), ("halfYearly", "半年"), ("yearly", "年")
    ]

    func nextOccurrence(onOrAfter day: Date) -> Date {
        let calendar = Calendar.current
        let target = hasTime ? day : calendar.startOfDay(for: day)
        var occurrence = hasTime ? date : calendar.startOfDay(for: date)
        var guardCount = 0
        while occurrence < target && guardCount < 10000 {
            guardCount += 1
            let count = max(repeatCount, 1)
            let next: Date?
            switch repeatUnit {
            case "days":
                next = calendar.date(byAdding: .day, value: count, to: occurrence)
            case "weeks":
                next = calendar.date(byAdding: .day, value: 7 * count, to: occurrence)
            case "biweekly":
                next = calendar.date(byAdding: .day, value: 14 * count, to: occurrence)
            case "bimonthly":
                next = calendar.date(byAdding: .month, value: 2 * count, to: occurrence)
            case "quarterly":
                next = calendar.date(byAdding: .month, value: 3 * count, to: occurrence)
            case "halfYearly":
                next = calendar.date(byAdding: .month, value: 6 * count, to: occurrence)
            case "yearly":
                next = calendar.date(byAdding: .month, value: 12 * count, to: occurrence)
            default:
                next = calendar.date(byAdding: .month, value: count, to: occurrence)
            }
            guard let next else { break }
            occurrence = hasTime ? next : calendar.startOfDay(for: next)
        }
        return occurrence
    }

    func displayText(on day: Date) -> String {
        let calendar = Calendar.current
        let target = calendar.startOfDay(for: day)
        if isCountdown {
            let next = nextOccurrence(onOrAfter: hasTime ? day : target)
            if hasTime {
                let parts = calendar.dateComponents([.day, .hour, .minute],
                                                    from: day, to: next)
                let d = max(parts.day ?? 0, 0)
                let h = max(parts.hour ?? 0, 0)
                let m = max(parts.minute ?? 0, 0)
                if d > 0 { return "還剩 \(d) 天 \(h) 小時" }
                if h > 0 { return "還剩 \(h) 小時 \(m) 分" }
                return m > 0 ? "還剩 \(m) 分" : "就是現在"
            }
            let days = calendar.dateComponents([.day], from: target, to: next).day ?? 0
            return days == 0 ? "就是今天" : "還剩 \(days) 天"
        }
        let start = calendar.startOfDay(for: date)
        guard start <= target else { return "還沒開始" }
        let parts = calendar.dateComponents([.year, .month, .day], from: start, to: target)
        let years = parts.year ?? 0
        let months = parts.month ?? 0
        let days = parts.day ?? 0
        if years == 0 && months == 0 {
            return "\(days + 1) 天"
        }
        var text = ""
        if years > 0 { text += "\(years) 年" }
        if months > 0 || years > 0 { text += "\(months) 個月" }
        text += "\(days) 天"
        return text
    }

    var dateText: String {
        guard hasTime else { return NoahDate.text(date) }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return "\(NoahDate.text(date)) \(formatter.string(from: date))"
    }
}

final class MilestoneStore: ObservableObject {
    static let shared = MilestoneStore()
    @Published var items: [MilestoneItem] = [] {
        didSet { save() }
    }
    private let key = "noah.milestones.v1"
    private var isLoading = false

    init() { reload() }

    func reload() {
        isLoading = true
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([MilestoneItem].self, from: data) {
            items = decoded
        } else {
            items = []
        }
        isLoading = false
    }

    func upsert(_ item: MilestoneItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
        // 同步寫進 Apple 行事曆（時光手帳行事曆讀的也是同一份）
        Task { await MilestoneCalendarSync.sync(item) }
    }

    func delete(_ item: MilestoneItem) {
        items.removeAll { $0.id == item.id }
        Task { await MilestoneCalendarSync.delete(item) }
    }

    // 從 Apple 行事曆匯入時用，不再回寫，避免循環
    func applyImported(_ imported: [MilestoneItem], deletingIDs: [UUID]) {
        isLoading = true
        var updated = items
        for item in imported {
            if let index = updated.firstIndex(where: { $0.id == item.id }) {
                var merged = item
                merged.imageFile = updated[index].imageFile
                updated[index] = merged
            } else {
                updated.append(item)
            }
        }
        updated.removeAll { deletingIDs.contains($0.id) }
        items = updated
        isLoading = false
        save()
    }

    func setEventIdentifier(_ identifier: String, for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              items[index].eventIdentifier != identifier else { return }
        isLoading = true
        items[index].eventIdentifier = identifier
        isLoading = false
        save()
    }

    func recordToday(_ item: MilestoneItem, on day: Date) {
        var copy = item
        copy.date = Calendar.current.startOfDay(for: day)
        upsert(copy)
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// 紀念日要寫進哪個 Apple 行事曆。
// 預設用專屬行事曆「諾雅方舟」:系統預設行事曆可能是家庭共享的,
// 紀念日名稱會被家人看到。使用者可以在設定裡改選其他行事曆,
// 或明知風險改回系統預設。只影響之後新增的紀念日,已同步的不搬移。
enum MilestoneCalendarChoice {
    static let dedicatedTitle = "諾雅方舟"
    private static let modeKey = "noah.milestones.calendarMode"
    private static let idKey = "noah.milestones.calendarID"
    private static let dedicatedIDKey = "noah.milestones.dedicatedCalendarID"

    // dedicated(預設) / default / custom
    static var mode: String {
        UserDefaults.standard.string(forKey: modeKey) ?? "dedicated"
    }

    static var customCalendarID: String? {
        UserDefaults.standard.string(forKey: idKey)
    }

    static func setDedicated() {
        UserDefaults.standard.set("dedicated", forKey: modeKey)
    }

    static func setDefault() {
        UserDefaults.standard.set("default", forKey: modeKey)
    }

    static func setCustom(calendarID: String) {
        UserDefaults.standard.set("custom", forKey: modeKey)
        UserDefaults.standard.set(calendarID, forKey: idKey)
    }

    static func targetCalendar(in store: EKEventStore) -> EKCalendar? {
        switch mode {
        case "default":
            return store.defaultCalendarForNewEvents
        case "custom":
            if let id = customCalendarID,
               let chosen = store.calendar(withIdentifier: id),
               chosen.allowsContentModifications {
                return chosen
            }
            // 選過的行事曆被刪了:退回專屬行事曆,不退回可能共享的預設
            return dedicatedCalendar(in: store) ?? store.defaultCalendarForNewEvents
        default:
            return dedicatedCalendar(in: store) ?? store.defaultCalendarForNewEvents
        }
    }

    private static func dedicatedCalendar(in store: EKEventStore) -> EKCalendar? {
        if let id = UserDefaults.standard.string(forKey: dedicatedIDKey),
           let existing = store.calendar(withIdentifier: id),
           existing.allowsContentModifications {
            return existing
        }
        if let existing = store.calendars(for: .event).first(where: {
            $0.title == dedicatedTitle && $0.allowsContentModifications
        }) {
            UserDefaults.standard.set(existing.calendarIdentifier, forKey: dedicatedIDKey)
            return existing
        }
        let source = store.defaultCalendarForNewEvents?.source
            ?? store.sources.first(where: { $0.sourceType == .local })
            ?? store.sources.first
        guard let source else { return nil }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = dedicatedTitle
        calendar.source = source
        calendar.cgColor = UIColor(red: 0.85, green: 0.42, blue: 0.51, alpha: 1).cgColor
        do {
            try store.saveCalendar(calendar, commit: true)
            UserDefaults.standard.set(calendar.calendarIdentifier, forKey: dedicatedIDKey)
            return calendar
        } catch {
            return nil
        }
    }
}

// 設定頁:紀念日行事曆選擇
struct MilestoneCalendarSettingsView: View {
    @State private var mode = MilestoneCalendarChoice.mode
    @State private var calendars: [EKCalendar] = []
    @State private var status = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("倒數紀念會同步到 Apple 行事曆。系統預設行事曆可能是家庭共享的,家人會看到紀念日名稱;建議用專屬行事曆「諾雅方舟」。改選只影響之後新增的紀念日,已經同步過去的不會搬移。")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)

                choiceRow(
                    title: "專屬行事曆「諾雅方舟」(建議)",
                    selected: mode == "dedicated"
                ) {
                    MilestoneCalendarChoice.setDedicated()
                    mode = "dedicated"
                    status = "之後新增的紀念日會寫進專屬行事曆"
                }

                choiceRow(
                    title: "系統預設行事曆(可能是家庭共享)",
                    selected: mode == "default"
                ) {
                    MilestoneCalendarChoice.setDefault()
                    mode = "default"
                    status = "之後新增的紀念日會寫進系統預設行事曆"
                }

                if !calendars.isEmpty {
                    Text("或選一個現有的行事曆:")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                    ForEach(calendars, id: \.calendarIdentifier) { calendar in
                        choiceRow(
                            title: "\(calendar.title) (\(calendar.source.title))",
                            selected: mode == "custom"
                                && MilestoneCalendarChoice.customCalendarID == calendar.calendarIdentifier
                        ) {
                            MilestoneCalendarChoice.setCustom(calendarID: calendar.calendarIdentifier)
                            mode = "custom"
                            status = "之後新增的紀念日會寫進「\(calendar.title)」"
                        }
                    }
                }

                if !status.isEmpty {
                    Text(status).font(.footnote).foregroundStyle(Theme.pink)
                }
                Spacer()
            }
            .padding()
        }
        .creamPage(title: "紀念日行事曆")
        .task { await loadCalendars() }
    }

    private func choiceRow(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(Theme.secondaryText)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.leading)
                Spacer()
            }
            .padding()
            .frame(minHeight: 44)
            .secondaryButtonBox()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func loadCalendars() async {
        let store = EKEventStore()
        guard (try? await store.requestFullAccessToEvents()) == true else {
            status = "還沒有行事曆權限,先到 iPhone 設定裡允許諾雅方舟讀寫行事曆"
            return
        }
        calendars = store.calendars(for: .event)
            .filter { $0.allowsContentModifications }
            .sorted { $0.title < $1.title }
    }
}

// 紀念日 / 倒數日三邊同步：日記 <-> 時光手帳行事曆 <-> Apple 行事曆
// Apple 行事曆事件的備註帶標記，匯入時靠標記認回來
enum MilestoneCalendarSync {
    private static let store = EKEventStore()
    private static let markerPrefix = "NoahArkMilestone:"

    static func marker(for item: MilestoneItem) -> String {
        "\(markerPrefix)\(item.id.uuidString):\(item.isCountdown ? 1 : 0):\(item.repeatUnit):\(item.repeatCount):\(item.hasTime ? 1 : 0)"
    }

    static func parse(_ event: EKEvent) -> MilestoneItem? {
        guard let notes = event.notes,
              let range = notes.range(of: markerPrefix) else { return nil }
        let tail = notes[range.upperBound...]
            .split(whereSeparator: { $0 == "\n" || $0 == " " })
            .first.map(String.init) ?? ""
        let parts = tail.split(separator: ":").map(String.init)
        guard parts.count >= 4, let id = UUID(uuidString: parts[0]) else { return nil }
        var item = MilestoneItem(
            id: id,
            name: event.title ?? "未命名",
            date: (parts.count > 4 && parts[4] == "1")
                ? event.startDate
                : Calendar.current.startOfDay(for: event.startDate),
            isCountdown: parts[1] == "1",
            repeatUnit: parts[2],
            repeatCount: Int(parts[3]) ?? 1
        )
        item.hasTime = parts.count > 4 && parts[4] == "1"
        item.eventIdentifier = event.calendarItemIdentifier
        return item
    }

    private static func recurrenceRule(for item: MilestoneItem) -> EKRecurrenceRule {
        let count = max(item.repeatCount, 1)
        if !item.isCountdown {
            return EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: nil)
        }
        switch item.repeatUnit {
        case "days":
            return EKRecurrenceRule(recurrenceWith: .daily, interval: count, end: nil)
        case "weeks":
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: count, end: nil)
        case "biweekly":
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: 2 * count, end: nil)
        case "bimonthly":
            return EKRecurrenceRule(recurrenceWith: .monthly, interval: 2 * count, end: nil)
        case "quarterly":
            return EKRecurrenceRule(recurrenceWith: .monthly, interval: 3 * count, end: nil)
        case "halfYearly":
            return EKRecurrenceRule(recurrenceWith: .monthly, interval: 6 * count, end: nil)
        case "yearly":
            return EKRecurrenceRule(recurrenceWith: .yearly, interval: count, end: nil)
        default:
            return EKRecurrenceRule(recurrenceWith: .monthly, interval: count, end: nil)
        }
    }

    private static func markedEvents() -> [EKEvent] {
        let calendar = Calendar.current
        let now = Date()
        var result: [EKEvent] = []
        var seen = Set<String>()
        // 分段抓（EventKit 單次範圍有限），涵蓋過去 2 年到未來 4 年
        for offsetYears in [-2, 0, 2] {
            guard let start = calendar.date(byAdding: .year, value: offsetYears, to: now),
                  let end = calendar.date(byAdding: .year, value: offsetYears + 2, to: now)
            else { continue }
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            for event in store.events(matching: predicate) where parse(event) != nil {
                let key = "\(event.calendarItemIdentifier)|\(event.startDate.timeIntervalSince1970)"
                if seen.insert(key).inserted {
                    result.append(event)
                }
            }
        }
        return result
    }

    @MainActor
    static func sync(_ item: MilestoneItem) async {
        guard (try? await store.requestFullAccessToEvents()) == true else { return }
        let existing = markedEvents().first { parse($0)?.id == item.id }
            ?? item.eventIdentifier.flatMap { store.calendarItem(withIdentifier: $0) as? EKEvent }
        let event = existing ?? EKEvent(eventStore: store)
        if existing == nil {
            // 新紀念日寫進使用者選的行事曆(預設專屬「諾雅方舟」,
            // 不寫進可能是家庭共享的系統預設行事曆)
            event.calendar = MilestoneCalendarChoice.targetCalendar(in: store)
                ?? store.defaultCalendarForNewEvents
        }
        let start = item.hasTime ? item.date
            : Calendar.current.startOfDay(for: item.date)
        event.title = item.name
        event.isAllDay = !item.hasTime
        event.startDate = start
        event.endDate = item.hasTime
            ? (Calendar.current.date(byAdding: .hour, value: 1, to: start) ?? start)
            : (Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start)
        event.notes = marker(for: item)
        event.url = URL(string: "noahark://milestone/\(item.id.uuidString)")
        event.recurrenceRules = [recurrenceRule(for: item)]
        do {
            try store.save(event, span: .futureEvents, commit: true)
            MilestoneStore.shared.setEventIdentifier(
                event.calendarItemIdentifier, for: item.id
            )
        } catch {
            // 沒有行事曆權限時先只存本機，之後允許權限會再同步
        }
    }

    @MainActor
    static func delete(_ item: MilestoneItem) async {
        guard (try? await store.requestFullAccessToEvents()) == true else { return }
        let targets = markedEvents().filter { parse($0)?.id == item.id }
        for event in targets {
            try? store.remove(event, span: .futureEvents, commit: true)
        }
    }

    // 把 Apple 行事曆裡的紀念日 / 倒數日匯回日記（在 Apple 那邊改名、改日期、刪除也會跟著變）
    @MainActor
    static func importFromApple() async {
        guard (try? await store.requestFullAccessToEvents()) == true else { return }
        let events = markedEvents()
        var byID: [UUID: MilestoneItem] = [:]
        for event in events {
            if let item = parse(event) {
                // 同一個重複事件會出現多次，保留日期最早的那次當開始日
                if let existing = byID[item.id], existing.date <= item.date {
                    continue
                }
                byID[item.id] = item
            }
        }
        let imported = Array(byID.values)
        let importedIDs = Set(imported.map(\.id))
        // 本機有同步過、但 Apple 那邊已經找不到的，視為在 Apple 被刪掉
        let deletingIDs = MilestoneStore.shared.items
            .filter { $0.eventIdentifier != nil && !importedIDs.contains($0.id) }
            .map(\.id)
        if !imported.isEmpty || !deletingIDs.isEmpty {
            MilestoneStore.shared.applyImported(imported, deletingIDs: deletingIDs)
        }
    }

    @MainActor
    static func importAndSyncAll() async {
        await importFromApple()
        for item in MilestoneStore.shared.items where item.eventIdentifier == nil {
            await sync(item)
        }
    }
}

struct MilestoneSectionView: View {
    let day: Date
    @ObservedObject private var store = MilestoneStore.shared
    @State private var editingItem: MilestoneItem?
    @State private var showingNew = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("倒數紀念")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                Spacer()
                Button {
                    showingNew = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("新增倒數紀念")
            }
            if store.items.isEmpty {
                Text("點右上角 + 新增，例如生日、美甲、繳費日")
                    .font(.footnote)
                    .foregroundStyle(Theme.pink)
            } else {
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    spacing: 12
                ) {
                    ForEach(store.items) { item in
                        card(item)
                    }
                }
            }
        }
        .task {
            await MilestoneCalendarSync.importAndSyncAll()
        }
        .sheet(isPresented: $showingNew) {
            MilestoneEditorView(item: nil, defaultDay: day)
        }
        .sheet(item: $editingItem) { item in
            MilestoneEditorView(item: item, defaultDay: day)
        }
    }

    private func card(_ item: MilestoneItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // 上半整區點按編輯;「今天記錄」是獨立按鈕,
            // 不再用整卡 onTapGesture 疊內層按鈕互相觸發。
            Button {
                editingItem = item
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        if let imageFile = item.imageFile {
                            DiaryImageThumbnail(file: imageFile)
                                .frame(width: 36, height: 36)
                                .clipShape(Circle())
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.pink)
                                .lineLimit(2)
                            Text(item.hasTime ? item.dateText
                                 : (item.isCountdown ? "倒數日" : item.dateText))
                                .font(.caption2)
                                .foregroundStyle(Theme.pink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Spacer(minLength: 0)
                    }
                    Text(item.displayText(on: day))
                        .font(.headline.bold())
                        .foregroundStyle(Theme.pink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, minHeight: 44,
                       alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !item.isCountdown {
                Button {
                    store.recordToday(item, on: day)
                } label: {
                    Text("今天記錄")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.buttonText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Theme.buttonFill)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .pinkBorderBox()
    }
}

struct MilestoneEditorView: View {
    let item: MilestoneItem?
    let defaultDay: Date
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var date = Date()
    @State private var isCountdown = false
    @State private var repeatUnit = "months"
    @State private var repeatCount = 1
    @State private var hasTime = false
    @State private var imageFile: String?
    @State private var showingPhotoPicker = false
    @State private var saveError = ""


    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle(title: item == nil ? "新增倒數紀念" : "編輯倒數紀念")
                    .font(.headline)

                Picker("種類", selection: $isCountdown) {
                    Text("紀念日").tag(false)
                    Text("倒數日").tag(true)
                }
                .pickerStyle(.segmented)
                .tint(Theme.pink)

                TextField("名稱，例如美甲、媽媽、電話費", text: $name)
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                Toggle("加時間", isOn: $hasTime)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.secondaryText)
                    .tint(Theme.pink)
                    .padding()
                    .frame(minHeight: 44)
                    .secondaryButtonBox()

                BilingualDateTimePicker(
                    title: isCountdown ? "第一次日期" : "開始日期",
                    date: $date,
                    showsTime: hasTime
                )

                if isCountdown {
                    HStack {
                        Text("重複")
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.pink)
                        Spacer()
                        Text("每")
                            .foregroundStyle(Theme.pink)
                        Stepper("\(repeatCount)", value: $repeatCount, in: 1...99)
                            .foregroundStyle(Theme.pink)
                            .fixedSize()
                        Picker("單位", selection: $repeatUnit) {
                            ForEach(MilestoneItem.repeatOptions, id: \.0) { option in
                                Text(option.1).tag(option.0)
                            }
                        }
                        .tint(Theme.pink)
                    }
                    .padding()
                    .pinkBorderBox()
                }

                Button {
                    showingPhotoPicker = true
                } label: {
                    Label(imageFile == nil ? "加入照片(可不加)" : "換照片", systemImage: "photo")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.vertical, 12)
                        .secondaryButtonBox()
                        .contentShape(Rectangle())
                }

                if !saveError.isEmpty {
                    Text(saveError)
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.nosePink)
                }

                Button {
                    let trimmed = name.trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        saveError = "名稱不能空白，先寫紀念日名稱"
                        return
                    }
                    saveError = ""
                    var saved = item ?? MilestoneItem(name: "", date: date, isCountdown: isCountdown)
                    saved.name = trimmed
                    saved.date = hasTime ? date
                        : Calendar.current.startOfDay(for: date)
                    saved.hasTime = hasTime
                    saved.isCountdown = isCountdown
                    saved.repeatUnit = repeatUnit
                    saved.repeatCount = repeatCount
                    saved.imageFile = imageFile
                    MilestoneStore.shared.upsert(saved)
                    dismiss()
                } label: {
                    PinkButtonLabel(title: "儲存", systemImage: "checkmark")
                }

                if let item {
                    Button {
                        MilestoneStore.shared.delete(item)
                        dismiss()
                    } label: {
                        Text("刪除")
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.vertical, 14)
                            .secondaryButtonBox()
                            .contentShape(Rectangle())
                    }
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
        .keyboardDismissToolbar()
        .onAppear {
            if let item {
                name = item.name
                date = item.date
                isCountdown = item.isCountdown
                repeatUnit = item.repeatUnit
                repeatCount = item.repeatCount
                hasTime = item.hasTime
                imageFile = item.imageFile
            } else {
                date = defaultDay
            }
        }
        .sheet(isPresented: $showingPhotoPicker) {
            DiaryPhotoPicker { picked in
                if let first = picked.first {
                    imageFile = first.imageFile
                }
            }
        }
    }
}

struct DiaryPageView: View {
    @ObservedObject var store: DiaryStore
    let day: Date
    let isSelected: Bool

    @State private var showingPhotoPicker = false
    @State private var viewingImage: String?

    private var entryBinding: Binding<DiaryEntry> {
        Binding(
            get: {
                store.entry(for: day)
                    ?? DiaryEntry(date: Calendar.current.startOfDay(for: day), title: "", body: "")
            },
            set: { store.upsert($0) }
        )
    }

    var body: some View {
        pageContent
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.cream.ignoresSafeArea())
    }

    private var dayText: String {
        NoahDate.text(day)
    }

    private var timeText: String? {
        guard let firstTypedAt = entryBinding.wrappedValue.firstTypedAt else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: firstTypedAt)
    }

    private var pageContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(dayText)
                        .font(.headline)
                        .foregroundStyle(Theme.pink)
                    Spacer()
                    if let timeText {
                        Text(timeText)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Theme.pink)
                    }
                }

                if !entryBinding.wrappedValue.imageFiles.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(entryBinding.wrappedValue.imageFiles, id: \.self) { file in
                                ZStack(alignment: .topTrailing) {
                                    Button {
                                        viewingImage = file
                                    } label: {
                                        DiaryImageThumbnail(file: file)
                                    }
                                    Button {
                                        removeImage(file)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(Theme.pink)
                                            .background(Theme.cream)
                                            .clipShape(Circle())
                                            .frame(width: 44, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .offset(x: 16, y: -16)
                                    .accessibilityLabel("刪除這張圖片")
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }

                GeometryReader { geometry in
                    // 一行 15 個中文字，左右空白平均
                    let fontSize = max((geometry.size.width - 36) / 15, 12)
                    TextEditor(text: bodyBinding)
                        .font(.system(size: fontSize))
                        .foregroundStyle(Theme.pink)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.hidden)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .pinkBorderBox()
                }
                .frame(height: 230)

                Button {
                    showingPhotoPicker = true
                } label: {
                    Label("加入照片", systemImage: "photo.badge.plus")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.vertical, 12)
                        .secondaryButtonBox()
                        .contentShape(Rectangle())
                }

                MilestoneSectionView(day: day)
            }
            .padding(.vertical, 8)
            .padding(.leading, 2)
            // 右邊多留:翻頁捲邊與捲動區不貼著文字
            .padding(.trailing, 14)
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $showingPhotoPicker) {
            DiaryPhotoPicker { picked in
                addPickedPhotos(picked)
            }
        }
        .sheet(item: $viewingImage) { file in
            DiaryImageViewer(
                imageFile: file,
                videoFile: entryBinding.wrappedValue.liveVideoFiles[file]
            )
        }
    }

    private var bodyBinding: Binding<String> {
        Binding(
            get: { entryBinding.wrappedValue.body },
            set: { newValue in
                var entry = entryBinding.wrappedValue
                if entry.firstTypedAt == nil && !newValue.isEmpty {
                    entry.firstTypedAt = Date()
                }
                entry.body = newValue
                store.upsert(entry)
            }
        )
    }

    private func removeImage(_ file: String) {
        var entry = entryBinding.wrappedValue
        // 配對影片一起刪,不留孤兒檔
        if let video = entry.liveVideoFiles[file] {
            DiaryImageFiles.delete(video)
        }
        entry.imageFiles.removeAll { $0 == file }
        entry.liveVideoFiles[file] = nil
        store.upsert(entry)
        DiaryImageFiles.delete(file)
    }

    private func addPickedPhotos(_ picked: [(imageFile: String, videoFile: String?)]) {
        guard !picked.isEmpty else { return }
        var entry = entryBinding.wrappedValue
        for item in picked {
            entry.imageFiles.append(item.imageFile)
            if let videoFile = item.videoFile {
                entry.liveVideoFiles[item.imageFile] = videoFile
            }
        }
        store.upsert(entry)
    }
}

// 翻書捲頁效果
final class DiaryPageHostingController: UIHostingController<DiaryPageView> {
    var dayIndex = 0
}

struct DiaryEndPageView: View {
    var body: some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            Text("已經沒有了~")
                .font(.headline.bold())
                .foregroundStyle(Theme.pink)
        }
    }
}

final class DiaryEndHostingController: UIHostingController<DiaryEndPageView> {
    var dayIndex = 0
}

struct DiaryPageCurlView: UIViewControllerRepresentable {
    @ObservedObject var store: DiaryStore
    let days: [Date]
    @Binding var selectedDay: Date

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = UIPageViewController(
            transitionStyle: .pageCurl,
            navigationOrientation: .horizontal,
            options: nil
        )
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        controller.view.backgroundColor = UIColor(
            red: 253 / 255, green: 248 / 255, blue: 244 / 255, alpha: 1
        )
        let index = context.coordinator.index(of: selectedDay)
        controller.setViewControllers(
            [context.coordinator.page(at: index)],
            direction: .forward,
            animated: false
        )
        context.coordinator.currentIndex = index
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        let index = context.coordinator.index(of: selectedDay)
        // 停在「已經沒有了~」提示頁時不要被拉回去
        if context.coordinator.currentIndex >= days.count {
            return
        }
        if index != context.coordinator.currentIndex {
            let direction: UIPageViewController.NavigationDirection =
                index > context.coordinator.currentIndex ? .forward : .reverse
            context.coordinator.currentIndex = index
            controller.setViewControllers(
                [context.coordinator.page(at: index)],
                direction: direction,
                animated: false
            )
        }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: DiaryPageCurlView
        var currentIndex = 0

        init(parent: DiaryPageCurlView) {
            self.parent = parent
        }

        func index(of day: Date) -> Int {
            parent.days.firstIndex {
                Calendar.current.isDate($0, inSameDayAs: day)
            } ?? max(parent.days.count - 1, 0)
        }

        func page(at index: Int) -> DiaryPageHostingController {
            let safeIndex = min(max(index, 0), max(parent.days.count - 1, 0))
            let day = parent.days.isEmpty ? Date() : parent.days[safeIndex]
            let controller = DiaryPageHostingController(
                rootView: DiaryPageView(store: parent.store, day: day, isSelected: true)
            )
            controller.dayIndex = safeIndex
            controller.view.backgroundColor = UIColor(
                red: 253 / 255, green: 248 / 255, blue: 244 / 255, alpha: 1
            )
            return controller
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            if viewController is DiaryEndHostingController {
                return page(at: parent.days.count - 1)
            }
            guard let current = viewController as? DiaryPageHostingController,
                  current.dayIndex > 0 else { return nil }
            return page(at: current.dayIndex - 1)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            if let end = viewController as? DiaryEndHostingController {
                _ = end
                return nil
            }
            guard let current = viewController as? DiaryPageHostingController else { return nil }
            if current.dayIndex < parent.days.count - 1 {
                return page(at: current.dayIndex + 1)
            }
            // 已經是最後一天（明天還沒生成）：翻頁動作照出，翻到提示頁
            let endController = DiaryEndHostingController(rootView: DiaryEndPageView())
            endController.dayIndex = parent.days.count
            endController.view.backgroundColor = UIColor(
                red: 253 / 255, green: 248 / 255, blue: 244 / 255, alpha: 1
            )
            return endController
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            guard completed else { return }
            if pageViewController.viewControllers?.first is DiaryEndHostingController {
                currentIndex = parent.days.count
                return
            }
            guard let current = pageViewController.viewControllers?.first as? DiaryPageHostingController,
                  parent.days.indices.contains(current.dayIndex) else { return }
            currentIndex = current.dayIndex
            parent.selectedDay = parent.days[current.dayIndex]
        }
    }
}

enum DiaryImageFiles {
    static var directory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("DiaryImages", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        return folder
    }

    /// 只接受安全的單一檔名:取 lastPathComponent 並檢查副檔名
    /// 白名單 (BackupImportGuard),../ 之類路徑穿越永遠指不到
    /// DiaryImages 目錄外。不合法的檔名回傳目錄內不存在的佔位
    /// 路徑,讀取自然失敗、刪除也刪不到任何真檔案。
    static func url(for file: String) -> URL {
        guard let safe = BackupImportGuard.sanitizedEmbeddedFileName(file) else {
            return directory.appendingPathComponent(".invalid-file")
        }
        return directory.appendingPathComponent(safe)
    }

    static func delete(_ file: String) {
        guard let safe = BackupImportGuard.sanitizedEmbeddedFileName(file) else { return }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(safe))
    }
}

struct DiaryImageThumbnail: View {
    let file: String

    var body: some View {
        if let image = UIImage(contentsOfFile: DiaryImageFiles.url(for: file).path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 110, height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            RoundedRectangle(cornerRadius: 12)
                .stroke(Theme.pink, lineWidth: 1.5)
                .frame(width: 110, height: 110)
        }
    }
}

struct DiaryImageViewer: View {
    let imageFile: String
    let videoFile: String?

    var body: some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            if let videoFile {
                LivePhotoView(
                    imageURL: DiaryImageFiles.url(for: imageFile),
                    videoURL: DiaryImageFiles.url(for: videoFile)
                )
            } else if let image = UIImage(contentsOfFile: DiaryImageFiles.url(for: imageFile).path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            }
        }
    }
}

struct LivePhotoView: UIViewRepresentable {
    let imageURL: URL
    let videoURL: URL

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        let placeholder = UIImage(contentsOfFile: imageURL.path)
        PHLivePhoto.request(
            withResourceFileURLs: [imageURL, videoURL],
            placeholderImage: placeholder,
            targetSize: CGSize(width: 1200, height: 1200),
            contentMode: .aspectFit
        ) { livePhoto, _ in
            DispatchQueue.main.async {
                view.livePhoto = livePhoto
                view.startPlayback(with: .full)
            }
        }
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {}
}

struct DiaryPhotoPicker: UIViewControllerRepresentable {
    let onPick: ([(imageFile: String, videoFile: String?)]) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .any(of: [.images, .livePhotos])
        configuration.selectionLimit = 0
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, dismiss: dismiss)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: ([(imageFile: String, videoFile: String?)]) -> Void
        let dismiss: DismissAction

        init(onPick: @escaping ([(imageFile: String, videoFile: String?)]) -> Void, dismiss: DismissAction) {
            self.onPick = onPick
            self.dismiss = dismiss
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            dismiss()
            guard !results.isEmpty else {
                onPick([])
                return
            }
            // 不主動要求完整相簿權限；PHPicker 選到的才處理
            DispatchQueue.global(qos: .userInitiated).async {
                var picked: [(imageFile: String, videoFile: String?)] = []
                let group = DispatchGroup()
                for result in results {
                    guard let assetID = result.assetIdentifier,
                          let asset = PHAsset.fetchAssets(
                            withLocalIdentifiers: [assetID], options: nil
                          ).firstObject else { continue }
                    group.enter()
                    Self.save(asset: asset) { item in
                        if let item { picked.append(item) }
                        group.leave()
                    }
                }
                group.notify(queue: .main) {
                    self.onPick(picked)
                }
            }
        }

        private static func save(
            asset: PHAsset,
            completion: @escaping ((imageFile: String, videoFile: String?)?) -> Void
        ) {
            let resources = PHAssetResource.assetResources(for: asset)
            guard let photo = resources.first(where: { $0.type == .photo }) else {
                completion(nil)
                return
            }
            let base = UUID().uuidString
            let imageFile = "\(base).jpg"
            let imageURL = DiaryImageFiles.url(for: imageFile)
            PHAssetResourceManager.default().writeData(
                for: photo, toFile: imageURL, options: nil
            ) { error in
                guard error == nil else {
                    completion(nil)
                    return
                }
                try? SecureStore.setCompleteFileProtection(at: imageURL)
                // 重新編碼 JPEG 移除 EXIF/GPS,並以 completeFileProtection
                // 寫入。重編碼或寫入失敗就刪掉原檔、整張不收
                // (fail closed),不留下帶位置資訊的原始照片。
                guard let image = UIImage(contentsOfFile: imageURL.path),
                      let jpeg = image.jpegData(compressionQuality: 0.92),
                      (try? jpeg.write(
                          to: imageURL,
                          options: [.atomic, .completeFileProtection]
                      )) != nil else {
                    try? FileManager.default.removeItem(at: imageURL)
                    completion(nil)
                    return
                }
                guard let video = resources.first(where: { $0.type == .pairedVideo }) else {
                    completion((imageFile, nil))
                    return
                }
                let videoFile = "\(base).mov"
                let videoURL = DiaryImageFiles.url(for: videoFile)
                PHAssetResourceManager.default().writeData(
                    for: video, toFile: videoURL, options: nil
                ) { videoError in
                    guard videoError == nil else {
                        try? FileManager.default.removeItem(at: videoURL)
                        completion((imageFile, nil))
                        return
                    }
                    try? SecureStore.setCompleteFileProtection(at: videoURL)
                    // 影片先清除位置等 metadata 再留下;清不掉就只留照片
                    stripVideoMetadata(at: videoURL) { success in
                        completion((imageFile, success ? videoFile : nil))
                    }
                }
            }
        }

        /// 用 AVAssetExportSession 重新輸出影片,只保留原況照片配對
        /// 需要的 content identifier,移除位置/時間等 metadata,
        /// 並設定 completeFileProtection。任一步失敗就刪掉影片
        /// 回傳 false (只留照片),不留下帶位置資訊的原始影片。
        private static func stripVideoMetadata(
            at videoURL: URL, completion: @escaping (Bool) -> Void
        ) {
            let asset = AVURLAsset(url: videoURL)
            Task {
                let metadata = (try? await asset.load(.metadata)) ?? []
                let kept = metadata.filter {
                    $0.identifier == .quickTimeMetadataContentIdentifier
                }
                let preset = AVAssetExportSession.exportPresets(compatibleWith: asset)
                    .contains(AVAssetExportPresetPassthrough)
                    ? AVAssetExportPresetPassthrough
                    : AVAssetExportPresetHighestQuality
                guard let export = AVAssetExportSession(asset: asset, presetName: preset),
                      export.supportedFileTypes.contains(.mov) else {
                    try? FileManager.default.removeItem(at: videoURL)
                    completion(false)
                    return
                }
                let tempURL = videoURL.deletingLastPathComponent()
                    .appendingPathComponent("\(UUID().uuidString).mov")
                export.outputURL = tempURL
                export.outputFileType = .mov
                export.metadata = kept
                export.shouldOptimizeForNetworkUse = false
                export.exportAsynchronously {
                    guard export.status == .completed else {
                        try? FileManager.default.removeItem(at: tempURL)
                        try? FileManager.default.removeItem(at: videoURL)
                        completion(false)
                        return
                    }
                    do {
                        try FileManager.default.removeItem(at: videoURL)
                        try FileManager.default.moveItem(at: tempURL, to: videoURL)
                        try SecureStore.setCompleteFileProtection(at: videoURL)
                        completion(true)
                    } catch {
                        try? FileManager.default.removeItem(at: tempURL)
                        try? FileManager.default.removeItem(at: videoURL)
                        completion(false)
                    }
                }
            }
        }

    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}


// MARK: - 記帳

struct ExpenseItem: Identifiable, Codable {
    var id = UUID()
    var amount: Double
    var isIncome: Bool
    var category: String
    var note: String
    var date = Date()
}

final class ExpenseStore: ObservableObject {
    @Published var items: [ExpenseItem] = [] { didSet { save() } }
    private let key = "noah.expenses.v1"
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ExpenseItem].self, from: data) {
            isLoading = true
            items = decoded
            isLoading = false
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct ExpenseView: View {
    @StateObject private var store = ExpenseStore()
    @State private var showingEditor = false
    @State private var editingItem: ExpenseItem?
    @State private var selectedDay: Date?
    @State private var calendarResetToken = 0
    // 薪水計算/預算管理用明確狀態導航:之前兩個 NavigationLink
    // 放在 List 同一列,整列點擊被後一個連結吃掉,點薪水跳預算。
    private enum ExpenseDestination: String, Identifiable {
        case salary, budget
        var id: String { rawValue }
    }
    @State private var destination: ExpenseDestination?

    private var sorted: [ExpenseItem] { store.items.sorted { $0.date > $1.date } }

    /// 點浮動日曆某天只看那天,再點一次或按「全部」看全部。
    private var visibleItems: [ExpenseItem] {
        guard let selectedDay else { return sorted }
        return sorted.filter {
            Calendar.current.isDate($0.date, inSameDayAs: selectedDay)
        }
    }

    private var expenseCalendar: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return VStack(spacing: 10) {
            HStack {
                Text("浮動日曆・上下滑看前後月份")
                    .font(.caption2)
                    .foregroundStyle(Theme.muted)
                Spacer()
                if selectedDay != nil {
                    Button("全部") { selectedDay = nil }
                        .font(.caption.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                }
                Button {
                    NoahHaptics.tap()
                    selectedDay = today
                    calendarResetToken += 1
                } label: {
                    Text("今天")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.buttonText)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Theme.buttonFill)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            // 日曆嵌在整頁 List 裡:內層不自己捲(巢狀同方向捲動
            // 會卡住整頁),用日曆右上上下鈕換週。
            NoahInfiniteCalendar(anchorDay: today,
                                 resetToken: calendarResetToken,
                                 height: 140,
                                 embeddedInPageScroll: true) { day in
                let isToday = calendar.isDate(day, inSameDayAs: today)
                let isSelected = selectedDay.map {
                    calendar.isDate(day, inSameDayAs: $0)
                } ?? false
                let dayItems = store.items.filter {
                    calendar.isDate($0.date, inSameDayAs: day)
                }
                Button {
                    selectedDay = isSelected ? nil : day
                } label: {
                    VStack(spacing: 2) {
                        Text("\(calendar.component(.day, from: day))")
                            .font(.subheadline)
                            .foregroundStyle(isToday ? Theme.buttonText : Theme.pink)
                        HStack(spacing: 2) {
                            if dayItems.contains(where: { !$0.isIncome }) {
                                Circle().fill(isToday ? Theme.cream : Theme.nosePink)
                                    .frame(width: 5, height: 5)
                            }
                            if dayItems.contains(where: \.isIncome) {
                                Circle().fill(isToday ? Theme.cream : Theme.blueEye)
                                    .frame(width: 5, height: 5)
                            }
                            if dayItems.isEmpty {
                                Circle().fill(Color.clear)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .frame(height: 5)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(isToday ? Theme.buttonFill : Theme.cream)
                    .clipShape(Circle())
                    .overlay {
                        if isSelected && !isToday {
                            Circle().stroke(Theme.pink, lineWidth: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            if let selectedDay {
                Text("\(NoahDate.text(selectedDay)) 共 \(visibleItems.count) 筆")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private var monthItems: [ExpenseItem] {
        let calendar = Calendar.current
        return store.items.filter {
            calendar.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }
    }
    private var monthIncome: Double { monthItems.filter(\.isIncome).reduce(0) { $0 + $1.amount } }
    private var monthExpense: Double { monthItems.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount } }

    /// 記帳頁專用小按鈕:固定奶茶暖棕 #7A563E 白字(深色不再變大白鈕),
    /// 無 shadow 發光,高度比 PinkButtonLabel 矮一截。
    private func expenseActionLabel(title: String,
                                    systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
            .font(.subheadline.bold())
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Theme.hex(0x7A563E))
            .clipShape(Capsule())
    }

    private var expenseHeader: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button { destination = .salary } label: {
                    expenseActionLabel(title: "薪水計算",
                                       systemImage: "banknote")
                }
                .buttonStyle(.plain)

                Button { destination = .budget } label: {
                    expenseActionLabel(title: "預算管理",
                                       systemImage: "chart.pie.fill")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal)
            .padding(.top, 12)

            HStack(spacing: 12) {
                summaryCard(title: "本月收入", amount: monthIncome)
                summaryCard(title: "本月支出", amount: monthExpense)
                summaryCard(title: "本月結餘", amount: monthIncome - monthExpense)
            }
            .padding(.horizontal)
            .padding(.bottom, 12)
        }
        // 實色底,不用玻璃:玻璃透光 + 小卡方角會在深色出現黑角發光。
        .background(Theme.cream)
    }

    var body: some View {
        // 整頁可上下滑:表頭、浮動日曆、列表都在同一個 List 裡。
        List {
            expenseHeader
                .listRowInsets(EdgeInsets())
                .listRowBackground(Theme.cream)
                .listRowSeparator(.hidden)
            expenseCalendar
                .listRowInsets(EdgeInsets())
                .listRowBackground(Theme.cream)
                .listRowSeparator(.hidden)
            if visibleItems.isEmpty {
                Text(selectedDay == nil
                     ? "還沒有紀錄，點右上角 + 新增一筆"
                     : "這天沒有紀錄")
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .listRowBackground(Theme.cream)
                    .listRowSeparator(.hidden)
            } else {
                ForEach(visibleItems) { item in
                    Button {
                        editingItem = item
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.category + (item.note.isEmpty ? "" : " · \(item.note)"))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                                    .lineLimit(2)
                                Text(NoahDate.textWithTime(item.date, seconds: true))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.pink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            Spacer(minLength: 8)
                            Text("\(item.isIncome ? "+" : "-")\(formatAmount(item.amount))")
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.pink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .layoutPriority(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Theme.cream)
                }
                .onDelete { offsets in
                    let ids = offsets.map { visibleItems[$0].id }
                    store.items.removeAll { ids.contains($0.id) }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .creamPage(title: "天天記帳")
        .navigationDestination(item: $destination) { dest in
            switch dest {
            case .salary:
                LockGateView(feature: .income) { IncomeHomeView() }
                    .lockPrompt(for: .income)
            case .budget:
                BudgetView()
            }
        }
        .onChange(of: destination) { _, dest in
            TabSwipeGate.shared.blocked = dest != nil
        }
        .onAppear {
            if destination == nil { TabSwipeGate.shared.blocked = false }
        }
        .onDisappear { TabSwipeGate.shared.blocked = false }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingEditor = true
                } label: {
                    Image(systemName: "plus").foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            ExpenseEditorView(item: nil) { store.items.append($0) }
        }
        .sheet(item: $editingItem) { item in
            ExpenseEditorView(item: item) { updated in
                if let index = store.items.firstIndex(where: { $0.id == updated.id }) {
                    store.items[index] = updated
                }
            }
        }
    }

    /// 三張本月小卡:奶茶卡 (白/深咖 card 底 + soft 邊框),
    /// 底色先裁圓角再描邊,不留方角黑角;無 shadow/glass。
    private func summaryCard(title: String, amount: Double) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(formatAmount(amount))
                .font(.subheadline.bold())
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(Theme.soft, lineWidth: 1)
        }
    }

    private func formatAmount(_ amount: Double) -> String {
        NoahMoney.text(amount)
    }
}

struct ExpenseEditorView: View {
    let item: ExpenseItem?
    let onSave: (ExpenseItem) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var amountText: String
    @State private var isIncome: Bool
    @State private var category: String
    @State private var note: String
    @State private var date: Date
    @State private var saveError = ""

    private let categories = ["餐飲", "交通", "購物", "娛樂", "醫療", "居住", "薪水", "其他"]

    init(item: ExpenseItem?, onSave: @escaping (ExpenseItem) -> Void) {
        self.item = item
        self.onSave = onSave
        _amountText = State(initialValue: item.map {
            NoahMoney.text($0.amount)
        } ?? "")
        _isIncome = State(initialValue: item?.isIncome ?? false)
        _category = State(initialValue: item?.category ?? "餐飲")
        _note = State(initialValue: item?.note ?? "")
        _date = State(initialValue: item?.date ?? Date())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle(title: item == nil ? "新增一筆" : "編輯一筆")
                    .font(.headline)

                HStack(spacing: 12) {
                    typeButton(title: "支出", selected: !isIncome) { isIncome = false }
                    typeButton(title: "收入", selected: isIncome) { isIncome = true }
                }

                TextField("", text: $amountText, prompt: Text("金額").foregroundStyle(Theme.pink))
                    .keyboardType(.decimalPad)
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                    ForEach(categories, id: \.self) { name in
                        Button {
                            category = name
                        } label: {
                            Text(name)
                                .font(.footnote.bold())
                                .foregroundStyle(category == name ? Color.white
                                                 : Theme.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(category == name ? Theme.hex(0x7A563E)
                                            : Theme.unselectedFill)
                                .clipShape(Capsule())
                                .overlay {
                                    Capsule().stroke(category == name
                                                     ? Theme.hex(0x7A563E)
                                                     : Theme.secondaryBorder,
                                                     lineWidth: 1)
                                }
                                .contentShape(Capsule())
                        }
                    }
                }

                TextField("", text: $note, prompt: Text("備註").foregroundStyle(Theme.pink))
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                BilingualDateTimePicker(title: "日期", date: $date)

                if !saveError.isEmpty {
                    Text(saveError)
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.nosePink)
                }

                Button {
                    guard let amount = NoahMoney.parse(amountText) else {
                        saveError = "金額要填大於 0 的數字，上限 999,999,999,999"
                        return
                    }
                    saveError = ""

                    var saved = item ?? ExpenseItem(
                        amount: amount, isIncome: isIncome, category: category, note: note
                    )
                    saved.amount = amount
                    saved.isIncome = isIncome
                    saved.category = category
                    saved.note = note
                    saved.date = date
                    onSave(saved)
                    dismiss()
                } label: {
                    PinkButtonLabel(title: "儲存", systemImage: "checkmark")
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
    }

    /// 支出/收入切換:選中固定奶茶暖棕 #7A563E 白字(深色不再變大白鈕),
    /// 未選中奶茶卡底;縮小高度,無 shadow。
    private func typeButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(selected ? Color.white : Theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Theme.hex(0x7A563E)
                            : Theme.unselectedFill)
                .clipShape(Capsule())
                .overlay {
                    Capsule().stroke(selected ? Theme.hex(0x7A563E)
                                     : Theme.secondaryBorder, lineWidth: 1)
                }
                .contentShape(Capsule())
        }
    }
}

// MARK: - 購物清單

struct ShoppingItem: Identifiable, Codable {
    var id = UUID()
    var name: String
    var quantity: String
    var category: String = "消耗品"
    var repeatFrequency: String = "不重複"
    var nextDueDate: Date?
    var isBought = false
    var createdAt = Date()

    init(name: String, quantity: String, category: String = "消耗品", repeatFrequency: String = "不重複") {
        self.name = name
        self.quantity = quantity
        self.category = category
        self.repeatFrequency = repeatFrequency
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        quantity = try container.decodeIfPresent(String.self, forKey: .quantity) ?? ""
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "消耗品"
        repeatFrequency = try container.decodeIfPresent(String.self, forKey: .repeatFrequency) ?? "不重複"
        nextDueDate = try container.decodeIfPresent(Date.self, forKey: .nextDueDate)
        isBought = try container.decodeIfPresent(Bool.self, forKey: .isBought) ?? false
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

final class ShoppingStore: ObservableObject {
    @Published var items: [ShoppingItem] = [] { didSet { save() } }
    private let key = "noah.shopping.v1"
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ShoppingItem].self, from: data) {
            isLoading = true
            items = decoded
            isLoading = false
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct ShoppingListView: View {
    @StateObject private var store = ShoppingStore()
    @State private var newName = ""
    @State private var newQuantity = ""
    @State private var selectedCategory = "消耗品"
    @State private var selectedRepeat = "不重複"
    @State private var addError = ""

    private let categories = ["消耗品", "耐用品", "貴重品", "租賃品"]
    private let repeatOptions = ["不重複", "天", "週", "雙週", "月", "季", "年"]

    private var sorted: [ShoppingItem] {
        store.items.filter { $0.category == selectedCategory }.sorted {
            if $0.isBought != $1.isBought { return !$0.isBought }
            return $0.createdAt < $1.createdAt
        }
    }

    private var shoppingHeader: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(category)
                            .font(.footnote.bold())
                            .foregroundStyle(selectedCategory == category ? Theme.buttonText : Theme.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(selectedCategory == category ? Theme.buttonFill : Theme.unselectedFill)
                            .clipShape(Capsule())
                            .overlay { Capsule().stroke(selectedCategory == category ? Theme.buttonFill : Theme.secondaryBorder, lineWidth: 1.5) }
                            .contentShape(Capsule())
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 12)

            HStack(spacing: 10) {
                TextField("", text: $newName, prompt: Text("要買什麼").foregroundStyle(Theme.pink))
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()
                TextField("", text: $newQuantity, prompt: Text("數量").foregroundStyle(Theme.pink))
                    .foregroundStyle(Theme.pink)
                    .frame(width: 84)
                    .padding()
                    .pinkBorderBox()
                Button {
                    addItem()
                } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.buttonText)
                        .padding(16)
                        .background(Theme.buttonFill)
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal)

            VStack(alignment: .leading, spacing: 8) {
                Text("重複")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4),
                          spacing: 8) {
                    ForEach(repeatOptions, id: \.self) { option in
                        Button {
                            selectedRepeat = option
                        } label: {
                            Text(option == "不重複" ? option : "每\(option)")
                                .font(.footnote.bold())
                                .foregroundStyle(selectedRepeat == option ? Theme.buttonText : Theme.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(selectedRepeat == option ? Theme.buttonFill : Theme.unselectedFill)
                                .clipShape(Capsule())
                                .overlay { Capsule().stroke(selectedRepeat == option ? Theme.buttonFill : Theme.secondaryBorder, lineWidth: 1.5) }
                                .contentShape(Capsule())
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, addError.isEmpty ? 12 : 4)
            if !addError.isEmpty {
                Text(addError)
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.nosePink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom, 12)
            }
        }
        // 表頭實色底:玻璃只有最上方 2.2 公分單層,
        // 表頭不再疊第二層玻璃。
        .background(Theme.cream)
    }

    var body: some View {
        // 表頭(分類/輸入/重複)固定在頂部玻璃條裡,
        // 購物列表捲到表頭和標題玻璃下。
        VStack(spacing: 14) {
            if sorted.isEmpty {
                Text("這個分類是空的，在上面輸入要買的東西")
                    .foregroundStyle(Theme.pink)
                    .padding()
                Spacer()
            } else {
                List {
                    ForEach(sorted) { item in
                        HStack(spacing: 12) {
                            Button {
                                toggle(item)
                            } label: {
                                Image(systemName: item.isBought ? "checkmark.circle.fill" : "circle")
                                    .font(.headline)
                                    .foregroundStyle(Theme.pink)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                                    .lineLimit(2)
                                    .strikethrough(item.isBought, color: Theme.pink)
                                if item.repeatFrequency != "不重複" {
                                    Text(repeatText(item))
                                        .font(.caption2)
                                        .foregroundStyle(Theme.pink)
                                }
                            }
                            Spacer()
                            if !item.quantity.isEmpty {
                                Text(item.quantity)
                                    .foregroundStyle(Theme.pink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .layoutPriority(1)
                            }
                        }
                        .listRowBackground(Theme.cream)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { sorted[$0].id }
                        store.items.removeAll { ids.contains($0.id) }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)

                if sorted.contains(where: \.isBought) {
                    Button {
                        store.items.removeAll { $0.isBought && $0.category == selectedCategory }
                    } label: {
                        Text("清除已買的")
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.vertical, 12)
                            .secondaryButtonBox()
                            .contentShape(Rectangle())
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 12)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            shoppingHeader
        }
        .creamPage(title: "購物清單")
        .onAppear {
            refreshDueItems()
        }
    }

    private func addItem() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else {
            addError = "先寫要買什麼，再按 + 加入"
            return
        }
        addError = ""

        store.items.append(ShoppingItem(
            name: name,
            quantity: newQuantity.trimmingCharacters(in: .whitespaces),
            category: selectedCategory,
            repeatFrequency: selectedRepeat
        ))
        newName = ""
        newQuantity = ""
    }

    private func toggle(_ item: ShoppingItem) {
        if let index = store.items.firstIndex(where: { $0.id == item.id }) {
            store.items[index].isBought.toggle()
            if store.items[index].isBought {
                store.items[index].nextDueDate = nextDate(
                    from: Date(), frequency: store.items[index].repeatFrequency
                )
            } else {
                store.items[index].nextDueDate = nil
            }
        }
    }

    private func nextDate(from date: Date, frequency: String) -> Date? {
        let calendar = Calendar.current
        switch frequency {
        case "天": return calendar.date(byAdding: .day, value: 1, to: date)
        case "週": return calendar.date(byAdding: .day, value: 7, to: date)
        case "雙週": return calendar.date(byAdding: .day, value: 14, to: date)
        case "月": return calendar.date(byAdding: .month, value: 1, to: date)
        case "季": return calendar.date(byAdding: .month, value: 3, to: date)
        case "年": return calendar.date(byAdding: .year, value: 1, to: date)
        default: return nil
        }
    }

    private func repeatText(_ item: ShoppingItem) -> String {
        if let nextDueDate = item.nextDueDate {
            return "每\(item.repeatFrequency) · 下次 \(NoahDate.text(nextDueDate))"
        }
        return "每\(item.repeatFrequency)"
    }

    private func refreshDueItems() {
        let today = Calendar.current.startOfDay(for: Date())
        for index in store.items.indices {
            if store.items[index].isBought,
               let due = store.items[index].nextDueDate,
               Calendar.current.startOfDay(for: due) <= today {
                store.items[index].isBought = false
                store.items[index].nextDueDate = nil
            }
        }
    }
}

// MARK: - 家用庫存紀錄

struct InventoryItem: Identifiable, Codable {
    var id = UUID()
    var name: String
    var quantity: Int
    var unit: String
    var lowThreshold: Int
    var expiryDate: Date?
}

final class InventoryStore: ObservableObject {
    @Published var items: [InventoryItem] = [] { didSet { save() } }
    private let key = "noah.inventory.v1"
    private var isLoading = false

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([InventoryItem].self, from: data) {
            isLoading = true
            items = decoded
            isLoading = false
        }
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct InventoryView: View {
    @StateObject private var store = InventoryStore()
    @State private var showingEditor = false
    @State private var editingItem: InventoryItem?

    var body: some View {
        Group {
            if store.items.isEmpty {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "shippingbox")
                        .font(.system(size: 44))
                        .foregroundStyle(Theme.muted)
                    Text("還沒有庫存紀錄")
                        .font(.headline)
                        .foregroundStyle(Theme.pink)
                    Text("點下面按鈕新增第一樣，例如衛生紙、洗髮精。")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                    Button { showingEditor = true } label: {
                        PinkButtonLabel(title: "新增庫存", systemImage: "plus")
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(.horizontal, 24)
            } else {
                List {
                    ForEach(store.items) { item in
                        HStack(spacing: 12) {
                            Button {
                                editingItem = item
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        Text(item.name)
                                            .font(.subheadline.bold())
                                            .foregroundStyle(Theme.pink)
                                            .lineLimit(2)
                                        if item.quantity <= item.lowThreshold {
                                            Text("快沒了")
                                                .font(.caption2.bold())
                                                .foregroundStyle(Theme.cream)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(Theme.pink)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    if let expiry = item.expiryDate {
                                        Text("到期 \(NoahDate.text(expiry))")
                                            .font(.footnote)
                                            .foregroundStyle(Theme.pink)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)

                            Button {
                                changeQuantity(item, by: -1)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .font(.headline)
                                    .foregroundStyle(Theme.pink)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Text("\(item.quantity)\(item.unit)")
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.pink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(minWidth: 52)

                            Button {
                                changeQuantity(item, by: 1)
                            } label: {
                                Image(systemName: "plus.circle")
                                    .font(.headline)
                                    .foregroundStyle(Theme.pink)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .listRowBackground(Theme.cream)
                    }
                    .onDelete { offsets in
                        store.items.remove(atOffsets: offsets)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .background(Theme.cream)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.cream.ignoresSafeArea())
        .creamPage(title: "庫存盤點")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingEditor = true
                } label: {
                    Image(systemName: "plus").foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            InventoryEditorView(item: nil) { store.items.append($0) }
        }
        .sheet(item: $editingItem) { item in
            InventoryEditorView(item: item) { updated in
                if let index = store.items.firstIndex(where: { $0.id == updated.id }) {
                    store.items[index] = updated
                }
            }
        }
    }

    private func changeQuantity(_ item: InventoryItem, by delta: Int) {
        if let index = store.items.firstIndex(where: { $0.id == item.id }) {
            store.items[index].quantity = max(0, store.items[index].quantity + delta)
        }
    }
}

struct InventoryEditorView: View {
    let item: InventoryItem?
    let onSave: (InventoryItem) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var quantityText: String
    @State private var unit: String
    @State private var thresholdText: String
    @State private var hasExpiry: Bool
    @State private var expiryDate: Date
    @State private var saveError = ""

    init(item: InventoryItem?, onSave: @escaping (InventoryItem) -> Void) {
        self.item = item
        self.onSave = onSave
        _name = State(initialValue: item?.name ?? "")
        _quantityText = State(initialValue: item.map { String($0.quantity) } ?? "1")
        _unit = State(initialValue: item?.unit ?? "個")
        _thresholdText = State(initialValue: item.map { String($0.lowThreshold) } ?? "1")
        _hasExpiry = State(initialValue: item?.expiryDate != nil)
        _expiryDate = State(initialValue: item?.expiryDate ?? Date())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle(title: item == nil ? "新增庫存" : "編輯庫存")
                    .font(.headline)

                TextField("", text: $name, prompt: Text("名稱，例如：衛生紙").foregroundStyle(Theme.pink))
                    .font(.headline)
                    .foregroundStyle(Theme.pink)
                    .padding()
                    .pinkBorderBox()

                HStack(spacing: 12) {
                    TextField("", text: $quantityText, prompt: Text("數量").foregroundStyle(Theme.pink))
                        .keyboardType(.numberPad)
                        .foregroundStyle(Theme.pink)
                        .padding()
                        .pinkBorderBox()
                    TextField("", text: $unit, prompt: Text("單位").foregroundStyle(Theme.pink))
                        .foregroundStyle(Theme.pink)
                        .frame(width: 90)
                        .padding()
                        .pinkBorderBox()
                }

                HStack(spacing: 12) {
                    Text("低於多少提醒快沒了")
                        .foregroundStyle(Theme.pink)
                    Spacer()
                    TextField("", text: $thresholdText, prompt: Text("1").foregroundStyle(Theme.pink))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.pink)
                        .frame(width: 70)
                        .padding()
                        .pinkBorderBox()
                }

                Toggle("有到期日", isOn: $hasExpiry)
                    .foregroundStyle(Theme.secondaryText)
                    .tint(Theme.pink)
                    .padding()
                    .frame(minHeight: 44)
                    .secondaryButtonBox()

                if hasExpiry {
                    BilingualDateTimePicker(title: "到期日", date: $expiryDate, showsTime: false)
                }

                if !saveError.isEmpty {
                    Text(saveError)
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.nosePink)
                }

                Button {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty else {
                        saveError = "名稱不能空白，先寫庫存名稱"
                        return
                    }
                    guard let quantity = Int(quantityText.trimmingCharacters(in: .whitespaces)),
                          (0...999_999_999).contains(quantity) else {
                        saveError = "數量要填 0 以上的整數"
                        return
                    }
                    guard let threshold = Int(thresholdText.trimmingCharacters(in: .whitespaces)),
                          (0...999_999_999).contains(threshold) else {
                        saveError = "提醒門檻要填 0 以上的整數"
                        return
                    }
                    let trimmedUnit = unit.trimmingCharacters(in: .whitespaces)
                    guard !trimmedUnit.isEmpty else {
                        saveError = "單位不能空白，例如：個、包、瓶"
                        return
                    }
                    saveError = ""
                    var saved = item ?? InventoryItem(
                        name: trimmed, quantity: 0, unit: trimmedUnit, lowThreshold: 1
                    )
                    saved.name = trimmed
                    saved.quantity = quantity
                    saved.unit = trimmedUnit
                    saved.lowThreshold = threshold
                    saved.expiryDate = hasExpiry ? expiryDate : nil
                    onSave(saved)
                    dismiss()
                } label: {
                    PinkButtonLabel(title: "儲存", systemImage: "checkmark")
                }
            }
            .padding()
        }
        .background(Theme.cream.ignoresSafeArea())
    }
}

// MARK: - 經期記錄推算

struct PeriodRecord: Identifiable, Codable {
    var id = UUID()
    var startDate: Date
    var endDate: Date?
}

/// 點日期登記選單的種類:月經出血走 records (同步健康),
/// 吃避孕藥/性行為只存本機日期標記,不進健康。
enum PeriodDayMark: String, CaseIterable {
    case period, pill, sex
    var title: String {
        switch self {
        case .period: return "月經出血"
        case .pill: return "吃避孕藥"
        case .sex: return "性行為"
        }
    }
}

final class PeriodStore: ObservableObject {
    @Published var records: [PeriodRecord] = [] { didSet { save() } }
    @Published var pillDays: [Date] = [] { didSet { saveMarks() } }
    @Published var sexDays: [Date] = [] { didSet { saveMarks() } }
    private let key = "noah.period.v1"
    private let pillKey = "noah.period.pill.v1"
    private let sexKey = "noah.period.sex.v1"
    private var isLoading = false

    private func loadMarks() {
        let calendar = Calendar.current
        func load(_ k: String) -> [Date] {
            guard let data = UserDefaults.standard.data(forKey: k),
                  let decoded = try? JSONDecoder().decode([Date].self, from: data)
            else { return [] }
            return Array(Set(decoded.map { calendar.startOfDay(for: $0) })).sorted()
        }
        isLoading = true
        pillDays = load(pillKey)
        sexDays = load(sexKey)
        isLoading = false
    }

    private func saveMarks() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(pillDays) {
            UserDefaults.standard.set(data, forKey: pillKey)
        }
        if let data = try? JSONEncoder().encode(sexDays) {
            UserDefaults.standard.set(data, forKey: sexKey)
        }
    }

    func isMarked(_ mark: PeriodDayMark, on day: Date) -> Bool {
        let target = Calendar.current.startOfDay(for: day)
        switch mark {
        case .period:
            return records.contains {
                target >= Calendar.current.startOfDay(for: $0.startDate)
                    && target <= Calendar.current.startOfDay(
                        for: $0.endDate ?? $0.startDate)
            }
        case .pill: return pillDays.contains(target)
        case .sex: return sexDays.contains(target)
        }
    }

    /// 避孕藥/性行為標記開關 (月經走 togglePeriodDay)。
    func toggleMark(_ mark: PeriodDayMark, on day: Date) {
        let target = Calendar.current.startOfDay(for: day)
        guard target <= Calendar.current.startOfDay(for: Date()) else { return }
        switch mark {
        case .period: break
        case .pill:
            pillDays = pillDays.contains(target)
                ? pillDays.filter { $0 != target }
                : (pillDays + [target]).sorted()
        case .sex:
            sexDays = sexDays.contains(target)
                ? sexDays.filter { $0 != target }
                : (sexDays + [target]).sorted()
        }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([PeriodRecord].self, from: data) {
            isLoading = true
            records = Self.sanitized(decoded)
            isLoading = false
            // 清理過的版本寫回,避免壞資料 (重疊/超長跨度/重複)
            // 每次進姨媽頁都讓健康同步與日曆重算爆量而閃退。
            if records.count != decoded.count { save() }
        }
        loadMarks()
    }

    /// 正規化紀錄:日期取當天零點、結束早於開始就丟結束日、
    /// 跨度上限 45 天、重疊或相鄰合併成一段、排序。
    static func sanitized(_ input: [PeriodRecord]) -> [PeriodRecord] {
        let calendar = Calendar.current
        var normalized: [PeriodRecord] = input.map { record in
            let start = calendar.startOfDay(for: record.startDate)
            var end = record.endDate.map { calendar.startOfDay(for: $0) }
            if let e = end, e < start { end = nil }
            if let e = end,
               let capped = calendar.date(byAdding: .day, value: 44, to: start),
               e > capped {
                end = capped
            }
            return PeriodRecord(id: record.id, startDate: start, endDate: end)
        }
        normalized.sort { $0.startDate < $1.startDate }
        var merged: [PeriodRecord] = []
        for record in normalized {
            let start = record.startDate
            let end = record.endDate ?? record.startDate
            if var last = merged.last {
                let lastEnd = last.endDate ?? last.startDate
                let dayAfter = calendar.date(byAdding: .day, value: 1,
                                             to: lastEnd) ?? lastEnd
                if start <= dayAfter {
                    if end > lastEnd {
                        last.endDate = calendar.isDate(end, inSameDayAs: last.startDate)
                            ? nil : end
                        merged[merged.count - 1] = last
                    }
                    continue
                }
            }
            merged.append(record)
        }
        return merged
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// 點日期記錄/取消那天是否經期,存檔並回傳切換後是否為經期日。
    /// 取消:整段只有那天就刪紀錄;在頭尾就縮短;在中間就拆成兩段。
    /// 新增:與相鄰紀錄合併(前後都有就橋接成一段),不然新開一段。
    /// 平均週期/天數由 PeriodCycleInfo 依 records 重算,自動更新。
    /// 未來日期不記錄(那是預計,不是實際),回傳目前狀態不變。
    @discardableResult
    func togglePeriodDay(_ day: Date) -> Bool {
        let calendar = Calendar.current
        let target = calendar.startOfDay(for: day)
        func start(of record: PeriodRecord) -> Date {
            calendar.startOfDay(for: record.startDate)
        }
        func end(of record: PeriodRecord) -> Date {
            calendar.startOfDay(for: record.endDate ?? record.startDate)
        }
        func shifted(_ date: Date, _ days: Int) -> Date {
            calendar.date(byAdding: .day, value: days, to: date) ?? date
        }
        let isPeriod = records.contains {
            target >= start(of: $0) && target <= end(of: $0)
        }
        guard target <= calendar.startOfDay(for: Date()) else {
            return isPeriod
        }
        var updated = records
        if isPeriod {
            guard let index = updated.firstIndex(where: {
                target >= start(of: $0) && target <= end(of: $0)
            }) else { return false }
            var record = updated[index]
            let recordStart = start(of: record)
            let recordEnd = end(of: record)
            if recordStart == recordEnd {
                updated.remove(at: index)
            } else if target == recordStart {
                record.startDate = shifted(target, 1)
                updated[index] = record
            } else if target == recordEnd {
                record.endDate = shifted(target, -1)
                updated[index] = record
            } else {
                record.endDate = shifted(target, -1)
                updated[index] = record
                updated.append(PeriodRecord(
                    startDate: shifted(target, 1), endDate: recordEnd))
            }
            records = updated.sorted { $0.startDate < $1.startDate }
            return false
        }
        var newStart = target
        var newEnd = target
        var kept: [PeriodRecord] = []
        for record in updated {
            let recordStart = start(of: record)
            let recordEnd = end(of: record)
            if shifted(recordEnd, 1) == target
                || shifted(recordStart, -1) == target {
                newStart = min(newStart, recordStart)
                newEnd = max(newEnd, recordEnd)
            } else {
                kept.append(record)
            }
        }
        kept.append(PeriodRecord(startDate: newStart, endDate: newEnd))
        records = kept.sorted { $0.startDate < $1.startDate }
        return true
    }
}

// MARK: - 六時期推算
//
// 依所有登記出血週期算平均週期與平均流血天數。
// 排卵核心日 = 平均週期 - 14 為錨,排卵期為核心日起 3 天
// (平均 28 天時是第 14-16 天)。其餘時期:
// 月經期第 1-7 天、濾泡前期第 5-7 天 (與月經期重疊:
// 還在流血算月經期,已停血算濾泡前期)、濾泡後期第 8 天到排卵前、
// 黃體前期排卵後到下次月經前 7 天之前、黃體後期下次月經前 7 天。
enum PeriodPhase: Int, CaseIterable {
    case menstrual = 1
    case follicularEarly
    case follicularLate
    case ovulation
    case lutealEarly
    case lutealLate

    var title: String {
        switch self {
        case .menstrual: return "月經期"
        case .follicularEarly: return "濾泡前期"
        case .follicularLate: return "濾泡後期"
        case .ovulation: return "排卵期"
        case .lutealEarly: return "黃體前期"
        case .lutealLate: return "黃體後期"
        }
    }

    var detail: String {
        switch self {
        case .menstrual: return "子宮內膜更新脫落"
        case .follicularEarly: return "卵子卵泡開始成長"
        case .follicularLate: return "子宮內膜開始增厚"
        case .ovulation: return "成熟卵排到輸卵管"
        case .lutealEarly: return "內膜增厚,著床備孕"
        case .lutealLate: return "黃體萎縮,準備剝落"
        }
    }

    /// 圓環六段色,依時期順序;圖例圓點共用 phase.color,自動同步新色
    var colorHex: UInt32 {
        switch self {
        case .menstrual: return 0xE05F77       // 月經期 #E05F77
        case .follicularEarly: return 0xF57C00 // 濾泡前期 #F57C00
        case .follicularLate: return 0xF9D423  // 濾泡後期 #F9D423
        case .ovulation: return 0x7EC8E3       // 排卵期 #7EC8E3
        case .lutealEarly: return 0x8D6E63     // 黃體前期 #8D6E63
        case .lutealLate: return 0xF4C2C2      // 黃體後期 #F4C2C2
        }
    }

    var color: Color { Theme.hex(colorHex) }

    /// 與另一段顏色各半混色 (圓環起訖接縫的漸層中點用)
    func blendedColor(with other: PeriodPhase) -> Color {
        func channel(_ hex: UInt32, _ shift: UInt32) -> Double {
            Double((hex >> shift) & 0xFF) / 255
        }
        return Color(
            red: (channel(colorHex, 16) + channel(other.colorHex, 16)) / 2,
            green: (channel(colorHex, 8) + channel(other.colorHex, 8)) / 2,
            blue: (channel(colorHex, 0) + channel(other.colorHex, 0)) / 2)
    }

    /// 有標題插畫 (圓環中間、大卡下方)
    var titledImageName: String { "periodPhase\(rawValue)" }
    /// 沒標題插畫 (小卡、中卡)
    var cardImageName: String { "periodCard\(rawValue)" }
}

struct PeriodCycleInfo {
    let cycleDay: Int
    let averageCycle: Int
    /// 未四捨五入的平均週期 (大卡顯示一位小數用)
    let averageCycleValue: Double
    let averageLength: Int
    let phase: PeriodPhase
    let daysUntilNext: Int
    let ovulationDay: Int

    static func make(records: [PeriodRecord],
                     today: Date = Date()) -> PeriodCycleInfo? {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: today)
        let starts = Array(Set(records.map {
            calendar.startOfDay(for: $0.startDate)
        })).sorted()
        guard let lastStart = starts.last else { return nil }

        // 所有登記出血週期算平均 (相鄰開始日間隔)
        let gaps = zip(starts.dropFirst(), starts).compactMap {
            calendar.dateComponents([.day], from: $1, to: $0).day
        }.filter { $0 > 0 }
        let averageCycleValue = gaps.isEmpty ? 28.0
            : Double(gaps.reduce(0, +)) / Double(gaps.count)
        let averageCycle = Int(averageCycleValue.rounded())

        let lengths = records.compactMap { record -> Int? in
            guard let end = record.endDate else { return nil }
            let days = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: record.startDate),
                to: calendar.startOfDay(for: end)).day ?? -1
            return days >= 0 ? days + 1 : nil
        }
        let averageLength = lengths.isEmpty ? 5
            : Int((Double(lengths.reduce(0, +))
                   / Double(lengths.count)).rounded())

        let cycleDay = max(1, (calendar.dateComponents(
            [.day], from: lastStart, to: todayStart).day ?? 0) + 1)
        let ovulationDay = averageCycle - 14

        let lastRecord = records.max { $0.startDate < $1.startDate }
        let stillBleeding: Bool
        if let end = lastRecord?.endDate {
            stillBleeding = todayStart <= calendar.startOfDay(for: end)
        } else {
            stillBleeding = cycleDay <= averageLength
        }

        let phase: PeriodPhase
        if cycleDay <= 4 {
            phase = .menstrual
        } else if cycleDay <= 7 {
            phase = stillBleeding ? .menstrual : .follicularEarly
        } else if cycleDay < ovulationDay {
            phase = .follicularLate
        } else if cycleDay <= ovulationDay + 2 {
            phase = .ovulation
        } else if cycleDay <= averageCycle - 7 {
            phase = .lutealEarly
        } else {
            phase = .lutealLate
        }

        return PeriodCycleInfo(
            cycleDay: cycleDay,
            averageCycle: averageCycle,
            averageCycleValue: averageCycleValue,
            averageLength: averageLength,
            phase: phase,
            daysUntilNext: averageCycle - cycleDay + 1,
            ovulationDay: ovulationDay)
    }

    /// 圓環六段各占天數 (總和約等於平均週期)
    var segmentLengths: [Double] {
        [
            5,
            2,
            Double(max(1, ovulationDay - 8)),
            3,
            Double(max(1, averageCycle - 7 - (ovulationDay + 3) + 1)),
            7
        ]
    }
}

/// 六時期圓環:六段指定色、圓潤鈴鐺指標、中間有標題插畫窄柔邊
struct PeriodPhaseRingView: View {
    let info: PeriodCycleInfo?

    private let diameter: CGFloat = 280
    private let lineWidth: CGFloat = 12

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                // 底盤降低不透明並 blur 柔邊,跟頁面底色融合不留硬圈
                Circle().fill(Theme.soft.opacity(0.35))
                    .blur(radius: 6)
                // 模糊光暈層只留一點點,避免六色大段融合糊在一起
                segments.blur(radius: 1.5).opacity(0.35)
                segments.opacity(0.9)
                center
                if let info {
                    bell(info: info)
                }
            }
            .frame(width: diameter, height: diameter)

            if let info {
                Text("\(info.phase.title):\(info.phase.detail)")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .multilineTextAlignment(.center)
                Text("平均週期 \(info.averageCycle) 天 · 平均流血 \(info.averageLength) 天")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            legend
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    /// 單圈連續 AngularGradient:段間不留縫 (沒有白色小段),
    /// 每段中段維持本色,跨段界的一小段角度漸層混到下一段色;
    /// 起訖接縫 (正上方) 用末段與首段的混色,繞一圈無跳色。
    private var segments: some View {
        let lengths = info?.segmentLengths ?? [5, 2, 6, 3, 5, 7]
        let total = lengths.reduce(0, +)
        let phases = PeriodPhase.allCases
        let seam = phases[phases.count - 1].blendedColor(with: phases[0])
        var stops: [Gradient.Stop] = [.init(color: seam, location: 0)]
        var acc = 0.0
        for (index, phase) in phases.enumerated() {
            let fraction = lengths[index] / total
            // 漸層半寬只留一點點 (全圈 0.7%,交界總寬約 1.4%),
            // 短段自動縮小避免色標順序倒置;不要大段融合
            let blend = min(0.007, fraction * 0.25)
            stops.append(.init(color: phase.color,
                               location: acc + blend))
            stops.append(.init(color: phase.color,
                               location: acc + fraction - blend))
            acc += fraction
        }
        stops.append(.init(color: seam, location: 1))
        // 色標位置強制 0...1 且遞增,避免異常平均週期讓漸層渲染閃退
        var lastLocation = 0.0
        stops = stops.map { stop in
            let location = min(max(stop.location, lastLocation), 1)
            lastLocation = location
            return Gradient.Stop(color: stop.color, location: location)
        }
        return Circle()
            .stroke(AngularGradient(stops: stops, center: .center),
                    style: StrokeStyle(lineWidth: lineWidth,
                                       lineCap: .butt))
            .rotationEffect(.degrees(-90))
            .padding(lineWidth / 2)
    }

    private var center: some View {
        VStack(spacing: 2) {
            // 原圖比例完整顯示 (scaledToFit),矩形柔邊 mask:
            // 橫、直兩道窄線性漸層相疊,四邊只化開一點,不裁成圓形
            Image((info?.phase ?? .menstrual).titledImageName)
                .resizable().scaledToFit()
                .frame(width: 196, height: 164)
                .mask {
                    LinearGradient(
                        stops: [.init(color: .clear, location: 0.075),
                                .init(color: .white, location: 0.115),
                                .init(color: .white, location: 0.885),
                                .init(color: .clear, location: 0.925)],
                        startPoint: .leading, endPoint: .trailing)
                }
                .mask {
                    LinearGradient(
                        stops: [.init(color: .clear, location: 0),
                                .init(color: .white, location: 0.055),
                                .init(color: .white, location: 0.945),
                                .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom)
                }
            if let info {
                Text("\(info.cycleDay)天")
                    .font(.headline.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text("還沒有紀錄")
                    .font(.headline.bold())
                    .foregroundStyle(Theme.pink)
                Text("點右上角 + 記錄這次開始日")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(width: diameter - lineWidth * 2 - 8)
    }

    private func bell(info: PeriodCycleInfo) -> some View {
        let fraction = Double(min(max(info.cycleDay, 1), info.averageCycle))
            / Double(max(info.averageCycle, 1))
        let angle = (fraction - 0.5 / Double(max(info.averageCycle, 1)))
            * 2 * Double.pi
        let radius = (diameter - lineWidth) / 2
        // 圓潤可愛鈴鐺:粉色漸層圓底 + 白色 bell.fill + 左上小高光,
        // 不用蝴蝶結;白邊讓它在六色圓環上也看得清楚
        return ZStack {
            Circle()
                .fill(LinearGradient(
                    colors: [Theme.hex(0xF4C2C2), Theme.hex(0xE05F77)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle()
                .fill(Color.white.opacity(0.55))
                .frame(width: 9, height: 9)
                .offset(x: -8, y: -9)
            Image(systemName: "bell.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.white)
                .shadow(color: Theme.hex(0xE05F77).opacity(0.45),
                        radius: 1, y: 1)
        }
        .frame(width: 34, height: 34)
        .overlay { Circle().stroke(Color.white, lineWidth: 2) }
        .shadow(color: Theme.hex(0xE05F77).opacity(0.35), radius: 4, y: 2)
        .position(x: diameter / 2 + radius * CGFloat(sin(angle)),
                  y: diameter / 2 - radius * CGFloat(cos(angle)))
    }

    private var legend: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2),
                  spacing: 8) {
            ForEach(PeriodPhase.allCases, id: \.rawValue) { phase in
                HStack(spacing: 5) {
                    Circle()
                        .fill(phase.color)
                        .overlay {
                            Circle().stroke(
                                Theme.brownMarking.opacity(0.4), lineWidth: 1)
                        }
                        .frame(width: 10, height: 10)
                    Text(phase.title)
                        .font(.footnote)
                        .minimumScaleFactor(0.7)
                        .fontWeight(info?.phase == phase ? .bold : .regular)
                        .foregroundStyle(Theme.pink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
    }
}

struct PeriodView: View {
    @StateObject private var store = PeriodStore()
    @State private var showingEditor = false
    @State private var editingRecord: PeriodRecord?

    private var sorted: [PeriodRecord] {
        store.records.sorted { $0.startDate > $1.startDate }
    }

    /// 六時期推算:平均週期/流血天數都由所有登記紀錄算
    private var info: PeriodCycleInfo? {
        PeriodCycleInfo.make(records: store.records)
    }

    private var nextPredicted: Date? {
        guard let last = sorted.first, let info else { return nil }
        return Calendar.current.date(
            byAdding: .day, value: info.averageCycle,
            to: Calendar.current.startOfDay(for: last.startDate))
    }

    private func togglePeriodWithHealth(_ day: Date) {
        if store.togglePeriodDay(day) {
            Task { await PeriodHealthSync.requestAndSync(store: store) }
        } else {
            Task {
                await PeriodHealthSync.deleteFromHealth(
                    record: PeriodRecord(startDate: day, endDate: day))
            }
        }
    }

    var body: some View {
        // 六時期圓環在上、預計經期日曆在下、紀錄列表最後
        List {
            Section {
                PeriodPhaseRingView(info: info)
                    .listRowBackground(Theme.cream)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 16, leading: 16,
                                              bottom: 8, trailing: 16))
            }
            Section {
                PeriodCalendarView(
                    records: sorted,
                    pillDays: store.pillDays,
                    sexDays: store.sexDays,
                    nextPredicted: nextPredicted,
                    averageCycleDays: info?.averageCycle ?? 28,
                    averageLength: info?.averageLength ?? 5,
                    onToggleMark: { mark, day in
                        // 避孕藥/性行為只存本機標記,不進健康。
                        if mark == .period {
                            togglePeriodWithHealth(day)
                        } else {
                            store.toggleMark(mark, on: day)
                        }
                    },
                    isMarked: { mark, day in store.isMarked(mark, on: day) },
                    onToggleDay: { day in
                        // 點日期 toggle 經期並存檔;平均由 info 重算。
                        // 新增那天同步進 Apple 健康,取消那天只刪
                        // 本 App 自己寫進健康的那天。
                        if store.togglePeriodDay(day) {
                            Task {
                                await PeriodHealthSync
                                    .requestAndSync(store: store)
                            }
                        } else {
                            Task {
                                await PeriodHealthSync.deleteFromHealth(
                                    record: PeriodRecord(
                                        startDate: day, endDate: day))
                            }
                        }
                    })
                    .listRowBackground(Theme.cream)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16,
                                              bottom: 8, trailing: 16))
            }
            if !sorted.isEmpty {
                Section {
                    ForEach(sorted) { record in
                        Button {
                            editingRecord = record
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("開始 \(NoahDate.text(record.startDate))")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Theme.pink)
                                if let end = record.endDate {
                                    Text("結束 \(NoahDate.text(end))")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.pink)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .listRowBackground(Theme.card)
                        .listRowSeparator(.hidden)
                    }
                    .onDelete { offsets in
                        let targets = offsets.map { sorted[$0] }
                        let ids = targets.map(\.id)
                        store.records.removeAll { ids.contains($0.id) }
                        Task {
                            for target in targets {
                                await PeriodHealthSync.deleteFromHealth(record: target)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .creamPage(title: "姨媽來了")
        .task {
            await PeriodHealthSync.requestAndSync(store: store)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingEditor = true
                } label: {
                    Image(systemName: "plus").foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            PeriodEditorView(record: nil) { record in
                store.records.append(record)
                Task { await PeriodHealthSync.requestAndSync(store: store) }
            }
        }
        .sheet(item: $editingRecord) { record in
            PeriodEditorView(record: record) { updated in
                if let index = store.records.firstIndex(where: { $0.id == updated.id }) {
                    store.records[index] = updated
                }
                Task { await PeriodHealthSync.requestAndSync(store: store) }
            }
        }
    }

}


// 姨媽來了日曆:無限上下滑看前後月份,標經期與預計經期
struct PeriodCalendarView: View {
    let records: [PeriodRecord]
    var pillDays: [Date] = []
    var sexDays: [Date] = []
    let nextPredicted: Date?
    let averageCycleDays: Int
    let averageLength: Int
    var onToggleMark: (PeriodDayMark, Date) -> Void = { _, _ in }
    var isMarked: (PeriodDayMark, Date) -> Bool = { _, _ in false }
    let onToggleDay: (Date) -> Void

    @State private var selectedDay: Date
    @State private var calendarResetToken = 0
    @State private var menuDay: Date?

    init(records: [PeriodRecord], pillDays: [Date] = [], sexDays: [Date] = [],
         nextPredicted: Date?,
         averageCycleDays: Int, averageLength: Int,
         onToggleMark: @escaping (PeriodDayMark, Date) -> Void = { _, _ in },
         isMarked: @escaping (PeriodDayMark, Date) -> Bool = { _, _ in false },
         onToggleDay: @escaping (Date) -> Void) {
        self.records = records
        self.pillDays = pillDays
        self.sexDays = sexDays
        self.nextPredicted = nextPredicted
        self.averageCycleDays = averageCycleDays
        self.averageLength = averageLength
        self.onToggleMark = onToggleMark
        self.isMarked = isMarked
        self.onToggleDay = onToggleDay
        _selectedDay = State(initialValue: Calendar.current.startOfDay(for: Date()))
    }

    private func goToday() {
        NoahHaptics.tap()
        selectedDay = Calendar.current.startOfDay(for: Date())
        calendarResetToken += 1
    }

    private func isPeriodDay(_ day: Date) -> Bool {
        let calendar = Calendar.current
        let target = calendar.startOfDay(for: day)
        return records.contains { record in
            let start = calendar.startOfDay(for: record.startDate)
            let end = calendar.startOfDay(for: record.endDate ?? record.startDate)
            return target >= start && target <= end
        }
    }

    private func isPredictedDay(_ day: Date) -> Bool {
        guard let next = nextPredicted, averageCycleDays > 0 else { return false }
        let calendar = Calendar.current
        let target = calendar.startOfDay(for: day)
        if isPeriodDay(day) { return false }
        for cycle in -1..<8 {
            guard let start = calendar.date(
                byAdding: .day, value: cycle * averageCycleDays, to: next
            ), let end = calendar.date(
                byAdding: .day, value: max(averageLength - 1, 0), to: start
            ) else { continue }
            if target >= start && target <= end { return true }
        }
        return false
    }

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())

        // 此日曆在 List 的一列裡:列內所有按鈕都必須加
        // .buttonStyle(.plain),否則 SwiftUI 把整列當一個按鈕。
        VStack(spacing: 10) {
            HStack {
                Text("上下滑看前後月份")
                    .font(.caption2)
                    .foregroundStyle(Theme.muted)
                Spacer()
                Button { goToday() } label: {
                    Text("今天")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.buttonText)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Theme.buttonFill)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            // 日曆嵌在整頁 List 裡:內層不自己捲,用上下鈕換週
            NoahInfiniteCalendar(anchorDay: today,
                                 resetToken: calendarResetToken,
                                 height: 140,
                                 embeddedInPageScroll: true) { day in
                let isToday = calendar.isDate(day, inSameDayAs: today)
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                let period = isPeriodDay(day)
                let predicted = isPredictedDay(day)

                Button {
                    selectedDay = day
                    // 點日期跳登記選單,不直接變經期。未來日期只選取。
                    if day <= today {
                        menuDay = day
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text("\(calendar.component(.day, from: day))")
                            .font(isToday ? .subheadline.bold() : .subheadline)
                            .foregroundStyle(period ? Theme.cream : Theme.pink)
                        HStack(spacing: 2) {
                            Circle()
                                .fill(period || predicted ? (period ? Theme.cream : Theme.pink) : Color.clear)
                                .frame(width: 5, height: 5)
                            if pillDays.contains(calendar.startOfDay(for: day)) {
                                Circle().fill(Theme.blueEye)
                                    .frame(width: 5, height: 5)
                            }
                            if sexDays.contains(calendar.startOfDay(for: day)) {
                                Circle().fill(Theme.yellowEye)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .frame(height: 5)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(period ? Theme.nosePink : (predicted ? Theme.nosePink.opacity(0.18) : Theme.cream))
                    .clipShape(Circle())
                    .overlay {
                        if predicted && !period {
                            Circle().stroke(Theme.nosePink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5]))
                                .padding(isToday ? 5 : 0)
                        }
                        if isToday {
                            Circle().stroke(period ? Theme.cream : Theme.yellowEye, lineWidth: 3)
                                .padding(1)
                        } else if isSelected && !period && !predicted {
                            Circle().stroke(Theme.pink, lineWidth: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 16) {
                HStack(spacing: 5) {
                    Circle().fill(Theme.nosePink).frame(width: 10, height: 10)
                    Text("經期").font(.caption).foregroundStyle(Theme.pink)
                }
                HStack(spacing: 5) {
                    Circle()
                        .fill(Theme.nosePink.opacity(0.18))
                        .overlay { Circle().stroke(Theme.nosePink, style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2])) }
                        .frame(width: 10, height: 10)
                    Text("預計經期").font(.caption).foregroundStyle(Theme.pink)
                }
                HStack(spacing: 5) {
                    Circle()
                        .stroke(Theme.yellowEye, lineWidth: 3)
                        .frame(width: 10, height: 10)
                    Text("今天").font(.caption).foregroundStyle(Theme.pink)
                }
                HStack(spacing: 5) {
                    Circle().fill(Theme.blueEye).frame(width: 8, height: 8)
                    Text("避孕藥").font(.caption).foregroundStyle(Theme.pink)
                }
                HStack(spacing: 5) {
                    Circle().fill(Theme.yellowEye).frame(width: 8, height: 8)
                    Text("性行為").font(.caption).foregroundStyle(Theme.pink)
                }
                Spacer()
            }
            .padding(.top, 2)

            Text("點日期登記月經出血/吃避孕藥/性行為")
                .font(.caption2)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Theme.cream)
        .confirmationDialog(
            menuDay.map { "\(NoahDate.text($0)) 登記" } ?? "登記",
            isPresented: Binding(
                get: { menuDay != nil },
                set: { if !$0 { menuDay = nil } }),
            titleVisibility: .visible
        ) {
            if let day = menuDay {
                ForEach(PeriodDayMark.allCases, id: \.self) { mark in
                    Button(isMarked(mark, day)
                           ? "✓ \(mark.title)(點按取消登記)"
                           : mark.title) {
                        onToggleMark(mark, day)
                        menuDay = nil
                    }
                }
            }
            Button("關閉", role: .cancel) { menuDay = nil }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(Theme.pink, lineWidth: 1.5)
        }
        .shadow(color: Theme.pink.opacity(0.35), radius: 12, x: 0, y: 6)
    }
}

// MARK: - 姨媽來了與 Apple 健康經期雙向同步

enum PeriodHealthSync {
    private static let healthStore = HKHealthStore()
    private static let syncLock = NSLock()
    private static var isSyncing = false

    static var menstrualType: HKCategoryType? {
        HKObjectType.categoryType(forIdentifier: .menstrualFlow)
    }

    static func requestAndSync(store: PeriodStore) async {
        // 防重入:進頁 .task 與點日期可能同時觸發,並行合併/寫入
        // 會互相 append 重複紀錄並爆量重算,是閃退主因之一。
        syncLock.lock()
        if isSyncing { syncLock.unlock(); return }
        isSyncing = true
        syncLock.unlock()
        defer {
            syncLock.lock(); isSyncing = false; syncLock.unlock()
        }
        guard HKHealthStore.isHealthDataAvailable(), let type = menstrualType else { return }
        do {
            try await healthStore.requestAuthorization(toShare: [type], read: [type])
        } catch {
            return
        }
        let healthDays = await readHealthDays(type: type)
        await MainActor.run {
            mergeHealthDays(healthDays, into: store)
        }
        await writeLocalDays(store: store, type: type, existingHealthDays: healthDays)
    }

    private static func readHealthDays(type: HKCategoryType) async -> Set<Date> {
        let predicate = HKQuery.predicateForSamples(
            withStart: Date().addingTimeInterval(-5 * 365 * 24 * 60 * 60),
            end: Date().addingTimeInterval(24 * 60 * 60)
        )
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type, predicate: predicate,
                limit: HKObjectQueryNoLimit, sortDescriptors: nil
            ) { _, samples, _ in
                let days = Set((samples ?? []).map {
                    Calendar.current.startOfDay(for: $0.startDate)
                })
                continuation.resume(returning: days)
            }
            healthStore.execute(query)
        }
    }

    @MainActor
    private static func mergeHealthDays(_ healthDays: Set<Date>, into store: PeriodStore) {
        guard !healthDays.isEmpty else { return }
        let calendar = Calendar.current
        // 把連續的日期合成一段紀錄
        let sortedDays = healthDays.sorted()
        var groups: [(start: Date, end: Date)] = []
        for day in sortedDays {
            if var last = groups.last,
               let next = calendar.date(byAdding: .day, value: 1, to: last.end),
               calendar.isDate(next, inSameDayAs: day) {
                last.end = day
                groups[groups.count - 1] = last
            } else {
                groups.append((day, day))
            }
        }
        // 與既有紀錄有重疊就跳過 (舊版只比開始日,開始日差一天就
        // 重複 append 一段,越進頁紀錄越多);整批算完一次賦值,
        // 不要逐筆 append 觸發存檔與畫面重算。
        var updated = store.records
        for group in groups {
            let overlaps = updated.contains { record in
                let start = calendar.startOfDay(for: record.startDate)
                let end = calendar.startOfDay(for: record.endDate ?? record.startDate)
                return group.start <= end && group.end >= start
            }
            if !overlaps {
                updated.append(PeriodRecord(
                    startDate: group.start,
                    endDate: calendar.isDate(group.start, inSameDayAs: group.end) ? nil : group.end
                ))
            }
        }
        let cleaned = PeriodStore.sanitized(updated)
        if cleaned.count != store.records.count {
            store.records = cleaned
        }
    }

    private static func writeLocalDays(
        store: PeriodStore, type: HKCategoryType, existingHealthDays: Set<Date>
    ) async {
        let calendar = Calendar.current
        var samples: [HKCategorySample] = []
        let records = await MainActor.run { store.records }
        var writtenDays = Set<Date>()
        for record in records {
            let start = calendar.startOfDay(for: record.startDate)
            var end = calendar.startOfDay(for: record.endDate ?? record.startDate)
            // 跨度上限 45 天:壞資料的超長跨度會讓 while 迴圈
            // 產生海量 sample 卡死/閃退。
            if let capped = calendar.date(byAdding: .day, value: 44, to: start),
               end > capped {
                end = capped
            }
            var day = start
            while day <= end && samples.count < 2000 {
                // HealthKit 驗證: sample 的 start/end 都不能在未來,
                // 否則 _validateForCreation 拋 NSException 直接閃退
                // (2026-12-29 crash log: HKCategorySample 建立時 abort)。
                // 今天那筆原本 end 寫明天零點 = 未來,是閃退根源。
                // 未來日期不寫;今天那筆 end 截到現在。
                let now = Date()
                guard day <= now else { break }
                if !existingHealthDays.contains(day) && !writtenDays.contains(day) {
                    writtenDays.insert(day)
                    let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
                    let sampleEnd = min(nextDay, now)
                    guard sampleEnd > day else {
                        day = nextDay
                        continue
                    }
                    samples.append(HKCategorySample(
                        type: type,
                        value: HKCategoryValueMenstrualFlow.unspecified.rawValue,
                        start: day,
                        end: sampleEnd,
                        // menstrualFlow 必須帶 HKMetadataKeyMenstrualCycleStart,
                        // 缺了 _validateForCreation 直接拋例外閃退
                        // (2026-12-29 第二份 crash log)。紀錄第一天 true,其餘 false。
                        // noahArkPeriod 標記自己寫的,刪除時只刪自己的。
                        metadata: [
                            HKMetadataKeyMenstrualCycleStart: day == start,
                            "noahArkPeriod": true
                        ]
                    ))
                }
                day = calendar.date(byAdding: .day, value: 1, to: day) ?? end.addingTimeInterval(86400)
            }
        }
        guard !samples.isEmpty else { return }
        try? await healthStore.save(samples)
    }

    static func deleteFromHealth(record: PeriodRecord) async {
        guard HKHealthStore.isHealthDataAvailable(), let type = menstrualType else { return }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: record.startDate)
        let end = calendar.date(
            byAdding: .day, value: 1,
            to: calendar.startOfDay(for: record.endDate ?? record.startDate)
        ) ?? start
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        // 只刪諾雅方舟自己寫進健康的紀錄:範圍內其他 App 或手動記的
        // 經期紀錄不動(用 deleteObjects 會把範圍內全部刪掉)。
        // 代價:紀錄原本來自其他 App 時,刪掉本機紀錄後下次同步可能再匯回來。
        let samples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type, predicate: predicate,
                limit: HKObjectQueryNoLimit, sortDescriptors: nil
            ) { _, found, _ in
                continuation.resume(returning: (found as? [HKCategorySample]) ?? [])
            }
            healthStore.execute(query)
        }
        let ownBundleID = Bundle.main.bundleIdentifier
        let own = samples.filter { sample in
            sample.sourceRevision.source.bundleIdentifier == ownBundleID
                || (sample.metadata?["noahArkPeriod"] as? Bool) == true
        }
        guard !own.isEmpty else { return }
        try? await healthStore.delete(own.map { $0 as HKObject })
    }
}

struct PeriodEditorView: View {
    let record: PeriodRecord?
    let onSave: (PeriodRecord) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var startDate: Date
    @State private var hasEnd: Bool
    @State private var endDate: Date
    @State private var saveError = ""

    init(record: PeriodRecord?, onSave: @escaping (PeriodRecord) -> Void) {
        self.record = record
        self.onSave = onSave
        _startDate = State(initialValue: record?.startDate ?? Date())
        _hasEnd = State(initialValue: record?.endDate != nil)
        _endDate = State(initialValue: record?.endDate ?? Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageTitle(title: record == nil ? "新增紀錄" : "編輯紀錄")
                .font(.headline)

            BilingualDateTimePicker(title: "開始日", date: $startDate, showsTime: false)

            Toggle("已結束", isOn: $hasEnd)
                .foregroundStyle(Theme.secondaryText)
                .tint(Theme.pink)
                .padding()
                .frame(minHeight: 44)
                .secondaryButtonBox()

            if hasEnd {
                BilingualDateTimePicker(title: "結束日", date: $endDate, showsTime: false)
            }

            if !saveError.isEmpty {
                Text(saveError)
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.nosePink)
            }

            Button {
                if hasEnd && Calendar.current.startOfDay(for: endDate)
                    < Calendar.current.startOfDay(for: startDate) {
                    saveError = "結束日不能比開始日早，檢查一下日期"
                    return
                }
                saveError = ""
                var saved = record ?? PeriodRecord(startDate: startDate)
                saved.startDate = startDate
                saved.endDate = hasEnd ? endDate : nil
                onSave(saved)
                dismiss()
            } label: {
                PinkButtonLabel(title: "儲存", systemImage: "checkmark")
            }

            Spacer()
        }
        .padding()
        .background(Theme.cream.ignoresSafeArea())
    }
}


// MARK: - 載具（原本的鎖定畫面圖片）

struct CarrierView: View {
    @State private var selectedItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var statusMessage = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                previewSection
                if image == nil {
                    Text("先點圖片預覽選一張載具圖片，才能上島顯示")
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.nosePink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                CarrierCountdownView()
                timerReminderSection
                lockCardSection

                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(Theme.pink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .scrollIndicators(.hidden)
        .creamPage(title: "載具條碼")
        .onAppear {
            image = SharedStore.loadImage()
        }
        .onChange(of: selectedItem) { _, newItem in
            Task { await loadPickedImage(newItem) }
        }
    }

    private var previewSection: some View {
        // 整個預覽區(含圖片上下左右留白)都可點選圖,
        // 不只有圖片本身那一塊。
        PhotosPicker(selection: $selectedItem, matching: .images) {
            VStack(alignment: .leading, spacing: 12) {
                Label("圖片預覽", systemImage: "photo")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.pink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                if let image {
                    // 原圖呈現:不切角,透明底填 App 底色;
                    // 固定高度讓留白區也算點擊範圍
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, minHeight: 220,
                               maxHeight: 220)
                        .background(Theme.cream)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 44))
                            .foregroundStyle(Theme.pink)
                        Text("尚未選擇圖片，點這裡從照片選擇")
                            .foregroundStyle(Theme.pink)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .background(Theme.cream)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Theme.pink, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("從照片選擇圖片")
    }

    // 上島計時提醒:重新放卡並開始計時,快消失前跳通知提醒。
    private var timerReminderSection: some View {
        Button {
            Task {
                do {
                    try await CarrierNotificationScheduler.refreshCardNow()
                    statusMessage = "已設定,開始計時。"
                } catch {
                    statusMessage = "設定失敗:\(error.localizedDescription)"
                }
            }
        } label: {
            PinkButtonLabel(title: "上島計時提醒", systemImage: "bell.badge")
        }
        .disabled(image == nil)
        .opacity(image == nil ? 0.5 : 1)
    }

    private var lockCardSection: some View {
        Button {
            Task { await startLockScreenOnlyCard() }
        } label: {
            PinkButtonLabel(title: "上島顯示4小時", systemImage: "lock.rectangle.stack")
        }
        .disabled(image == nil)
        .opacity(image == nil ? 0.5 : 1)
    }

    private func loadPickedImage(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            if let data = try await item.loadTransferable(type: Data.self),
               let picked = UIImage(data: data) {
                await MainActor.run {
                    apply(image: picked)
                }
            }
        } catch {
            await MainActor.run {
                statusMessage = "讀取圖片失敗：\(error.localizedDescription)"
            }
        }
    }

    private func apply(image newImage: UIImage) {
        image = newImage
        let shared = SharedStore.save(newImage)
        WidgetCenter.shared.reloadAllTimelines()
        statusMessage = shared
            ? "圖片已儲存，鎖定卡會使用這張圖。"
            : "圖片已儲存在 App 內，但共用空間無法寫入，鎖定卡可能讀不到。請把錯誤訊息截圖給奶茶看。"
    }

    private func startLockScreenOnlyCard() async {
        do {
            try await LockCardService.startLockScreenOnlyCard()
            CarrierNotificationScheduler.recordCardStarted()
            statusMessage = "已設定"
        } catch {
            statusMessage = "設定失敗：\(error.localizedDescription)"
        }
    }
}

// MARK: - 桌面式編輯首頁元件

/// 編輯模式卡片抖動,像 iPhone 編輯桌面
struct JiggleModifier: ViewModifier {
    let active: Bool
    let phase: Double
    @State private var angle: Double = 0

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(angle))
            .onAppear { update() }
            .onChange(of: active) { _, _ in update() }
    }

    private func update() {
        if active {
            angle = -0.9
            withAnimation(.easeInOut(duration: 0.14)
                .repeatForever(autoreverses: true)
                .delay(phase * 0.02)) {
                angle = 0.9
            }
        } else {
            withAnimation(.easeOut(duration: 0.15)) { angle = 0 }
        }
    }
}

/// 拖曳卡片到另一張上即交換順序位置
struct HomeCardDropDelegate: DropDelegate {
    let targetID: UUID
    let store: HomeConfigStore
    @Binding var dragging: UUID?
    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != targetID,
              let from = store.cards.firstIndex(where: { $0.id == dragging }),
              let to = store.cards.firstIndex(where: { $0.id == targetID }) else { return }
        withAnimation { store.moveCard(from: from, to: to) }
    }
    func performDrop(info: DropInfo) -> Bool { dragging = nil; return true }
}

/// + 加入功能卡:任一功能可無限張,選尺寸樣式圖選後加入
struct AddHomeCardView: View {
    let onDone: () -> Void
    @ObservedObject private var store = HomeConfigStore.shared
    @State private var selected: HomeFeature?
    @State private var layout = HomeCardLayout(size: .small, style: .white)
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(HomeFeature.allCases.filter { $0 != .settings }) { feature in
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                selected = selected == feature ? nil : feature
                            } label: {
                                HStack(spacing: 12) {
                                    HomeFeatureLabelView(feature: feature)
                                    Spacer(minLength: 8)
                                    Image(systemName: selected == feature
                                          ? "checkmark.circle.fill" : "plus.circle")
                                        .font(.title3).foregroundStyle(Theme.pink)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if selected == feature {
                                HomeCardLayoutPickerView(feature: feature, layout: $layout)
                                Button {
                                    store.addCard(feature: feature, layout: layout)
                                    onDone()
                                } label: {
                                    PinkButtonLabel(title: "加入首頁", systemImage: "plus")
                                }.buttonStyle(.plain)
                            }
                        }.padding(14).pinkBorderBox()
                    }
                }.padding()
            }
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle("加入功能卡")
            .navigationBarTitleDisplayMode(.inline)
            .topGlassBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onDone() }.foregroundStyle(Theme.pink)
                }
            }
        }.tint(Theme.pink)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
