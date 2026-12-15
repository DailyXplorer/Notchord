import AppKit
import NotchordCore
import Testing

@testable import Notchord

/// This opt-in test records the actual panel as it appears, expands, collapses, and disappears.
/// Window flicker and spring overshoot are visible only on screen.
///
///     NOTCHORD_CAPTURE=/tmp/notchord.mov swift test --filter NotchAnimationCapture
///
/// Quit Notchord first to avoid overlapping panels. The test runs only when an output path is set.
private let captureOutput = ProcessInfo.processInfo.environment["NOTCHORD_CAPTURE"]

@MainActor
@Suite(.serialized) struct NotchAnimationCapture {
  @Test(.enabled(if: captureOutput != nil))
  func recordHoverCycle() async throws {
    let output = try #require(captureOutput)
    let screen = try #require(NotchScreen.current())
    _ = NSApplication.shared
    let model = NotchModel()
    let controller = NotchPanelController(model: model, contextMenu: NSMenu())

    // The recording includes a strip of the desktop around the expanded panel.
    let band = CGRect(x: screen.frame.midX - 240, y: 0, width: 480, height: 200)
    let recorder = Process()
    recorder.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    recorder.arguments = [
      "-x", "-v", "-V", "12",
      "-R", "\(Int(band.minX)),\(Int(band.minY)),\(Int(band.width)),\(Int(band.height))", output,
    ]
    try recorder.run()
    try await pause(1.5)

    func show(_ title: String) {
      model.handle(
        .nowPlaying(
          NowPlaying(
            track: Track(title: title, artist: "Jane Doe", album: "Album", sourceBundleID: "com.apple.Music"),
            clock: PlaybackClock(elapsed: 10, measuredAt: Date(), rate: 1, duration: 200),
            isPlaying: true),
          artwork: nil))
    }
    show("First track")
    try await pause(1.2)
    for title in ["Second track", "Third track"] {
      model.hoverChanged(true)
      // An update while the panel opens must not duplicate the title.
      try await pause(0.27)
      show(title)
      try await pause(1.13)
      model.hoverChanged(false)
      try await pause(1.6)
    }
    // Reenter before the collapse finishes to interrupt the animation.
    model.hoverChanged(true)
    try await pause(0.5)
    model.hoverChanged(false)
    try await pause(0.36)
    show("Final track")
    model.hoverChanged(true)
    try await pause(0.3)
    model.hoverChanged(false)
    try await pause(1.2)
    model.handle(.idle)
    try await pause(1.2)
    recorder.waitUntilExit()
    #expect(recorder.terminationStatus == 0)
    #expect(FileManager.default.fileExists(atPath: output))
    withExtendedLifetime(controller) {}
  }

  /// Yield to the main queue so model timers and Core Animation can run. Spinning the run loop
  /// inside the test cannot reenter the main queue.
  private func pause(_ seconds: TimeInterval) async throws {
    try await Task.sleep(for: .seconds(seconds))
  }
}
