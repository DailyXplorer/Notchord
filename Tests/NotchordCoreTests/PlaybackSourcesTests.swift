import Foundation
import Testing
@testable import NotchordCore

struct PlaybackSourcesTests {
  @Test func appsAreIdentifiedByBundleAndWebsitesByExactDomain() {
    var sources = PlaybackSources()
    #expect(sources.allows(Track(title: "Voice message", sourceBundleID: "com.apple.Music")))
    #expect(sources.allows(Track(title: "Song", sourceBundleID: "com.spotify.client")))
    #expect(!sources.allows(Track(title: "YouTube", sourceBundleID: "net.whatsapp.WhatsApp")))
    #expect(!sources.allows(Track(title: "YouTube", sourceBundleID: "app.lithium.browser")))
    #expect(!sources.allows(Track(title: "Music")))
    var web = Track(title: "Song", sourceBundleID: "app.lithium.browser", website: "WWW.YouTube.COM.")
    #expect(sources.allows(web))
    sources.sites.remove("youtube.com")
    #expect(!sources.allows(web))
    web.website = "music.youtube.com"
    #expect(sources.allows(web))
    for domain in ["web.whatsapp.com", "notyoutube.com", "music.youtube.com.example.org", "example.com", ""] {
      web.website = domain
      #expect(!sources.allows(web))
    }
    sources.sites.insert("example.com")
    web.website = "example.com"
    #expect(sources.allows(web))
  }

  @Test func websiteSettingsNeverStorePathsOrCredentials() {
    for invalid in ["", "https://example.com", "music.example.com/one", "user@example.com", "*.com",
                    "example.com?key", "a..com", "-x.com", "a-.example", ".example.com"] {
      #expect(PlaybackSources.domain(invalid) == nil)
    }
    #expect(PlaybackSources.domain("  Music.Example.com  ") == "music.example.com")
  }

  @Test func aDifferentSiteInTheSameBrowserIsADifferentItem() throws {
    let data = Data(#"{"type":"nowPlaying","title":"A","bundleID":"example.browser","website":"open.spotify.com"}"#.utf8)
    guard case .nowPlaying(let item, _) = try BridgeEvent.decode(line: data, receivedAt: .now) else {
      Issue.record("Missing browser track")
      return
    }
    #expect(item.track.website == "open.spotify.com")
    var next = item.track
    next.website = "web.whatsapp.com"
    #expect(!item.track.isSameItem(as: next))
  }
}
