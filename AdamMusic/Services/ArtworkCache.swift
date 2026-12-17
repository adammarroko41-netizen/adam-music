import UIKit

/// Album covers, downscaled to 600 px JPEG in Caches/Artwork, keyed by `Track.albumKey`.
enum ArtworkCache {
    static let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Artwork", isDirectory: true)
    private static let memory = NSCache<NSString, UIImage>()

    static func fileURL(for albumKey: String) -> URL {
        directory.appendingPathComponent(stableHash(albumKey) + ".jpg")
    }

    static func hasArtwork(for albumKey: String) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: albumKey).path)
    }

    /// Ignores data that is not an image.
    static func store(_ data: Data, for albumKey: String) {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(1, 600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.85) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? jpeg.write(to: fileURL(for: albumKey), options: .atomic)
    }

    static func image(for albumKey: String) -> UIImage? {
        if let cached = memory.object(forKey: albumKey as NSString) { return cached }
        guard let image = UIImage(contentsOfFile: fileURL(for: albumKey).path) else { return nil }
        memory.setObject(image, forKey: albumKey as NSString)
        return image
    }

    /// FNV-1a 64. `hashValue` is randomised per launch and unusable for file names.
    static func stableHash(_ s: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in s.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}
