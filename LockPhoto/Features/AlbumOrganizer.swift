import Photos
import SwiftUI
import UIKit

// MARK: - 整理相簿
//
// 核心原則:本 App 只當媒介。
// - 照片與影片一直留在蘋果「照片」App 裡,本 App 不儲存、不複製、不上傳。
// - 只用 PhotoKit(PHAsset / PHPhotoLibrary / PHImageManager),無第三方 SDK。
// - 位置 metadata 只在本機用來分組顯示,絕不傳出裝置,也不做反向地理編碼
//   (反向地理編碼會把座標送到蘋果伺服器,所以刻意不做)。
// - 刪除走 PHPhotoLibrary.performChanges,會跳出蘋果系統確認視窗,由使用者決定。
// - 掃描結果只放在記憶體,關閉畫面後不保留,不寫入任何檔案或資料庫。
// - 支援 limited access(使用者只授權部分照片):只整理被授權的那部分,
//   並提供 presentLimitedLibraryPicker 讓使用者管理選取範圍。
//
// 整合方式:把 AlbumOrganizerView 放進既有 NavigationStack 裡推入即可,
// 例如 NavigationLink { AlbumOrganizerView() } label: { Text("整理相簿") }。
// 本檔不自帶 NavigationStack,避免和外層導覽列重疊。

/// 整理相簿的 10 種篩選。
enum AlbumFilter: String, CaseIterable, Identifiable {
    case duplicates
    case similar
    case screenshots
    case screenRecordings
    case largeVideos
    case blurry
    case unorganized
    case byDate
    case byLocation
    case downloads

    var id: String { rawValue }

    var title: String {
        switch self {
        case .duplicates: return "重複照片"
        case .similar: return "相似照片"
        case .screenshots: return "截圖"
        case .screenRecordings: return "螢幕錄影"
        case .largeVideos: return "大影片"
        case .blurry: return "模糊照片"
        case .unorganized: return "未整理"
        case .byDate: return "依日期"
        case .byLocation: return "依地點"
        case .downloads: return "下載圖片"
        }
    }

    var systemImage: String {
        switch self {
        case .duplicates: return "doc.on.doc"
        case .similar: return "square.stack.3d.up"
        case .screenshots: return "camera.viewfinder"
        case .screenRecordings: return "record.circle"
        case .largeVideos: return "film"
        case .blurry: return "aqi.low"
        case .unorganized: return "tray"
        case .byDate: return "calendar"
        case .byLocation: return "mappin.and.ellipse"
        case .downloads: return "arrow.down.circle"
        }
    }

    /// 這個篩選是不是近似判斷(不是精確判定)。UI 會據此顯示說明,不假裝精確。
    var isApproximate: Bool {
        switch self {
        case .duplicates, .similar, .blurry, .downloads:
            return true
        case .screenshots, .screenRecordings, .largeVideos, .unorganized, .byDate, .byLocation:
            return false
        }
    }

    /// 列表頁的一行說明。
    var subtitle: String {
        switch self {
        case .duplicates: return "疑似重複(近似判斷,請逐張確認)"
        case .similar: return "連拍與短時間連續拍攝(近似分組)"
        case .screenshots: return "系統標記為截圖的照片"
        case .screenRecordings: return "系統標記為螢幕錄影的影片"
        case .largeVideos: return "檔案較大或很長的影片,依大小排序"
        case .blurry: return "低解析度照片(近似,不保證模糊)"
        case .unorganized: return "不在任何使用者相簿裡的照片與影片"
        case .byDate: return "依建立年月分組"
        case .byLocation: return "依拍攝位置粗略分組(座標只在本機顯示)"
        case .downloads: return "疑似下載或儲存的圖片(近似判斷)"
        }
    }

    /// 篩選頁頂部的詳細說明,講清楚判斷方式與限制。
    var detailNote: String {
        switch self {
        case .duplicates:
            return "疑似重複:把尺寸、建立時間(同一秒)與檔案大小都相同的照片分在一組。這是近似判斷,不是逐像素比對;連拍或同秒拍的照片也可能被分進來,刪除前請逐張確認。"
        case .similar:
            return "相似照片:以連拍(burst)分組為主,另外把 3 秒內連續拍攝、尺寸相同的照片分在一組。這是近似分組,內容是否真的相似請自行確認。"
        case .screenshots:
            return "依系統的截圖標記(mediaSubtypes)列出,這是蘋果相簿本身的分類。"
        case .screenRecordings:
            return "依系統的螢幕錄影標記(mediaSubtypes)列出,這是蘋果相簿本身的分類。"
        case .largeVideos:
            return "列出檔案大小 50 MB 以上,或長度 5 分鐘以上的影片,依檔案大小由大到小排序。檔案大小讀不到時改用長度判斷。"
        case .blurry:
            return "近似判斷:這裡列的是低解析度照片(長邊 1280 像素以下,或總像素約 100 萬以下)。低解析度不代表一定模糊,高解析度的模糊照片也不會出現在這裡;本 App 不逐張分析影像內容,所以不假裝能精確偵測模糊。"
        case .unorganized:
            return "不在任何使用者相簿(你自己建立或同步的相簿)裡的照片與影片。系統智慧相簿(例如「最近項目」「自拍」)不算整理過。"
        case .byDate:
            return "依建立日期的年月分組,由新到舊。"
        case .byLocation:
            return "依拍攝位置分組,座標只取到小數點後 1 位(大約 11 公里範圍)並只在本機顯示。本 App 不會把位置傳出裝置,也不做地名查詢,所以只顯示粗略座標,不顯示地名。沒有位置資訊的照片不會出現在這裡。"
        case .downloads:
            return "疑似下載圖片:蘋果相簿沒有「下載」這個標記,所以用近似方式判斷——來自 iCloud 共享或 iTunes 同步的圖片,或沒有拍攝位置且檔名不像相機檔名(例如不是 IMG_ 開頭)的圖片。相機拍但關閉定位的照片、修圖後存回的照片也可能被誤判,請逐張確認。"
        }
    }

