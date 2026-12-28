import SwiftUI

@MainActor
final class NHentaiViewModel: ObservableObject {
    @Published var galleries: [NHentaiGallery] = []
    @Published var searchText = ""
    @Published var activeQuery = ""
    @Published var activeTag: NHentaiTag?
    @Published var sort: NHentaiSort = .newest
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var needsCloudflare = false
    @Published var currentPage = 1
    @Published var totalPages = 1
    @Published var jumpGallery: NHentaiGallery?

    func load(page: Int = 1) async {
        currentPage = max(1, page)
        isLoading = true
        errorMessage = nil
        needsCloudflare = false
        defer { isLoading = false }

        do {
            let response: NHentaiListResponse
            if let tag = activeTag {
                response = try await NHentaiService.shared.fetchByTag(tagId: tag.id, page: currentPage)
            } else if activeQuery.isEmpty {
                response = try await NHentaiService.shared.fetchLatest(page: currentPage, sort: sort)
            } else {
                response = try await NHentaiService.shared.search(query: activeQuery, page: currentPage, sort: sort)
            }
            galleries = response.result
            totalPages = max(1, response.numPages ?? currentPage)
        } catch NetworkError.cloudflareBlocked {
            needsCloudflare = true
            errorMessage = "nHentai pide una verificación única (Cloudflare / edad). Se abre en modo 0 anuncios y queda guardada."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func performSearch() async {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        // 5-7 digit numeric code jumps straight to the gallery detail like nhentai.net/g/{code}
        let cleanDigits = trimmed.replacingOccurrences(of: "#", with: "")
        if let code = Int(cleanDigits), (5...7).contains(cleanDigits.count) {
            isLoading = true
            defer { isLoading = false }
            do {
                let gallery = try await NHentaiService.shared.fetchGallery(id: code)
                jumpGallery = gallery
                return
            } catch NetworkError.cloudflareBlocked {
                needsCloudflare = true
                errorMessage = "Completa la verificación única para abrir #\(code)."
                return
            } catch {
                // Fall back to regular search
            }
        }
        activeTag = nil
        activeQuery = trimmed
        await load(page: 1)
    }

    func searchByTag(_ tag: NHentaiTag) async {
        activeTag = tag
        activeQuery = ""
        searchText = "\(tag.type):\(tag.name)"
        await load(page: 1)
    }

    func clearFilters() async {
        activeTag = nil
        activeQuery = ""
        searchText = ""
        sort = .newest
        await load(page: 1)
    }
}

struct NHentaiView: View {
    @StateObject private var vm = NHentaiViewModel()
    @State private var showCloudflareSheet = false
    @State private var showPageJump = false
    @State private var pageJumpText = ""

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Sort bar matching nhentai.net
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(NHentaiSort.allCases) { option in
                            Button {
                                vm.sort = option
                                vm.activeTag = nil
                                Task { await vm.load(page: 1) }
                            } label: {
                                Text(option.label)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        vm.sort == option && vm.activeTag == nil ? Color.pink : Color.secondary.opacity(0.18),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(vm.sort == option && vm.activeTag == nil ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }

                        if vm.activeTag != nil || !vm.activeQuery.isEmpty {
                            Button {
                                Task { await vm.clearFilters() }
                            } label: {
                                Label("Limpiar", systemImage: "xmark.circle.fill")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.secondary.opacity(0.2), in: Capsule())
                                    .foregroundStyle(.pink)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }

                Group {
                    if vm.isLoading && vm.galleries.isEmpty {
                        Spacer()
                        ProgressView("Cargando nHentai...")
                        Spacer()
                    } else if let error = vm.errorMessage, vm.galleries.isEmpty {
                        Spacer()
                        VStack(spacing: 14) {
                            Image(systemName: vm.needsCloudflare ? "shield.lefthalf.filled" : "exclamationmark.triangle")
                                .font(.largeTitle)
                                .foregroundStyle(.pink)
                            Text(error)
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal)
                            if vm.needsCloudflare {
                                Button("Verificar (0 anuncios)") {
                                    showCloudflareSheet = true
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.pink)
                            }
                            Button("Reintentar") {
                                Task {
                                    WebSessionClient.nhentai.invalidateBootstrap()
                                    await vm.load(page: vm.currentPage)
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                        Spacer()
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView {
                                Color.clear.frame(height: 0).id("top")

                                LazyVGrid(columns: columns, spacing: 10) {
                                    ForEach(vm.galleries) { gallery in
                                        NavigationLink(value: gallery) {
                                            NHentaiCard(gallery: gallery)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.top, 4)

                                // Classic nHentai pagination bar
                                paginationBar { targetPage in
                                    Task {
                                        await vm.load(page: targetPage)
                                        withAnimation { proxy.scrollTo("top", anchor: .top) }
                                    }
                                }
                                .padding(.vertical, 20)
                            }
                            .refreshable {
                                await vm.load(page: vm.currentPage)
                            }
                        }
                    }
                }
            }
            .navigationTitle("nHentai")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        pageJumpText = "\(vm.currentPage)"
                        showPageJump = true
                    } label: {
                        Text("Pág. \(vm.currentPage)")
                            .font(.caption.monospacedDigit())
                    }
                }
            }
            .searchable(text: $vm.searchText, prompt: "Buscar tags, título o #código...")
            .onSubmit(of: .search) {
                Task { await vm.performSearch() }
            }
            .navigationDestination(for: NHentaiGallery.self) { gallery in
                NHentaiDetailView(gallery: gallery) { tag in
                    Task { await vm.searchByTag(tag) }
                }
            }
            .navigationDestination(isPresented: Binding(
                get: { vm.jumpGallery != nil },
                set: { if !$0 { vm.jumpGallery = nil } }
            )) {
                if let gallery = vm.jumpGallery {
                    NHentaiDetailView(gallery: gallery) { tag in
                        Task { await vm.searchByTag(tag) }
                    }
                }
            }
            .alert("Ir a página", isPresented: $showPageJump) {
                TextField("Número (1–\(vm.totalPages))", text: $pageJumpText)
                    .keyboardType(.numberPad)
                Button("Ir") {
                    if let p = Int(pageJumpText), p >= 1 {
                        Task { await vm.load(page: min(p, vm.totalPages)) }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .sheet(isPresented: $showCloudflareSheet) {
                NavigationStack {
                    CloudflareWebView(
                        url: URL(string: "https://nhentai.net/")!,
                        allowedHostSuffix: "nhentai.net",
                        autoCloseConditionJS: nil
                    ) {
                        showCloudflareSheet = false
                        Task {
                            await WebSessionClient.nhentai.syncCookiesToSharedStorage()
                            await WebSessionClient.nhentai.bootstrap(forceReload: true)
                            await vm.load(page: vm.currentPage)
                        }
                    }
                    .navigationTitle("Verificación (0 anuncios)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancelar") { showCloudflareSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") {
                                showCloudflareSheet = false
                                Task {
                                    await WebSessionClient.nhentai.syncCookiesToSharedStorage()
                                    await WebSessionClient.nhentai.bootstrap(forceReload: true)
                                    await vm.load(page: vm.currentPage)
                                }
                            }
                            .bold()
                        }
                    }
                }
            }
            .task {
                if vm.galleries.isEmpty {
                    await vm.load(page: 1)
                }
            }
        }
    }

    private func paginationBar(onSelect: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 10) {
            Button { onSelect(1) } label: {
                Image(systemName: "chevron.left.2")
            }
            .disabled(vm.currentPage <= 1)

            Button { onSelect(vm.currentPage - 1) } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(vm.currentPage <= 1)

            Button {
                pageJumpText = "\(vm.currentPage)"
                showPageJump = true
            } label: {
                Text("\(vm.currentPage) / \(vm.totalPages)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.pink.opacity(0.2), in: Capsule())
                    .foregroundStyle(.pink)
            }

            Button { onSelect(vm.currentPage + 1) } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(vm.currentPage >= vm.totalPages)

            Button { onSelect(vm.totalPages) } label: {
                Image(systemName: "chevron.right.2")
            }
            .disabled(vm.currentPage >= vm.totalPages)
        }
        .buttonStyle(.bordered)
        .tint(.pink)
    }
}

private struct NHentaiCard: View {
    let gallery: NHentaiGallery

    var body: some View {
        ZStack(alignment: .bottom) {
            RemoteImageView(
                url: gallery.coverURL,
                headers: ["Referer": "https://nhentai.net/"]
            )
            .frame(height: 245)
            .frame(maxWidth: .infinity)
            .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.88)],
                startPoint: .center,
                endPoint: .bottom
            )
            .frame(height: 90)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if let lang = gallery.languageBadge {
                        Text(lang)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.pink, in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(.white)
                    }
                    if gallery.totalPages > 0 {
                        Text("\(gallery.totalPages)p")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    Spacer()
                }

                Text(gallery.displayTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
            }
            .padding(7)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct NHentaiDetailView: View {
    let initialGallery: NHentaiGallery
    var onSelectTag: ((NHentaiTag) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var gallery: NHentaiGallery
    @State private var related: [NHentaiGallery] = []
    @State private var isLoadingDetails = false
    @State private var selectedPageIndex: Int?

    init(gallery: NHentaiGallery, onSelectTag: ((NHentaiTag) -> Void)? = nil) {
        self.initialGallery = gallery
        self.onSelectTag = onSelectTag
        _gallery = State(initialValue: gallery)
    }

    private let thumbColumns = [
        GridItem(.adaptive(minimum: 100), spacing: 6)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header card just like nhentai.net/g/{id}/
                HStack(alignment: .top, spacing: 14) {
                    RemoteImageView(
                        url: gallery.coverURL,
                        headers: ["Referer": "https://nhentai.net/"]
                    )
                    .frame(width: 130, height: 185)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .onTapGesture {
                        if !gallery.pageURLs.isEmpty { selectedPageIndex = 0 }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(gallery.fullTitle)
                            .font(.subheadline.bold())
                            .lineLimit(4)

                        if let jp = gallery.title.japanese, !jp.isEmpty, jp != gallery.fullTitle {
                            Text(jp)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }

                        Text("#\(gallery.id)")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.pink)
                            .textSelection(.enabled)

                        HStack(spacing: 12) {
                            Label("\(gallery.totalPages)", systemImage: "doc.on.doc")
                            if let favs = gallery.numFavorites {
                                Label("\(favs)", systemImage: "heart.fill")
                                    .foregroundStyle(.pink)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        if !gallery.pageURLs.isEmpty {
                            Button {
                                selectedPageIndex = 0
                            } label: {
                                Label("Leer", systemImage: "book.open.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.pink)
                        }
                    }
                }

                // Grouped clickable tags
                if !gallery.groupedTags.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(gallery.groupedTags, id: \.type) { group in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.label)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.secondary)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 6)], alignment: .leading, spacing: 6) {
                                    ForEach(group.tags) { tag in
                                        Button {
                                            onSelectTag?(tag)
                                            dismiss()
                                        } label: {
                                            Text(tag.name)
                                                .font(.caption2.weight(.medium))
                                                .lineLimit(1)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .frame(maxWidth: .infinity)
                                                .background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 6))
                                                .foregroundStyle(.primary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }

                // Page thumbnails preview grid
                if isLoadingDetails && gallery.pageThumbURLs.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("Cargando páginas...")
                        Spacer()
                    }
                } else if !gallery.pageThumbURLs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Páginas (\(gallery.pageThumbURLs.count))")
                            .font(.subheadline.bold())

                        LazyVGrid(columns: thumbColumns, spacing: 6) {
                            ForEach(Array(gallery.pageThumbURLs.enumerated()), id: \.offset) { idx, thumbURL in
                                Button {
                                    selectedPageIndex = idx
                                } label: {
                                    RemoteImageView(
                                        url: thumbURL,
                                        headers: ["Referer": "https://nhentai.net/"]
                                    )
                                    .frame(height: 145)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(alignment: .bottomTrailing) {
                                        Text("\(idx + 1)")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                                            .foregroundStyle(.white)
                                            .padding(4)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Related galleries
                if !related.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Relacionados")
                            .font(.subheadline.bold())
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(related) { item in
                                    NavigationLink(value: item) {
                                        NHentaiCard(gallery: item)
                                            .frame(width: 145)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("#\(gallery.id)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(isPresented: Binding(
            get: { selectedPageIndex != nil },
            set: { if !$0 { selectedPageIndex = nil } }
        )) {
            NHentaiReaderView(gallery: gallery, startIndex: selectedPageIndex ?? 0)
        }
        .task {
            if gallery.pageURLs.isEmpty {
                isLoadingDetails = true
                if let full = try? await NHentaiService.shared.fetchGallery(id: gallery.id) {
                    gallery = full
                }
                isLoadingDetails = false
            }
            related = await NHentaiService.shared.fetchRelated(galleryId: gallery.id)
        }
    }
}

struct NHentaiReaderView: View {
    let gallery: NHentaiGallery
    let startIndex: Int

    @State private var currentPage: Int
    @State private var verticalMode = true
    @State private var showControls = true

    init(gallery: NHentaiGallery, startIndex: Int = 0) {
        self.gallery = gallery
        self.startIndex = startIndex
        _currentPage = State(initialValue: startIndex)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()

            if verticalMode {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(gallery.pageURLs.enumerated()), id: \.offset) { index, url in
                                RemoteImageView(
                                    url: url,
                                    headers: ["Referer": "https://nhentai.net/"],
                                    contentMode: .fit
                                )
                                .frame(maxWidth: .infinity)
                                .id(index)
                                .onAppear { currentPage = index }
                            }
                        }
                    }
                    .onAppear {
                        if startIndex > 0 {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                proxy.scrollTo(startIndex, anchor: .top)
                            }
                        }
                    }
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showControls.toggle()
                        }
                    }
                }
            } else {
                TabView(selection: $currentPage) {
                    ForEach(Array(gallery.pageURLs.enumerated()), id: \.offset) { index, url in
                        RemoteImageView(
                            url: url,
                            headers: ["Referer": "https://nhentai.net/"],
                            contentMode: .fit
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .tag(index)
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showControls.toggle()
                            }
                        }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }

            if showControls && !gallery.pageURLs.isEmpty {
                HStack(spacing: 12) {
                    Text("\(currentPage + 1) / \(gallery.pageURLs.count)")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())

                    Spacer()

                    Button {
                        verticalMode.toggle()
                    } label: {
                        Label(verticalMode ? "Vertical" : "Paginado", systemImage: verticalMode ? "arrow.up.and.down" : "arrow.left.and.right")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .navigationTitle(gallery.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(showControls ? .visible : .hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }
}
