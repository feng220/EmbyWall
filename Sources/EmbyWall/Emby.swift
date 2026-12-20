import Foundation

// MARK: - Models

struct EmbyAuthResponse: Decodable {
    let AccessToken: String?
    let User: EmbyUser?
    let ServerId: String?
}

struct EmbyUser: Decodable {
    let Id: String
    let Name: String?
}

struct EmbyItemsResponse: Decodable {
    let Items: [EmbyItem]
    let TotalRecordCount: Int?
}

struct EmbyItem: Decodable, Identifiable, Hashable {
    let Id: String
    let Name: String
    let itemType: String?
    let Overview: String?
    let ProductionYear: Int?
    let CommunityRating: Double?
    let OfficialRating: String?
    let RunTimeTicks: Int64?
    let SeriesName: String?
    let SeriesId: String?
    let SeasonName: String?
    let IndexNumber: Int?
    let ParentIndexNumber: Int?
    let Container: String?
    let MediaSources: [EmbyMediaSource]?
    let UserData: EmbyUserData?
    let ImageTags: [String: String]?
    let BackdropImageTags: [String]?
    let SeriesPrimaryImageTag: String?

    enum CodingKeys: String, CodingKey {
        case Id, Name
        case itemType = "Type"
        case Overview, ProductionYear, CommunityRating, OfficialRating, RunTimeTicks
        case SeriesName, SeriesId, SeasonName, IndexNumber, ParentIndexNumber
        case Container, MediaSources, UserData, ImageTags, BackdropImageTags, SeriesPrimaryImageTag
    }

    var id: String { Id }

    var isSeries: Bool { itemType == "Series" }
    var isEpisode: Bool { itemType == "Episode" }

    var runtimeMinutes: Int? {
        guard let t = RunTimeTicks else { return nil }
        return Int(t / 600_000_000)
    }

    var playedPercentage: Double? {
        guard let p = UserData?.PlayedPercentage, p > 0 else { return nil }
        return p / 100.0
    }

    var resumeTicks: Int64 { UserData?.PlaybackPositionTicks ?? 0 }

    var displayTitle: String {
        if isEpisode {
            let s = ParentIndexNumber.map { "S\($0)" } ?? ""
            let e = IndexNumber.map { String(format: "E%02d", $0) } ?? ""
            let base = SeriesName ?? Name
            return "\(base) \(s)\(e)"
        }
        return Name
    }

    var subtitle: String {
        var parts: [String] = []
        if let y = ProductionYear { parts.append(String(y)) }
        if let r = CommunityRating { parts.append(String(format: "★ %.1f", r)) }
        if let m = runtimeMinutes { parts.append("\(m) 分钟") }
        if let c = Container { parts.append(c.uppercased()) }
        return parts.joined(separator: "  ·  ")
    }

    /// Best container guess for deciding direct play vs transcoding.
    var bestContainer: String {
        if let c = MediaSources?.first?.Container, !c.isEmpty { return c.lowercased() }
        return (Container ?? "").lowercased()
    }

    var mediaSourceId: String? { MediaSources?.first?.Id }
}

struct EmbyMediaSource: Decodable, Hashable {
    let Id: String?
    let Container: String?
    let Path: String?
}

struct EmbyUserData: Decodable, Hashable {
    let PlaybackPositionTicks: Int64?
    let PlayedPercentage: Double?
    let Played: Bool?
    let IsFavorite: Bool?
}

struct EmbyPlaybackInfo: Decodable {
    let MediaSources: [EmbyMediaSource]?
}

// MARK: - Client

enum EmbyError: LocalizedError {
    case badURL
    case http(Int, String)
    case authFailed
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "服务器地址无效"
        case .http(let code, let body):
            if code == 401 { return "用户名或密码错误" }
            return "服务器返回 \(code)" + (body.isEmpty ? "" : "：\(body.prefix(120))")
        case .authFailed: return "登录失败：服务器未返回令牌"
        case .transport(let m): return "网络错误：\(m)"
        }
    }
}

