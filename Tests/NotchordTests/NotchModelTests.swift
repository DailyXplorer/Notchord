import AppKit
import NotchordCore
import Testing

@testable import Notchord

@MainActor
struct NotchModelTests {
  private func track(_ title: String, source: Int32 = 42, artwork: String? = nil) -> NowPlaying {
    NowPlaying(
      track: Track(title: title, sourceBundleID: "com.apple.Music", sourcePID: source),
      clock: PlaybackClock(elapsed: 12, measuredAt: Date(), rate: 1, duration: 200),
      isPlaying: true, artworkID: artwork)
  }

  private func picture() throws -> Data {
    let image = NSImage(size: CGSize(width: 8, height: 8), flipped: false) { rect in
      NSColor.red.setFill()
      rect.fill()
      return true
    }
    return try #require(image.tiffRepresentation)
  }

  @Test(arguments: ["net.imput.helium", "app.lithium.browser", "net.whatsapp.WhatsApp", "example.player", nil])
  func playbackNeedsNoAppOrWebsiteRule(_ bundleID: String?) {
    let model = NotchModel()
    var item = track("Media")
    item.track.sourceBundleID = bundleID
    model.handle(.nowPlaying(item, artwork: nil))
    #expect(model.presentation == .compact)
    item.isPlaying = false
    item.clock.rate = 0
    model.handle(.nowPlaying(item, artwork: nil))
    #expect(model.state.awaitsPauseGrace)
  }

  @Test func aStaleVoiceMessageCannotReopenThePanelOrReceiveCommands() {
    let model = NotchModel()
    var sent: [PlayerCommand] = []
    model.sendCommand = { sent.append($0) }
    var voice = track("Voice message", source: 43)
    voice.track.sourceBundleID = "net.whatsapp.WhatsApp"
    voice.isPlaying = false
    voice.clock.rate = 0
    model.handle(.nowPlaying(voice, artwork: nil))
    #expect(model.presentation == .hidden)
    model.togglePlayPause()
    model.next()
    model.previous()
    model.seek(to: 1)
    #expect(sent.isEmpty)
  }

  @Test func coverBelongsToTheDisplayedTrack() throws {
    let model = NotchModel()
    model.handle(.nowPlaying(track("A", artwork: "red"), artwork: try picture()))
    #expect(model.artwork?.id == "red")
    model.handle(.nowPlaying(track("A"), artwork: nil))
    #expect(model.artwork?.id == "red")
    model.handle(.nowPlaying(track("B"), artwork: nil))
    model.handle(.nowPlaying(track("B"), artwork: nil))
    #expect(model.artwork == nil)
    model.handle(.nowPlaying(track("B", artwork: "new"), artwork: try picture()))
    #expect(model.artwork?.id == "new")
    model.handle(.nowPlaying(track("B", source: 43), artwork: nil))
    #expect(model.artwork == nil)
  }

  @Test func aMissingOrCorruptNewImageNeverShowsTheOldOne() throws {
    let model = NotchModel()
    model.handle(.nowPlaying(track("A", artwork: "red"), artwork: try picture()))
    model.handle(.nowPlaying(track("B", artwork: "other"), artwork: Data([1])))
    #expect(model.artwork == nil)
    model.handle(.nowPlaying(track("B", artwork: "other"), artwork: try picture()))
    #expect(model.artwork?.id == "other")
  }

  @Test func pausingAnAdvancingWebPlayerDoesNotRestartIt() {
    let model = NotchModel()
    var sent: [PlayerCommand] = []
    model.sendCommand = { sent.append($0) }
    var web = track("A")
    web.isPlaying = false
    web.clock.rate = 0
    for _ in 0..<4 {
      model.handle(.nowPlaying(web, artwork: nil))
      web.clock.elapsed += 0.5
      web.clock.measuredAt.addTimeInterval(0.5)
    }
    #expect(model.state.nowPlaying?.isPlaying == true)
    model.togglePlayPause()
    #expect(sent == [.pause])
    // The pause response includes the final half second of playback.
    model.handle(.nowPlaying(web, artwork: nil))
    #expect(model.state.nowPlaying?.isPlaying == false)
    model.togglePlayPause()
    #expect(sent == [.pause, .play])
  }

  @Test func aSeekThePlayerIgnoresReturnsToTheReportedPosition() async throws {
    let model = NotchModel()
    model.handle(.nowPlaying(track("A"), artwork: nil))
    // The second seek starts from an unconfirmed position. It must not become the fallback.
    model.seek(to: 100)
    model.seek(to: 150)
    #expect(try #require(model.state.nowPlaying).clock.position(at: Date()) >= 150)
    try await Task.sleep(for: .seconds(3.3))
    let shown = try #require(model.state.nowPlaying).clock.position(at: Date())
    #expect(abs(shown - 15.3) < 1)
  }

  @Test func aSeekThePlayerConfirmsKeepsItsPosition() async throws {
    let model = NotchModel()
    var item = track("A")
    model.handle(.nowPlaying(item, artwork: nil))
    model.seek(to: 150)
    item.clock.elapsed = 149
    item.clock.measuredAt = Date()
    model.handle(.nowPlaying(item, artwork: nil))
    try await Task.sleep(for: .seconds(3.3))
    let shown = try #require(model.state.nowPlaying).clock.position(at: Date())
    #expect(abs(shown - 152.3) < 1)
  }

  @Test func aPendingHoverCannotExpandANewSession() async throws {
    let model = NotchModel()
    model.handle(.nowPlaying(track("A"), artwork: nil))
    model.hoverChanged(true)
    model.handle(.idle)
    model.handle(.nowPlaying(track("B"), artwork: nil))
    try await Task.sleep(for: .milliseconds(300))
    #expect(model.presentation == .compact)
  }

  @Test func losingTheBridgeClearsTheOpenPanel() async throws {
    let model = NotchModel()
    model.handle(.nowPlaying(track("A"), artwork: nil))
    model.hoverChanged(true)
    try await Task.sleep(for: .milliseconds(300))
    #expect(model.presentation == .expanded)
    model.handle(.failure("Disconnected"))
    model.handle(.nowPlaying(track("B"), artwork: nil))
    #expect(model.presentation == .compact)
  }

  @Test func theMenuDropsTheErrorOnceTheBridgeRecovers() {
    let model = NotchModel()
    model.handle(.failure("Disconnected"))
    #expect(model.failure == "Disconnected")
    model.handle(.idle)
    #expect(model.failure == nil)
  }
}
