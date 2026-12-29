import Foundation
import WebKit

/// Multi-layer Zero-Ads engine combining:
/// 1) Native C++ WKContentRuleList blocking 100+ ad/popunder/cam/tracker networks & third-party ad frames.
/// 2) Document-start JS shield locking window.open, neutralizing click-hijack overlays, and stripping ad DOM nodes.
/// 3) Site-specific CSS collapsing ad containers cleanly so the original UI renders with zero spam.
enum ZeroAdsEngine {
    static let ruleListIdentifier = "hhub-zero-ads-v2"
    static let messageHandlerName = "hhubAdBlock"

    static let adDomainSuffixes: [String] = [
        // Adult ad networks & popunders
        "exoclick.com", "exosrv.com", "exdynsrv.com", "exosrv.net",
        "realsrv.com", "magsrv.com", "pemsrv.com", "tsyndicate.com",
        "juicyads.com", "trafficjunky.com", "trafficjunky.net",
        "trafficstars.com", "ero-advertising.com", "plugrush.com",
        "adtng.com", "crakrevenue.com", "adspyglass.com", "twinrdsrv.com",
        "popads.net", "popcash.net", "propellerads.com", "adsterra.com",
        "hilltopads.net", "clickadu.com", "onclkds.com", "monetag.com",
        "adcash.com", "bidvertiser.com", "clicksor.com", "clickaine.com",
        "galaksion.com", "evadav.com", "pushhouse.com", "richads.com",
        "admaven.com", "kadam.net", "zeropark.com", "rollerads.com",
        "mondiad.com", "mybid.io", "clksite.com", "trackwilltrk.com",
        "go2cloud.org", "voluumtrk.com", "lospollos.com", "adcombo.com",
        "highperformanceformat.com", "profitablecpmrate.com", "highrevenuegate.com",
        "bidgear.com", "acint.net", "a-ads.com", "aads.com", "bitmedia.io",
        "coinzilla.com", "cointraffic.io", "adskeeper.com", "mgid.com",
        "revcontent.com", "zergnet.com",
        // Betting / outstream video ad spam
        "1xbet.com", "1x-bet.com", "melbet.com", "betwinner.com", "linebet.com",
        "mostbet.com", "22bet.com", "parimatch.com", "stake.com", "bc.game",
        "adsco.re", "onclckmn.com", "syndication.exdynsrv.com",
        // Adult cam / sponsor spam
        "chaturbate.com", "stripchat.com", "bongacams.com", "livejasmin.com",
        "cam4.com", "myfreecams.com", "camsoda.com", "jerkmate.com",
        "nutaku.net", "nutaku.com", "jlist.com", "xlovecam.com",
        "flirt4free.com", "imlive.com", "adultfriendfinder.com",
        "onlyfans.com", "fansly.com",
        // General ad networks & trackers (Google, Criteo, JP networks used by Pixiv)
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "google-analytics.com", "googletagmanager.com", "amazon-adsystem.com",
        "criteo.com", "criteo.net", "outbrain.com", "taboola.com",
        "adnxs.com", "pubmatic.com", "rubiconproject.com", "openx.net",
        "adform.net", "smartadserver.com", "yieldmo.com", "indexww.com",
        "casalemedia.com", "sharethrough.com", "media.net", "quantserve.com",
        "scorecardresearch.com", "hotjar.com", "clarity.ms", "mc.yandex.ru",
        "yandex.ru", "ads-twitter.com", "connect.facebook.net",
        "microad.jp", "microad.net", "fluct.jp", "geniee.jp", "genieesspv.jp",
        "im-apps.net", "fout.jp", "yjtag.yahoo.co.jp", "yads.c.yimg.jp",
        "ad-stir.com", "nend.net", "i-mobile.co.jp", "kauli.net",
        "adingo.jp", "logly.co.jp", "popin.cc", "uzou.jp", "gmossp-sp.jp",
        "socdm.com", "amoad.com", "bypass.jp", "zucks.net", "dable.io",
        "adjust.com", "appsflyer.com", "branch.io", "bat.bing.com",
        "browser-intake-datadoghq.com", "sentry.io"
    ]

