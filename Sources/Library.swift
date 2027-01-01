import Foundation
import ImageIO
import UniformTypeIdentifiers
import CryptoKit

struct Issue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Shot: Codable, Identifiable, Hashable {
    let id: String
    var date: Date?
    func url(_ root: URL) -> URL { root.appendingPathComponent(id + ".jpg") }
    var caption: String { date?.formatted(date: .abbreviated, time: .omitted) ?? "" }
}

enum Rotation: String, CaseIterable, Codable {
    case ordered = "In order", random = "Shuffle", memory = "On This Day"
}
struct Album: Codable {
    var shots: [Shot] = []
    var rotation = Rotation.random
    var minutes = 60
    var caption = true
    var anchor = Date()
    var seed = UInt64.random(in: 1 ... .max)
    var start = 0

    func matching(_ now: Date, calendar: Calendar = .current) -> [Shot] {
        guard rotation == .memory else { return shots }
        let part = calendar.dateComponents([.year, .month, .day], from: now)
        let subset = shots.filter { shot in
            guard let date = shot.date else { return false }
            let old = calendar.dateComponents([.year, .month, .day], from: date)
            return part.month == old.month && part.day == old.day && old.year! < part.year!
        }
        return subset.isEmpty ? shots : subset
    }
    var interval: Double { Double(max(minutes, 1)) * 60 }
    func tick(_ date: Date) -> Int { max(0, Int(floor(date.timeIntervalSince(anchor) / interval))) }
    func current(_ date: Date) -> Shot? {
        let pool = matching(date)
        guard !pool.isEmpty else { return nil }
        let order = ordered(pool)
        return order[(start + tick(date)) % order.count]
    }
    private func ordered(_ pool: [Shot]) -> [Shot] {
        if rotation == .ordered { return pool }
        return pool.map { (rank($0), $0) }.sorted { $0.0 < $1.0 }.map { $0.1 }
    }
    // Stable over process restarts, including the widget's separate process.
    private func rank(_ shot: Shot) -> UInt64 {
        shot.id.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
    mutating func select(_ shot: Shot, at date: Date = Date()) {
        if !matching(date).contains(shot) { rotation = .ordered }
        let pool = matching(date)
        let order = ordered(pool)
        start = order.firstIndex(of: shot) ?? 0
        anchor = date
    }
    func timeline(from now: Date, count: Int = 8) -> [Date] {
        var dates = [now]
        let next = tick(now) + 1
        for i in 0..<count {
            dates.append(anchor.addingTimeInterval(Double(next + i) * interval))
        }
        if rotation == .memory, let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end,
           midnight < dates.last!, !dates.contains(midnight) { dates.append(midnight) }
        return dates.sorted()
    }
}

enum Store {
    static func shared() -> URL? {
        let fm = FileManager.default
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DayframeGroup") as? String else { return nil }
        if group == "local" {
            guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
            return URL(fileURLWithPath: String(cString: home), isDirectory: true)
                .appendingPathComponent("Library/Application Support/dev.safar.dayframe", isDirectory: true)
        }
        guard let base = fm.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return base.appendingPathComponent("Dayframe", isDirectory: true)
    }
    static func prepare(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }
    static func read(_ root: URL) throws -> Album {
        let url = root.appendingPathComponent("album.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return Album() }
        return try JSONDecoder().decode(Album.self, from: Data(contentsOf: url))
    }
    static func write(_ album: Album, _ root: URL) throws {
        try JSONEncoder().encode(album).write(to: root.appendingPathComponent("album.json"), options: .atomic)
    }
    static func thumbnail(_ url: URL, size: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return scaled(source, size)
    }
    private static func scaled(_ source: CGImageSource, _ size: Int) -> CGImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                      kCGImageSourceCreateThumbnailWithTransform: true,
                                      kCGImageSourceThumbnailMaxPixelSize: size,
                                      kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
    static func save(_ data: Data, date: Date?, root: URL) throws -> Shot {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = scaled(source, 1600) else { throw Issue("Unsupported image.") }
        var taken = date
        if taken == nil, let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let value = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            taken = formatter.date(from: value)
        }
        let jpeg = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Issue("Cannot create JPEG.")
        }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(out) else { throw Issue("Cannot save preview.") }
        let id = SHA256.hash(data: jpeg as Data).map { String(format: "%02x", $0) }.joined()
        let shot = Shot(id: id, date: taken)
        if !FileManager.default.fileExists(atPath: shot.url(root).path) {
            try (jpeg as Data).write(to: shot.url(root), options: .atomic)
        }
        return shot
    }
}
