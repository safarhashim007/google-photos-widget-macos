import AppKit
import CryptoKit
import Network

struct GoogleClient: Decodable {
    struct Desktop: Decodable {
        let client_id: String
        let client_secret: String?
    }
    let installed: Desktop
    static func load(_ url: URL) throws -> Desktop {
        guard let config = try? JSONDecoder().decode(Self.self, from: Data(contentsOf: url)),
              config.installed.client_id.hasSuffix(".apps.googleusercontent.com") else {
            throw Issue("Choose the OAuth JSON for a Google Cloud Desktop app.")
        }
        return config.installed
    }
}
private extension Data {
    var web64: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
private func fields(_ values: [String: String]) -> String {
    var c = URLComponents()
    c.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
    return (c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
}
@MainActor final class Callback {
    private let state = UUID().uuidString
    private var failure: Issue?
    private var result: String?
    private var port: UInt16?
    static func query(_ request: String, expected: String) -> [URLQueryItem]? {
        let parts = request.components(separatedBy: "\r\n")[0].split(separator: " ")
        guard parts.count == 3, parts[0] == "GET", parts[1].hasPrefix("/?"),
              let items = URLComponents(string: String(parts[1]))?.queryItems,
              items.filter({ $0.name == "state" }).count == 1,
              items.first(where: { $0.name == "state" })?.value == expected else { return nil }
        return items
    }
    private func receive(_ conn: NWConnection, pending: Data = Data()) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, done, error in
            Task { @MainActor in
                var bytes = pending
                if let data { bytes.append(data) }
                guard bytes.count <= 32768, error == nil else { conn.cancel(); return }
                let raw = String(decoding: bytes, as: UTF8.self)
                guard raw.contains("\r\n\r\n") else {
                    if done { conn.cancel() } else { self.receive(conn, pending: bytes) }
                    return
                }
                let args = Self.query(raw, expected: self.state)
                let code = args?.first(where: { $0.name == "code" })?.value
                let valid = args != nil && code?.isEmpty == false
                let message = valid ? "Return to Dayframe to select your photos. You can close this tab." : "Sign-in was not completed. Return to Dayframe."
                let response = "HTTP/1.1 \(valid ? "200 OK" : "400 Bad Request")\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n" + message
                conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in conn.cancel() })
                if valid { self.result = code }
                else if args != nil { self.failure = Issue("Google sign-in was cancelled.") }
            }
        }
    }
    func authorize(_ client: GoogleClient.Desktop, verifier: String) async throws -> (String, String) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: parameters)
        server.stateUpdateHandler = { [weak self, weak server] state in
            Task { @MainActor in
                switch state {
                case .ready: self?.port = server?.port?.rawValue
                case .failed: self?.failure = Issue("Could not start local sign-in.")
                default: break
                }
            }
        }
        server.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                connection.start(queue: .main)
                self?.receive(connection)
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { connection.cancel() }
            }
        }
        server.start(queue: .main)
        defer { server.cancel() }
        for _ in 0..<100 where port == nil && failure == nil { try await Task.sleep(for: .milliseconds(50)) }
        guard let port else { throw Issue("Could not open a loopback port for Google sign-in.") }
        let redirect = "http://127.0.0.1:\(port)/"
        let params = fields(["client_id": client.client_id, "redirect_uri": redirect, "response_type": "code",
                             "scope": "https://www.googleapis.com/auth/photospicker.mediaitems.readonly",
                             "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).web64,
                             "code_challenge_method": "S256", "state": state, "access_type": "online"])
        guard let url = URL(string: "https://accounts.google.com/o/oauth2/v2/auth?" + params),
              NSWorkspace.shared.open(url) else { throw Issue("Could not launch the browser.") }
        for _ in 0..<1500 {
            if let failure { throw failure }
            if let result { return (result, redirect) }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw Issue("Sign-in timed out. Please try again.")
    }
}

struct PickerSession: Decodable {
    struct Timing: Decodable { var pollInterval: String?; var timeoutIn: String? }
    let id: String
    var mediaItemsSet: Bool?
    var pickerUri: URL?
    var pollingConfig: Timing?
    static func seconds(_ duration: String?, fallback: Double) -> Double {
        guard let duration, duration.hasSuffix("s"), let n = Double(duration.dropLast()), n.isFinite, n >= 0 else { return fallback }
        return n
    }
}
struct Page: Decodable {
    struct Item: Decodable {
        struct File: Decodable { let baseUrl: String }
        let type: String
        let createTime: String?
        let mediaFile: File
        var date: Date? {
            guard let createTime else { return nil }
            let formatter = ISO8601DateFormatter()
            if let date = formatter.date(from: createTime) { return date }
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: createTime)
        }
    }
    var mediaItems: [Item]?
    var nextPageToken: String?
}

