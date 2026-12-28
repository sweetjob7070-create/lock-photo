import ActivityKit
import Foundation
import UIKit

enum SharedStore {
    static let appGroupID = "group.tw.naicha.lockphoto"
    private static let imageFileName = "lock-image.png"
    private static let legacyImageFileName = "lock-image.jpg"

    /// AltStore rewrites the granted App Group id (appending the team id)
    /// and records the actual id in Info.plist under ALTAppGroups, on both
    /// the app and the widget extension. Resolve that first, then fall back
    /// to the literal id used in the entitlements.
    static var resolvedAppGroupID: String {
        if let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
           let first = groups.first, !first.isEmpty {
            return first
        }
        if let group = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? String,
           !group.isEmpty {
            return group
        }
        return appGroupID
    }

    static var sharedImageURL: URL? {
        for candidate in [resolvedAppGroupID] + profileGroups() + [appGroupID] {
            if let url = FileManager.default
                .containerURL(forSecurityApplicationGroupIdentifier: candidate) {
                return url.appendingPathComponent(imageFileName)
            }
        }
        return nil
    }

    /// App Groups granted by the installed provisioning profile.
    private static func profileGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return [] }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
              let ents = plist["Entitlements"] as? [String: Any],
              let groups = ents["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups.filter { !$0.contains("*") }
    }

    static var localImageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(imageFileName)
    }

    private static var legacySharedImageURL: URL? {
        sharedImageURL?.deletingLastPathComponent()
            .appendingPathComponent(legacyImageFileName)
    }

    private static var legacyLocalImageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(legacyImageFileName)
    }

    /// Saves to the App Group container so the widget / Live Activity can read it.
    /// Returns false when the App Group is unavailable (for example, if signing
    /// stripped the entitlement), while still keeping a local copy for the app.
    @discardableResult
    static func save(_ image: UIImage) -> Bool {
        let resized = image.resized(maxDimension: 1400)
        // PNG keeps transparency. JPEG flattened transparent pixels to
        // black, which made a cut-out barcode invisible on the card.
        guard let data = resized.pngData() else { return false }

        try? data.write(to: localImageURL, options: .atomic)

        guard let sharedImageURL else { return false }
        do {
            try data.write(to: sharedImageURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func loadImage() -> UIImage? {
        if let sharedImageURL, let image = UIImage(contentsOfFile: sharedImageURL.path) {
            return image
        }
        if let image = UIImage(contentsOfFile: localImageURL.path) {
            return image
        }
        if let legacySharedImageURL,
           let image = UIImage(contentsOfFile: legacySharedImageURL.path) {
            return image
        }
        return UIImage(contentsOfFile: legacyLocalImageURL.path)
    }
}

extension UIImage {
    func resized(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

/// Live Activity model. The image itself stays in the App Group container;
/// only a timestamp travels in the content state so the system re-renders.
struct LockImageAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var updatedAt: Double
    }

    var title: String
}
