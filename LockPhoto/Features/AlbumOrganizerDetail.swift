import AVFoundation
import AVKit
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 整理相簿:單張檢視
//
// - 原況照片(Live Photo):PHLivePhotoView 自動重複播放(靜音)。
// - GIF:用 ImageIO 解析每一幀與延遲時間,自動重複播放。
// - 影片:AVPlayer 播放,播完自動重播。
// - 一般照片:載入縮小到螢幕大小的版本,不載入完整原圖進記憶體。
// - 影像只在檢視期間放在記憶體,不寫入檔案、不上傳。
// - 位置只顯示粗略座標(小數點後 2 位),不傳出裝置、不查地名。

struct AlbumAssetDetailView: View {
    let asset: PHAsset
    /// 刪除成功後通知呼叫端把項目從清單移除。
    var onDeleted: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var media: DetailMedia = .loading
    @State private var fileSize: Int64?
    @State private var showAlbumPicker = false
    @State private var isDeleting = false
    @State private var alertMessage: String?
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID

    private enum DetailMedia {
        case loading
        case livePhoto(PHLivePhoto)
        case gif(frames: [UIImage], delays: [TimeInterval])
        case image(UIImage)
        case video(AVPlayer)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    mediaView
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 320)
                        .background(Theme.pink.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                        .clipShape(RoundedRectangle(cornerRadius: 16))

                    infoSection
                }
                .padding(16)
            }
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .tint(Theme.pink)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉") { dismiss() }
                        .foregroundStyle(Theme.pink)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showAlbumPicker = true
                    } label: {
                        Image(systemName: "rectangle.stack.badge.plus")
                            .foregroundStyle(Theme.pink)
                    }
                    .accessibilityLabel("加入相簿")

                    Button(role: .destructive) {
                        deleteAsset()
                    } label: {
                        if isDeleting {
                            ProgressView().tint(Theme.pink)
                        } else {
                            Image(systemName: "trash")
                        }
                    }
                    .disabled(isDeleting)
                    .accessibilityLabel("刪除")
                }
            }
            .sheet(isPresented: $showAlbumPicker) {
                AlbumPickerSheet(assets: [asset]) { message in
                    alertMessage = message
                }
            }
            .alert("整理相簿", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("好", role: .cancel) { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
            .onAppear { load() }
            .onDisappear { cancelRequests() }
        }
    }

    private var title: String {
        if asset.mediaType == .video {
            return asset.mediaSubtypes.contains(.videoScreenRecording) ? "螢幕錄影" : "影片"
        }
        if asset.mediaSubtypes.contains(.photoLive) { return "原況照片" }
        if asset.mediaSubtypes.contains(.photoScreenshot) { return "截圖" }
        return "照片"
    }

    @ViewBuilder
    private var mediaView: some View {
        switch media {
        case .loading:
            VStack(spacing: 12) {
                ProgressView().tint(Theme.pink)
                Text("載入中")
                    .font(.subheadline)
                    .foregroundStyle(Theme.pink)
            }
        case .livePhoto(let livePhoto):
            AlbumLivePhotoPlayerView(livePhoto: livePhoto)
                .aspectRatio(aspectRatio, contentMode: .fit)
        case .gif(let frames, let delays):
            AlbumGIFPlayerView(frames: frames, delays: delays)
        case .image(let image):
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
        case .video(let player):
            VideoPlayer(player: player)
                .aspectRatio(aspectRatio, contentMode: .fit)
                .onAppear { player.play() }
                .onDisappear { player.pause() }
                .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { _ in
                    player.seek(to: .zero)
                    player.play()
                }
        case .failed(let message):
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(Theme.pink)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.pink)
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
    }

    private var aspectRatio: CGFloat {
        guard asset.pixelHeight > 0 else { return 1 }
        return CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)
    }

    private var infoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let date = asset.creationDate {
                infoRow("建立日期", NoahDate.textWithTime(date))
            }
            infoRow("尺寸", "\(asset.pixelWidth) x \(asset.pixelHeight)")
            if asset.mediaType == .video {
                infoRow("長度", AlbumFilterView.durationText(asset.duration))
            }
            if let fileSize {
                infoRow("檔案大小", ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file))
            }
            if asset.isFavorite {
                infoRow("最愛", "是")
            }
            if let location = asset.location {
                // 只顯示粗略座標,不傳出裝置、不查地名。
                let lat = (location.coordinate.latitude * 100).rounded() / 100
                let lon = (location.coordinate.longitude * 100).rounded() / 100
                infoRow("拍攝位置", String(format: "約 %.2f, %.2f(粗略座標,只在本機顯示)", lat, lon))
            }
            Text("這張照片一直留在蘋果「照片」App 裡,本 App 沒有儲存或上傳它的副本。")
                .font(.footnote)
                .foregroundStyle(Theme.pink.opacity(0.8))
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.pink.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.subheadline.bold())
                .foregroundStyle(Theme.pink)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
            Spacer()
        }
    }

    // MARK: 載入

    private func load() {
        loadFileSize()
        if asset.mediaType == .video {
            loadVideo()
        } else if asset.mediaSubtypes.contains(.photoLive) {
            loadLivePhoto()
        } else {
            loadStillOrGIF()
        }
    }

    private func loadFileSize() {
        let asset = self.asset
        Task.detached(priority: .utility) {
            let resources = PHAssetResource.assetResources(for: asset)
            let primary = resources.first {
                $0.type == .photo || $0.type == .video
                    || $0.type == .fullSizePhoto || $0.type == .fullSizeVideo
            } ?? resources.first
            let size = (primary?.value(forKey: "fileSize") as? NSNumber)?.int64Value
            await MainActor.run { fileSize = size }
        }
    }

    private func loadLivePhoto() {
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        requestID = PHImageManager.default().requestLivePhoto(
            for: asset,
            targetSize: CGSize(width: 1600, height: 1600),
            contentMode: .aspectFit,
            options: options
        ) { livePhoto, info in
            DispatchQueue.main.async {
                if let livePhoto {
                    media = .livePhoto(livePhoto)
                } else if !Self.isCancelled(info) {
                    // 原況照片載入失敗時退回一般照片顯示,不讓畫面空白。
                    loadStillImage()
                }
            }
        }
    }

    private func loadVideo() {
        let options = PHVideoRequestOptions()
        options.deliveryMode = .automatic
        options.isNetworkAccessAllowed = true
        requestID = PHImageManager.default().requestAVAsset(
            forVideo: asset, options: options
        ) { avAsset, _, info in
            DispatchQueue.main.async {
                if let avAsset {
                    media = .video(AVPlayer(playerItem: AVPlayerItem(asset: avAsset)))
                } else if !Self.isCancelled(info) {
                    media = .failed("影片載入失敗。可能是 iCloud 影片還沒下載完成,請確認網路後再試一次。")
                }
            }
        }
    }

    /// 一般照片與 GIF 共用:先看資源型別是不是 GIF,是就解析幀動畫,不是就顯示靜態圖。
    private func loadStillOrGIF() {
        let asset = self.asset
        Task.detached(priority: .userInitiated) {
            let resources = PHAssetResource.assetResources(for: asset)
            let isGIF = resources.contains {
                $0.uniformTypeIdentifier == UTType.gif.identifier
            }
            await MainActor.run {
                if isGIF {
                    loadGIFData()
                } else {
                    loadStillImage()
                }
            }
        }
    }

    private func loadStillImage() {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        requestID = PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 2048, height: 2048),
            contentMode: .aspectFit,
            options: options
        ) { image, info in
            DispatchQueue.main.async {
                if let image {
                    media = .image(image)
                } else if !Self.isCancelled(info) {
                    media = .failed("照片載入失敗。可能是 iCloud 照片還沒下載完成,請確認網路後再試一次。")
                }
            }
        }
    }

    private func loadGIFData() {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        requestID = PHImageManager.default().requestImageDataAndOrientation(
            for: asset, options: options
        ) { data, _, _, info in
            guard let data else {
                DispatchQueue.main.async {
                    if !Self.isCancelled(info) {
                        media = .failed("GIF 載入失敗。可能是 iCloud 照片還沒下載完成,請確認網路後再試一次。")
                    }
                }
                return
            }
            // 解析幀是 CPU 工作,放背景執行緒;只保留在記憶體播放,不寫檔。
            Task.detached(priority: .userInitiated) {
                let parsed = AlbumGIFParser.parse(data: data)
                await MainActor.run {
                    if let parsed, parsed.frames.count > 1 {
                        media = .gif(frames: parsed.frames, delays: parsed.delays)
                    } else if let image = UIImage(data: data) {
                        media = .image(image)
                    } else {
                        media = .failed("GIF 解析失敗,無法播放。")
                    }
                }
            }
        }
    }

    private func cancelRequests() {
        if requestID != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(requestID)
            requestID = PHInvalidImageRequestID
        }
        if case .video(let player) = media {
            player.pause()
        }
    }

    private static func isCancelled(_ info: [AnyHashable: Any]?) -> Bool {
        (info?[PHImageCancelledKey] as? NSNumber)?.boolValue ?? false
    }

    // MARK: 刪除(系統確認)

    private func deleteAsset() {
        isDeleting = true
        AlbumPhotoActions.delete(assets: [asset]) { outcome in
            isDeleting = false
            switch outcome {
            case .success:
                onDeleted()
                dismiss()
            case .failure(let error):
                if AlbumPhotoActions.isUserCancelled(error) {
                    alertMessage = "已取消刪除,照片沒有被刪除。"
                } else {
                    alertMessage = "刪除沒有完成:\(error.localizedDescription)"
                }
            }
        }
    }
}

