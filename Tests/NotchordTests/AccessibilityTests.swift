import AppKit
import NotchordCore
import SwiftUI
import Testing

@testable import Notchord

@MainActor
@Suite(.serialized) struct AccessibilityTests {
  private let layout = NotchLayout(notch: CGSize(width: 185, height: 32))

  private func makePanel(title: String = "Track", reduceMotion: Bool = false) async throws -> (NotchModel, NSWindow, NSView) {
    _ = NSApplication.shared
    let model = NotchModel()
    model.handle(
      .nowPlaying(
        NowPlaying(
          track: Track(title: title, artist: "Artist", sourceBundleID: "com.apple.Music"),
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
      let bars = try #require(host.first(EqualizerLayerView.self)?.layer?.sublayers)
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

  @Test func onlyATitleThatDoesNotFitScrolls() async throws {
    let long = "A deliberately long track title to check how the panel shows text"
    // A picture of the last title would be too wide to draw, so the title would vanish.
    let post = String(repeating: long, count: 100)
    for (title, reduceMotion) in [("Track", false), (long, true), (post, false)] {
      let (model, window, host) = try await makePanel(title: title, reduceMotion: reduceMotion)
      defer { window.close() }
      model.hoverChanged(true)
      try await Task.sleep(for: .milliseconds(800))
      #expect(model.presentation == .expanded)
      #expect(host.first(MarqueeLayerView.self) == nil)
    }

    let (model, window, host) = try await makePanel(title: long)
    defer { window.close() }
    model.hoverChanged(true)
    try await Task.sleep(for: .milliseconds(800))
    let marquee = try #require(host.first(MarqueeLayerView.self))
    // Check the rendered position. An installed animation can still be frozen.
    #expect(marquee.strip.presentation()?.transform.m41 == 0)
    try await Task.sleep(for: .seconds(2.5))
    let first = try #require(marquee.strip.presentation()).transform.m41
    try await Task.sleep(for: .milliseconds(500))
    let second = try #require(marquee.strip.presentation()).transform.m41
    #expect(first < 0 && second < first)
  }

  @Test(arguments: [
    (String(repeating: "عنوان طويل جدا ", count: 6) + "(Official Video)", true),
    ("اسم - A long English name that takes most of the line (Official Video)", false),
  ])
  func aTitleStartsWhereMostOfItStarts(_ title: String, _ startsOnRight: Bool) async throws {
    let (model, window, host) = try await makePanel(title: title)
    defer { window.close() }
    model.hoverChanged(true)
    try await Task.sleep(for: .milliseconds(800))
    let marquee = try #require(host.first(MarqueeLayerView.self))
    let line = try #require(marquee.strip.sublayers?.first).frame.offsetBy(dx: marquee.strip.frame.minX, dy: 0)
    let next = try #require(marquee.strip.sublayers?.last).frame.offsetBy(dx: marquee.strip.frame.minX, dy: 0)
    // Rest at the start of the line, with the next copy waiting at its end. Then bring in the end.
    #expect(abs(startsOnRight ? line.maxX - marquee.bounds.width : line.minX) < 0.5)
    #expect(startsOnRight ? next.maxX < line.minX : next.minX > line.maxX)
    #expect(marquee.strip.presentation()?.transform.m41 == 0)
    try await Task.sleep(for: .seconds(2.5))
    let moved = try #require(marquee.strip.presentation()).transform.m41
    #expect(startsOnRight ? moved > 0 : moved < 0)
  }

  // MARK: VoiceOver

  /// Find an element by role in the tree that VoiceOver reads. SwiftUI's elements answer the
  /// accessibility messages without declaring the protocol, so send the messages dynamically.
  private func element(_ role: NSAccessibility.Role, in root: AnyObject) -> AnyObject? {
    if let found = root.accessibilityRole?(), found == role { return root }
    guard let children = root.accessibilityChildren?() else { return nil }
    return children.lazy.compactMap { element(role, in: $0 as AnyObject) }.first
  }

  @Test func voiceOverOpensThePanelSeeksAndClosesIt() async throws {
    let (model, window, host) = try await makePanel()
    defer { window.close() }
    var positions: [TimeInterval] = []
    model.sendCommand = { if case .seek(let position) = $0 { positions.append(position) } }
    // VoiceOver sets this attribute. SwiftUI builds the tree only once an assistive app asks for it.
    // The attribute has no counterpart in the current protocol, so send the older message.
    NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
    try await Task.sleep(for: .milliseconds(200))

    let compact = try #require(element(.button, in: host))
    #expect(compact.accessibilityLabel?() == "Track, Artist")
    #expect(compact.accessibilityPerformPress?() == true)
    try await Task.sleep(for: .milliseconds(800))
    #expect(model.presentation == .expanded)

    let slider = try #require(element(.slider, in: host))
    #expect(slider.accessibilityLabel?() == "Position")
    #expect(slider.accessibilityPerformIncrement?() == true)
    #expect(positions.count == 1)
    #expect((positions.first ?? 0) > 11)

    let controls = try #require(host.accessibilityChildren()?.first) as AnyObject
    let actions = try #require(controls.accessibilityCustomActions?())
    #expect(actions.first?.handler?() == true)
    try await Task.sleep(for: .milliseconds(800))
    #expect(model.presentation == .compact)
  }
}
