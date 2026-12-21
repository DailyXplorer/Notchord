import Foundation
import NotchordCore
import Testing

@testable import Notchord

/// The dictionaries follow the format that SkyLight returned on macOS 27.
struct FullScreenSpacesTests {
  private func display(_ id: String, type: Int) -> [String: Any] {
    ["Display Identifier": id, "Current Space": ["ManagedSpaceID": 7, "type": type], "Spaces": [["type": 4]]]
  }

  @Test func onlyTheCurrentSpaceOfTheDisplayCounts() {
    let displays = [display("built-in", type: 0), display("external", type: 4)]
    #expect(!FullScreenSpaces.isFullScreen("built-in", in: displays))
    #expect(FullScreenSpaces.isFullScreen("external", in: displays))
    #expect(!FullScreenSpaces.isFullScreen("unplugged", in: displays))
  }

  @Test func displaysThatShareTheirSpacesUseTheSingleEntry() {
    #expect(FullScreenSpaces.isFullScreen("built-in", in: [display("Main", type: 4)]))
    #expect(!FullScreenSpaces.isFullScreen("built-in", in: [display("Main", type: 0)]))
  }

  @Test func anUnknownFormatLeavesThePanelVisible() {
    #expect(!FullScreenSpaces.isFullScreen("built-in", in: []))
    #expect(!FullScreenSpaces.isFullScreen("built-in", in: [["Display Identifier": "built-in"]]))
  }
}

@MainActor
struct HideInFullScreenTests {
  private func makeDefaults() throws -> UserDefaults {
    let name = "NotchordTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defaults.removePersistentDomain(forName: name)
    return defaults
  }

  private let song = NowPlaying(
    track: Track(title: "Song", sourceBundleID: "com.apple.Music"),
    clock: PlaybackClock(elapsed: 0, measuredAt: Date(), rate: 1, duration: 200), isPlaying: true)

  @Test func thePanelHidesInFullScreenAndReturns() throws {
    let model = NotchModel(defaults: try makeDefaults())
    model.handle(.nowPlaying(song, artwork: nil))
    model.displayFullScreenChanged(true)
    #expect(model.presentation == .hidden)
    // Playback can stop and start again while the app stays in full screen.
    model.handle(.idle)
    model.handle(.nowPlaying(song, artwork: nil))
    #expect(model.presentation == .hidden)
    model.displayFullScreenChanged(false)
    #expect(model.presentation == .compact)
  }

  @Test func theMenuSettingAppliesAtOnceAndPersists() throws {
    let defaults = try makeDefaults()
    let model = NotchModel(defaults: defaults)
    model.handle(.nowPlaying(song, artwork: nil))
    model.displayFullScreenChanged(true)
    model.hidesInFullScreen = false
    #expect(model.presentation == .compact)
    #expect(!NotchModel(defaults: defaults).hidesInFullScreen)
    model.hidesInFullScreen = true
    #expect(model.presentation == .hidden)
  }
}
