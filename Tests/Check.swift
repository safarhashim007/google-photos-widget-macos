import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

final class Stub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let body: String
        if url.host == "photospicker.googleapis.com" {
            precondition(url.query!.contains("sessionId=test"))
            if url.query!.contains("pageToken=second") {
                body = #"{"mediaItems":[{"type":"VIDEO","mediaFile":{"baseUrl":"https://example.com/no"}}]}"#
            } else {
                body = #"{"mediaItems":[{"type":"PHOTO","createTime":"2020-01-01T12:00:00.000Z","mediaFile":{"baseUrl":"https://lh3.googleusercontent.com/file"}}],"nextPageToken":"second"}"#
            }
        } else {
            precondition(url.absoluteString == "https://lh3.googleusercontent.com/file=w1600-h1600")
            body = "bytes"
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct Check {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Store.prepare(root)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12))!
        let old = Calendar.current.date(byAdding: .year, value: -2, to: now)!
        let first = Shot(id: "a", date: old)
        let second = Shot(id: "b", date: now)
        let unknown = Shot(id: "c", date: nil)
        var album = Album()
        precondition(album.current(now) == nil)
        album.shots = [first, second, unknown]
        album.anchor = now
        album.rotation = .ordered
        precondition(album.current(now.addingTimeInterval(3599)) == first)
        precondition(album.current(now.addingTimeInterval(3600)) == second)
        precondition(album.current(now.addingTimeInterval(10800)) == first)
        album.rotation = .memory
        precondition(album.matching(now) == [first])
        precondition(album.matching(now.addingTimeInterval(86400)).count == 3)
        album.minutes = 360
        let dates = album.timeline(from: now.addingTimeInterval(1))
        precondition(dates == dates.sorted() && Set(dates).count == dates.count)
        album.rotation = .random
        album.select(second, at: now)
        precondition(album.current(now) == second)
        let cycle = album.timeline(from: now).prefix(3).compactMap { album.current($0) }
        precondition(Set(cycle).count == 3)
        try Store.write(album, root)
        let restored = try Store.read(root)
        precondition(restored.shots == album.shots && restored.current(now) == second)
        print("PASS rotation, wraparound, anniversaries, fallback, scheduling, shuffle and persistence")
        let ctx = CGContext(data: nil, width: 2400, height: 1200, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let samples = ProcessInfo.processInfo.environment["DAYFRAME_FIXTURES"].map { URL(fileURLWithPath: $0) }
        for i in 0...1 {
            let output = NSMutableData()
            let dest = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)!
            ctx.setFillColor(red: i == 0 ? 0.3 : 0.65, green: 0.4, blue: 0.52, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1200))
            ctx.setFillColor(red: 1, green: 0.76, blue: 0.48, alpha: 1)
            ctx.fillEllipse(in: CGRect(x: 600 + 800 * i, y: 440, width: 420, height: 420))
            let exif = [kCGImagePropertyExifDateTimeOriginal: "202\(i):01:01 12:00:00"]
            CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImagePropertyExifDictionary:exif] as CFDictionary)
            precondition(CGImageDestinationFinalize(dest))
            if let samples { try (output as Data).write(to: samples.appendingPathComponent("Sample\(i).jpg")) }
            let shot = try Store.save(output as Data, date: nil, root: root)
            let again = try Store.save(output as Data, date: nil, root: root)
            precondition(shot == again && shot.date != nil)
            let image = Store.thumbnail(shot.url(root), size: 2000)!
            precondition(image.width == 1600 && image.height == 800)
        }
        do { _ = try Store.save(Data(), date: nil, root: root); fatalError("accepted bad image") }
        catch is Issue {}
        print("PASS preview scaling, EXIF, duplicate detection and invalid files")
        precondition(Callback.query("GET /?state=ok&code=a%2Fb HTTP/1.1\r\n", expected: "ok")?.last?.value == "a/b")
        precondition(Callback.query("GET /?state=no&code=1 HTTP/1.1", expected: "ok") == nil)
        precondition(Callback.query("GET /?state=ok&state=x HTTP/1.1", expected: "ok") == nil)
        precondition(!GooglePicker.trusted(URL(string: "https://evilgoogleusercontent.com")!, domain: "googleusercontent.com"))
        precondition(PickerSession.seconds("2.25s", fallback: 5) == 2.25)
        precondition(PickerSession.seconds("0s", fallback: 5) == 0)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        var count = 0
        let ignored = try await GooglePicker(network: URLSession(configuration: config)).download("test", progress: { _ in }) { data, date in
            precondition(data == Data("bytes".utf8) && date != nil)
            count += 1
        }
        precondition(count == 1 && ignored == 1)
        print("PASS OAuth callback checks, timing, host validation, mock Google pagination and video exclusion")
    }
}
