import SwiftUI

enum HubSite: String, CaseIterable, Identifiable {
    case nhentai
    case hanime
    case pixiv

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nhentai: return "nHentai"
        case .hanime: return "Hanime"
        case .pixiv: return "Pixiv"
        }
    }

    var systemImage: String {
        switch self {
        case .nhentai: return "book.closed.fill"
        case .hanime: return "play.rectangle.fill"
        case .pixiv: return "paintbrush.fill"
        }
    }

    var homeURL: URL {
        switch self {
        case .nhentai: return URL(string: "https://nhentai.net/")!
        case .hanime: return URL(string: "https://hanime.tv/search")!
        case .pixiv: return URL(string: "https://www.pixiv.net/en/")!
        }
    }

    /// Strict main-frame navigation allowlist. Any host outside this list is blocked (0 ads / 0 redirects).
    var allowedNavigationHostSuffixes: [String] {
        switch self {
        case .nhentai:
            return [
                "nhentai.net",
                "cloudflare.com",
                "challenges.cloudflare.com",
                "hcaptcha.com",
                "recaptcha.net"
            ]
        case .hanime:
            return [
                "hanime.tv",
                "cloudflare.com",
                "challenges.cloudflare.com",
                "hcaptcha.com",
                "recaptcha.net"
            ]
        case .pixiv:
            return [
                "pixiv.net",
                "accounts.pixiv.net",
                "pximg.net",
                "accounts.google.com",
                "cloudflare.com",
                "challenges.cloudflare.com",
                "hcaptcha.com",
                "recaptcha.net"
            ]
        }
    }

    /// Returns true if the URL's host is allowed for top-level navigation in this tab.
    func isAllowedNavigationURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "about" || scheme == "blob" || scheme == "data" { return true }
        guard scheme == "http" || scheme == "https" else { return false }
        guard let host = url.host?.lowercased() else { return false }
        return allowedNavigationHostSuffixes.contains { suffix in
            host == suffix || host.hasSuffix(".\(suffix)")
        }
    }

    /// Hosts allowed for external links inside inline DOM cards (for surgical ad stripping).
    var primaryDomain: String {
        switch self {
        case .nhentai: return "nhentai.net"
        case .hanime: return "hanime.tv"
        case .pixiv: return "pixiv.net"
        }
    }

    /// Extra CSS injected on document-start to collapse ad slots cleanly with zero empty boxes.
    var extraHideCSS: String {
        switch self {
        case .nhentai:
            return """
            section.advertisement,
            .advertisement,
            #ad-container,
            #ads,
            .ads,
            .ad-banner,
            .ad-container,
            .ad-slot,
            .reader-ad,
            [id*="exoclick"],
            [class*="exoclick"],
            [id*="juicyads"],
            [class*="juicyads"],
            [id*="trafficjunky"],
            [class*="trafficjunky"],
            [id*="popads"],
            [class*="popunder"],
            video,
            a[href*="1xbet"],
            a[href*="a.1xbet"],
            iframe:not([src*="cloudflare"]):not([src*="hcaptcha"]):not([src*="recaptcha"]):not([src*="nhentai.net"]) {
                display: none !important;
                height: 0 !important;
                min-height: 0 !important;
                margin: 0 !important;
                padding: 0 !important;
                visibility: hidden !important;
                pointer-events: none !important;
            }
            """
        case .hanime:
            return """
            .advertisement,
            .ad,
            .ads,
            .ad-container,
            .ad-banner,
            .ad-slot,
            .htv-ad,
            .banner-ad,
            .promo-banner,
            .sponsor,
            .sponsored,
            .hv-ad,
            [class*="ad-wrapper"],
            [class*="ad_container"],
            [class*="sponsor"],
            [class*="nutaku"],
            [id*="exoclick"],
            [id*="juicyads"],
            [id*="trafficjunky"],
            [id*="popads"],
            a[href*="nutaku"],
            a[href*="jlist"],
            a[href*="chaturbate"],
            a[href*="stripchat"],
            a[href*="bongacams"],
            a[href*="livejasmin"],
            a[href*="jerkmate"],
            a[href*="fakku.net"],
            a[href*="crakrevenue"],
            a[href*="exoclick"],
            a[href*="juicyads"],
            a[href*="trafficjunky"],
            iframe:not([src*="cloudflare"]):not([src*="hcaptcha"]):not([src*="recaptcha"]):not([src*="hanime.tv"]) {
                display: none !important;
                height: 0 !important;
                min-height: 0 !important;
                margin: 0 !important;
                padding: 0 !important;
                visibility: hidden !important;
                pointer-events: none !important;
            }
            """
        case .pixiv:
            return """
            .ad,
            .ads,
            .ad-banner,
            .ad-container,
            .ad-slot,
            ._ad-container,
            .ad-footer,
            .ad-header,
            [id^="div-gpt-ad"],
            [id^="google_ads"],
            [class*="ad-iframe"],
            [data-ga4-label*="ad_"],
            iframe[title*="ad" i],
            iframe[title*="Advertisement" i],
            iframe[src*="doubleclick"],
            iframe[src*="googlesyndication"],
            iframe[src*="criteo"],
            iframe[src*="microad"],
            iframe[src*="fluct"],
            iframe[src*="geniee"],
            iframe[src*="yimg"],
            iframe[src*="amazon-adsystem"],
            iframe:not([src*="pixiv.net"]):not([src*="recaptcha"]):not([src*="cloudflare"]):not([src*="hcaptcha"]):not([src*="google.com/recaptcha"]) {
                display: none !important;
                height: 0 !important;
                min-height: 0 !important;
                margin: 0 !important;
                padding: 0 !important;
                visibility: hidden !important;
                pointer-events: none !important;
            }
            """
        }
    }
}
