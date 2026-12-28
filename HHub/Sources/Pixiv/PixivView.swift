import SwiftUI

@MainActor
final class PixivViewModel: ObservableObject {
    @Published var items: [PixivIllustItem] = []
    @Published var searchText: String = ""
    @Published var activeTag: String = ""
    @Published var sortOrder: PixivSortOrder = .newest
    @Published var popularityTier: PixivPopularityTier = .any
    @Published var contentMode: PixivContentMode = .all
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var currentPage = 1
    @Published var isLoggedIn = false
    @Published var isPremium = false

    func refreshAuth() async {
        let info = await PixivService.shared.refreshSession()
        isLoggedIn = info.isLoggedIn
        isPremium = info.isPremium
    }

    func load(reset: Bool = true) async {
        if reset { currentPage = 1 }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let results = try await PixivService.shared.search(
                query: activeTag,
                order: sortOrder,
                popularityTier: popularityTier,
                mode: contentMode,
                page: currentPage
            )
            if reset {
                items = results
            } else {
                var seen = Set(items.map(\.illustId))
                let fresh = results.filter { seen.insert($0.illustId).inserted }
                items.append(contentsOf: fresh)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func searchTag(_ tag: String) async {
        let clean = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        searchText = clean
        activeTag = clean
        await load(reset: true)
    }

    func loadNextPage() async {
        guard !isLoading else { return }
        currentPage += 1
        await load(reset: false)
    }
}

struct PixivView: View {
    @StateObject private var vm = PixivViewModel()
    @State private var showLoginSheet = false
    @State private var showBookmarksSheet = false

    private let columns = [
        GridItem(.adaptive(minimum: 155), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Sort + Mode + optional bookmark tier bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // Chronological (default) vs Popular inside current tag
                        ForEach(PixivSortOrder.allCases) { order in
                            Button {
                                vm.sortOrder = order
                                Task { await vm.load(reset: true) }
                            } label: {
                                Label(
                                    order.label,
                                    systemImage: order == .newest ? "clock" : "flame.fill"
                                )
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    vm.sortOrder == order ? Color.pink : Color.secondary.opacity(0.18),
                                    in: Capsule()
                                )
                                .foregroundStyle(vm.sortOrder == order ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }

                        Divider().frame(height: 18)

                        // Content mode (All / SFW / R-18)
                        Menu {
                            ForEach(PixivContentMode.allCases) { mode in
                                Button {
                                    vm.contentMode = mode
                                    Task { await vm.load(reset: true) }
                                } label: {
                                    if vm.contentMode == mode {
                                        Label(mode.label, systemImage: "checkmark")
                                    } else {
                                        Text(mode.label)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(vm.contentMode.label)
                                Image(systemName: "chevron.down")
                                    .font(.caption2)
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.18), in: Capsule())
                        }

                        // Optional users入り bookmark filter menu (default: Todos)
                        Menu {
                            ForEach(PixivPopularityTier.allCases) { tier in
                                Button {
                                    vm.popularityTier = tier
                                    Task { await vm.load(reset: true) }
                                } label: {
                                    if vm.popularityTier == tier {
                                        Label(tier.rawValue, systemImage: "checkmark")
                                    } else {
                                        Text(tier.rawValue)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "bookmark")
                                Text(vm.popularityTier == .any ? "Filtro" : vm.popularityTier.rawValue)
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                vm.popularityTier != .any ? Color.blue.opacity(0.25) : Color.secondary.opacity(0.18),
                                in: Capsule()
                            )
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                Group {
                    if vm.isLoading && vm.items.isEmpty {
                        Spacer()
                        ProgressView("Buscando en Pixiv...")
                        Spacer()
                    } else if let error = vm.errorMessage, vm.items.isEmpty {
                        Spacer()
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.largeTitle)
                                .foregroundStyle(.pink)
                            Text(error)
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                            Button("Reintentar") {
                                Task { await vm.load(reset: true) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.pink)
                        }
                        .padding()
                        Spacer()
                    } else if vm.items.isEmpty {
                        Spacer()
                        Text("Sin resultados para ese tag.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(vm.items) { item in
                                    NavigationLink(value: item) {
                                        PixivCardView(item: item)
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
            .navigationTitle(vm.activeTag.isEmpty ? "Pixiv" : "#\(vm.activeTag)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if vm.isLoggedIn {
                        Button {
                            showBookmarksSheet = true
                        } label: {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(.pink)
                        }
                    }
                    Button {
                        showLoginSheet = true
                    } label: {
                        Image(systemName: vm.isLoggedIn ? "person.crop.circle.fill.badge.checkmark" : "person.circle")
                            .foregroundStyle(vm.isLoggedIn ? .green : .primary)
                    }
                }
            }
            .searchable(text: $vm.searchText, prompt: "Buscar tag (ej: pokemon)...")
            .onSubmit(of: .search) {
                Task { await vm.searchTag(vm.searchText) }
            }
            .navigationDestination(for: PixivIllustItem.self) { item in
                PixivDetailView(
                    item: item,
                    onSelectTag: { tag in
                        Task { await vm.searchTag(tag) }
                    },
                    onRequestLogin: {
                        showLoginSheet = true
                    }
                )
            }
            .sheet(isPresented: $showLoginSheet) {
                NavigationStack {
                    CloudflareWebView(
                        url: URL(string: "https://accounts.pixiv.net/login")!,
                        allowedHostSuffix: "pixiv.net"
                    ) {
                        showLoginSheet = false
                        Task {
                            await WebSessionClient.pixiv.syncCookiesToSharedStorage()
                            await WebSessionClient.pixiv.bootstrap(forceReload: true)
                            await vm.refreshAuth()
                        }
                    }
                    .navigationTitle("Iniciar sesión en Pixiv")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cerrar") { showLoginSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") {
                                showLoginSheet = false
                                Task {
                                    await WebSessionClient.pixiv.syncCookiesToSharedStorage()
                                    await WebSessionClient.pixiv.bootstrap(forceReload: true)
                                    await vm.refreshAuth()
                                }
                            }
                            .bold()
                        }
                    }
                }
            }
            .sheet(isPresented: $showBookmarksSheet) {
                PixivBookmarksSheet { tag in
                    showBookmarksSheet = false
                    Task { await vm.searchTag(tag) }
                } onRequestLogin: {
                    showBookmarksSheet = false
                    showLoginSheet = true
                }
            }
            .task {
                await vm.refreshAuth()
                if vm.items.isEmpty {
                    await vm.load(reset: true)
                }
            }
        }
    }
}

private struct PixivCardView: View {
    let item: PixivIllustItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                RemoteImageView(
                    url: item.imageURL,
                    headers: PixivService.imageHeaders
                )
                .frame(height: 205)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                HStack(spacing: 4) {
                    if item.bookmarkData != nil {
                        Image(systemName: "heart.fill")
                            .font(.caption2)
                            .foregroundStyle(.pink)
                            .padding(5)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    if item.pageCount > 1 {
                        Text("\(item.pageCount)")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                .padding(6)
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
}

struct PixivDetailView: View {
    let item: PixivIllustItem
    var onSelectTag: ((String) -> Void)?
    var onRequestLogin: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var pageURLs: [URL] = []
    @State private var detail: PixivIllustDetail?
    @State private var isLoading = true
    @State private var isLiked = false
    @State private var likeCount = 0
    @State private var bookmarkId: String?
    @State private var bookmarkCount = 0
    @State private var actionError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView("Cargando páginas...")
                            .padding(.vertical, 40)
                        Spacer()
                    }
                } else {
                    LazyVStack(spacing: 6) {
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

                VStack(alignment: .leading, spacing: 12) {
                    Text(detail?.title ?? item.title)
                        .font(.headline)

                    Text(detail?.userName ?? item.userName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    // Like & Bookmark action bar matching original Pixiv
                    HStack(spacing: 12) {
                        Button {
                            Task { await toggleLike() }
                        } label: {
                            Label(
                                likeCount > 0 ? "Like (\(likeCount))" : "Like",
                                systemImage: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isLiked ? .blue : Color(white: 0.22))
                        .disabled(isLiked)

                        Button {
                            Task { await toggleBookmark() }
                        } label: {
                            Label(
                                bookmarkCount > 0 ? "Guardar (\(bookmarkCount))" : "Guardar",
                                systemImage: bookmarkId != nil ? "heart.fill" : "heart"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(bookmarkId != nil ? .pink : Color(white: 0.22))
                    }

                    if let actionError {
                        Text(actionError)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    if let desc = detail?.description, !desc.isEmpty {
                        Text(desc.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    // Clickable tags
                    let tags = detail?.tagNames.isEmpty == false ? (detail?.tagNames ?? []) : item.tags
                    if !tags.isEmpty {
                        Text("Tags")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 95), spacing: 6)], alignment: .leading, spacing: 6) {
                            ForEach(tags, id: \.self) { tag in
                                Button {
                                    onSelectTag?(tag)
                                    dismiss()
                                } label: {
                                    Text("#\(tag)")
                                        .font(.caption2.weight(.medium))
                                        .lineLimit(1)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .frame(maxWidth: .infinity)
                                        .background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task {
            isLoading = true
            bookmarkId = item.bookmarkData?.id
            bookmarkCount = item.bookmarkCount ?? 0

            async let pagesTask = try? PixivService.shared.fetchIllustPages(illustId: item.illustId)
            async let detailTask = try? PixivService.shared.fetchIllustDetail(illustId: item.illustId)

            let (urls, det) = await (pagesTask, detailTask)
            if let urls, !urls.isEmpty {
                pageURLs = urls
            } else if let fallback = item.imageURL {
                pageURLs = [fallback]
            }
            if let det {
                detail = det
                isLiked = det.likeData ?? false
                likeCount = det.likeCount ?? 0
                bookmarkId = det.bookmarkData?.id
                bookmarkCount = det.bookmarkCount ?? bookmarkCount
            }
            isLoading = false
        }
    }

    @MainActor
    private func toggleLike() async {
        actionError = nil
        do {
            try await PixivService.shared.likeIllust(illustId: item.illustId)
            isLiked = true
            likeCount += 1
        } catch NetworkError.unauthorized {
            actionError = "Inicia sesión en Pixiv para dar Like."
            onRequestLogin?()
        } catch {
            actionError = error.localizedDescription
        }
    }

    @MainActor
    private func toggleBookmark() async {
        actionError = nil
        do {
            if let existing = bookmarkId {
                try await PixivService.shared.removeBookmark(bookmarkId: existing)
                bookmarkId = nil
                bookmarkCount = max(0, bookmarkCount - 1)
            } else {
                let newId = try await PixivService.shared.addBookmark(illustId: item.illustId, isPrivate: false)
                bookmarkId = newId ?? "saved"
                bookmarkCount += 1
            }
        } catch NetworkError.unauthorized {
            actionError = "Inicia sesión en Pixiv para guardar en Favoritos."
            onRequestLogin?()
        } catch {
            actionError = error.localizedDescription
        }
    }
}

private struct PixivBookmarksSheet: View {
    var onSelectTag: (String) -> Void
    var onRequestLogin: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var items: [PixivIllustItem] = []
    @State private var isPrivate = false
    @State private var isLoading = true
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 150), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Tipo", selection: $isPrivate) {
                    Text("Públicos").tag(false)
                    Text("Privados").tag(true)
                }
                .pickerStyle(.segmented)
                .padding()
                .onChange(of: isPrivate) { _ in
                    Task { await load() }
                }

                if isLoading {
                    Spacer()
                    ProgressView("Cargando favoritos...")
                    Spacer()
                } else if let errorMessage {
                    Spacer()
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                    Spacer()
                } else if items.isEmpty {
                    Spacer()
                    Text("No tienes favoritos guardados aquí.")
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(items) { item in
                                NavigationLink(value: item) {
                                    PixivCardView(item: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Mis Favoritos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .navigationDestination(for: PixivIllustItem.self) { item in
                PixivDetailView(item: item, onSelectTag: onSelectTag, onRequestLogin: onRequestLogin)
            }
            .task {
                await load()
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            items = try await PixivService.shared.fetchMyBookmarks(isPrivate: isPrivate)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