final class EmbyClient {
    static let shared = EmbyClient()

    private let session: URLSession
    private(set) var server: String = ""
    private(set) var token: String = ""
    private(set) var userId: String = ""
    private(set) var userName: String = ""
    var deviceId: String

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpAdditionalHeaders = [
            // Some Emby deployments sit behind bot protection that rejects
            // default tool user agents, so present a normal browser UA.
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        ]
        session = URLSession(configuration: cfg)

        let d = UserDefaults.standard
        if let existing = d.string(forKey: "emby.deviceId") {
            deviceId = existing
        } else {
            deviceId = "embywall-" + UUID().uuidString
            d.set(deviceId, forKey: "emby.deviceId")
        }
        server = d.string(forKey: "emby.server") ?? ""
        token = d.string(forKey: "emby.token") ?? ""
        userId = d.string(forKey: "emby.userId") ?? ""
        userName = d.string(forKey: "emby.userName") ?? ""
    }

    var isSignedIn: Bool { !server.isEmpty && !token.isEmpty && !userId.isEmpty }

    static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty { return s }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        return s
    }

    private func authHeader() -> String {
        var h = "MediaBrowser Client=\"EmbyWall\", Device=\"Mac\", DeviceId=\"\(deviceId)\", Version=\"1.0.0\""
        if !token.isEmpty { h += ", Token=\"\(token)\"" }
        return h
    }

    private func request(_ path: String,
                         query: [String: String] = [:],
                         method: String = "GET",
                         jsonBody: Data? = nil,
                         authenticated: Bool = true) throws -> URLRequest {
        let base = server.isEmpty ? "" : server
        guard var comps = URLComponents(string: base + path) else { throw EmbyError.badURL }
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        if authenticated && !token.isEmpty {
            items.append(URLQueryItem(name: "api_key", value: token))
        }
        if !items.isEmpty { comps.queryItems = items }
        guard let url = comps.url else { throw EmbyError.badURL }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(authHeader(), forHTTPHeaderField: "X-Emby-Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if authenticated && !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "X-Emby-Token")
        }
        if let b = jsonBody {
            req.httpBody = b
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    private func send<T: Decodable>(_ req: URLRequest, as type: T.Type) async throws -> T {
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw EmbyError.http(code, String(data: data, encoding: .utf8) ?? "")
            }
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw EmbyError.transport("数据解析失败")
            }
        } catch let e as EmbyError {
            throw e
        } catch {
            throw EmbyError.transport(error.localizedDescription)
        }
    }

    private func sendNoContent(_ req: URLRequest) async {
        _ = try? await session.data(for: req)
    }

    // MARK: Auth

    func signIn(server rawServer: String, username: String, password: String) async throws {
        server = Self.normalize(rawServer)
        token = ""
        let body = try JSONSerialization.data(withJSONObject: ["Username": username, "Pw": password])
        let req = try request("/Users/AuthenticateByName", method: "POST", jsonBody: body, authenticated: false)
        let res: EmbyAuthResponse = try await send(req, as: EmbyAuthResponse.self)
        guard let t = res.AccessToken, let u = res.User else { throw EmbyError.authFailed }
        token = t
        userId = u.Id
        userName = u.Name ?? username
        let d = UserDefaults.standard
        d.set(server, forKey: "emby.server")
        d.set(token, forKey: "emby.token")
        d.set(userId, forKey: "emby.userId")
        d.set(userName, forKey: "emby.userName")
    }

    func signOut() {
        token = ""; userId = ""; userName = ""
        let d = UserDefaults.standard
        d.removeObject(forKey: "emby.token")
        d.removeObject(forKey: "emby.userId")
        d.removeObject(forKey: "emby.userName")
    }

    // MARK: Library

    private static let itemFields = "Overview,ProductionYear,CommunityRating,RunTimeTicks,Container,MediaSources,SeriesName,SeasonName,IndexNumber,ParentIndexNumber,PrimaryImageAspectRatio"

    func latest(type: String, limit: Int = 18) async throws -> [EmbyItem] {
        let req = try request("/Users/\(userId)/Items/Latest", query: [
            "IncludeItemTypes": type,
            "Limit": String(limit),
            "Fields": Self.itemFields,
            "ImageTypeLimit": "1",
            "EnableImageTypes": "Primary,Backdrop",
            "GroupItems": "true"
        ])
        return try await send(req, as: [EmbyItem].self)
    }

    func resume(limit: Int = 12) async throws -> [EmbyItem] {
        let req = try request("/Users/\(userId)/Items/Resume", query: [
            "Limit": String(limit),
            "MediaTypes": "Video",
            "Fields": Self.itemFields,
            "ImageTypeLimit": "1",
            "EnableImageTypes": "Primary,Backdrop"
        ])
        let res: EmbyItemsResponse = try await send(req, as: EmbyItemsResponse.self)
        return res.Items
    }

    func randomBackdrops(limit: Int = 12) async throws -> [EmbyItem] {
        let req = try request("/Users/\(userId)/Items", query: [
            "IncludeItemTypes": "Movie,Series",
            "Recursive": "true",
            "SortBy": "Random",
            "Limit": String(limit),
            "Filters": "IsNotFolder",
            "Fields": Self.itemFields,
            "ImageTypeLimit": "1",
            "EnableImageTypes": "Backdrop,Primary"
        ])
        let res: EmbyItemsResponse = try await send(req, as: EmbyItemsResponse.self)
        return res.Items
    }

    func search(_ term: String, limit: Int = 40) async throws -> [EmbyItem] {
        let req = try request("/Users/\(userId)/Items", query: [
            "SearchTerm": term,
            "IncludeItemTypes": "Movie,Series,Episode",
            "Recursive": "true",
            "Limit": String(limit),
            "Fields": Self.itemFields,
            "ImageTypeLimit": "1",
            "EnableImageTypes": "Primary"
        ])
        let res: EmbyItemsResponse = try await send(req, as: EmbyItemsResponse.self)
        return res.Items
    }

    func item(_ id: String) async throws -> EmbyItem {
        let req = try request("/Users/\(userId)/Items/\(id)", query: ["Fields": Self.itemFields])
        return try await send(req, as: EmbyItem.self)
    }

    func seasons(seriesId: String) async throws -> [EmbyItem] {
        let req = try request("/Shows/\(seriesId)/Seasons", query: [
            "userId": userId,
            "Fields": Self.itemFields,
            "ImageTypeLimit": "1",
            "EnableImageTypes": "Primary"
        ])
        let res: EmbyItemsResponse = try await send(req, as: EmbyItemsResponse.self)
        return res.Items
    }

    func episodes(seriesId: String, seasonId: String) async throws -> [EmbyItem] {
        let req = try request("/Shows/\(seriesId)/Episodes", query: [
            "userId": userId,
            "seasonId": seasonId,
            "Fields": Self.itemFields,
            "ImageTypeLimit": "1",
            "EnableImageTypes": "Primary,Backdrop"
        ])
        let res: EmbyItemsResponse = try await send(req, as: EmbyItemsResponse.self)
        return res.Items
    }

    func toggleFavorite(_ id: String, on: Bool) async {
        guard let req = try? request("/Users/\(userId)/FavoriteItems/\(id)", method: on ? "POST" : "DELETE") else { return }
        await sendNoContent(req)
    }

    // MARK: Images

    func imageURL(_ item: EmbyItem, type: String, maxWidth: Int) -> URL? {
        // Episodes often have no primary art of their own; fall back to series.
        var id = item.Id
        var hasTag = item.ImageTags?[type] != nil
        if type == "Backdrop" { hasTag = !(item.BackdropImageTags ?? []).isEmpty }
        if !hasTag, let sid = item.SeriesId {
            id = sid
            if type == "Backdrop" {
                // series backdrop is usually present; request without tag
                hasTag = true
            } else {
                hasTag = item.SeriesPrimaryImageTag != nil
            }
        }
        if type == "Backdrop" && !hasTag {
            // fall back to primary art so the hero is never empty
            return imageURL(item, type: "Primary", maxWidth: maxWidth)
        }
        guard var comps = URLComponents(string: server + "/Items/\(id)/Images/\(type)") else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: "90"),
            URLQueryItem(name: "api_key", value: token)
        ]
        return comps.url
    }

    // MARK: Playback

    /// MP4-family containers can be handed straight to AVFoundation.
    /// Everything else (mkv, avi, ts, wmv…) goes through Emby's HLS transcoder.
    func playbackURL(for item: EmbyItem) -> (url: URL, method: String, direct: Bool) {
        let container = item.bestContainer
        let directPlayable: Set<String> = ["mp4", "mov", "m4v", "m4a"]
        if directPlayable.contains(container), let src = item.mediaSourceId {
            if var c = URLComponents(string: server + "/Videos/\(item.Id)/stream") {
                c.queryItems = [
                    URLQueryItem(name: "static", value: "true"),
                    URLQueryItem(name: "mediaSourceId", value: src),
                    URLQueryItem(name: "api_key", value: token),
                    URLQueryItem(name: "deviceId", value: deviceId)
                ]
                if let u = c.url { return (u, "DirectPlay", true) }
            }
        }
        if var c = URLComponents(string: server + "/Videos/\(item.Id)/master.m3u8") {
            c.queryItems = [
                URLQueryItem(name: "api_key", value: token),
                URLQueryItem(name: "deviceId", value: deviceId),
                URLQueryItem(name: "VideoCodec", value: "h264,hevc"),
                URLQueryItem(name: "AudioCodec", value: "aac,mp3"),
                URLQueryItem(name: "VideoBitrate", value: "12000000"),
                URLQueryItem(name: "AudioBitrate", value: "192000"),
                URLQueryItem(name: "MaxWidth", value: "1920"),
                URLQueryItem(name: "TranscodingMaxAudioChannels", value: "2"),
                URLQueryItem(name: "SegmentContainer", value: "ts"),
                URLQueryItem(name: "MinSegments", value: "1"),
                URLQueryItem(name: "BreakOnNonKeyFrames", value: "True")
            ]
            if let src = item.mediaSourceId {
                c.queryItems?.append(URLQueryItem(name: "MediaSourceId", value: src))
            }
            if let u = c.url { return (u, "Transcode", false) }
        }
        // last resort
        let u = URL(string: server + "/Videos/\(item.Id)/stream?static=true&api_key=\(token)")!
        return (u, "DirectStream", true)
    }

    func reportStart(itemId: String, ticks: Int64, method: String) async {
        let body: [String: Any] = [
            "ItemId": itemId, "PositionTicks": ticks, "CanSeek": true,
            "IsPaused": false, "PlayMethod": method, "PlaySessionId": deviceId
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body),
              let req = try? request("/Sessions/Playing", method: "POST", jsonBody: data) else { return }
        await sendNoContent(req)
    }

    func reportProgress(itemId: String, ticks: Int64, paused: Bool, method: String) async {
        let body: [String: Any] = [
            "ItemId": itemId, "PositionTicks": ticks, "CanSeek": true,
            "IsPaused": paused, "PlayMethod": method, "PlaySessionId": deviceId
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body),
              let req = try? request("/Sessions/Playing/Progress", method: "POST", jsonBody: data) else { return }
        await sendNoContent(req)
    }

    func reportStopped(itemId: String, ticks: Int64, method: String) async {
        let body: [String: Any] = [
            "ItemId": itemId, "PositionTicks": ticks, "PlayMethod": method, "PlaySessionId": deviceId
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body),
              let req = try? request("/Sessions/Playing/Stopped", method: "POST", jsonBody: data) else { return }
        await sendNoContent(req)
    }
}
