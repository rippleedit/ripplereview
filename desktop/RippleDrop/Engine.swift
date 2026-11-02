// RippleDrop engine: everything except the window.
//
// Takes an export, works out where it belongs in the RippleReview Dropbox app
// folder from its job code (SIM-20), makes the 3 Mbps review copy next to the
// export, then uploads the review copy as _PREVIEW_… and the master into the
// project's hidden _MASTERS folder with its specs beside it. Same result as
// tools/proxy.mjs, which it replaces. Nothing large is written to the Mac's
// own disk: the review copy is made beside the export (the external drive).
//
// Uses the Dropbox key the Proxy Watcher saved in ~/.ripplereview/dropbox.json.
// For tests, RR_DROPBOX_API / RR_DROPBOX_CONTENT / RR_TOKEN_FILE / RR_CHUNK_MB
// point it at a pretend Dropbox.

import CryptoKit
import Foundation

// MARK: - Settings

enum Env {
    private static let env = ProcessInfo.processInfo.environment
    static let api = env["RR_DROPBOX_API"] ?? "https://api.dropboxapi.com"
    static let content = env["RR_DROPBOX_CONTENT"] ?? "https://content.dropboxapi.com"
    static let tokenFile = URL(fileURLWithPath: env["RR_TOKEN_FILE"] ?? NSHomeDirectory() + "/.ripplereview/dropbox.json")
    // Uploads go in pieces this size (Dropbox takes up to 150 MB per piece).
    static let chunk = (Int(env["RR_CHUNK_MB"] ?? "") ?? 64) * 1024 * 1024
    static let reviewSite = "https://review.ripple-edit.com"
}

struct DropError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct NotFound: Error {}

// MARK: - Sizes and times, the way people say them

enum Say {
    static func size(_ bytes: Int64) -> String {
        bytes >= 1_000_000_000
            ? String(format: "%.1f GB", Double(bytes) / 1e9)
            : "\(max(1, Int((Double(bytes) / 1e6).rounded()))) MB"
    }

    // "42s", "3m 05s", "1h 02m"
    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(String(format: "%02d", s % 60))s" }
        return "\(s / 3600)h \(String(format: "%02d", (s / 60) % 60))m"
    }
}

// MARK: - What the export is

struct Specs: Equatable {
    var width: Int?
    var height: Int?
    var fps: Double?
    var bitrate: Int64?
    var size: Int64?
    var duration: Double?
    var codec: String?

