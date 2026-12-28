import SwiftUI

@MainActor
final class HanimeViewModel: ObservableObject {
    @Published var items: [HanimeHit] = []
    @Published var searchText = ""
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var currentPage = 0

    func load(reset: Bool = true) async {
        if reset { currentPage = 0 }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let results = try await HanimeService.shared.search(query: trimmed, page: currentPage)
            if reset {
                items = results
            } else {
                items.append(contentsOf: results)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadNextPage() async {
        guard !isLoading else { return }
        currentPage += 1
        await load(reset: false)
    }
}

struct HanimeView: View {
    @StateObject private var vm = HanimeViewModel()

    private let columns = [
        GridItem(.adaptive(minimum: 150), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if vm.isLoading && vm.items.isEmpty {
                    ProgressView("Cargando videos...")
                } else if let error = vm.errorMessage, vm.items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundStyle(.pink)
                        Text(error)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        Button("Reintentar") {
                            Task { await vm.load(reset: true) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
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
                                        .frame(height: 210)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))

                                        Text(item.name)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(2)
                                            .foregroundStyle(.primary)

                                        if let brand = item.brand {
                                            Text(brand)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .onAppear {
                                    if item.id == vm.items.last?.id {
                                        Task { await vm.loadNextPage() }
                                    }
                                }
                            }
                        }
                        .padding()

                        if vm.isLoading {
                            ProgressView().padding()
                        }
                    }
                    .refreshable {
                        await vm.load(reset: true)
                    }
                }
            }
            .navigationTitle("Hanime")
            .searchable(text: $vm.searchText, prompt: "Buscar series o episodios...")
            .onSubmit(of: .search) {
                Task { await vm.load(reset: true) }
            }
            .navigationDestination(for: HanimeHit.self) { hit in
                HanimeDetailView(hit: hit)
            }
            .task {
                if vm.items.isEmpty {
                    await vm.load(reset: true)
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
    @State private var errorMessage: String?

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
                        Text(errorMessage ?? "No se encontraron streams disponibles.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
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
                                    Button("\(stream.height)p") {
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
        .task {
            await loadStreams()
        }
    }

    @MainActor
    private func loadStreams() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let response = try await HanimeService.shared.fetchVideo(slug: hit.slug)
            synopsis = response.hentaiVideo?.description
            let allStreams = response.videosManifest?.servers.flatMap { $0.streams } ?? []
            let playable = allStreams.filter { $0.streamURL != nil }
            streams = playable
            selectedStream = playable.first(where: { $0.height == "720" }) ?? playable.first
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
