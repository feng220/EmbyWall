import SwiftUI
import AppKit

// MARK: - Palette

enum Palette {
    static let bg = Color(red: 0.055, green: 0.058, blue: 0.075)
    static let card = Color(white: 0.13)
    static let accent = Color(red: 0.35, green: 0.72, blue: 1.0)
    static let text = Color.white.opacity(0.92)
    static let sub = Color.white.opacity(0.55)
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            if state.signedIn {
                HomeView()
            } else {
                LoginView()
            }
        }
        .frame(minWidth: 1000, minHeight: 640)
        .preferredColorScheme(.dark)
        .environmentObject(state)
    }
}

// MARK: - Login

struct LoginView: View {
    @EnvironmentObject var state: AppState
    @State private var server = EmbyClient.shared.server
    @State private var user = ""
    @State private var pass = ""

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.08, green: 0.10, blue: 0.16),
                                    Color(red: 0.03, green: 0.03, blue: 0.05)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    Text("EmbyWall")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("你的 Emby 海报墙")
                        .font(.system(size: 15))
                        .foregroundColor(Palette.sub)
                }
                .frame(width: 380, alignment: .leading)
                .padding(.bottom, 28)

                VStack(spacing: 14) {
                    field("服务器地址", text: $server, secure: false, hint: "https://your-emby-server")
                    field("用户名", text: $user, secure: false, hint: "Emby 账号")
                    field("密码", text: $pass, secure: true, hint: "留空表示无密码")
                }
                .frame(width: 380)

                if let e = state.errorText {
                    Text(e)
                        .font(.system(size: 12))
                        .foregroundColor(Color(red: 1.0, green: 0.45, blue: 0.45))
                        .frame(width: 380, alignment: .leading)
                        .padding(.top, 12)
                }

                Button(action: submit) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Palette.accent)
                            .frame(height: 44)
                        if state.busy {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("登录").font(.system(size: 15, weight: .semibold)).foregroundColor(.black)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(state.busy || server.isEmpty || user.isEmpty)
                .frame(width: 380)
                .padding(.top, 22)

                Text("凭据仅保存在本机，登录令牌由 Emby 服务器签发")
                    .font(.system(size: 11))
                    .foregroundColor(Palette.sub.opacity(0.7))
                    .padding(.top, 16)
                Spacer()
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, secure: Bool, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundColor(Palette.sub)
            Group {
                if secure {
                    SecureField(hint, text: text)
                } else {
                    TextField(hint, text: text)
                }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.10), lineWidth: 1))
            .onSubmit(submit)
        }
    }

    private func submit() {
        guard !state.busy else { return }
        Task { await state.signIn(server: server, user: user, pass: pass) }
    }
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
        VStack(spacing: 0) {
            TopBar()
            ZStack(alignment: .top) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 26) {
                        HeroBanner()
                            .frame(height: 430)

                        if !state.resumeItems.isEmpty {
                            PosterRow(title: "继续观看", items: state.resumeItems, showProgress: true)
                        }
                        if !state.movies.isEmpty {
                            PosterRow(title: "最新电影", items: state.movies)
                        }
                        if !state.series.isEmpty {
                            PosterRow(title: "最新剧集", items: state.series)
                        }
                        if state.movies.isEmpty && state.series.isEmpty && !state.busy {
                            VStack(spacing: 10) {
                                Text("没有读到媒体内容").foregroundColor(Palette.text)
                                Text(state.errorText ?? "试试右上角刷新，或确认账号有媒体库权限")
                                    .font(.system(size: 12)).foregroundColor(Palette.sub)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                        }
                        Spacer(minLength: 30)
                    }
                    .padding(.bottom, 20)
                }
                if !state.searchText.isEmpty {
                    SearchResultsView()
                        .background(Palette.bg.opacity(0.98))
                }
            }
        }
        .sheet(item: $state.detail) { item in
            DetailView(item: item)
                .environmentObject(state)
        }
            if let ctx = state.playing {
                PlayerOverlay(context: ctx)
                    .environmentObject(state)
                    .transition(.opacity)
            }
        }
    }
}

struct TopBar: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 14) {
            Text("EmbyWall")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundColor(.white)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundColor(Palette.sub).font(.system(size: 12))
                TextField("搜索电影、剧集…", text: Binding(
                    get: { state.searchText },
                    set: { state.updateSearch($0) }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundColor(.white)
                if !state.searchText.isEmpty {
                    Button(action: { state.updateSearch("") }) {
                        Image(systemName: "xmark.circle.fill").foregroundColor(Palette.sub)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .frame(width: 300, height: 30)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))

            Spacer()

            Text(state.statusLine)
                .font(.system(size: 11))
                .foregroundColor(Palette.sub)
                .lineLimit(1)

            Button(action: { Task { await state.loadHome() } }) {
                Image(systemName: "arrow.clockwise").foregroundColor(Palette.text)
            }.buttonStyle(.plain).help("刷新媒体库")

            Button(action: { state.signOut() }) {
                Image(systemName: "rectangle.portrait.and.arrow.right").foregroundColor(Palette.text)
            }.buttonStyle(.plain).help("退出登录")
        }
        .padding(.horizontal, 22)
        .frame(height: 52)
        .background(Palette.bg.opacity(0.96))
    }
}

