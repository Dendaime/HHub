import SwiftUI

@MainActor
final class HanimeViewModel: ObservableObject {
    @Published var items: [HanimeHit] = []
    @Published var searchText = ""
    @Published var sort: HanimeSort = .recent
    @Published var isLoading = false
    @Published var errorMessage: String?

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let results = try await HanimeService.shared.search(query: searchText, sort: sort, page: 0)
            items = results
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct HanimeView: View {
    @StateObject private var vm = HanimeViewModel()
    @State private var showLoginSheet = false

    private let columns = [
        GridItem(.adaptive(minimum: 155), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(HanimeSort.allCases) { option in
                            Button {
                                vm.sort = option
                                Task { await vm.load() }
                            } label: {
                                Text(option.label)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        vm.sort == option ? Color.pink : Color.secondary.opacity(0.18),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(vm.sort == option ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                Group {
                    if vm.isLoading && vm.items.isEmpty {
                        Spacer()
                        ProgressView("Cargando Hanime...")
                        Spacer()
                    } else if let error = vm.errorMessage, vm.items.isEmpty {
                        Spacer()
                        VStack(spacing: 14) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.largeTitle)
                                .foregroundStyle(.pink)
                            Text(error)
                                .font(.caption)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal)
                            HStack(spacing: 10) {
                                Button("Reintentar") {
                                    Task {
                                        WebSessionClient.hanime.invalidateBootstrap()
                                        await vm.load()
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.pink)

                                Button("Verificar / Login") {
                                    showLoginSheet = true
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(vm.items) { item in
                                    NavigationLink(value: item) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            RemoteImageView(
                                                url: item.thumbnailURL,
                                                headers: ["Referer": "https://hanime.tv/"]
                                            )
                                            .frame(height: 215)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))

                                            Text(item.name)
                                                .font(.caption.weight(.medium))
                                                .lineLimit(2)
                                                .foregroundStyle(.primary)

                                            if let brand = item.brand, !brand.isEmpty {
                                                Text(brand)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding()
                        }
                        .refreshable {
                            await vm.load()
                        }
                    }
                }
            }
            .navigationTitle("Hanime")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showLoginSheet = true
                    } label: {
                        Image(systemName: "person.circle")
                    }
                }
            }
            .searchable(text: $vm.searchText, prompt: "Buscar series o episodios...")
            .onSubmit(of: .search) {
                Task { await vm.load() }
            }
            .navigationDestination(for: HanimeHit.self) { hit in
                HanimeDetailView(hit: hit)
            }
            .sheet(isPresented: $showLoginSheet) {
                NavigationStack {
                    CloudflareWebView(
                        url: URL(string: "https://hanime.tv/")!,
                        allowedHostSuffix: "hanime.tv"
                    ) {
                        showLoginSheet = false
                        Task {
                            await WebSessionClient.hanime.syncCookiesToSharedStorage()
                            await WebSessionClient.hanime.bootstrap(forceReload: true)
                            await vm.load()
                        }
                    }
                    .navigationTitle("Hanime (0 anuncios)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cerrar") { showLoginSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") {
                                showLoginSheet = false
                                Task {
                                    await WebSessionClient.hanime.syncCookiesToSharedStorage()
                                    await WebSessionClient.hanime.bootstrap(forceReload: true)
                                    await vm.load()
                                }
                            }
                            .bold()
                        }
                    }
                }
            }
            .task {
                if vm.items.isEmpty {
                    await vm.load()
                }
            }
        }
    }
}

struct HanimeDetailView: View {
    let hit: HanimeHit

    @State private var streams: [HanimeStream] = []
    @State private var selectedStream: HanimeStream?
    @State private var synopsis: String?
    @State private var isLoading = true
    @State private var needsLogin = false
    @State private var showLoginSheet = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let stream = selectedStream, let url = stream.streamURL {
                    NativeVideoPlayerView(
                        url: url,
                        headers: [
                            "Referer": "https://hanime.tv/",
                            "Origin": "https://hanime.tv",
                            "User-Agent": NetworkClient.shared.userAgent
                        ]
                    )
                    .id(stream.id)
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                } else if isLoading {
                    ZStack {
                        Color.black
                        ProgressView("Obteniendo stream sin anuncios...")
                    }
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    ZStack {
                        Color.secondary.opacity(0.15)
                        VStack(spacing: 10) {
                            Image(systemName: needsLogin ? "person.badge.key.fill" : "video.slash")
                                .font(.title2)
                                .foregroundStyle(.pink)
                            Text(needsLogin
                                 ? "Hanime ahora exige iniciar sesión en una cuenta gratuita para devolver los enlaces de video."
                                 : "No se encontraron streams disponibles.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                            Button("Iniciar sesión en Hanime") {
                                showLoginSheet = true
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.pink)
                            .font(.caption)
                        }
                        .padding()
                    }
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                if !streams.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Calidad")
                            .font(.subheadline.weight(.semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(streams) { stream in
                                    Button(stream.height == "Auto" ? "Auto" : "\(stream.height)p") {
                                        selectedStream = stream
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(selectedStream?.id == stream.id ? .pink : .secondary)
                                }
                            }
                        }
                    }
                }

                Text(hit.name)
                    .font(.title3.bold())

                if let synopsis, !synopsis.isEmpty {
                    Text(synopsis.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .navigationTitle(hit.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showLoginSheet) {
            NavigationStack {
                CloudflareWebView(
                    url: URL(string: "https://hanime.tv/login")!,
                    allowedHostSuffix: "hanime.tv"
                ) {
                    showLoginSheet = false
                    Task {
                        await WebSessionClient.hanime.syncCookiesToSharedStorage()
                        await loadStreams()
                    }
                }
                .navigationTitle("Login Hanime (0 anuncios)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cerrar") { showLoginSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Listo") {
                            showLoginSheet = false
                            Task {
                                await WebSessionClient.hanime.syncCookiesToSharedStorage()
                                await loadStreams()
                            }
                        }
                        .bold()
                    }
                }
            }
        }
        .task {
            await loadStreams()
        }
    }

    @MainActor
    private func loadStreams() async {
        isLoading = true
        needsLogin = false
        defer { isLoading = false }

        do {
            let result = try await HanimeService.shared.fetchVideo(slug: hit.slug)
            synopsis = result.synopsis
            streams = result.streams
            needsLogin = result.needsLogin
            selectedStream = result.streams.first(where: { $0.height == "720" }) ?? result.streams.first
        } catch {
            needsLogin = true
        }
    }
}
