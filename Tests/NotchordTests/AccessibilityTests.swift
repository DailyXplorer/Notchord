import AppKit
import NotchordCore
import SwiftUI
import Testing

@testable import Notchord

@MainActor
@Suite(.serialized) struct AccessibilityTests {
  private let layout = NotchLayout(notch: CGSize(width: 185, height: 32))

  private func makePanel(reduceMotion: Bool = false) async throws -> (NotchModel, NSWindow, NSView) {
    _ = NSApplication.shared
    let model = NotchModel()
    model.handle(
      .nowPlaying(
        NowPlaying(
          track: Track(title: "Track", artist: "Artist", sourceBundleID: "com.apple.Music"),
          clock: PlaybackClock(elapsed: 10, measuredAt: Date(), rate: 1, duration: 200),
          isPlaying: true),
        artwork: nil))
    let window = NSPanel(
      contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: layout.canvas.size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.isOpaque = false
    window.backgroundColor = .clear
    // The public key is read-only, so set the value that SwiftUI derives it from.
    let host = NSHostingView(
      rootView: NotchView(model: model, layout: layout).environment(\._accessibilityReduceMotion, reduceMotion))
    host.sizingOptions = []
    window.contentView = host
    window.orderFrontRegardless()
    try await Task.sleep(for: .milliseconds(500))
    return (model, window, host)
  }

  // MARK: Reduce motion

  /// Opacity along the center of the panel, just below the notch and just above the bottom edge. Both
  /// strips lie outside the compact view and hold no content.
  private func opacity(of view: NSView) throws -> (top: CGFloat, bottom: CGFloat) {
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let scale = CGFloat(bitmap.pixelsHigh) / view.bounds.height
    func alpha(_ y: CGFloat) -> CGFloat {
      bitmap.colorAt(x: bitmap.pixelsWide / 2, y: Int(y * scale))?.alphaComponent ?? 0
    }
    return (alpha(layout.notch.height + 3), alpha(layout.size(for: .expanded).height - 3))
  }

  @Test func withReducedMotionThePanelFadesInsteadOfGrowing() async throws {
    let (model, window, host) = try await makePanel(reduceMotion: true)
    defer { window.close() }
    for isHovering in [true, false] {
      model.hoverChanged(isHovering)
      let end = Date().addingTimeInterval(1.2)
      while Date() < end {
        // A growing shape covers the top strip long before it reaches the bottom one.
        let opacity = try opacity(of: host)
        #expect(opacity.top == opacity.bottom)
        try await Task.sleep(for: .milliseconds(15))
      }
      #expect(try opacity(of: host).bottom == (isHovering ? 1 : 0))
    }
  }

  @Test func withReducedMotionTheBarsShowPlaybackWithoutMoving() async throws {
    let (model, window, host) = try await makePanel(reduceMotion: true)
    defer { window.close() }
    func barHeights() throws -> [CGFloat] {
      let bars = try #require(equalizer(in: host)?.layer?.sublayers)
      return bars.compactMap { $0.presentation()?.transform.m22 }
    }
    let playing = try barHeights()
    try await Task.sleep(for: .milliseconds(140))
    #expect(try barHeights() == playing)

    var paused = try #require(model.state.nowPlaying)
    paused.isPlaying = false
    paused.clock.rate = 0
    model.handle(.nowPlaying(paused, artwork: nil))
    try await Task.sleep(for: .milliseconds(300))
    // The bars must still tell playback from a pause.
    #expect(try barHeights() != playing)
  }

  private func equalizer(in view: NSView) -> EqualizerLayerView? {
    if let bars = view as? EqualizerLayerView { return bars }
    return view.subviews.lazy.compactMap { equalizer(in: $0) }.first
  }
}
