// AdBanner.swift
// HouseholdApp
//
// The one ad in the app: a full-width banner between the tab content and the
// bottom bar (RootView). It takes no space until an ad has loaded.

import SwiftUI
import GoogleMobileAds

struct AdBanner: View {
    @EnvironmentObject private var ads: AdsController
    /// Collapsed rather than removed (keyboard up), so the same ad comes back
    /// instead of a new request each time.
    var isCollapsed: Bool

    @State private var isLoaded = false
    @State private var width: CGFloat = 0

    private var isVisible: Bool { isLoaded && !isCollapsed }
    /// Full width, 50 to 90 pt tall. Google marks this deprecated in favour of
    /// `largeAnchoredAdaptiveBanner`, which can reach 150 pt: too much of a
    /// list this dense. If it's ever removed, use AdSizeBanner (320×50).
    private var adSize: AdSize { currentOrientationAnchoredAdaptiveBanner(width: width) }

    @ViewBuilder
    private var banner: some View {
        if AdsController.usesPlaceholder {
            Color.gray.opacity(0.3).overlay { Text("Ad placeholder").font(.footnote) }
                .onAppear { isLoaded = true }
        } else {
            BannerAdView(size: adSize, isLoaded: $isLoaded)
        }
    }

    var body: some View {
        if ads.canShowAds {
            VStack(spacing: 0) {
                Divider()
                if width > 0 {
                    banner
                        .frame(width: adSize.size.width, height: adSize.size.height)
                        .id(width)   // rotating an iPad needs a new banner
                        // Space around it, so a tap meant for a tab isn't an ad tap.
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Advertisement")
                }
            }
            .frame(maxWidth: .infinity)
            .background(.bar)
            .frame(height: isVisible ? nil : 0, alignment: .top)
            .clipped()
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { width = proxy.size.width }
                        .onChange(of: proxy.size.width) { _, new in width = new }
                }
            }
        }
    }
}

private struct BannerAdView: UIViewRepresentable {
    let size: AdSize
    @Binding var isLoaded: Bool

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: size)
        banner.adUnitID = AdsController.bannerUnitID
        banner.delegate = context.coordinator
        banner.load(Request())   // later refreshes follow the ad unit's setting in AdMob
        return banner
    }

    func updateUIView(_ banner: BannerView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(isLoaded: $isLoaded) }

    final class Coordinator: NSObject, BannerViewDelegate {
        private let isLoaded: Binding<Bool>
        init(isLoaded: Binding<Bool>) { self.isLoaded = isLoaded }

        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            withMotion(.easeOut(duration: 0.2)) { isLoaded.wrappedValue = true }
        }

        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            #if DEBUG
            print("Banner ad failed to load: \(error.localizedDescription)")
            #endif
        }
    }
}
