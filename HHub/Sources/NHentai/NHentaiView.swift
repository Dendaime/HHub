import SwiftUI

@MainActor
final class NHentaiViewModel: ObservableObject {
    @Published var galleries: [NHentaiGallery] = []
    @Published var searchText = ""
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var needsCloudflare = false
    @Published var currentPage = 1

    func load(reset: Bool = true) async {
        if reset {
            currentPage = 1
        }
        isLoading = true
        errorMessage = nil
        needsCloudflare = false
        defer { isLoading = false }

        do {
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let response: NHentaiListResponse
            if trimmed.isEmpty {
                response = try await NHentaiService.shared.fetchLatest(page: currentPage)
            } else {
                response = try await NHentaiService.shared.search(query: trimmed, page: currentPage)
            }
            if reset {
                galleries = response.result
            } else {
                galleries.append(contentsOf: response.result)
            }
        } catch NetworkError.cloudflareBlocked {
            needsCloudflare = true
            errorMessage = NetworkError.cloudflareBlocked.localizedDescription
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

struct NHentaiView: View {
    @StateObject private var vm = NHentaiViewModel()
    @State private var showCloudflareSheet = false

    private let columns = [
        GridItem(.adaptive(minimum: 150), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if vm.isLoading && vm.galleries.isEmpty {
                    ProgressView("Cargando galerías...")
                } else if let error = vm.errorMessage, vm.galleries.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: vm.needsCloudflare ? "shield.lefthalf.filled" : "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundStyle(.pink)
                        Text(error)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                        if vm.needsCloudflare {
                            Button("Resolver Cloudflare") {
                                showCloudflareSheet = true
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button("Reintentar") {
                                Task { await vm.load(reset: true) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(vm.galleries) { gallery in
                                NavigationLink(value: gallery) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        RemoteImageView(
                                            url: gallery.coverURL,
                                            headers: ["Referer": "https://nhentai.net/"]
                                        )
                                        .frame(height: 220)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))

                                        Text(gallery.displayTitle)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(2)
                                            .foregroundStyle(.primary)

                                        if let pages = gallery.numPages {
                                            Text("\(pages) págs.")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .onAppear {
                                    if gallery.id == vm.galleries.last?.id {
                                        Task { await vm.loadNextPage() }
                                    }
                                }
                            }
                        }
                        .padding()

                        if vm.isLoading {
                            ProgressView()
                                .padding()
                        }
                    }
                    .refreshable {
                        await vm.load(reset: true)
                    }
                }
            }
            .navigationTitle("nHentai")
            .searchable(text: $vm.searchText, prompt: "Buscar títulos, tags, artistas...")
            .onSubmit(of: .search) {
                Task { await vm.load(reset: true) }
            }
            .navigationDestination(for: NHentaiGallery.self) { gallery in
                NHentaiReaderView(gallery: gallery)
            }
            .sheet(isPresented: $showCloudflareSheet) {
                NavigationStack {
                    CloudflareWebView(url: URL(string: "https://nhentai.net/")!) {
                        showCloudflareSheet = false
                        Task { await vm.load(reset: true) }
                    }
                    .navigationTitle("Verificación Cloudflare")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cerrar") { showCloudflareSheet = false }
                        }
                    }
                }
            }
            .task {
                if vm.galleries.isEmpty {
                    await vm.load(reset: true)
                }
            }
        }
    }
}

struct NHentaiReaderView: View {
    let gallery: NHentaiGallery

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(Array(gallery.pageURLs.enumerated()), id: \.offset) { index, url in
                    RemoteImageView(
                        url: url,
                        headers: ["Referer": "https://nhentai.net/"],
                        contentMode: .fit
                    )
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .bottomTrailing) {
                        Text("\(index + 1)/\(gallery.pageURLs.count)")
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(8)
                    }
                }
            }
        }
        .navigationTitle(gallery.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