    /// 是否需要顯示分組標題(依日期、依地點、重複、相似是多組;其餘是單一列表)。
    var showsGroupHeaders: Bool {
        switch self {
        case .duplicates, .similar, .byDate, .byLocation:
            return true
        case .screenshots, .screenRecordings, .largeVideos, .blurry, .unorganized, .downloads:
            return false
        }
    }
}

/// 一組照片(例如同一個月、同一組疑似重複)。只持有 PHAsset 參照,不持有影像資料。
struct AlbumAssetGroup: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    var assets: [PHAsset]
}

/// 單一篩選的掃描結果。
struct AlbumScanResult {
    let filter: AlbumFilter
    var groups: [AlbumAssetGroup]
    /// 這次實際掃描的項目總數。
    let scannedCount: Int
    /// 是否因為達到掃描上限而可能有更多項目沒被掃到。
    let isTruncated: Bool
    /// 額外限制說明(例如下載圖片只檢查了前 N 張),沒有則為 nil。
    let note: String?

    var totalCount: Int {
        Set(groups.flatMap { $0.assets.map { $0.localIdentifier } }).count
    }

    var allAssets: [PHAsset] {
        var seen = Set<String>()
        var result: [PHAsset] = []
        for group in groups {
            for asset in group.assets where seen.insert(asset.localIdentifier).inserted {
                result.append(asset)
            }
        }
        return result
    }
}

/// 讓 PHAsset 能用在 sheet(item:) 等需要 Identifiable 的地方。
struct AlbumAssetRef: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

// MARK: - 掃描(背景佇列執行,只讀 metadata,不載入原圖)

enum AlbumLibraryScanner {
    /// 一次最多掃描的項目數。超過的部分不掃,並在 UI 說明。
    static let maxScanCount = 20_000
    /// 下載圖片近似判斷最多檢查檔名的張數(讀檔名要存取 PHAssetResource,比較慢)。
    static let maxFilenameChecks = 8_000
    /// 相簿成員清單最多列舉的筆數(判斷未整理用)。
    static let maxMembershipEntries = 200_000

    private static let largeVideoByteThreshold: Int64 = 50 * 1024 * 1024
    private static let largeVideoDurationThreshold: TimeInterval = 300

    /// 在背景執行緒掃描整個相簿,回傳 10 種篩選的結果;被取消時回傳 nil。
    /// progress 的兩個參數是完成比例(0...1)與目前階段文字,會在背景執行緒呼叫,
    /// 呼叫端要自己切回主執行緒更新 UI。
    static func scan(progress: @escaping (Double, String) -> Void) -> [AlbumFilter: AlbumScanResult]? {
        let context = ScanContext()

        // 1. 抓取資產:只抓照片與影片,依建立日期由新到舊,設 fetchLimit。
        //    includeAllBurstAssets 讓連拍的每一張都出現,相似照片才分得出來。
        progress(0.02, "正在讀取相簿清單")
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = maxScanCount + 1 // 多抓 1 筆用來判斷是否超過上限
        options.includeAllBurstAssets = true
        options.predicate = NSPredicate(
            format: "mediaType == %d OR mediaType == %d",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaType.video.rawValue
        )
        let fetchResult = PHAsset.fetchAssets(with: options)
        let isTruncated = fetchResult.count > maxScanCount

        var assets: [PHAsset] = []
        assets.reserveCapacity(min(fetchResult.count, maxScanCount))
        // 用索引逐筆取、單執行緒 append:不用 enumerateObjects 的
        // 回呼收集,避免回呼併發/順序不確定時 append 競態或順序亂掉。
        let assetCount = min(fetchResult.count, maxScanCount)
        for index in 0..<assetCount {
            if index % 1000 == 0 {
                if Task.isCancelled { break }
                progress(0.02 + 0.28 * Double(index) / Double(max(1, assetCount)),
                         "正在讀取相簿清單")
            }
            assets.append(fetchResult.object(at: index))
        }
        if Task.isCancelled { return nil }

        let images = assets.filter { $0.mediaType == .image }
        let videos = assets.filter { $0.mediaType == .video }

        // 2. 使用者相簿成員(判斷未整理)。只收集 localIdentifier,不讀內容。
        progress(0.35, "正在檢查相簿歸屬")
        var organizedIDs = Set<String>()
        var membershipCapped = false
        let albumCollections = PHAssetCollection.fetchAssetCollections(
            with: .album, subtype: .any, options: nil
        )
        var membershipEntries = 0
        // 同上:索引逐筆取、單執行緒收集,不用回呼 append/insert。
        for collectionIndex in 0..<albumCollections.count {
            if Task.isCancelled || membershipCapped { break }
            let collection = albumCollections.object(at: collectionIndex)
            let members = PHAsset.fetchAssets(in: collection, options: nil)
            for memberIndex in 0..<members.count {
                organizedIDs.insert(members.object(at: memberIndex).localIdentifier)
                membershipEntries += 1
                if membershipEntries >= maxMembershipEntries {
                    membershipCapped = true
                    break
                }
            }
        }
        if Task.isCancelled { return nil }

        // 3. 系統標記類篩選(精確)。
        progress(0.45, "正在分類")
        let screenshots = images.filter { $0.mediaSubtypes.contains(.photoScreenshot) }
        let screenRecordings = videos.filter { $0.mediaSubtypes.contains(.videoScreenRecording) }
        let unorganized = assets.filter { !organizedIDs.contains($0.localIdentifier) }

        // 4. 疑似重複:先用尺寸 + 建立時間(同一秒)分組,候選組再比檔案大小。
        //    檔案大小只讀候選組,不讀全部照片,避免掃描太慢。
        progress(0.55, "正在比對疑似重複")
        let duplicateGroups = makeDuplicateGroups(images: images, context: context)
        if Task.isCancelled { return nil }
        let duplicateIDs = Set(duplicateGroups.flatMap { $0.assets.map { $0.localIdentifier } })

        // 5. 相似:連拍分組 + 短時間連續拍攝分組(排除已列入疑似重複的)。
        progress(0.65, "正在分組相似照片")
        let similarGroups = makeSimilarGroups(images: images, excluding: duplicateIDs)

        // 6. 大影片:影片數量通常比照片少,可以逐支讀檔案大小。
        progress(0.72, "正在計算影片大小")
        let largeVideos = makeLargeVideos(videos: videos, context: context)
        if Task.isCancelled { return nil }

        // 7. 低解析度(近似模糊)。
        let blurry = images
            .filter { asset in
                !asset.mediaSubtypes.contains(.photoScreenshot)
                    && (max(asset.pixelWidth, asset.pixelHeight) <= 1280
                        || asset.pixelWidth * asset.pixelHeight <= 1_000_000)
            }
            .sorted { ($0.pixelWidth * $0.pixelHeight) < ($1.pixelWidth * $1.pixelHeight) }

        // 8. 疑似下載圖片(近似)。
        progress(0.82, "正在判斷疑似下載圖片")
        let downloads = makeDownloads(images: images, context: context)
        if Task.isCancelled { return nil }

        // 9. 依日期、依地點分組。
        progress(0.92, "正在依日期與地點分組")
        let dateGroups = makeDateGroups(assets: assets)
        let locationGroups = makeLocationGroups(assets: assets)

        progress(1.0, "掃描完成")

        func result(_ filter: AlbumFilter, _ groups: [AlbumAssetGroup], note: String? = nil) -> AlbumScanResult {
            AlbumScanResult(filter: filter, groups: groups, scannedCount: assets.count,
                            isTruncated: isTruncated, note: note)
        }
        func single(_ filter: AlbumFilter, _ list: [PHAsset], note: String? = nil) -> AlbumScanResult {
            result(filter, list.isEmpty ? [] : [AlbumAssetGroup(id: filter.rawValue, title: filter.title,
                                                                subtitle: nil, assets: list)], note: note)
        }

        return [
            .duplicates: result(.duplicates, duplicateGroups),
            .similar: result(.similar, similarGroups),
            .screenshots: single(.screenshots, screenshots),
            .screenRecordings: single(.screenRecordings, screenRecordings),
            .largeVideos: single(.largeVideos, largeVideos),
            .blurry: single(.blurry, blurry),
            .unorganized: single(.unorganized, unorganized,
                                  note: membershipCapped
                                    ? "相簿成員清單太長,只檢查了前 \(maxMembershipEntries) 筆歸屬,未整理清單可能不完整。"
                                    : nil),
            .byDate: result(.byDate, dateGroups),
            .byLocation: result(.byLocation, locationGroups),
            .downloads: single(.downloads, downloads.assets, note: downloads.note),
        ]
    }

