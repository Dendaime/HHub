import SwiftUI

@MainActor
final class PixivViewModel: ObservableObject {
    @Published var items: [PixivRankingItem] = []
    @Published var selectedMode: String = "daily"
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var currentPage = 1

    let modes: [(id: String, label: String)] = [
        ("daily", "Diario"),
        ("weekly", "Semanal"),
        ("monthly", "Mensual"),
        ("rookie", "Nuevos")
    ]

    func load(reset: Bool = true) async {
        if reset { currentPage = 1 }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let results = try await PixivService.shared.fetchRanking(mode: selectedMode, page: currentPage)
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

struct PixivView: View {
    @StateObject private var vm = PixivViewModel()

    private let columns = [
        GridItem(.adaptive(minimum: 150), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Ranking", selection: $vm.selectedMode) {
                    ForEach(vm.modes, id: \.id) { mode in
                        Text(mode.label).tag(mode.id)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .onChange(of: vm.selectedMode) { _ in
                    Task { await vm.load(reset: true) }
                }

                Group {
                    if vm.isLoading && vm.items.isEmpty {
                        Spacer()
                        ProgressView("Cargando ilustraciones...")
                        Spacer()
                    } else if let error = vm.errorMessage, vm.items.isEmpty {
                        Spacer()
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
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(vm.items) { item in
                                    NavigationLink(value: item) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            ZStack(alignment: .topTrailing) {
                                                RemoteImageView(
                                                    url: item.imageURL,
                                                    headers: PixivService.imageHeaders
                                                )
                                                .frame(height: 200)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))

                                                if item.pageCount > 1 {
                                                    Text("\(item.pageCount)")
                                                        .font(.caption2.bold())
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 3)
                                                        .background(.ultraThinMaterial, in: Capsule())
                                                        .padding(6)
                                                }
                                            }

                                            Text(item.title)
                                                .font(.caption.weight(.medium))
                                                .lineLimit(1)
                                                .foregroundStyle(.primary)

                                            Text(item.userName)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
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
            }
            .navigationTitle("Pixiv")
            .navigationDestination(for: PixivRankingItem.self) { item in
                PixivDetailView(item: item)
            }
            .task {
                if vm.items.isEmpty {
                    await vm.load(reset: true)
                }
            }
        }
    }
}

struct PixivDetailView: View {
    let item: PixivRankingItem

    @State private var pageURLs: [URL] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if isLoading {
                    ProgressView("Cargando páginas...")
                        .padding(.top, 40)
                } else {
                    ForEach(Array(pageURLs.enumerated()), id: \.offset) { _, url in
                        RemoteImageView(
                            url: url,
                            headers: PixivService.imageHeaders,
                            contentMode: .fit
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task {
            isLoading = true
            defer { isLoading = false }
            if let urls = try? await PixivService.shared.fetchIllustPages(illustId: item.illustId), !urls.isEmpty {
                pageURLs = urls
            } else if let fallback = item.imageURL {
                pageURLs = [fallback]
            }
        }
    }
}
