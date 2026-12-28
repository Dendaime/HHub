import SwiftUI

struct ContentView: View {
    @State private var selectedTab: SourceTab = .nhentai

    enum SourceTab: Hashable {
        case nhentai
        case hanime
        case pixiv
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NHentaiView()
                .tabItem {
                    Label("nHentai", systemImage: "book.closed.fill")
                }
                .tag(SourceTab.nhentai)

            HanimeView()
                .tabItem {
                    Label("Hanime", systemImage: "play.rectangle.fill")
                }
                .tag(SourceTab.hanime)

            PixivView()
                .tabItem {
                    Label("Pixiv", systemImage: "paintbrush.fill")
                }
                .tag(SourceTab.pixiv)
        }
        .tint(.pink)
    }
}
