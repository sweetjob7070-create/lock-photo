import SwiftUI
import PhotosUI
import UserNotifications

// 美化小工具 (2026-12-31 使用者定案):鎖定畫面小工具、動態島小工具、
// 桌布製作、圖示捷徑、自定義提醒,能加都加。系統主題與全局字體
// 蘋果不開放,不做,也不走漏洞路線。
struct BeautifyToolsView: View {
    @State private var wallpaperItem: PhotosPickerItem?
    @State private var wallpaperImage: UIImage?
    @State private var status = ""
    @State private var reminderTitle = ""
    @State private var reminderDate = Date().addingTimeInterval(3600)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                section("鎖定畫面小工具", "lock.rectangle") {
                    Text("長按鎖定畫面 → 自訂 → 鎖定畫面 → 點小工具區,加入諾雅方舟的小工具。載具條碼大卡在「載具條碼」功能裡放。")
                    NavigationLink { CarrierView() } label: {
                        PinkButtonLabel(title: "去載具條碼放鎖屏卡",
                                        systemImage: "barcode")
                    }.buttonStyle(.plain)
                }
                section("動態島小工具", "capsule") {
                    Text("載具卡放上鎖定畫面時,動態島會短暫展開顯示;伺服器推送放卡時也會。蘋果不開放常駐自訂動態島內容,只能用即時動態顯示。")
                    NavigationLink { CarrierRefreshSettingsView() } label: {
                        PinkButtonLabel(title: "載具卡刷新設定",
                                        systemImage: "arrow.clockwise")
                    }.buttonStyle(.plain)
                }
                section("桌布製作", "photo.on.rectangle") {
                    Text("選一張照片,存成桌布尺寸到相簿,再到「設定 → 背景圖片」套用。蘋果不開放 App 直接換桌布。")
                    if let wallpaperImage {
                        Image(uiImage: wallpaperImage).resizable()
                            .scaledToFit().frame(maxHeight: 320)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    PhotosPicker(selection: $wallpaperItem,
                                 matching: .images) {
                        PinkButtonLabel(title: "選照片做桌布",
                                        systemImage: "photo")
                    }
                    if wallpaperImage != nil {
                        Button {
                            saveWallpaper()
                        } label: {
                            PinkButtonLabel(title: "存到相簿",
                                            systemImage: "square.and.arrow.down")
                        }.buttonStyle(.plain)
                    }
                }
                section("圖示捷徑", "app.badge") {
                    Text("用「捷徑」App 做桌面圖示:捷徑 → + → 加入動作選諾雅方舟的功能 → 分享 → 加入主畫面,圖示和名稱自己選。")
                    Button {
                        if let url = URL(string: "shortcuts://") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        PinkButtonLabel(title: "打開捷徑 App",
                                        systemImage: "bolt.fill")
                    }.buttonStyle(.plain)
                }
                section("自定義提醒", "bell.badge") {
                    TextField("提醒內容", text: $reminderTitle)
                        .padding(12).pinkBorderBox()
                    DatePicker("提醒時間", selection: $reminderDate)
                        .foregroundStyle(Theme.pink)
                    Button { scheduleReminder() } label: {
                        PinkButtonLabel(title: "設定提醒",
                                        systemImage: "bell.fill")
                    }.buttonStyle(.plain)
                }
                if !status.isEmpty {
                    Text(status).font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                }
                Text("系統主題和全局字體蘋果不開放給 App 修改,這裡不做。")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            .padding(20)
        }
        .creamPage(title: "美化小工具")
        .onChange(of: wallpaperItem) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(
                    type: Data.self) {
                    wallpaperImage = UIImage(data: data)
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ icon: String,
                         @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.headline).foregroundStyle(Theme.pink)
            content()
                .font(.subheadline).foregroundStyle(Theme.text)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func saveWallpaper() {
        guard let wallpaperImage else { return }
        let size = UIScreen.main.bounds.size
        let scale = UIScreen.main.scale
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: size.width * scale,
                         height: size.height * scale))
        let image = renderer.image { _ in
            let target = CGRect(origin: .zero, size: renderer.format.bounds.size)
            let imageSize = wallpaperImage.size
            let ratio = max(target.width / imageSize.width,
                            target.height / imageSize.height)
            let drawSize = CGSize(width: imageSize.width * ratio,
                                  height: imageSize.height * ratio)
            wallpaperImage.draw(in: CGRect(
                x: (target.width - drawSize.width) / 2,
                y: (target.height - drawSize.height) / 2,
                width: drawSize.width, height: drawSize.height))
        }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        status = "桌布已存到相簿,到設定 → 背景圖片套用。"
    }

    private func scheduleReminder() {
        let title = reminderTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { status = "先打提醒內容。"; return }
        guard reminderDate > Date() else {
            status = "提醒時間要選之後的時間。"; return
        }
        Task {
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(
                options: [.alert, .sound])) ?? false
            guard granted else {
                status = "通知權限沒開,到設定 → 通知打開諾雅方舟。"
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "諾雅方舟提醒"
            content.body = title
            content.sound = .default
            let comps = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: reminderDate)
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(
                identifier: "noah.beautify.reminder.\(UUID().uuidString)",
                content: content, trigger: trigger))
            status = "提醒設好了:\(NoahDate.textWithTime(reminderDate))"
        }
    }
}