// MARK: - 原況照片自動重複播放

struct AlbumLivePhotoPlayerView: UIViewRepresentable {
    let livePhoto: PHLivePhoto

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.isMuted = true // 自動重複播放時靜音,避免一直出聲
        view.delegate = context.coordinator
        context.coordinator.livePhotoView = view
        return view
    }

    func updateUIView(_ view: PHLivePhotoView, context: Context) {
        if view.livePhoto !== livePhoto {
            view.livePhoto = livePhoto
            context.coordinator.shouldLoop = true
            // 等 view 進到畫面階層後再播放,太早呼叫 startPlayback 會沒反應。
            DispatchQueue.main.async {
                view.startPlayback(with: .full)
            }
        }
    }

    static func dismantleUIView(_ view: PHLivePhotoView, coordinator: Coordinator) {
        coordinator.shouldLoop = false
        view.stopPlayback()
    }

    final class Coordinator: NSObject, PHLivePhotoViewDelegate {
        weak var livePhotoView: PHLivePhotoView?
        var shouldLoop = true

        func livePhotoView(_ livePhotoView: PHLivePhotoView,
                           didEndPlaybackWith playbackStyle: PHLivePhotoViewPlaybackStyle) {
            guard shouldLoop else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.shouldLoop else { return }
                self.livePhotoView?.startPlayback(with: .full)
            }
        }
    }
}