    // "4K · 24fps · 2.3 GB", as on the Download Master button.
    var summary: String {
        let long = max(width ?? 0, height ?? 0)
        let resolution = long >= 7680 ? "8K" : long >= 5760 ? "6K" : long >= 3840 ? "4K" : long >= 2560 ? "1440p"
            : long >= 1920 ? "1080p" : long >= 1280 ? "720p" : long > 0 ? "\(min(width ?? 0, height ?? 0))p" : ""
        let rate = fps.map { f -> String in
            let r = (f * 1000).rounded() / 1000
            return r == r.rounded() ? "\(Int(r))fps" : "\(r)fps"
        } ?? ""
        return [resolution, rate, size.map(Say.size) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // The .json saved beside the master, read by the Download Master button.
    func json(file: String) -> Data {
        var out: [String: Any] = ["file": file]
        if let width { out["width"] = width }
        if let height { out["height"] = height }
        if let fps { out["fps"] = fps }
        if let bitrate { out["bitrate"] = bitrate }
        if let size { out["size"] = size }
        if let duration { out["duration"] = duration }
        if let codec { out["codec"] = codec }
        let data = (try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        return data + Data("\n".utf8)
    }
}

enum Tools {
    static func find(_ name: String) -> String? {
        ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
            .map { "\($0)/\(name)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // Reads the export. No duration means it can't be read (yet): usually it is
    // still being exported or copied.
    static func probe(_ file: URL) async throws -> Specs? {
        guard let ffprobe = find("ffprobe") else { throw DropError("ffprobe isn't installed (it comes with ffmpeg).") }
        let data = try await capture(ffprobe, [
            "-v", "error", "-select_streams", "v:0",
            "-show_entries", "stream=codec_name,width,height,avg_frame_rate,r_frame_rate:format=duration,size,bit_rate",
            "-of", "json", file.path,
        ])
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let video = (root["streams"] as? [[String: Any]])?.first ?? [:]
        let format = root["format"] as? [String: Any] ?? [:]
        func rate(_ text: Any?) -> Double {
            let parts = String(describing: text ?? "").split(separator: "/").compactMap { Double($0) }
            return parts.count == 2 && parts[1] > 0 ? parts[0] / parts[1] : 0
        }
        func number(_ value: Any?) -> Double? { Double(String(describing: value ?? "")) }
        guard let duration = number(format["duration"]), duration > 0 else { return nil }
        let fps = rate(video["avg_frame_rate"]) > 0 ? rate(video["avg_frame_rate"]) : rate(video["r_frame_rate"])
        return Specs(
            width: video["width"] as? Int,
            height: video["height"] as? Int,
            fps: fps > 0 ? (fps * 1000).rounded() / 1000 : nil,
            bitrate: number(format["bit_rate"]).map { Int64($0) },
            size: number(format["size"]).map { Int64($0) },
            duration: (duration * 100).rounded() / 100,
            codec: video["codec_name"] as? String
        )
    }

    static func capture(_ path: String, _ args: [String]) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = args
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { _ in
                continuation.resume(returning: output.fileHandleForReading.readDataToEndOfFile())
            }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
    }
}

// MARK: - Naming (the convention RippleReview is built around)

enum Naming {
    private static let job = try! NSRegularExpression(pattern: "^([A-Za-z]{2,4})[-_ ]?(\\d{1,3})$")
    private static let versionPattern = try! NSRegularExpression(pattern: "[\\s._-]*v(?:ersion)?[\\s._-]*(\\d{1,3})$", options: .caseInsensitive)
    // Cut markers look like job codes (SF-01); they are never the job.
    private static let markers: Set<String> = ["sf", "lf", "tr", "reel", "promo", "bts", "teaser", "v"]
    private static let cuts: [String: String] = [
        "lf": "Long form", "film": "Long form", "tr": "Trailer", "trailer": "Trailer", "teaser": "Teaser",
        "sf": "Short", "short": "Short", "reel": "Reel", "promo": "Promo", "bts": "Behind the scenes",
    ]

    static func stem(_ name: String) -> String { (name as NSString).deletingPathExtension }

    static func pieces(_ name: String) -> [String] {
        stem(name).split(whereSeparator: { $0 == "_" || $0 == " " }).map(String.init)
    }

    private static func match(_ part: String) -> (String, Int)? {
        let range = NSRange(part.startIndex..., in: part)
        guard let m = job.firstMatch(in: part, range: range),
              let letters = Range(m.range(at: 1), in: part), let digits = Range(m.range(at: 2), in: part),
              let number = Int(part[digits]) else { return nil }
        return (String(part[letters]).uppercased(), number)
    }

    // "SIM-20" from SIM-20_Title_LF_v1.mp4, SIM20_…, or the folder "SIM-20 - Title".
    static func jobCode(_ name: String) -> String? {
        for part in pieces(name) {
            if let (letters, number) = match(part), !markers.contains(letters.lowercased()) { return "\(letters)-\(number)" }
        }
        return nil
    }

    static func letters(_ code: String) -> String { String(code.split(separator: "-").first ?? "") }

    static func version(_ name: String) -> Int? {
        let s = stem(name)
        guard let m = versionPattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return Int(s[r])
    }

    // v01, v02 ... v10, as RippleReview shows them, whether the file says v1 or v01.
    static func versionLabel(_ n: Int) -> String { String(format: "v%02d", n) }

    static func previewName(_ name: String) -> String {
        let s = stem(name)
        return (s.lowercased().hasPrefix("_preview_") ? s : "_PREVIEW_\(s)") + ".mp4"
    }

    static func masterName(_ name: String) -> String {
        name.lowercased().hasPrefix("_preview_") ? String(name.dropFirst("_preview_".count)) : name
    }

    private static func isNoise(_ part: String) -> Bool {
        let word = part.split(separator: "-").first.map { $0.lowercased() } ?? ""
        return cuts[word] != nil || ["final", "rough", "vsl"].contains(word)
            || part.range(of: "^v\\d{1,3}$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    // Which cut it is, as RippleReview shows it: "Long form", "Short 01", or for
    // VSL projects the piece ("Main VSL").
    static func cut(_ name: String) -> String {
        let parts = pieces(name).filter { $0.lowercased() != "_preview_" && $0.lowercased() != "preview" }
        if let vsl = parts.firstIndex(where: { $0.lowercased() == "vsl" }) {
            let piece = parts[(vsl + 1)...]
                .filter { !["rough"].contains($0.lowercased()) && $0.range(of: "^v\\d{1,3}$", options: [.regularExpression, .caseInsensitive]) == nil }
                .flatMap { $0.split(separator: "-").map(String.init) }
                .joined(separator: " ")
            let rough = parts.contains { $0.lowercased() == "rough" }
            return (piece.isEmpty ? "VSL" : piece) + (rough ? " (rough cut)" : "")
        }
        for part in parts {
            let words = part.split(separator: "-").map(String.init)
            for (i, word) in words.enumerated() {
                guard let label = cuts[word.lowercased()] else { continue }
                if let next = words.dropFirst(i + 1).first, let n = Int(next) { return "\(label) \(String(format: "%02d", n))" }
                return label
            }
        }
        return "Video"
    }

    // A starting point for a new project's name: the words after the job code,
    // before any cut marker. SIM-20_Lil-Baby-Breakdown_LF_v1 → "Lil Baby Breakdown".
    static func title(_ name: String) -> String {
        let parts = pieces(name).filter { $0.lowercased() != "_preview_" && $0.lowercased() != "preview" }
        guard let at = parts.firstIndex(where: { jobCode($0) != nil }) else { return "New project" }
        if parts.dropFirst(at + 1).first?.lowercased() == "vsl" { return "VSL" }
        let words = parts.dropFirst(at + 1).prefix { !isNoise($0) }
        let title = words.joined(separator: " ").replacingOccurrences(of: "-", with: " ")
            .split(separator: " ").joined(separator: " ")
        return title.isEmpty ? "New project" : title
    }

    // What the RippleReview app puts in its address bar for a project.
    static func reviewLink(client: String, project: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.!~*'()"))
        let enc = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }
        return URL(string: "\(Env.reviewSite)/#/c/\(enc(client))/p/\(enc(project))")!
    }
}

// MARK: - Dropbox

struct Credentials: Codable {
    var app_key: String
    var refresh_token: String
}

final class SentDelegate: NSObject, URLSessionTaskDelegate {
    let onSent: ((Int64) -> Void)?
    init(_ onSent: ((Int64) -> Void)?) { self.onSent = onSent }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        onSent?(totalBytesSent)
    }
}

actor Dropbox {
    static func saved() -> Credentials? {
        guard let data = try? Data(contentsOf: Env.tokenFile) else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    private var token = ""
    private var expires = Date.distantPast

    private static func form(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
    }

    private func accessToken() async throws -> String {
        if !token.isEmpty && Date() < expires.addingTimeInterval(-60) { return token }
        guard let saved = Dropbox.saved() else { throw DropError("RippleDrop isn't connected to Dropbox yet.") }
        var request = URLRequest(url: URL(string: "\(Env.api)/oauth2/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Dropbox.form(["grant_type": "refresh_token", "refresh_token": saved.refresh_token, "client_id": saved.app_key])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = body["access_token"] as? String else {
            throw DropError("Dropbox didn't accept RippleDrop's key. Use RippleDrop → Connect Dropbox… to reconnect.")
        }
        token = value
        expires = Date().addingTimeInterval((body["expires_in"] as? Double) ?? 14_400)
        return value
    }

    // Dropbox-API-Arg travels as a header, so anything beyond plain ASCII is escaped.
    private static func header(_ value: Any) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])) ?? Data("null".utf8)
        var out = ""
        for unit in String(decoding: data, as: UTF8.self).utf16 {
            out += unit < 0x7F ? String(UnicodeScalar(UInt8(unit))) : String(format: "\\u%04x", unit)
        }
        return out
    }

    // One Dropbox call: JSON in, or bytes in with the arguments in a header.
    // A dropped connection or a busy Dropbox is retried a few times.
    @discardableResult
    func call(_ endpoint: String, _ args: Any?, host: String = Env.api, body: Data? = nil,
              onSent: ((Int64) -> Void)? = nil) async throws -> Any? {
        for attempt in 1...4 {
            try Task.checkCancellation()
            var request = URLRequest(url: URL(string: "\(host)/2/\(endpoint)")!)
            request.httpMethod = "POST"
            request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
            do {
                let data: Data
                let response: URLResponse
                if let body {
                    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                    request.setValue(Dropbox.header(args ?? NSNull()), forHTTPHeaderField: "Dropbox-API-Arg")
                    (data, response) = try await URLSession.shared.upload(for: request, from: body, delegate: SentDelegate(onSent))
                } else {
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONSerialization.data(withJSONObject: args ?? NSNull(), options: [.fragmentsAllowed])
                    (data, response) = try await URLSession.shared.data(for: request)
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 200 {
                    return data.isEmpty ? nil : try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                }
                let text = String(decoding: data, as: UTF8.self)
                if status == 401 { token = "" }
                if status == 409 && text.contains("not_found") { throw NotFound() }
                guard status == 401 || status == 429 || status >= 500, attempt < 4 else {
                    throw DropError("Dropbox said: \(text.prefix(160))")
                }
                let wait = Double((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? Double(attempt * 3)
                try await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            } catch let error as URLError {
                try Task.checkCancellation()
                if attempt == 4 { throw DropError("Couldn't reach Dropbox (\(error.localizedDescription)).") }
                try await Task.sleep(nanoseconds: UInt64(attempt) * 3_000_000_000)
            }
        }
        throw DropError("Dropbox didn't answer.")
    }

    func entries(_ path: String) async throws -> [[String: Any]] {
        var page = try await call("files/list_folder", ["path": path, "limit": 2000]) as? [String: Any] ?? [:]
        var all = page["entries"] as? [[String: Any]] ?? []
        while page["has_more"] as? Bool == true {
            page = try await call("files/list_folder/continue", ["cursor": page["cursor"] as? String ?? ""]) as? [String: Any] ?? [:]
            all += page["entries"] as? [[String: Any]] ?? []
        }
        return all
    }

    private func folders(_ path: String) async throws -> [[String: Any]] {
        try await entries(path).filter {
            ($0[".tag"] as? String) == "folder" && !((($0["name"] as? String) ?? ".").hasPrefix(".") || (($0["name"] as? String) ?? "_").hasPrefix("_"))
        }
    }

    // Every client folder, and every project folder inside them.
    func library() async throws -> (clients: [String], projects: [Project]) {
        var clients: [String] = []
        var projects: [Project] = []
        for client in try await folders("") {
            let name = client["name"] as? String ?? ""
            clients.append(name)
            for project in try await folders(client["path_lower"] as? String ?? "/\(name.lowercased())") {
                projects.append(Project(client: name, name: project["name"] as? String ?? ""))
            }
        }
        return (clients.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }, projects)
    }

    func fileNames(in path: String) async throws -> Set<String> {
        do {
            return Set(try await entries(path).compactMap { ($0[".tag"] as? String) == "file" ? ($0["name"] as? String)?.lowercased() : nil })
        } catch is NotFound {
            return []
        }
    }

    func upload(data: Data, to path: String) async throws {
        try await call("files/upload", ["path": path, "mode": "overwrite", "mute": true], host: Env.content, body: data)
    }

    // Straight from the drive to Dropbox, in pieces, so a file of any size works.
    // `progress` hears how many bytes of this file are up. A file of the same name is replaced.
    func upload(file: URL, to path: String, progress: @escaping (Int64) -> Void) async throws {
        let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let chunk = Int64(Env.chunk)
        func piece(_ offset: Int64) throws -> Data {
            try handle.seek(toOffset: UInt64(offset))
            return try handle.read(upToCount: Int(min(chunk, size - offset))) ?? Data()
        }
        let commit: [String: Any] = ["path": path, "mode": "overwrite", "mute": true]
        if size <= chunk {
            try await call("files/upload", commit, host: Env.content, body: try piece(0)) { progress($0) }
            return
        }
        let first = try piece(0)
        let started = try await call("files/upload_session/start", ["close": false], host: Env.content, body: first) { progress($0) }
        guard let session = (started as? [String: Any])?["session_id"] as? String else { throw DropError("Dropbox didn't start the upload.") }
        var offset = Int64(first.count)
        while size - offset > chunk {
            let data = try piece(offset)
            let base = offset
            try await call("files/upload_session/append_v2", ["cursor": ["session_id": session, "offset": offset], "close": false],
                           host: Env.content, body: data) { progress(base + $0) }
            offset += Int64(data.count)
        }
        let base = offset
        try await call("files/upload_session/finish", ["cursor": ["session_id": session, "offset": offset], "commit": commit],
                       host: Env.content, body: try piece(offset)) { progress(base + $0) }
    }
}

// Connecting once: Dropbox's sign-in in the browser, then the code pasted back
// (the same steps as setup/dropbox-token.mjs). The key is kept in the home folder.
enum Connect {
    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func start(appKey: String) -> (url: URL, verifier: String) {
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64url(Data(bytes))
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        var url = URLComponents(string: "https://www.dropbox.com/oauth2/authorize")!
        url.queryItems = [
            URLQueryItem(name: "client_id", value: appKey), URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "token_access_type", value: "offline"), URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        return (url.url!, verifier)
    }

    static func finish(appKey: String, code: String, verifier: String) async throws {
        var request = URLRequest(url: URL(string: "\(Env.api)/oauth2/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let fields = ["grant_type": "authorization_code", "code": code, "client_id": appKey, "code_verifier": verifier]
        request.httpBody = Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
        let (data, _) = try await URLSession.shared.data(for: request)
        let body = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard let refresh = body["refresh_token"] as? String else {
            throw DropError("Dropbox said no (\(body["error_description"] as? String ?? "unknown")). Try again with the newest code.")
        }
        let folder = Env.tokenFile.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let saved = try JSONEncoder().encode(Credentials(app_key: appKey, refresh_token: refresh))
        try saved.write(to: Env.tokenFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Env.tokenFile.path)
    }
}

// MARK: - Where an export goes

struct Project: Hashable {
    let client: String
    let name: String
}

struct Plan: Identifiable {
    let id = UUID()
    let file: URL
    let specs: Specs
    let code: String
    var client: String
    var project: String            // the folder, "SIM-20 - Lil Baby Breakdown"
    let isNewProject: Bool
    let suggestedClients: [String] // clients that already use these letters (new projects)
    let allClients: [String]
    var replacing: Bool            // this exact version is already up

    var name: String { file.lastPathComponent }
    var version: Int? { Naming.version(name) }
    var cut: String { Naming.cut(name) }
    var previewName: String { Naming.previewName(name) }
    var masterName: String { Naming.masterName(name) }
    var projectPath: String { "/\(client)/\(project)" }
    var projectTitle: String {
        let title = project.replacingOccurrences(of: code, with: "").trimmingCharacters(in: CharacterSet(charactersIn: " -–_"))
        return title.isEmpty ? project : title
    }
    var reviewLink: URL { Naming.reviewLink(client: client, project: project) }
}

enum Planner {
    static let videoTypes: Set<String> = ["mp4", "m4v", "mov", "mkv", "avi", "mxf", "webm"]

    static func plan(for file: URL, dropbox: Dropbox) async throws -> Plan {
        let name = file.lastPathComponent
        guard videoTypes.contains(file.pathExtension.lowercased()) else { throw DropError("\(name) isn't a video file.") }
        guard let code = Naming.jobCode(name) else {
            throw DropError("There's no job code in “\(name)”. Name it like SIM-20_Title_LF_v1.mp4.")
        }
        guard let specs = try await Tools.probe(file) else {
            throw DropError("“\(name)” can't be read. If it's still exporting or copying, drop it again when it's finished.")
        }
        let (clients, projects) = try await dropbox.library()
        let matches = projects.filter { Naming.jobCode($0.name) == code }
        if matches.count > 1 {
            throw DropError("\(code) matches \(matches.count) project folders in Dropbox (\(matches.map(\.name).joined(separator: ", "))). Keep one.")
        }
        if let project = matches.first {
            let existing = try await dropbox.fileNames(in: "/\(project.client)/\(project.name)")
            return Plan(file: file, specs: specs, code: code, client: project.client, project: project.name, isNewProject: false,
                        suggestedClients: [project.client], allClients: clients,
                        replacing: existing.contains(Naming.previewName(name).lowercased()))
        }
        // A new project: the client is whoever already uses these letters.
        let letters = Naming.letters(code)
        let owners = Array(Set(projects.filter { Naming.jobCode($0.name).map(Naming.letters) == letters }.map(\.client))).sorted()
        return Plan(file: file, specs: specs, code: code, client: owners.first ?? "", project: "\(code) - \(Naming.title(name))",
                    isNewProject: true, suggestedClients: owners, allClients: clients, replacing: false)
    }
}

// MARK: - Making the review copy

// What ffmpeg says while it works, read on two background queues at once, so
// kept behind a lock.
final class FFmpegReport: @unchecked Sendable {
    private let lock = NSLock()
    private let duration: Double
    private var pending = ""
    private var at = 0.0
    private var speed: String?
    private var errors = ""

    init(duration: Double) { self.duration = duration }

    // ffmpeg's -progress lines in; (fraction done, speed) out, once per report.
    func read(_ text: String) -> [(Double, String?)] {
        lock.lock()
        defer { lock.unlock() }
        pending += text
        var lines = pending.components(separatedBy: "\n")
        pending = lines.removeLast()
        var out: [(Double, String?)] = []
        for line in lines {
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2 else { continue }
            switch pair[0] {
            case "out_time_us", "out_time_ms": if let us = Double(pair[1]) { at = us / 1e6 }
            case "speed": if pair[1] != "N/A" { speed = pair[1] }
            case "progress": out.append((min(1, at / duration), speed))
            default: break
            }
        }
        return out
    }

    func complain(_ text: String) {
        lock.lock()
        errors += text
        lock.unlock()
    }

    var lastWords: String {
        lock.lock()
        defer { lock.unlock() }
        return errors.split(separator: "\n").suffix(2).joined(separator: " ")
    }
}

final class Encoder {
    // Same review copy as before: 3 Mbit/s at up to 1080p, a keyframe every
    // second so scrubbing lands where you expect, AAC 256k, web-ready.
    func run(source: URL, out: URL, specs: Specs, progress: @escaping (Double, String?) -> Void) async throws {
        guard let ffmpeg = Tools.find("ffmpeg") else { throw DropError("ffmpeg isn't installed.") }
        let vertical = (specs.height ?? 0) > (specs.width ?? 0)
        let scale = vertical ? "scale=-2:'min(1080,ih)'" : "scale='min(1920,iw)':-2"
        let keyframes = String(max(1, Int((specs.fps ?? 25).rounded())))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = [
            "-hide_banner", "-loglevel", "error", "-nostats", "-progress", "pipe:1", "-y", "-i", source.path,
            "-vf", scale,
            "-c:v", "libx264", "-profile:v", "high", "-preset", "medium",
            "-b:v", "3M", "-maxrate", "4.5M", "-bufsize", "12M",
            "-g", keyframes, "-keyint_min", keyframes, "-sc_threshold", "0",
            "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "256k", "-ar", "48000",
            "-movflags", "+faststart",
            out.path,
        ]
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let report = FFmpegReport(duration: max(specs.duration ?? 1, 0.01))
        // ffmpeg reports about twice a second: how far into the film it is, and how fast.
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            for (fraction, speed) in report.read(String(decoding: data, as: UTF8.self)) { progress(fraction, speed) }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            report.complain(String(decoding: handle.availableData, as: UTF8.self))
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { finished in
                    output.fileHandleForReading.readabilityHandler = nil
                    errors.fileHandleForReading.readabilityHandler = nil
                    if finished.terminationStatus == 0 {
                        continuation.resume()
                    } else if finished.terminationReason == .uncaughtSignal {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        let last = report.lastWords
                        continuation.resume(throwing: DropError("Making the review copy failed: \(last.isEmpty ? "ffmpeg stopped" : last)"))
                    }
                }
                do { try process.run() } catch { continuation.resume(throwing: error) }
            }
        } onCancel: {
            process.terminate()
        }
    }
}

// MARK: - The whole job

enum Event {
    case encoding(Double, String?)   // fraction, ffmpeg's speed ("1.6x")
    case encoded(Int64)              // review copy size
    case uploading(Int64, Int64)     // bytes up, bytes in all
    case uploaded
}

enum Pipeline {
    // Beside the export (on the drive), so nothing big lands on the Mac's own
    // disk; the Mac's temporary folder only if that folder can't be written.
    static func workFile(for source: URL) -> URL {
        let name = ".rippledrop-\(UUID().uuidString.prefix(8)).mp4"
        let folder = source.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: folder.path)
            ? folder.appendingPathComponent(name)
            : FileManager.default.temporaryDirectory.appendingPathComponent(name)
    }

    static func run(_ plan: Plan, dropbox: Dropbox, encoder: Encoder, report: @escaping (Event) -> Void) async throws {
        let work = workFile(for: plan.file)
        defer { try? FileManager.default.removeItem(at: work) }

        try await encoder.run(source: plan.file, out: work, specs: plan.specs) { report(.encoding($0, $1)) }
        let previewSize = (try FileManager.default.attributesOfItem(atPath: work.path)[.size] as? NSNumber)?.int64Value ?? 0
        let masterSize = (try FileManager.default.attributesOfItem(atPath: plan.file.path)[.size] as? NSNumber)?.int64Value ?? 0
        report(.encoded(previewSize))

        let total = previewSize + masterSize
        report(.uploading(0, total))
        try await dropbox.upload(file: work, to: "\(plan.projectPath)/\(plan.previewName)") { report(.uploading($0, total)) }
        let stem = Naming.stem(plan.masterName)
        try await dropbox.upload(data: plan.specs.json(file: plan.masterName), to: "\(plan.projectPath)/_MASTERS/\(stem).json")
        try await dropbox.upload(file: plan.file, to: "\(plan.projectPath)/_MASTERS/\(plan.masterName)") {
            report(.uploading(previewSize + $0, total))
        }
        report(.uploaded)
    }
}