    static func buildRuleListJSON() -> String {
        var rules: [[String: Any]] = []

        // Rule 1: Block every request targeting any known ad/popunder/cam/tracker domain
        // (Must use url-filter — WKContentRuleList's if-domain matches the top-level document, not the target.)
        for domain in adDomainSuffixes {
            let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
            rules.append([
                "trigger": [
                    "url-filter": "^https?://([a-z0-9-]+\\.)*\(escaped)([/:?#]|$)"
                ],
                "action": ["type": "block"]
            ])
        }

        // Rule 2: Block common ad script / VAST / popunder URL patterns
        rules.append([
            "trigger": [
                "url-filter": "^https?://[^/]*(popunder|popads|adserver|adservice|exoclick|juicyads|trafficjunky|tsyndicate|realsrv|magsrv|pemsrv|doubleclick|googlesyndication|adsterra|propellerads|crakrevenue)",
                "resource-type": ["script", "document", "raw", "image", "media"]
            ],
            "action": ["type": "block"]
        ])

        // Rule 3: Block third-party ad/vast/pre-roll endpoints (scoped carefully to avoid legit media)
        rules.append([
            "trigger": [
                "url-filter": "(/vast\\.xml|/vmap\\.xml|/popunder\\.js|/pop\\.js|/pre-roll|/preroll|/adserver/|/pagead/|/gpt/pubads|show_ads\\.js|adsbygoogle\\.js)",
                "resource-type": ["script", "raw", "document", "media"]
            ],
            "action": ["type": "block"]
        ])

        // Rule 4: Hide universal ad containers & ad iframes
        rules.append([
            "trigger": ["url-filter": ".*"],
            "action": [
                "type": "css-display-none",
                "selector": "section.advertisement, .advertisement, .ad-container, .ad-banner, .ad-slot, .ads-container, [id^='div-gpt-ad'], [id^='google_ads'], iframe[src*='doubleclick'], iframe[src*='googlesyndication'], iframe[src*='exoclick'], iframe[src*='juicyads'], iframe[src*='trafficjunky'], iframe[src*='tsyndicate'], iframe[src*='criteo'], iframe[title*='Advertisement'], iframe[title*='advertisement'], a[href*='nutaku.'], a[href*='chaturbate.'], a[href*='stripchat.'], a[href*='jerkmate.'], a[href*='crakrevenue.']"
            ]
        ])

        guard let data = try? JSONSerialization.data(withJSONObject: rules),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }

