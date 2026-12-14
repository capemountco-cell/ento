import UIKit
import EntoCore

/// Item photos live as JPEG files on the device and are mirrored to Supabase
/// Storage. Views read them through a small in-memory cache.
final class PhotoStore {
    static let shared = PhotoStore()

    private let directory: URL
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        directory = AppStore.supportDirectory.appendingPathComponent("photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        cache.countLimit = 300
    }

    func url(for id: String) -> URL { directory.appendingPathComponent("\(id).jpg") }

    func exists(_ id: String) -> Bool { FileManager.default.fileExists(atPath: url(for: id).path) }

    func data(for id: String) -> Data? { try? Data(contentsOf: url(for: id)) }

    /// Stores a photo scaled to at most 1600 px on its long edge and returns its id.
    func save(_ image: UIImage) -> String? {
        let id = IDGen.uuid()
        let maxSide: CGFloat = 1600
        let scale = min(1, maxSide / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.82) else { return nil }
        do {
            try jpeg.write(to: url(for: id), options: .atomic)
            return id
        } catch {
            return nil
        }
    }

    func store(_ data: Data, id: String) {
        try? data.write(to: url(for: id), options: .atomic)
        cache.removeObject(forKey: id as NSString)
        cache.removeObject(forKey: "\(id)#thumb" as NSString)
    }

    func image(_ id: String, thumbnail: Bool) -> UIImage? {
        let key = (thumbnail ? "\(id)#thumb" : id) as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let full = UIImage(contentsOfFile: url(for: id).path) else { return nil }
        let result: UIImage
        if thumbnail {
            let side: CGFloat = 240
            let scale = side / max(min(full.size.width, full.size.height), 1)
            let size = CGSize(width: full.size.width * scale, height: full.size.height * scale)
            result = full.preparingThumbnail(of: size) ?? full
        } else {
            result = full
        }
        cache.setObject(result, forKey: key)
        return result
    }

    func delete(_ id: String) {
        try? FileManager.default.removeItem(at: url(for: id))
        cache.removeObject(forKey: id as NSString)
        cache.removeObject(forKey: "\(id)#thumb" as NSString)
    }
}
