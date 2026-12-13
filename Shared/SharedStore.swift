import ActivityKit
import Foundation
import UIKit

enum SharedStore {
    static let appGroupID = "group.tw.naicha.lockphoto"
    private static let imageFileName = "lock-image.jpg"

    static var sharedImageURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent(imageFileName)
    }

    static var localImageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(imageFileName)
    }

    /// Saves to the App Group container so the widget / Live Activity can read it.
    /// Returns false when the App Group is unavailable (for example, if signing
    /// stripped the entitlement), while still keeping a local copy for the app.
    @discardableResult
    static func save(_ image: UIImage) -> Bool {
        let resized = image.resized(maxDimension: 1400)
        guard let data = resized.jpegData(compressionQuality: 0.92) else { return false }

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
        return UIImage(contentsOfFile: localImageURL.path)
    }
}

extension UIImage {
    func resized(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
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