// MARK: - GIF 解析與播放(ImageIO)

enum AlbumGIFParser {
    /// 最多保留的幀數,避免超長 GIF 吃光記憶體;超過就等距抽幀。
    static let maxFrames = 240
    /// 每一幀的最長邊像素,避免用原尺寸解碼。
    static let maxPixelSize = 1600

    static func parse(data: Data) -> (frames: [UIImage], delays: [TimeInterval])? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }

        let stride = max(1, Int(ceil(Double(count) / Double(maxFrames))))
        var frames: [UIImage] = []
        var delays: [TimeInterval] = []

        var index = 0
        while index < count {
            if let frame = makeFrame(source: source, index: index) {
                frames.append(frame)
                // 抽幀時把被跳過幀的延遲加回來,播放速度才不會變快。
                var delay: TimeInterval = 0
                for skipped in index..<min(index + stride, count) {
                    delay += frameDelay(source: source, index: skipped)
                }
                delays.append(max(delay, 0.02))
            }
            index += stride
        }
        guard !frames.isEmpty else { return nil }
        return (frames, delays)
    }

    private static func makeFrame(source: CGImageSource, index: Int) -> UIImage? {
        let options: [String: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    private static func frameDelay(source: CGImageSource, index: Int) -> TimeInterval {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any],
              let gifProperties = properties[kCGImagePropertyGIFDictionary as String] as? [String: Any] else {
            return 0.1
        }
        // UnclampedDelayTime 是原始延遲,DelayTime 是被系統修正過的;優先用原始值。
        let unclamped = (gifProperties[kCGImagePropertyGIFUnclampedDelayTime as String] as? NSNumber)?.doubleValue
        let clamped = (gifProperties[kCGImagePropertyGIFDelayTime as String] as? NSNumber)?.doubleValue
        let delay = unclamped ?? clamped ?? 0.1
        // 延遲寫 0 的 GIF 依慣例用 0.1 秒,避免閃到看不見。
        return delay > 0 ? delay : 0.1
    }
}

struct AlbumGIFPlayerView: View {
    let frames: [UIImage]
    let delays: [TimeInterval]
    @State private var frameIndex = 0

    var body: some View {
        Image(uiImage: frames[min(frameIndex, frames.count - 1)])
            .resizable()
            .scaledToFit()
            .task(id: frames.count) {
                // 自動重複播放;畫面離開時 task 會被取消,迴圈跟著停。
                guard frames.count > 1 else { return }
                while !Task.isCancelled {
                    let delay = delays[min(frameIndex, delays.count - 1)]
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    if Task.isCancelled { break }
                    frameIndex = (frameIndex + 1) % frames.count
                }
            }
    }
}