    // MARK: 分組實作

    private static func makeDuplicateGroups(images: [PHAsset], context: ScanContext) -> [AlbumAssetGroup] {
        var byKey: [String: [PHAsset]] = [:]
        for asset in images where !asset.mediaSubtypes.contains(.photoScreenshot) {
            guard let date = asset.creationDate else { continue }
            let key = "\(asset.pixelWidth)x\(asset.pixelHeight)@\(Int(date.timeIntervalSince1970))"
            byKey[key, default: []].append(asset)
        }

        var groups: [AlbumAssetGroup] = []
        for (_, candidates) in byKey where candidates.count >= 2 {
            if Task.isCancelled { return groups }
            // 再用檔案大小細分;大小讀不到的自成一組(key 用 -1),不和別組混。
            var bySize: [Int64: [PHAsset]] = [:]
            for asset in candidates {
                bySize[context.fileSize(of: asset) ?? -1, default: []].append(asset)
            }
            for (size, members) in bySize where members.count >= 2 {
                let first = members[0]
                let sizeText = size >= 0
                    ? ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
                    : "檔案大小不明"
                let dateText = first.creationDate.map { NoahDate.textWithTime($0, seconds: true) } ?? "日期不明"
                groups.append(AlbumAssetGroup(
                    id: "dup-\(first.localIdentifier)",
                    title: "疑似重複(\(members.count) 張)",
                    subtitle: "\(first.pixelWidth) x \(first.pixelHeight)・\(sizeText)・\(dateText)",
                    assets: members
                ))
            }
        }
        return groups.sorted {
            ($0.assets.first?.creationDate ?? .distantPast) > ($1.assets.first?.creationDate ?? .distantPast)
        }
    }

    private static func makeSimilarGroups(images: [PHAsset], excluding duplicateIDs: Set<String>) -> [AlbumAssetGroup] {
        var groups: [AlbumAssetGroup] = []

        // 連拍:burstIdentifier 相同。
        var byBurst: [String: [PHAsset]] = [:]
        for asset in images {
            if let burstID = asset.burstIdentifier {
                byBurst[burstID, default: []].append(asset)
            }
        }
        for (_, members) in byBurst where members.count >= 2 {
            let sorted = members.sorted {
                ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast)
            }
            let dateText = sorted.first?.creationDate.map { NoahDate.textWithTime($0) } ?? "日期不明"
            groups.append(AlbumAssetGroup(
                id: "burst-\(sorted[0].localIdentifier)",
                title: "連拍(\(sorted.count) 張)",
                subtitle: dateText,
                assets: sorted
            ))
        }