struct HeroBanner: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let hero = state.hero {
                RemoteImage(url: state.client.imageURL(hero, type: "Backdrop", maxWidth: 1800))
                    .frame(maxWidth: .infinity)
                    .frame(height: 430)
                    .clipped()

                LinearGradient(colors: [.clear, Palette.bg.opacity(0.55), Palette.bg],
                               startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [Palette.bg.opacity(0.92), .clear, .clear],
                               startPoint: .leading, endPoint: .trailing)

                VStack(alignment: .leading, spacing: 12) {
                    Text(hero.displayTitle)
                        .font(.system(size: 40, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.6), radius: 8)
                    Text(hero.subtitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.75))
                    if let o = hero.Overview {
                        Text(o)
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.72))
                            .lineLimit(3)
                            .frame(maxWidth: 620, alignment: .leading)
                    }
                    HStack(spacing: 12) {
                        Button(action: { state.play(hero) }) {
                            HStack(spacing: 7) {
                                Image(systemName: "play.fill")
                                Text(hero.resumeTicks > 0 ? "继续播放" : "播放")
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 22).frame(height: 38)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white))
                        }.buttonStyle(.plain)

                        Button(action: { state.open(hero) }) {
                            HStack(spacing: 7) {
                                Image(systemName: "info.circle")
                                Text("详情")
                            }
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 20).frame(height: 38)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.18)))
                        }.buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
                .padding(.leading, 34)
                .padding(.bottom, 26)
            } else {
                Rectangle().fill(Color.white.opacity(0.04)).frame(height: 430)
                if state.busy {
                    ProgressView().controlSize(.large).frame(maxWidth: .infinity)
                }
            }
        }
        .frame(height: 430)
        .clipped()
    }
}

struct PosterRow: View {
    let title: String
    let items: [EmbyItem]
    var showProgress = false
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(Palette.text)
                .padding(.leading, 26)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(items) { item in
                        PosterCard(item: item, showProgress: showProgress)
                            .onTapGesture { state.open(item) }
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 4)
            }
        }
    }
}

struct PosterCard: View {
    let item: EmbyItem
    var showProgress = false
    var width: CGFloat = 158
    @EnvironmentObject var state: AppState
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottom) {
                RemoteImage(url: state.client.imageURL(item, type: "Primary", maxWidth: 420))
                    .frame(width: width, height: width * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.white.opacity(hovering ? 0.55 : 0.06), lineWidth: hovering ? 2 : 1)
                    )
                    .shadow(color: .black.opacity(hovering ? 0.55 : 0.25), radius: hovering ? 14 : 6, y: 4)

                if showProgress, let p = item.playedPercentage {
                    VStack(spacing: 0) {
                        Spacer()
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.black.opacity(0.6)).frame(height: 3)
                                Rectangle().fill(Palette.accent).frame(width: geo.size.width * p, height: 3)
                            }
                        }.frame(height: 3)
                    }
                    .frame(width: width, height: width * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                if hovering {
                    ZStack {
                        Color.black.opacity(0.35)
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 42))
                            .foregroundColor(.white.opacity(0.92))
                    }
                    .frame(width: width, height: width * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .scaleEffect(hovering ? 1.035 : 1.0)
            .animation(.easeOut(duration: 0.14), value: hovering)

            Text(item.displayTitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Palette.text)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
            Text(item.ProductionYear.map(String.init) ?? (item.itemType ?? ""))
                .font(.system(size: 11))
                .foregroundColor(Palette.sub)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
        .onHover { hovering = $0 }
    }
}

struct SearchResultsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("搜索「\(state.searchText)」")
                        .font(.system(size: 17, weight: .semibold)).foregroundColor(Palette.text)
                    if state.searching { ProgressView().controlSize(.small) }
                    Spacer()
                }
                if state.searchResults.isEmpty && !state.searching {
                    Text("没有匹配结果").foregroundColor(Palette.sub).font(.system(size: 13))
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 6), spacing: 20) {
                    ForEach(state.searchResults) { item in
                        PosterCard(item: item, width: 150)
                            .onTapGesture { state.open(item) }
                    }
                }
            }
            .padding(26)
        }
    }
}

