import ActivityKit
import CoreImage
import Photos
import PhotosUI
import SwiftUI
import WidgetKit

struct ContentView: View {
    @State private var selectedItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var barcodeText = ""
    @State private var statusMessage = ""
    @State private var isActivityRunning = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    previewSection
                    chooseSection
                    wallpaperSection
                    widgetSection
                    liveActivitySection

                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .navigationTitle("鎖屏圖片")
            .onAppear {
                image = SharedStore.loadImage()
                isActivityRunning = !Activity<LockImageAttributes>.activities.isEmpty
            }
            .onChange(of: selectedItem) { _, newItem in
                Task { await loadPickedImage(newItem) }
            }
        }
    }

    // MARK: - Sections

    private var previewSection: some View {
        GroupBox {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("尚未選擇圖片")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            }
        } label: {
            Label("要顯示的圖片", systemImage: "photo")
        }
    }

    private var chooseSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            PhotosPicker(selection: $selectedItem, matching: .images) {
                Label("從照片選擇圖片", systemImage: "photo.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Divider()

            Text("或輸入文字產生條碼")
                .font(.headline)
            HStack(spacing: 12) {
                TextField("例如載具號碼", text: $barcodeText)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)

                Button("產生") {
                    generateBarcode()
                }
                .buttonStyle(.bordered)
                .disabled(barcodeText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("條碼只在你的手機上產生，不會傳送到任何地方。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var wallpaperSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("把圖片合成到桌布的第五列位置，存到照片後手動設為鎖定畫面桌布。完全不會出現在動態島，也不會被誤觸開啟 App。缺點是換圖片時要重新產生、重新設定桌布。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button {
                    Task { await saveWallpaper() }
                } label: {
                    Label("產生桌布並存到照片", systemImage: "rectangle.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(image == nil)
            }
        } label: {
            Label("模式 A：桌布（真分開，推薦）", systemImage: "lock.rectangle")
        }
    }

    private var widgetSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("選好圖片後，長按鎖定畫面 → 自訂 → 點時間下方的小工具區，加入「鎖屏圖片」。它只出現在第四列小工具區，完全不會出現在動態島；缺點是尺寸比較小。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button {
                    WidgetCenter.shared.reloadAllTimelines()
                    statusMessage = "已要求小工具重新整理。如果鎖定畫面還沒變，等幾秒或重新加入小工具。"
                } label: {
                    Label("重新整理鎖定畫面小工具", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(image == nil)
            }
        } label: {
            Label("模式 B：鎖定畫面小工具（真分開）", systemImage: "square.grid.2x2")
        }
    }

    private var liveActivitySection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("圖片會以大卡出現在鎖定畫面第五列，接近你第二張截圖的樣子。Apple 規定即時動態必須同時支援動態島，所以我把動態島做成空白、盡量不顯眼；開始後你還可以在動態島上向內滑，把它收起來，鎖定畫面大卡會留著。但只要動態島還在，點到它仍可能開啟 App，這是系統行為，App 無法完全關閉。另外即時動態最長約 8 小時，過期要回 App 重新開始。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button {
                    Task { await startLockScreenOnlyCard() }
                } label: {
                    Label("只留鎖定卡 4 小時（動態島立即消失）", systemImage: "lock.rectangle.stack")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(image == nil)

                Text("這個按鈕會先開始即時動態、再立刻結束它：系統會馬上把動態島移除，但鎖定畫面大卡最多保留 4 小時。這是最接近「只顯示鎖定畫面」的做法，代價是每 4 小時要回 App 按一次。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if isActivityRunning {
                    Button(role: .destructive) {
                        Task { await endLiveActivity() }
                    } label: {
                        Label("結束鎖定畫面大卡", systemImage: "stop.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        startLiveActivity()
                    } label: {
                        Label("開始鎖定畫面大卡", systemImage: "play.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(image == nil)
                }
            }
        } label: {
            Label("模式 C：即時動態大卡（最大張）", systemImage: "rectangle.stack")
        }
    }

    // MARK: - Image handling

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

    private func generateBarcode() {
        let text = barcodeText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty,
              let filter = CIFilter(name: "CICode128BarcodeGenerator") else { return }

        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue(7.0, forKey: "inputQuietSpace")

        guard let output = filter.outputImage else { return }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return }

        // Put the barcode on a white card with the text underneath.
        let barcode = UIImage(cgImage: cgImage)
        let cardSize = CGSize(width: 1200, height: 560)
        let renderer = UIGraphicsImageRenderer(size: cardSize)
        let card = renderer.image { rendererContext in
            UIColor.white.setFill()
            rendererContext.fill(CGRect(origin: .zero, size: cardSize))
            barcode.draw(in: CGRect(x: 60, y: 50, width: cardSize.width - 120, height: 360))

            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 64, weight: .semibold),
                .foregroundColor: UIColor.black
            ]
            let textSize = (text as NSString).size(withAttributes: attributes)
            (text as NSString).draw(
                at: CGPoint(x: (cardSize.width - textSize.width) / 2, y: 450),
                withAttributes: attributes
            )
        }
        apply(image: card)
    }

    private func apply(image newImage: UIImage) {
        image = newImage
        let shared = SharedStore.save(newImage)
        WidgetCenter.shared.reloadAllTimelines()
        statusMessage = shared
            ? "圖片已儲存，小工具與大卡會使用這張圖。"
            : "圖片已儲存在 App 內，但共用空間無法寫入，小工具可能讀不到。請把安裝時的錯誤訊息截圖給奶茶看。"

        if isActivityRunning {
            Task { await updateLiveActivity() }
        }
    }

    // MARK: - Wallpaper

    private func saveWallpaper() async {
        guard let image else { return }
        let wallpaper = WallpaperComposer.compose(with: image)

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            statusMessage = "沒有取得儲存照片的權限，請到「設定 → 鎖屏圖片 → 照片」允許加入照片。"
            return
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: wallpaper)
            }
            statusMessage = "桌布已存到照片。接著長按鎖定畫面 → 自訂 → 切換桌布，選剛存的圖；設定時把圖片縮到剛好滿版，並關閉景深效果，卡片位置才會準。"
        } catch {
            statusMessage = "儲存桌布失敗：\(error.localizedDescription)"
        }
    }

    // MARK: - Live Activity

    private func startLiveActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            statusMessage = "即時動態被關閉了。請到「設定 → App → 鎖屏圖片 → 即時動態」開啟後再試。"
            return
        }

        let attributes = LockImageAttributes(title: "鎖屏圖片")
        let state = LockImageAttributes.ContentState(updatedAt: Date().timeIntervalSince1970)
        let content = ActivityContent(
            state: state,
            staleDate: Date().addingTimeInterval(8 * 60 * 60)
        )

        do {
            _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
            isActivityRunning = true
            statusMessage = "大卡已開始。回到主畫面後，在動態島上向內滑可以把動態島收起來，鎖定畫面大卡會留著。"
        } catch {
            statusMessage = "開始大卡失敗：\(error.localizedDescription)"
        }
    }

    private func startLockScreenOnlyCard() async {
        do {
            try await LockCardService.startLockScreenOnlyCard()
            isActivityRunning = false
            statusMessage = "已設定：動態島不會留著，鎖定畫面大卡最多保留 4 小時。鎖定手機看一下第五列有沒有出現；也可以用捷徑自動化每 4 小時自動執行「只留鎖定卡 4 小時」。"
        } catch {
            statusMessage = "設定失敗：\(error.localizedDescription)"
        }
    }

    private func updateLiveActivity() async {
        let state = LockImageAttributes.ContentState(updatedAt: Date().timeIntervalSince1970)
        let content = ActivityContent(
            state: state,
            staleDate: Date().addingTimeInterval(8 * 60 * 60)
        )
        for activity in Activity<LockImageAttributes>.activities {
            await activity.update(content)
        }
    }

    private func endLiveActivity() async {
        for activity in Activity<LockImageAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        isActivityRunning = false
        statusMessage = "大卡已結束。"
    }
}