        // 短時間連續拍攝:間隔 3 秒內、尺寸相同、至少 3 張。
        // 排除連拍與疑似重複,避免同一張照片在多組重複出現。
        let candidates = images
            .filter {
                $0.burstIdentifier == nil
                    && !$0.mediaSubtypes.contains(.photoScreenshot)
                    && !duplicateIDs.contains($0.localIdentifier)
                    && $0.creationDate != nil
            }
            .sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }

        var cluster: [PHAsset] = []
        func flushCluster() {
            if cluster.count >= 3, let first = cluster.first {
                let dateText = first.creationDate.map { NoahDate.textWithTime($0) } ?? "日期不明"
                groups.append(AlbumAssetGroup(
                    id: "cluster-\(first.localIdentifier)",
                    title: "短時間連續拍攝(\(cluster.count) 張)",
                    subtitle: dateText,
                    assets: cluster
                ))
            }
            cluster = []
        }
        for asset in candidates {
            if let last = cluster.last,
               let lastDate = last.creationDate,
               let date = asset.creationDate,
               date.timeIntervalSince(lastDate) <= 3,
               asset.pixelWidth == last.pixelWidth,
               asset.pixelHeight == last.pixelHeight {
                cluster.append(asset)
            } else {
                flushCluster()
                cluster = [asset]
            }
        }
        flushCluster()

        return groups.sorted {
            ($0.assets.first?.creationDate ?? .distantPast) > ($1.assets.first?.creationDate ?? .distantPast)
        }
    }

    private static func makeLargeVideos(videos: [PHAsset], context: ScanContext) -> [PHAsset] {
        var sized: [(asset: PHAsset, size: Int64)] = []
        for asset in videos {
            if Task.isCancelled { break }
            let size = context.fileSize(of: asset) ?? 0
            if size >= largeVideoByteThreshold || asset.duration >= largeVideoDurationThreshold {
                sized.append((asset, size))
            }
        }
        return sized.sorted { $0.size > $1.size }.map { $0.asset }
    }

    private static func makeDownloads(images: [PHAsset],
                                      context: ScanContext) -> (assets: [PHAsset], note: String?) {
        // 相機檔名常見開頭;不符合的才列為疑似下載。
        let cameraPrefixes = ["IMG_", "IMG-", "DSC", "DCIM", "PXL_", "MVIMG", "VID_"]
        var result: [PHAsset] = []
        var filenameChecks = 0
        var capped = false

        for asset in images where !asset.mediaSubtypes.contains(.photoScreenshot) {
            if Task.isCancelled { break }
            // 來源是 iCloud 共享相簿或 iTunes 同步:不是這支手機拍的,直接列入。
            if asset.sourceType.contains(.typeCloudShared) || asset.sourceType.contains(.typeiTunesSynced) {
                result.append(asset)
                continue
            }
            // 原況照片、全景、景深照片幾乎都是相機拍的,不用檔名判斷。
            if asset.mediaSubtypes.contains(.photoLive)
                || asset.mediaSubtypes.contains(.photoPanorama)
                || asset.mediaSubtypes.contains(.photoDepthEffect) {
                continue
            }
            // 有拍攝位置的多半是相機拍的;沒位置的才檢查檔名。
            guard asset.location == nil else { continue }
            if filenameChecks >= maxFilenameChecks {
                capped = true
                continue
            }
            filenameChecks += 1
            guard let filename = context.originalFilename(of: asset) else { continue }
            let upper = filename.uppercased()
            if !cameraPrefixes.contains(where: { upper.hasPrefix($0) }) {
                result.append(asset)
            }
        }

        let note = capped
            ? "沒有位置資訊的照片太多,只檢查了前 \(maxFilenameChecks) 張的檔名,清單可能不完整。"
            : nil
        return (result, note)
    }

    private static func makeDateGroups(assets: [PHAsset]) -> [AlbumAssetGroup] {
        let calendar = Calendar.current
        var byMonth: [Int: [PHAsset]] = [:]
        var noDate: [PHAsset] = []
        for asset in assets {
            guard let date = asset.creationDate else {
                noDate.append(asset)
                continue
            }
            let key = calendar.component(.year, from: date) * 100 + calendar.component(.month, from: date)
            byMonth[key, default: []].append(asset)
        }
        var groups = byMonth.keys.sorted(by: >).map { key -> AlbumAssetGroup in
            let year = key / 100
            let month = key % 100
            let members = byMonth[key] ?? []
            return AlbumAssetGroup(
                id: "date-\(key)",
                title: "\(year) 年 \(month) 月",
                subtitle: "\(members.count) 個項目",
                assets: members
            )
        }
        if !noDate.isEmpty {
            groups.append(AlbumAssetGroup(id: "date-none", title: "沒有日期",
                                          subtitle: "\(noDate.count) 個項目", assets: noDate))
        }
        return groups
    }

    private static func makeLocationGroups(assets: [PHAsset]) -> [AlbumAssetGroup] {
        // 座標只取到小數點後 1 位做粗略分組;不傳出裝置,不查地名。
        var byArea: [String: [PHAsset]] = [:]
        for asset in assets {
            guard let location = asset.location else { continue }
            let lat = (location.coordinate.latitude * 10).rounded() / 10
            let lon = (location.coordinate.longitude * 10).rounded() / 10
            let key = String(format: "%.1f,%.1f", lat, lon)
            byArea[key, default: []].append(asset)
        }
        return byArea
            .map { key, members in
                AlbumAssetGroup(
                    id: "loc-\(key)",
                    title: "約 \(key)",
                    subtitle: "\(members.count) 個項目(粗略座標,只在本機顯示)",
                    assets: members
                )
            }
            .sorted { $0.assets.count > $1.assets.count }
    }

    /// 掃描期間的快取:檔案大小與原始檔名只讀一次。
    /// 只在掃描的背景執行緒使用,不跨執行緒共用。
    private final class ScanContext {
        private var fileSizeCache: [String: Int64] = [:]
        private var filenameCache: [String: String] = [:]

        func fileSize(of asset: PHAsset) -> Int64? {
            if let cached = fileSizeCache[asset.localIdentifier] { return cached }
            guard let resource = Self.primaryResource(of: asset),
                  let number = resource.value(forKey: "fileSize") as? NSNumber else {
                return nil
            }
            // PHAssetResource 沒有公開的 fileSize 屬性,實務上用 KVC 讀取;
            // 讀不到就回傳 nil,呼叫端會改用其他條件,不會假裝知道大小。
            let size = number.int64Value
            fileSizeCache[asset.localIdentifier] = size
            return size
        }

        func originalFilename(of asset: PHAsset) -> String? {
            if let cached = filenameCache[asset.localIdentifier] { return cached }
            guard let filename = Self.primaryResource(of: asset)?.originalFilename else { return nil }
            filenameCache[asset.localIdentifier] = filename
            return filename
        }

        private static func primaryResource(of asset: PHAsset) -> PHAssetResource? {
            let resources = PHAssetResource.assetResources(for: asset)
            return resources.first {
                $0.type == .photo || $0.type == .video
                    || $0.type == .fullSizePhoto || $0.type == .fullSizeVideo
            } ?? resources.first
        }
    }
}

// MARK: - 狀態管理