    static func compileRuleList() async -> WKContentRuleList? {
        let json = buildRuleListJSON()
        return await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                WKContentRuleListStore.default().compileContentRuleList(
                    forIdentifier: ruleListIdentifier,
                    encodedContentRuleList: json
                ) { list, error in
                    if let error {
                        print("[ZeroAdsEngine] compileContentRuleList error: \(error.localizedDescription)")
                    }
                    continuation.resume(returning: list)
                }
            }
        }
    }

    /// Generates a hardened document-start shield tailored to the given site.
    static func shieldScript(for site: HubSite) -> String {
        let allowedHosts = site.allowedNavigationHostSuffixes
        let allowedJSON: String
        if let data = try? JSONSerialization.data(withJSONObject: allowedHosts),
           let str = String(data: data, encoding: .utf8) {
            allowedJSON = str
        } else {
            allowedJSON = "[\"\(site.primaryDomain)\"]"
        }

        let escapedCSS = site.extraHideCSS
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "$", with: "\\$")

        let adDomainFragments = [
            "exoclick", "exosrv", "realsrv", "magsrv", "pemsrv", "tsyndicate",
            "juicyads", "trafficjunky", "trafficstars", "popads", "popcash",
            "propellerads", "adsterra", "hilltopads", "clickadu", "onclkds",
            "monetag", "adcash", "bidvertiser", "crakrevenue", "adspyglass",
            "chaturbate", "stripchat", "bongacams", "livejasmin", "cam4",
            "myfreecams", "camsoda", "jerkmate", "nutaku", "jlist", "doubleclick",
            "googlesyndication", "googleadservices", "criteo", "outbrain",
            "taboola", "microad", "fluct.jp", "geniee", "ad-stir", "nend.net",
            "mgid.com", "adskeeper", "revcontent", "plugrush", "ero-advertising",
            "highrevenuegate", "profitablecpmrate", "highperformanceformat",
            "lospollos", "adcombo", "evadav", "richads", "galaksion", "clickaine"
        ]
        let adFragmentsJSON: String
        if let data = try? JSONSerialization.data(withJSONObject: adDomainFragments),
           let str = String(data: data, encoding: .utf8) {
            adFragmentsJSON = str
        } else {
            adFragmentsJSON = "[]"
        }

        return """
        (function() {
            'use strict';
            const ALLOWED_SUFFIXES = \(allowedJSON);
            const AD_FRAGMENTS = \(adFragmentsJSON);
            const PRIMARY_DOMAIN = '\(site.primaryDomain)';
            const HANDLER_NAME = '\(messageHandlerName)';

            function reportBlock(reason) {
                try {
                    window.webkit?.messageHandlers?.[HANDLER_NAME]?.postMessage({ reason: reason || 'ad' });
                } catch (_) {}
            }

            function isAllowedHost(hostname) {
                if (!hostname) return true;
                const h = hostname.toLowerCase();
                return ALLOWED_SUFFIXES.some(s => h === s || h.endsWith('.' + s));
            }

            function isAdURL(rawUrl) {
                if (!rawUrl || typeof rawUrl !== 'string') return false;
                const lower = rawUrl.toLowerCase();
                if (AD_FRAGMENTS.some(f => lower.includes(f))) return true;
                return false;
            }

            function isExternalSpamURL(rawUrl) {
                if (!rawUrl || typeof rawUrl !== 'string') return false;
                if (rawUrl.startsWith('/') || rawUrl.startsWith('#') || rawUrl.startsWith('?')) return false;
                if (rawUrl.startsWith('javascript:') || rawUrl.startsWith('about:')) return false;
                try {
                    const u = new URL(rawUrl, location.href);
                    if (u.protocol !== 'http:' && u.protocol !== 'https:') return true;
                    return !isAllowedHost(u.hostname);
                } catch (_) {
                    return false;
                }
            }

            // 1) Permanently lock window.open (blocks all popups & popunders)
            try {
                const blockedOpen = function() {
                    reportBlock('popup');
                    return null;
                };
                Object.defineProperty(window, 'open', {
                    value: blockedOpen,
                    writable: false,
                    configurable: false
                });
            } catch (_) {
                window.open = function() { reportBlock('popup'); return null; };
            }

            // 2) Inject site-specific CSS immediately & keep it attached
            function injectCSS() {
                if (document.getElementById('hhub-zero-ads-style')) return;
                const style = document.createElement('style');
                style.id = 'hhub-zero-ads-style';
                style.textContent = `\(escapedCSS)`;
                (document.head || document.documentElement).appendChild(style);
            }
            injectCSS();

            // 3) Block programmatic anchor clicks pointing outside the allowed origin
            const origAnchorClick = HTMLAnchorElement.prototype.click;
            HTMLAnchorElement.prototype.click = function() {
                const href = this.getAttribute('href') || '';
                if (isAdURL(href) || isExternalSpamURL(href)) {
                    reportBlock('redirect-click');
                    return;
                }
                return origAnchorClick.apply(this, arguments);
            };

            // 4) Block dynamically inserted ad scripts & ad iframes
            const origCreateElement = document.createElement.bind(document);
            document.createElement = function(tagName, options) {
                const el = origCreateElement(tagName, options);
                const tag = String(tagName || '').toLowerCase();
                if (tag === 'script' || tag === 'iframe') {
                    const origSetAttr = el.setAttribute.bind(el);
                    el.setAttribute = function(name, value) {
                        if (String(name).toLowerCase() === 'src' && isAdURL(String(value))) {
                            reportBlock(tag);
                            return;
                        }
                        return origSetAttr(name, value);
                    };
                }
                return el;
            };

            // 5) Kill click-hijacks on external links & target=_blank spam in capture phase
            ['click', 'auxclick'].forEach(evtName => {
                document.addEventListener(evtName, function(e) {
                    const a = e.target && e.target.closest ? e.target.closest('a') : null;
                    if (a) {
                        const href = a.getAttribute('href') || '';
                        if (isAdURL(href) || isExternalSpamURL(href)) {
                            e.preventDefault();
                            e.stopImmediatePropagation();
                            reportBlock('external-link');
                            return false;
                        }
                        // Force allowed target="_blank" links to open in the same tab cleanly
                        if (a.target === '_blank' && href) {
                            a.removeAttribute('target');
                        }
                    }

                    // Neutralize invisible full-screen click-hijack overlays (common on nHentai/Hanime!)
                    const el = e.target;
                    if (el && el !== document.body && el !== document.documentElement) {
                        const cs = window.getComputedStyle(el);
                        const rect = el.getBoundingClientRect();
                        const coversScreen = rect.width >= window.innerWidth * 0.75 && rect.height >= window.innerHeight * 0.75;
                        const z = parseInt(cs.zIndex, 10) || 0;
                        const opacity = parseFloat(cs.opacity);
                        const isTransparent = opacity < 0.05 || cs.backgroundColor === 'rgba(0, 0, 0, 0)' || cs.backgroundColor === 'transparent';
                        const hasNoMeaningfulContent = !el.querySelector('img, video, input, button, form, iframe[src*="cloudflare"], iframe[src*="hcaptcha"], iframe[src*="recaptcha"]') && (el.innerText || '').trim().length < 5;
                        if ((cs.position === 'fixed' || cs.position === 'absolute') && coversScreen && z >= 500 && isTransparent && hasNoMeaningfulContent) {
                            e.preventDefault();
                            e.stopImmediatePropagation();
                            el.remove();
                            reportBlock('overlay');
                            return false;
                        }
                    }
                }, true);
            });

            // 6) Continuously purge ad containers, external promo banners, and ad iframes
            function purgeAds() {
                injectCSS();
                let removed = 0;

                // Remove obvious ad/sponsor blocks
                const selectors = [
                    'section.advertisement',
                    '.advertisement',
                    '.ad-container',
                    '.ad-banner',
                    '.ad-slot',
                    '.htv-ad',
                    '.reader-ad',
                    '[id^="div-gpt-ad"]',
                    '[id^="google_ads"]'
                ];
                selectors.forEach(sel => {
                    document.querySelectorAll(sel).forEach(node => {
                        node.remove();
                        removed++;
                    });
                });

                // Remove third-party ad iframes (never touch Cloudflare / CAPTCHA / same-site iframes)
                document.querySelectorAll('iframe').forEach(frame => {
                    const src = frame.getAttribute('src') || '';
                    if (!src) return;
                    const lower = src.toLowerCase();
                    if (lower.includes('cloudflare') || lower.includes('hcaptcha') || lower.includes('recaptcha') || lower.includes(PRIMARY_DOMAIN)) {
                        return;
                    }
                    if (isAdURL(src) || isExternalSpamURL(src)) {
                        frame.remove();
                        removed++;
                    }
                });

                // Remove promo anchors whose sole content is an ad banner image pointing outside the site
                document.querySelectorAll('a[href^="http"]').forEach(a => {
                    const href = a.getAttribute('href') || '';
                    if (!isAdURL(href) && !isExternalSpamURL(href)) return;
                    // On Pixiv keep legitimate profile bio/social text links, only strip obvious ad banners/cards
                    if (PRIMARY_DOMAIN === 'pixiv.net' && !isAdURL(href)) return;
                    const img = a.querySelector('img');
                    if (img || isAdURL(href)) {
                        const parent = a.closest('section, .ad, .advertisement, .promo, .banner');
                        if (parent && parent.querySelectorAll('a').length <= 2) {
                            parent.remove();
                        } else {
                            a.remove();
                        }
                        removed++;
                    }
                });

                // Remove invisible full-screen click-trap layers
                document.querySelectorAll('div, a, span').forEach(el => {
                    const st = el.style;
                    if (!st) return;
                    if (st.position === 'fixed' && (parseInt(st.zIndex, 10) || 0) >= 99999) {
                        const rect = el.getBoundingClientRect();
                        if (rect.width >= window.innerWidth * 0.7 && rect.height >= window.innerHeight * 0.7) {
                            const hasInteractive = el.querySelector('input, button, form, video, iframe[src*="cloudflare"], iframe[src*="hcaptcha"], iframe[src*="recaptcha"]');
                            if (!hasInteractive && (el.innerText || '').trim().length < 5) {
                                el.remove();
                                removed++;
                            }
                        }
                    }
                });

                if (removed > 0) {
                    reportBlock('dom-purge');
                }
            }

            if (document.readyState === 'loading') {
                document.addEventListener('DOMContentLoaded', purgeAds, { once: true });
            } else {
                purgeAds();
            }

            // Re-run on dynamic SPA updates (Hanime Nuxt, Pixiv React, nHentai reader)
            const observer = new MutationObserver(() => {
                clearTimeout(window.__hhubPurgeTimer);
                window.__hhubPurgeTimer = setTimeout(purgeAds, 180);
            });
            const startObserver = () => {
                if (document.documentElement) {
                    observer.observe(document.documentElement, { childList: true, subtree: true });
                }
            };
            startObserver();
            document.addEventListener('DOMContentLoaded', startObserver, { once: true });
            window.addEventListener('hhub-cleanup', purgeAds);
        })();
        """
    }
}