// MARK: - Wallpaper composition

enum WallpaperComposer {
    /// iPhone 14 Pro native resolution. The card sits in the lower-middle
    /// area (the fifth row in the user's layout), above the two Lock Screen
    /// controls and below the clock widgets.
    static func compose(with image: UIImage) -> UIImage {
        let size = CGSize(width: 1179, height: 2556)
        let renderer = UIGraphicsImageRenderer(size: size)

        return renderer.image { context in
            let cgContext = context.cgContext

            // Background gradient similar to the reference screenshots.
            let colors = [
                UIColor(red: 0.16, green: 0.20, blue: 0.38, alpha: 1).cgColor,
                UIColor(red: 0.42, green: 0.44, blue: 0.62, alpha: 1).cgColor,
                UIColor(red: 0.78, green: 0.62, blue: 0.62, alpha: 1).cgColor
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 0.55, 1]
            ) {
                cgContext.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: 0, y: size.height),
                    options: []
                )
            }

            // White rounded card.
            let cardRect = CGRect(x: 48, y: 1540, width: size.width - 96, height: 600)
            let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 72)
            UIColor.white.setFill()
            cardPath.fill()

            // Image fitted inside the card, preserving aspect ratio.
            let insetRect = cardRect.insetBy(dx: 42, dy: 42)
            let imageAspect = image.size.width / max(image.size.height, 1)
            let rectAspect = insetRect.width / insetRect.height
            var drawRect = insetRect
            if imageAspect > rectAspect {
                let height = insetRect.width / imageAspect
                drawRect = CGRect(
                    x: insetRect.minX,
                    y: insetRect.midY - height / 2,
                    width: insetRect.width,
                    height: height
                )
            } else {
                let width = insetRect.height * imageAspect
                drawRect = CGRect(
                    x: insetRect.midX - width / 2,
                    y: insetRect.minY,
                    width: width,
                    height: insetRect.height
                )
            }

            cgContext.saveGState()
            UIBezierPath(roundedRect: insetRect, cornerRadius: 40).addClip()
            image.draw(in: drawRect)
            cgContext.restoreGState()
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
