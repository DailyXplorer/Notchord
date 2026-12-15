import AppKit
import CryptoKit
import NotchordCore
import Testing

@testable import Notchord

@MainActor
struct SourceMenuTests {
  @Test func disablingAnAppAndAWebsiteSurvivesRelaunch() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = NotchModel()
    let settings = SourceMenu(defaults: defaults) { model.sources = $0 }
    let menu = NSMenu()
    settings.addItems(to: menu)
    for (name, title) in [("Allowed Apps", "Music"), ("Allowed Websites", "youtube.com")] {
      let submenu = try #require(menu.item(withTitle: name)?.submenu)
      let item = try #require(submenu.item(withTitle: title))
      #expect(item.state == .on)
      submenu.performActionForItem(at: submenu.index(of: item))
    }
    let saved = SourceMenu(defaults: defaults) { _ in }
    #expect(saved.sources == model.sources)
    #expect(saved.sources.apps["com.apple.Music"] == nil)
    #expect(!saved.sources.sites.contains("youtube.com"))
    #expect(saved.sources.sites.contains("music.youtube.com"))
    #expect(BrowserApps.contains("app.lithium.browser"))
    #expect(!BrowserApps.contains("com.apple.Music"))
  }

  @Test func aWebKitProcessCannotReuseAnotherSitesTitleOrCover() {
    let model = NotchModel()
    let song = "Sample track"
    let site = LithiumSite(host: "www.youtube.com", titleHash: Data(SHA256.hash(data: Data(song.utf8))))
    #expect(site.website(for: "Voice message") == nil)
    var report = NowPlaying(
      track: Track(title: song, sourceBundleID: LithiumSite.browserID, sourcePID: 42, clientPID: 43,
                   website: site.website(for: song)),
      clock: PlaybackClock(elapsed: 10, measuredAt: Date(), rate: 1, duration: 60), isPlaying: true)
    model.handle(.nowPlaying(report, artwork: nil))
    #expect(model.presentation == .compact)
    report.track.website = "web.whatsapp.com"
    model.handle(.nowPlaying(report, artwork: nil))
    #expect(model.presentation == .hidden)
    #expect(model.state.nowPlaying == nil)
  }
}
