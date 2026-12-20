import Foundation
import SwiftUI
import AppKit

// MARK: - Image cache

final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, NSImage>()
    private var inFlight: [URL: Task<NSImage?, Never>] = [:]
    private let lock = NSLock()

    init() { cache.totalCostLimit = 220 * 1024 * 1024 }

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> NSImage? {
        if let hit = cached(url) { return hit }
        lock.lock()
        if let t = inFlight[url] {
            lock.unlock()
            return await t.value
        }
        let task = Task<NSImage?, Never> {
            var req = URLRequest(url: url)
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 30
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let code = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(code),
                  let img = NSImage(data: data) else { return nil }
            self.cache.setObject(img, forKey: url as NSURL, cost: data.count)
            return img
        }
        inFlight[url] = task
        lock.unlock()
        let img = await task.value
        lock.lock(); inFlight[url] = nil; lock.unlock()
        return img
    }
}

struct RemoteImage: View {
    let url: URL?
    var contentMode: SwiftUI.ContentMode = .fill
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let img = image {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                } else {
                    LinearGradient(colors: [Color(white: 0.16), Color(white: 0.10)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    if failed {
                        Image(systemName: "film")
                            .font(.system(size: 26, weight: .light))
                            .foregroundColor(.white.opacity(0.22))
                    } else {
                        ProgressView().controlSize(.small).opacity(0.5)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .task(id: url) {
            guard let u = url else { failed = true; return }
            if let hit = ImageCache.shared.cached(u) { image = hit; return }
            let img = await ImageCache.shared.load(u)
            if let img { image = img } else { failed = true }
        }
    }
}

// MARK: - Playback context

struct PlayingContext: Identifiable {
    let id = UUID()
    let item: EmbyItem
    let url: URL
    let method: String
    let startTicks: Int64
}

// MARK: - App state

@MainActor
final class AppState: ObservableObject {
    @Published var signedIn = EmbyClient.shared.isSignedIn
    @Published var busy = false
    @Published var errorText: String?
    @Published var hero: EmbyItem?
    @Published var resumeItems: [EmbyItem] = []
    @Published var movies: [EmbyItem] = []
    @Published var series: [EmbyItem] = []
    @Published var detail: EmbyItem?
    @Published var playing: PlayingContext?
    @Published var searchText = ""
    @Published var searchResults: [EmbyItem] = []
    @Published var searching = false
    @Published var statusLine = ""

    private var searchTask: Task<Void, Never>?
    let client = EmbyClient.shared

    var userName: String { client.userName }

    func bootstrap() async {
        guard signedIn else { return }
        await loadHome()
    }

    func loadHome() async {
        busy = true
        errorText = nil
        statusLine = "正在加载媒体库…"
        async let r = try? client.resume()
        async let m = try? client.latest(type: "Movie")
        async let s = try? client.latest(type: "Series")
        async let b = try? client.randomBackdrops()
        let (rr, mm, ss, bb) = await (r, m, s, b)
        resumeItems = rr ?? []
        movies = mm ?? []
        series = ss ?? []
        let heroPool = (bb ?? []).filter { $0.Overview != nil }
        hero = heroPool.randomElement() ?? movies.first ?? series.first
        busy = false
        let total = movies.count + series.count
        statusLine = total == 0 ? "媒体库为空或无法读取" : "\(userName) · 已加载 \(total) 项"
        if total == 0 && (rr ?? []).isEmpty {
            errorText = "没有读到内容，可能是账号权限或服务器接口问题"
        }
    }

    func signIn(server: String, user: String, pass: String) async {
        busy = true
        errorText = nil
        do {
            try await client.signIn(server: server, username: user, password: pass)
            signedIn = true
            busy = false
            await loadHome()
        } catch {
            busy = false
            errorText = error.localizedDescription
        }
    }

    func signOut() {
        client.signOut()
        signedIn = false
        hero = nil; resumeItems = []; movies = []; series = []
        detail = nil; playing = nil
        searchResults = []; searchText = ""
    }

    func open(_ item: EmbyItem) {
        detail = item
        Task {
            if let full = try? await client.item(item.Id) {
                if detail?.Id == item.Id { detail = full }
            }
        }
    }

    func play(_ item: EmbyItem) {
        let p = client.playbackURL(for: item)
        statusLine = p.direct ? "直连播放 · \(item.bestContainer.uppercased())" : "服务器转码播放 · \(item.bestContainer.uppercased())"
        playing = PlayingContext(item: item, url: p.url, method: p.method, startTicks: item.resumeTicks)
        detail = nil
    }

    func updateSearch(_ text: String) {
        searchText = text
        searchTask?.cancel()
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { searchResults = []; searching = false; return }
        searching = true
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard let self, !Task.isCancelled else { return }
            let res = (try? await self.client.search(term)) ?? []
            if !Task.isCancelled {
                self.searchResults = res
                self.searching = false
            }
        }
    }
}