@MainActor
final class AlbumOrganizerStore: ObservableObject {
    @Published private(set) var authorizationStatus: PHAuthorizationStatus =
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published private(set) var results: [AlbumFilter: AlbumScanResult] = [:]
    @Published private(set) var isScanning = false
    @Published private(set) var scanProgress: Double = 0
    @Published private(set) var scanStage = ""

    private var scanTask: Task<Void, Never>?
    /// 掃描世代:取消後立刻重掃時,舊掃描的進度/結果回呼
    /// 世代不符就丟棄,不會蓋掉新掃描的狀態。
    private var scanGeneration = 0

    var canAccessLibrary: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    var hasResults: Bool { !results.isEmpty }

    /// 重新讀取權限狀態(例如從系統設定或 limited 選取畫面回來時),
    /// 有權限且還沒掃描過就自動開始掃描。
    func refreshAuthorization() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if canAccessLibrary && !hasResults && !isScanning {
            startScan()
        }
    }

    /// 請求讀寫權限(整理需要讀寫:加入相簿、刪除都要)。
    func requestAuthorization() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                self.authorizationStatus = status
                if self.canAccessLibrary && !self.hasResults {
                    self.startScan()
                }
            }
        }
    }

    func startScan() {
        guard canAccessLibrary, !isScanning else { return }
        isScanning = true
        scanProgress = 0
        scanStage = "準備掃描"
        scanGeneration += 1
        let generation = scanGeneration
        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let scanned = AlbumLibraryScanner.scan { fraction, stage in
                Task { @MainActor in
                    guard let self, self.scanGeneration == generation,
                          self.isScanning else { return }
                    // 進度回呼切回主執行緒的順序不保證,只接受往前的進度。
                    if fraction >= self.scanProgress {
                        self.scanProgress = fraction
                        self.scanStage = stage
                    }
                }
            }
            await MainActor.run {
                guard let self, self.scanGeneration == generation else { return }
                if let scanned, !Task.isCancelled {
                    self.results = scanned
                }
                self.isScanning = false
                self.scanStage = ""
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        // 世代前進讓舊掃描的遲到回呼失效,並立刻恢復可重掃狀態。
        scanGeneration += 1
        isScanning = false
        scanStage = ""
        scanProgress = 0
    }

    /// 刪除成功後把項目從記憶體中的結果移除,不必整批重掃。
    func removeAssets(withIDs ids: Set<String>) {
        guard !ids.isEmpty else { return }
        for filter in AlbumFilter.allCases {
            guard var result = results[filter] else { continue }
            result.groups = result.groups.compactMap { group in
                var group = group
                group.assets.removeAll { ids.contains($0.localIdentifier) }
                return group.assets.isEmpty ? nil : group
            }
            results[filter] = result
        }
    }

    func count(for filter: AlbumFilter) -> Int? {
        results[filter]?.totalCount
    }
}

// MARK: - 相簿操作(加入相簿 / 新建相簿 / 刪除)

enum AlbumPhotoActions {
    /// 刪除資產。系統會跳出確認視窗;使用者取消時 completion 收到 userCancelled 錯誤。
    static func delete(assets: [PHAsset], completion: @escaping (Result<Void, Error>) -> Void) {
        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        } completionHandler: { success, error in
            DispatchQueue.main.async {
                if success {
                    completion(.success(()))
                } else {
                    completion(.failure(error ?? AlbumActionError.unknown))
                }
            }
        }
    }

    /// 把資產加入既有相簿。已在相簿裡的項目系統會自動略過。
    static func add(assets: [PHAsset], to collection: PHAssetCollection,
                    completion: @escaping (Result<Void, Error>) -> Void) {
        PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: collection)?.addAssets(assets as NSArray)
        } completionHandler: { success, error in
            DispatchQueue.main.async {
                if success {
                    completion(.success(()))
                } else {
                    completion(.failure(error ?? AlbumActionError.unknown))
                }
            }
        }
    }

    /// 新建相簿並把資產加入。
    static func createAlbum(title: String, adding assets: [PHAsset],
                            completion: @escaping (Result<Void, Error>) -> Void) {
        PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            request.addAssets(assets as NSArray)
        } completionHandler: { success, error in
            DispatchQueue.main.async {
                if success {
                    completion(.success(()))
                } else {
                    completion(.failure(error ?? AlbumActionError.unknown))
                }
            }
        }
    }

    static func isUserCancelled(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == PHPhotosErrorDomain
            && nsError.code == PHPhotosError.Code.userCancelled.rawValue
    }

    /// 可加入項目的使用者相簿(依名稱排序)。
    static func editableUserAlbums() -> [PHAssetCollection] {
        let collections = PHAssetCollection.fetchAssetCollections(
            with: .album, subtype: .albumRegular, options: nil
        )
        var albums: [PHAssetCollection] = []
        for index in 0..<collections.count {
            let collection = collections.object(at: index)
            if collection.canPerform(.addContent) {
                albums.append(collection)
            }
        }
        return albums.sorted {
            ($0.localizedTitle ?? "") < ($1.localizedTitle ?? "")
        }
    }
}

enum AlbumActionError: LocalizedError {
    case unknown
    var errorDescription: String? { "操作沒有完成,請再試一次。" }
}

// MARK: - 入口畫面:權限狀態 + 10 種篩選列表