// MARK: - Detail

struct DetailView: View {
    let item: EmbyItem
    @EnvironmentObject var state: AppState
    @State private var seasons: [EmbyItem] = []
    @State private var episodes: [EmbyItem] = []
    @State private var selectedSeason: EmbyItem?
    @State private var loadingEpisodes = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: state.client.imageURL(item, type: "Backdrop", maxWidth: 1400))
                    .frame(height: 240).clipped()
                LinearGradient(colors: [.clear, Palette.bg], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 7) {
                    Text(item.displayTitle)
                        .font(.system(size: 27, weight: .bold)).foregroundColor(.white).lineLimit(2)
                    Text(item.subtitle).font(.system(size: 12)).foregroundColor(.white.opacity(0.7))
                }
                .padding(.leading, 26).padding(.bottom, 16)

                HStack {
                    Spacer()
                    Button(action: { state.detail = nil }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22)).foregroundColor(.white.opacity(0.8))
                    }.buttonStyle(.plain).padding(14)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(height: 240)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        if !item.isSeries {
                            Button(action: { state.play(item) }) {
                                HStack(spacing: 7) {
                                    Image(systemName: "play.fill")
                                    Text(item.resumeTicks > 0 ? "继续播放" : "播放")
                                }
                                .font(.system(size: 14, weight: .semibold)).foregroundColor(.black)
                                .padding(.horizontal, 22).frame(height: 36)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white))
                            }.buttonStyle(.plain)
                        }
                        Button(action: {
                            Task { await state.client.toggleFavorite(item.Id, on: !(item.UserData?.IsFavorite ?? false)) }
                        }) {
                            Image(systemName: (item.UserData?.IsFavorite ?? false) ? "heart.fill" : "heart")
                                .foregroundColor(Palette.text)
                                .padding(.horizontal, 14).frame(height: 36)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.12)))
                        }.buttonStyle(.plain)
                        Spacer()
                    }

                    if let o = item.Overview, !o.isEmpty {
                        Text(o).font(.system(size: 13)).foregroundColor(Palette.text.opacity(0.85))
                            .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    }

                    if item.isSeries {
                        if seasons.isEmpty {
                            HStack { ProgressView().controlSize(.small); Text("正在读取剧集…").foregroundColor(Palette.sub).font(.system(size: 12)) }
                        } else {
                            Picker("季", selection: Binding(
                                get: { selectedSeason?.Id ?? "" },
                                set: { id in
                                    if let s = seasons.first(where: { $0.Id == id }) {
                                        selectedSeason = s
                                        loadEpisodes(s)
                                    }
                                })) {
                                ForEach(seasons) { s in Text(s.Name).tag(s.Id) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()

                            if loadingEpisodes {
                                ProgressView().controlSize(.small)
                            }
                            ForEach(episodes) { ep in
                                EpisodeRow(episode: ep)
                                    .onTapGesture { state.play(ep) }
                            }
                        }
                    }
                }
                .padding(26)
            }
        }
        .frame(width: 780, height: 640)
        .background(Palette.bg)
        .task {
            guard item.isSeries else { return }
            seasons = (try? await state.client.seasons(seriesId: item.Id)) ?? []
            if let first = seasons.first {
                selectedSeason = first
                loadEpisodes(first)
            }
        }
    }

    private func loadEpisodes(_ season: EmbyItem) {
        loadingEpisodes = true
        episodes = []
        Task {
            let eps = (try? await state.client.episodes(seriesId: item.Id, seasonId: season.Id)) ?? []
            episodes = eps
            loadingEpisodes = false
        }
    }
}

struct EpisodeRow: View {
    let episode: EmbyItem
    @EnvironmentObject var state: AppState
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 14) {
            RemoteImage(url: state.client.imageURL(episode, type: "Primary", maxWidth: 320))
                .frame(width: 132, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 5) {
                Text("\(episode.IndexNumber.map { "第 \($0) 集" } ?? "") · \(episode.Name)")
                    .font(.system(size: 13, weight: .medium)).foregroundColor(Palette.text).lineLimit(1)
                if let o = episode.Overview {
                    Text(o).font(.system(size: 11)).foregroundColor(Palette.sub).lineLimit(2)
                }
                if let m = episode.runtimeMinutes {
                    Text("\(m) 分钟").font(.system(size: 10)).foregroundColor(Palette.sub.opacity(0.8))
                }
            }
            Spacer()
            Image(systemName: "play.circle").foregroundColor(Palette.text.opacity(hovering ? 1 : 0.4))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(hovering ? 0.09 : 0.04)))
        .onHover { hovering = $0 }
    }
}
