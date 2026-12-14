// Publish a silent Now Playing session and log commands so the app can be tested without a browser
// or music player.
//
//     swiftc -O -parse-as-library scripts/fake-player.swift -o /tmp/fake-player
//     /tmp/fake-player [seconds] [pixels] [skip] [dropout] [false-pause]
//
// By default the player runs indefinitely with a 600-pixel cover and changes tracks on command.
// Use a positive cover size. Set any time interval to zero to disable that timer.
// Set skip to advance tracks automatically. Try 3000-pixel covers to stress image decoding.
// Set dropout to hide the session for 0.3 seconds at regular intervals. The panel should stay
// visible.
// Set false-pause to publish advancing positions with a paused state and zero rate. The panel
// should still show playback. Each command appears on stdout.

import AppKit
import MediaPlayer

let tracks: [(title: String, artist: String, album: String, duration: Double, hue: CGFloat)] = [
  ("Morning Light", "The Examples", "First Take", 214, 0.58),
  ("A deliberately long track title to check how the panel truncates text", "Jane Doe", "Second Take", 187, 0.05),
  ("After Dark", "The Sample Trio", "Third Take", 251, 0.78),
]

@MainActor
final class FakePlayer {
  private var index = 0
  private var isPlaying = true
  private var elapsed: Double = 12
  private var measuredAt = Date()
  private let center = MPNowPlayingInfoCenter.default()
  private let artworkSide: CGFloat
  private var skipTimer: Timer?
  private var flapTimer: Timer?
  private var falsePauseTimer: Timer?
  /// In false-pause mode the player reports a pause even while the clock advances.
  private var claimsPause = false

  init(artworkSide: CGFloat) {
    self.artworkSide = artworkSide
  }

  /// Advance tracks at a fixed interval.
  func skipAutomatically(every interval: TimeInterval) {
    skipTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { _ = self?.skip(by: 1, log: "auto next") }
    }
  }

  /// Drop the session for 0.3 seconds at a time.
  func flap(every interval: TimeInterval) {
    flapTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.center.nowPlayingInfo = nil
        self.center.playbackState = .stopped
        self.log("flap")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.publish() }
      }
    }
  }

  /// Report a new position at regular intervals while claiming to be paused.
  func claimPause(every interval: TimeInterval) {
    claimsPause = true
    falsePauseTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.elapsed = self.currentPosition()
        self.measuredAt = Date()
        self.publish()
      }
    }
  }

  func start() {
    let commands = MPRemoteCommandCenter.shared()
    commands.playCommand.addTarget { [self] _ in set(playing: true, log: "play") }
    commands.pauseCommand.addTarget { [self] _ in set(playing: false, log: "pause") }
    commands.togglePlayPauseCommand.addTarget { [self] _ in set(playing: !isPlaying, log: isPlaying ? "pause" : "play") }
    commands.nextTrackCommand.addTarget { [self] _ in skip(by: 1, log: "next") }
    commands.previousTrackCommand.addTarget { [self] _ in skip(by: -1, log: "previous") }
    commands.changePlaybackPositionCommand.addTarget { [self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
      elapsed = event.positionTime
      measuredAt = Date()
      log("seek \(Int(event.positionTime))")
      publish()
      return .success
    }
    publish()
  }

  private func currentPosition() -> Double {
    isPlaying ? elapsed + Date().timeIntervalSince(measuredAt) : elapsed
  }

  private func set(playing: Bool, log message: String) -> MPRemoteCommandHandlerStatus {
    elapsed = currentPosition()
    measuredAt = Date()
    isPlaying = playing
    log(message)
    publish()
    return .success
  }

  private func skip(by offset: Int, log message: String) -> MPRemoteCommandHandlerStatus {
    index = (index + offset + tracks.count) % tracks.count
    elapsed = 0
    measuredAt = Date()
    log(message)
    publish()
    return .success
  }

  private func publish() {
    let track = tracks[index]
    let image = Self.artwork(hue: track.hue, side: artworkSide)
    center.nowPlayingInfo = [
      MPMediaItemPropertyTitle: track.title,
      MPMediaItemPropertyArtist: track.artist,
      MPMediaItemPropertyAlbumTitle: track.album,
      MPMediaItemPropertyPlaybackDuration: track.duration,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying && !claimsPause ? 1.0 : 0.0,
      MPMediaItemPropertyArtwork: MPMediaItemArtwork(boundsSize: image.size) { _ in image },
    ]
    center.playbackState = isPlaying && !claimsPause ? .playing : .paused
  }

  private func log(_ message: String) {
    print("got \(message)")
    fflush(stdout)
  }

  /// A different gradient identifies each track.
  private static func artwork(hue: CGFloat, side: CGFloat) -> NSImage {
    let size = NSSize(width: side, height: side)
    return NSImage(size: size, flipped: false) { rect in
      NSGradient(
        starting: NSColor(hue: hue, saturation: 0.75, brightness: 0.95, alpha: 1),
        ending: NSColor(hue: hue + 0.08, saturation: 0.9, brightness: 0.45, alpha: 1)
      )?.draw(in: rect, angle: -60)
      NSColor.white.withAlphaComponent(0.85).setFill()
      NSBezierPath(ovalIn: rect.insetBy(dx: side * 0.32, dy: side * 0.32)).fill()
      return true
    }
  }
}

@main
enum FakePlayerApp {
  @MainActor
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let arguments = CommandLine.arguments.dropFirst().map { Double($0) }
    let player = FakePlayer(artworkSide: CGFloat((arguments.count > 1 ? arguments[1] : nil) ?? 600))
    player.start()
    if let seconds = arguments.first ?? nil, seconds > 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
    }
    if arguments.count > 2, let interval = arguments[2], interval > 0 {
      player.skipAutomatically(every: interval)
    }
    if arguments.count > 3, let interval = arguments[3], interval > 0 {
      player.flap(every: interval)
    }
    if arguments.count > 4, let interval = arguments[4], interval > 0 {
      player.claimPause(every: interval)
    }
    // Keep the player alive for the lifetime of the run loop.
    app.run()
  }
}