struct AlbumOrganizerView: View {
    @StateObject private var store = AlbumOrganizerStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch store.authorizationStatus {
            case .notDetermined:
                notDeterminedView
            case .denied, .restricted:
                deniedView
            case .authorized, .limited:
                filterListView
            @unknown default:
                deniedView
            }
        }
        .background(Theme.cream.ignoresSafeArea())
        .navigationTitle("整理相簿")
        .navigationBarTitleDisplayMode(.inline)
        .topGlassBar()
        .tint(Theme.pink)
        .task { store.refreshAuthorization() }
        .onChange(of: scenePhase) { _, phase in
            // 從系統設定改完權限回來時,自動更新狀態。
            if phase == .active { store.refreshAuthorization() }
        }
    }

    // MARK: 權限未決定

    private var notDeterminedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44))
                .foregroundStyle(Theme.pink)
            Text("整理相簿需要相簿權限")
                .font(.headline)
                .foregroundStyle(Theme.pink)
            privacyText
            Button {
                store.requestAuthorization()
            } label: {
                Text("允許存取照片")
                    .font(.headline)
                    .foregroundStyle(Theme.buttonText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.buttonFill, in: RoundedRectangle(cornerRadius: 14))
            }
            Text("你也可以只授權部分照片,本 App 就只整理你選的那部分。")
                .font(.footnote)
                .foregroundStyle(Theme.pink.opacity(0.8))
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 權限被拒

    private var deniedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.shield")
                .font(.system(size: 44))
                .foregroundStyle(Theme.pink)
            Text("目前沒有相簿權限")
                .font(.headline)
                .foregroundStyle(Theme.pink)
            Text("整理相簿需要讀寫相簿的權限。請到「設定」>「隱私權與安全性」>「照片」,選擇本 App,改成「所有照片」或「選取的照片」。")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
                .multilineTextAlignment(.center)
            privacyText
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("開啟系統設定")
                    .font(.headline)
                    .foregroundStyle(Theme.buttonText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.buttonFill, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var privacyText: some View {
        Text("照片與影片一直留在蘋果「照片」App 裡。本 App 只當媒介:不儲存、不上傳、不傳送位置資訊,也不使用第三方追蹤或分析。刪除時會跳出蘋果系統確認視窗,由你決定。")
            .font(.footnote)
            .foregroundStyle(Theme.pink.opacity(0.85))
            .multilineTextAlignment(.center)
    }

    // MARK: 篩選列表

    private var filterListView: some View {
        List {
            if store.authorizationStatus == .limited {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("你只授權了部分照片,這裡只整理你選的那部分。")
                            .font(.subheadline)
                            .foregroundStyle(Theme.pink)
                        Button("管理選取的照片") {
                            presentLimitedLibraryPicker()
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .listRowBackground(Theme.cream)
                }
            }

            if store.isScanning {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(store.scanStage.isEmpty ? "掃描中" : store.scanStage)
                                .font(.subheadline)
                                .foregroundStyle(Theme.pink)
                            Spacer()
                            Button("取消") { store.cancelScan() }
                                .font(.subheadline)
                                .foregroundStyle(Theme.pink)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        ProgressView(value: store.scanProgress)
                            .tint(Theme.pink)
                        Text("只讀取照片資訊(日期、尺寸、大小),不載入原圖,也不上傳任何資料。")
                            .font(.footnote)
                            .foregroundStyle(Theme.pink.opacity(0.8))
                    }
                    .listRowBackground(Theme.cream)
                }
            }

            Section {
                ForEach(AlbumFilter.allCases) { filter in
                    NavigationLink {
                        AlbumFilterView(filter: filter, store: store)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: filter.systemImage)
                                .foregroundStyle(Theme.pink)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(filter.title)
                                    .foregroundStyle(Theme.pink)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text(filter.subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.pink.opacity(0.75))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            if let count = store.count(for: filter) {
                                Text("\(count)")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.pink.opacity(0.8))
                            } else if store.isScanning {
                                ProgressView()
                                    .tint(Theme.pink)
                            }
                        }
                    }
                    .listRowBackground(Theme.cream)
                }
            } header: {
                Text("篩選方式")
                    .foregroundStyle(Theme.pink)
            } footer: {
                Text("照片與影片一直留在蘋果「照片」App 裡。本 App 只當媒介:不儲存、不上傳、不傳送位置資訊,也不使用第三方追蹤或分析。掃描結果只放在記憶體,關閉後不保留。標示「近似」或「疑似」的篩選不是精確判定,刪除前請逐張確認。")
                    .foregroundStyle(Theme.pink.opacity(0.8))
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.cream.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.startScan()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(Theme.pink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .disabled(store.isScanning)
                .accessibilityLabel("重新掃描")
            }
        }
    }

    /// limited access 時讓使用者調整授權的照片範圍,完成後重新掃描。
    private func presentLimitedLibraryPicker() {
        guard let topViewController = Self.topViewController() else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: topViewController) { _ in
            Task { @MainActor in
                store.refreshAuthorization()
                store.startScan()
            }
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

// MARK: - 篩選結果:格狀列表 + 多選 + 加入相簿 + 刪除

struct AlbumFilterView: View {
    let filter: AlbumFilter
    @ObservedObject var store: AlbumOrganizerStore

    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    /// 單一 sheet 狀態:詳情/加入相簿共用一個 .sheet,不互相擋住。
    private enum ActiveSheet: Identifiable {
        case detail(AlbumAssetRef)
        case albumPicker
        var id: String {
            switch self {
            case .detail(let ref): return "detail-\(ref.id)"
            case .albumPicker: return "albumPicker"
            }
        }
    }
    @State private var activeSheet: ActiveSheet?
    @State private var isDeleting = false
    @State private var alertMessage: String?
    /// sheet 關閉後才要跳的提示:sheet 還沒關完就跳 alert 會被擋掉,
    /// 先存起來,sheet onDismiss 再串接顯示。
    @State private var pendingAlertMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
    ]

    private var result: AlbumScanResult? { store.results[filter] }

    private var selectedAssets: [PHAsset] {
        (result?.allAssets ?? []).filter { selectedIDs.contains($0.localIdentifier) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                noteSection

                if let result {
                    if result.groups.isEmpty {
                        emptyView
                    } else {
                        ForEach(result.groups) { group in
                            groupSection(group)
                        }
                    }
                } else if store.isScanning {
                    VStack(spacing: 12) {
                        ProgressView(value: store.scanProgress)
                            .tint(Theme.pink)
                        Text(store.scanStage.isEmpty ? "掃描中" : store.scanStage)
                            .font(.subheadline)
                            .foregroundStyle(Theme.pink)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else {
                    VStack(spacing: 12) {
                        Text("尚未掃描")
                            .foregroundStyle(Theme.pink)
                        Button("開始掃描") { store.startScan() }
                            .font(.headline)
                            .foregroundStyle(Theme.pink)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                }
            }
            .padding(16)
        }
        .background(Theme.cream.ignoresSafeArea())
        .navigationTitle(filter.title)
        .navigationBarTitleDisplayMode(.inline)
        .topGlassBar()
        .tint(Theme.pink)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isSelecting ? "完成" : "選取") {
                    isSelecting.toggle()
                    if !isSelecting { selectedIDs = [] }
                }
                .foregroundStyle(Theme.pink)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(result?.groups.isEmpty ?? true)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting {
                selectionBar
            }
        }
        .sheet(item: $activeSheet, onDismiss: {
            if let pendingAlertMessage {
                self.pendingAlertMessage = nil
                alertMessage = pendingAlertMessage
            }
        }) { sheet in
            switch sheet {
            case .detail(let ref):
                AlbumAssetDetailView(asset: ref.asset) {
                    store.removeAssets(withIDs: [ref.id])
                    selectedIDs.remove(ref.id)
                }
            case .albumPicker:
                AlbumPickerSheet(assets: selectedAssets) { message in
                    pendingAlertMessage = message
                    selectedIDs = []
                    isSelecting = false
                }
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
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(filter.detailNote)
                .font(.footnote)
                .foregroundStyle(Theme.pink.opacity(0.9))
            if store.isScanning {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.pink)
                    Text("重新掃描中,以下先顯示上次結果")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink)
                }
            }
            if let result {
                Text("共 \(result.totalCount) 個項目(本次掃描 \(result.scannedCount) 個項目)")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.pink)
                if result.isTruncated {
                    Text("相簿項目超過一次掃描上限 \(AlbumLibraryScanner.maxScanCount) 個,只掃描了最近的 \(AlbumLibraryScanner.maxScanCount) 個,較舊的項目可能沒被列出。")
                        .font(.footnote)
                        .foregroundStyle(Theme.pink.opacity(0.9))
                }
                if let note = result.note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Theme.pink.opacity(0.9))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.pink.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 36))
                .foregroundStyle(Theme.pink)
            Text("這個分類目前沒有項目")
                .foregroundStyle(Theme.pink)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    @ViewBuilder
    private func groupSection(_ group: AlbumAssetGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if filter.showsGroupHeaders {
                HStack(alignment: .firstTextBaseline) {
                    Text(group.title)
                        .font(.headline)
                        .foregroundStyle(Theme.pink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let subtitle = group.subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(Theme.pink.opacity(0.75))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 8)
                    if isSelecting {
                        Button(groupSelectionTitle(group)) {
                            toggleGroupSelection(group)
                        }
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .layoutPriority(1)
                    }
                }
            }
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(group.assets, id: \.localIdentifier) { asset in
                    cell(asset)
                }
            }
        }
    }

    private func groupSelectionTitle(_ group: AlbumAssetGroup) -> String {
        let allSelected = group.assets.allSatisfy { selectedIDs.contains($0.localIdentifier) }
        return allSelected ? "取消整組" : "選取整組"
    }

    private func toggleGroupSelection(_ group: AlbumAssetGroup) {
        let ids = group.assets.map { $0.localIdentifier }
        if ids.allSatisfy({ selectedIDs.contains($0) }) {
            selectedIDs.subtract(ids)
        } else {
            selectedIDs.formUnion(ids)
        }
    }

    private func cell(_ asset: PHAsset) -> some View {
        let isSelected = selectedIDs.contains(asset.localIdentifier)
        // 點按與長按互斥手勢:長按進選取模式時不會同時觸發點按開詳情,
        // 不用 Button 疊 onLongPressGesture (放開時兩邊都可能觸發)。
        return ZStack(alignment: .bottomLeading) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        AlbumAssetThumbnailView(asset: asset)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        if isSelecting && isSelected {
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Theme.pink, lineWidth: 3)
                        }
                    }
                    .opacity(isSelecting && !isSelected ? 0.75 : 1)

                badges(for: asset)
                    .padding(6)

                if isSelecting {
                    VStack {
                        HStack {
                            Spacer()
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? Theme.buttonFill : Theme.cream)
                                .background(Circle().fill(isSelected ? Theme.buttonText : Theme.pink.opacity(0.35)))
                        }
                        Spacer()
                    }
                    .padding(6)
                }
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .gesture(
            LongPressGesture(minimumDuration: 0.5)
                .exclusively(before: TapGesture())
                .onEnded { value in
                    if case .first = value {
                        if !isSelecting {
                            isSelecting = true
                            selectedIDs.insert(asset.localIdentifier)
                        }
                    } else if isSelecting {
                        if isSelected {
                            selectedIDs.remove(asset.localIdentifier)
                        } else {
                            selectedIDs.insert(asset.localIdentifier)
                        }
                    } else {
                        activeSheet = .detail(AlbumAssetRef(asset: asset))
                    }
                }
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(isSelecting
                            ? (isSelected ? "取消選取" : "選取")
                            : "查看照片詳情")
    }

    @ViewBuilder
    private func badges(for asset: PHAsset) -> some View {
        HStack(spacing: 4) {
            if asset.mediaType == .video {
                Label(Self.durationText(asset.duration), systemImage: "play.fill")
            } else if asset.mediaSubtypes.contains(.photoLive) {
                Image(systemName: "livephoto")
            } else if asset.mediaSubtypes.contains(.photoScreenshot) {
                Image(systemName: "camera.viewfinder")
            }
        }
        .font(.caption2.bold())
        .foregroundStyle(Theme.cream)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Theme.pink.opacity(0.75), in: Capsule())
        .opacity(asset.mediaType == .video || asset.mediaSubtypes.contains(.photoLive)
                 || asset.mediaSubtypes.contains(.photoScreenshot) ? 1 : 0)
    }

    static func durationText(_ duration: TimeInterval) -> String {
        let total = Int(duration.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    private var selectionBar: some View {
        HStack(spacing: 16) {
            Button(allSelected ? "取消全選" : "全選") {
                if allSelected {
                    selectedIDs = []
                } else {
                    selectedIDs = Set((result?.allAssets ?? []).map { $0.localIdentifier })
                }
            }
            .foregroundStyle(Theme.pink)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())

            Spacer()

            Text("已選 \(selectedIDs.count) 個")
                .font(.subheadline)
                .foregroundStyle(Theme.pink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer()

            Button("加入相簿") {
                activeSheet = .albumPicker
            }
            .foregroundStyle(Theme.pink)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .disabled(selectedIDs.isEmpty)

            Button(role: .destructive) {
                deleteSelected()
            } label: {
                if isDeleting {
                    ProgressView().tint(Theme.pink)
                } else {
                    Text("刪除")
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .disabled(selectedIDs.isEmpty || isDeleting)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(Theme.cream)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.pink.opacity(0.25)).frame(height: 1)
        }
    }

    private var allSelected: Bool {
        guard let result, result.totalCount > 0 else { return false }
        return selectedIDs.count >= result.totalCount
    }

    private func deleteSelected() {
        let assets = selectedAssets
        guard !assets.isEmpty else { return }
        isDeleting = true
        // performChanges 會跳出蘋果系統確認視窗;使用者按取消就什麼都不會刪。
        AlbumPhotoActions.delete(assets: assets) { outcome in
            isDeleting = false
            switch outcome {
            case .success:
                store.removeAssets(withIDs: Set(assets.map { $0.localIdentifier }))
                selectedIDs = []
                isSelecting = false
                alertMessage = "已刪除 \(assets.count) 個項目。刪除的項目會先進蘋果「照片」的「最近刪除」,30 天內可以還原。"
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

// MARK: - 縮圖(只載入縮圖,不載入原圖)

struct AlbumAssetThumbnailView: View {
    let asset: PHAsset
    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID

    var body: some View {
        ZStack {
            Theme.pink.opacity(0.12)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: asset.mediaType == .video ? "film" : "photo")
                    .foregroundStyle(Theme.pink.opacity(0.6))
            }
        }
        .onAppear { load() }
        .onDisappear { cancel() }
        .onChange(of: asset.localIdentifier) { _, _ in
            // 格子被重用到另一張照片時,取消舊請求並重載,
            // 不讓舊縮圖的遲到回呼蓋到新照片上。
            cancel()
            image = nil
            load()
        }
    }

    private func load() {
        guard image == nil else { return }
        let requestedID = asset.localIdentifier
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic // 先給低畫質縮圖,再換高畫質
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true // iCloud 照片的縮圖需要從 iCloud 下載
        requestID = PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 360, height: 360),
            contentMode: .aspectFill,
            options: options
        ) { result, _ in
            if let result {
                DispatchQueue.main.async {
                    // 回呼可能在格子換照片/消失後才到,只接受同一個 asset 的結果。
                    guard requestedID == asset.localIdentifier else { return }
                    image = result
                }
            }
        }
    }

    private func cancel() {
        if requestID != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(requestID)
            requestID = PHInvalidImageRequestID
        }
    }
}

// MARK: - 加入相簿(選現有相簿或新建)

struct AlbumPickerSheet: View {
    let assets: [PHAsset]
    /// 完成後回傳要顯示給使用者的訊息。
    let onDone: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var albums: [PHAssetCollection] = []
    @State private var newAlbumName = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("新相簿名稱", text: $newAlbumName)
                            .foregroundStyle(Theme.pink)
                        Button("建立並加入") {
                            createAlbum()
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.pink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .disabled(newAlbumName.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
                    }
                    .listRowBackground(Theme.cream)
                } header: {
                    Text("新建相簿")
                        .foregroundStyle(Theme.pink)
                }

                Section {
                    if albums.isEmpty {
                        Text("目前沒有可加入的使用者相簿")
                            .font(.subheadline)
                            .foregroundStyle(Theme.pink.opacity(0.8))
                            .listRowBackground(Theme.cream)
                    }
                    ForEach(albums, id: \.localIdentifier) { album in
                        Button {
                            add(to: album)
                        } label: {
                            HStack {
                                Image(systemName: "rectangle.stack")
                                    .foregroundStyle(Theme.pink)
                                Text(album.localizedTitle ?? "未命名相簿")
                                    .foregroundStyle(Theme.pink)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                if album.estimatedAssetCount != NSNotFound {
                                    Text("\(album.estimatedAssetCount)")
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.pink.opacity(0.75))
                                }
                            }
                        }
                        .disabled(isWorking)
                        .listRowBackground(Theme.cream)
                    }
                } header: {
                    Text("加入現有相簿")
                        .foregroundStyle(Theme.pink)
                } footer: {
                    Text("加入相簿只是把照片歸類,不會複製檔案,也不會佔用額外空間。")
                        .foregroundStyle(Theme.pink.opacity(0.8))
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .listRowBackground(Theme.cream)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle("加入相簿(\(assets.count) 個項目)")
            .navigationBarTitleDisplayMode(.inline)
            .topGlassBar()
            .tint(Theme.pink)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Theme.pink)
                        .disabled(isWorking)
                }
                if isWorking {
                    ToolbarItem(placement: .topBarTrailing) {
                        ProgressView().tint(Theme.pink)
                    }
                }
            }
            .task {
                let loaded = await Task.detached(priority: .userInitiated) {
                    AlbumPhotoActions.editableUserAlbums()
                }.value
                albums = loaded
            }
        }
    }

    private func add(to album: PHAssetCollection) {
        isWorking = true
        errorMessage = nil
        let title = album.localizedTitle ?? "未命名相簿"
        AlbumPhotoActions.add(assets: assets, to: album) { outcome in
            isWorking = false
            switch outcome {
            case .success:
                dismiss()
                onDone("已把 \(assets.count) 個項目加入相簿「\(title)」。")
            case .failure(let error):
                errorMessage = failureText(error)
            }
        }
    }

    private func createAlbum() {
        let title = newAlbumName.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        isWorking = true
        errorMessage = nil
        AlbumPhotoActions.createAlbum(title: title, adding: assets) { outcome in
            isWorking = false
            switch outcome {
            case .success:
                dismiss()
                onDone("已建立相簿「\(title)」,並加入 \(assets.count) 個項目。")
            case .failure(let error):
                errorMessage = failureText(error)
            }
        }
    }

    private func failureText(_ error: Error) -> String {
        if AlbumPhotoActions.isUserCancelled(error) {
            return "已取消,沒有加入相簿。"
        }
        return "加入相簿沒有完成:\(error.localizedDescription)。如果你的相簿權限是「選取的照片」,只能整理你授權的那部分。"
    }
}