@MainActor final class GooglePicker {
    private var token: String?
    private let api = "https://photospicker.googleapis.com/v1/"
    private let network: URLSession
    init(network: URLSession = URLSession(configuration: .ephemeral)) { self.network = network }
    static func trusted(_ url: URL, domain: String) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased(), url.user == nil, url.port == nil else { return false }
        return host == domain || host.hasSuffix("." + domain)
    }
    private func send(_ address: String, method: String = "GET", body: String? = nil, form: Bool = false) async throws -> Data {
        guard let url = URL(string: address),
              Self.trusted(url, domain: "googleapis.com") || Self.trusted(url, domain: "googleusercontent.com") else {
            throw Issue("Unexpected Google Photos address.")
        }
        var req = URLRequest(url: url, timeoutInterval: 45)
        req.httpMethod = method
        if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue(form ? "application/x-www-form-urlencoded" : "application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data(body.utf8)
        }
        let (data, response) = try await network.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            switch status {
            case 401: throw Issue("Google access expired. Sign in again.")
            case 403: throw Issue("Google denied access. Check the Picker API and OAuth test users.")
            case 429: throw Issue("Google rate limit reached. Try again later.")
            default: throw Issue("Google returned HTTP \(status). Check your Desktop app configuration and try again.")
            }
        }
        return data
    }
    func run(client: GoogleClient.Desktop, progress: (String) -> Void,
             accept: (Data, Date?) async throws -> Void) async throws -> Int {
        struct Token: Decodable { let access_token: String }
        progress("Sign in using your browser…")
        let verifier = Data((0..<48).map { _ in UInt8.random(in: 0...255) }).web64
        let callback = Callback()
        defer { withExtendedLifetime(callback) {} }
        let (code, redirect) = try await callback.authorize(client, verifier: verifier)
        var payload = ["client_id": client.client_id, "code": code, "code_verifier": verifier,
                       "redirect_uri": redirect, "grant_type": "authorization_code"]
        if let secret = client.client_secret { payload["client_secret"] = secret }
        let bytes = try await send("https://oauth2.googleapis.com/token", method: "POST", body: fields(payload), form: true)
        token = try JSONDecoder().decode(Token.self, from: bytes).access_token
        defer { token = nil }
        let reply = try await send(api + "sessions", method: "POST", body: #"{"pickingConfig":{"maxItemCount":"250"}}"#)
        var session = try JSONDecoder().decode(PickerSession.self, from: reply)
        let address = api + "sessions/" + session.id
        guard let picker = session.pickerUri, Self.trusted(picker, domain: "google.com"),
              NSWorkspace.shared.open(picker) else { throw Issue("Could not open the Google Photos picker.") }
        progress("Choose photos in your browser, then click Done.")
        do {
            var deadline = Date().addingTimeInterval(1800)
            while session.mediaItemsSet != true {
                let delay = max(1, PickerSession.seconds(session.pollingConfig?.pollInterval, fallback: 4))
                let timeout = PickerSession.seconds(session.pollingConfig?.timeoutIn, fallback: 1800)
                deadline = min(deadline, Date().addingTimeInterval(timeout))
                guard Date().addingTimeInterval(delay) < deadline else { throw Issue("Selection timed out. Try again.") }
                try await Task.sleep(for: .seconds(delay))
                session = try JSONDecoder().decode(PickerSession.self, from: await send(address))
            }
            let skipped = try await download(session.id, progress: progress, accept: accept)
            _ = try? await send(address, method: "DELETE")
            return skipped
        } catch {
            let cleanup = Task { try? await self.send(address, method: "DELETE") }
            _ = await cleanup.value
            throw error
        }
    }
    func download(_ id: String, progress: (String) -> Void, accept: (Data, Date?) async throws -> Void) async throws -> Int {
        var query = ["sessionId": id, "pageSize": "100"]
        var items: [Page.Item] = []
        repeat {
            try Task.checkCancellation()
            let page = try JSONDecoder().decode(Page.self, from: await send(api + "mediaItems?" + fields(query)))
            items += page.mediaItems ?? []
            query["pageToken"] = page.nextPageToken
        } while query["pageToken"]?.isEmpty == false
        var skipped = 0
        for (i, item) in items.enumerated() {
            try Task.checkCancellation()
            guard item.type == "PHOTO" else { skipped += 1; continue }
            progress("Importing \(i + 1) of \(items.count)…")
            let data = try await send(item.mediaFile.baseUrl + "=w1600-h1600")
            try await accept(data, item.date)
        }
        return skipped
    }
}
