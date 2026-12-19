import UIKit

/// Own playlist pictures: one JPEG per playlist key, scaled down to 800 px, so the photo library is never needed again.
enum PlaylistCoverStore {
    private static let memory = NSCache<NSString, UIImage>()
    static let maxSide: CGFloat = 800

    static func fileURL(for key: String, in directory: URL) -> URL {
        directory.appendingPathComponent(ArtworkCache.stableHash(key) + ".jpg")
    }

    static func save(_ data: Data, for key: String, in directory: URL) -> Bool {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return false }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scaled = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = scaled.jpegData(compressionQuality: 0.85) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try jpeg.write(to: fileURL(for: key, in: directory), options: .atomic)
        } catch { return false }
        memory.setObject(scaled, forKey: cacheKey(key, directory))
        return true
    }

    static func image(for key: String, in directory: URL) -> UIImage? {
        if let cached = memory.object(forKey: cacheKey(key, directory)) { return cached }
        guard let image = UIImage(contentsOfFile: fileURL(for: key, in: directory).path) else { return nil }
        memory.setObject(image, forKey: cacheKey(key, directory))
        return image
    }

    static func remove(for key: String, in directory: URL) {
        memory.removeObject(forKey: cacheKey(key, directory))
        try? FileManager.default.removeItem(at: fileURL(for: key, in: directory))
    }

    private static func cacheKey(_ key: String, _ directory: URL) -> NSString {
        (directory.path + "|" + key) as NSString
    }
}
