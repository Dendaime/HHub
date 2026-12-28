import SwiftUI

struct ContentView: View {
    @State private var selectedTab: HubSite = .nhentai

    @StateObject private var nhentaiController = SiteWebController(site: .nhentai)
    @StateObject private var hanimeController = SiteWebController(site: .hanime)
    @StateObject private var pixivController = SiteWebController(site: .pixiv)

    var body: some View {
        TabView(selection: $selectedTab) {
            HubSiteScreen(controller: nhentaiController)
                .tabItem {
                    Label(HubSite.nhentai.title, systemImage: HubSite.nhentai.systemImage)
                }
                .tag(HubSite.nhentai)

            HubSiteScreen(controller: hanimeController)
                .tabItem {
                    Label(HubSite.hanime.title, systemImage: HubSite.hanime.systemImage)
                }
                .tag(HubSite.hanime)

            HubSiteScreen(controller: pixivController)
                .tabItem {
                    Label(HubSite.pixiv.title, systemImage: HubSite.pixiv.systemImage)
                }
                .tag(HubSite.pixiv)
        }
        .tint(.pink)
    }
}
