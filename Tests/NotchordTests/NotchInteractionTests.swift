import AppKit
import NotchordCore
import SwiftUI
import Testing

@testable import Notchord

/// Click the expanded panel and check which commands reach the player. This exercises the wiring
/// between the views and the model.
@MainActor
// Run in series because each test sends timed events to its own window.
@Suite(.serialized) struct NotchInteractionTests {
  private let layout = NotchLayout(notch: CGSize(width: 185, height: 32))

  private func makeOverlay(
    model: NotchModel, display: FakeDisplay? = nil
  ) throws -> (NotchPanelController, NSWindow, NotchHostingView) {
    // The controller reads the real display, which can show a full-screen app during the tests.
    model.hidesInFullScreen = false
    let app = NSApplication.shared
    let existing = Set(app.windows.map(ObjectIdentifier.init))
    let controller =
      if let display {
        NotchPanelController(
          model: model, contextMenu: NSMenu(), currentScreen: { display.screen }, pointerLocation: { display.pointer })
      } else {
        NotchPanelController(model: model, contextMenu: NSMenu())
      }
    let panel = try #require(app.windows.first { !existing.contains(ObjectIdentifier($0))
      && $0.contentView?.subviews.first is NotchHostingView })
    panel.ignoresMouseEvents = true
    let host = try #require(panel.contentView?.subviews.first as? NotchHostingView)
    return (controller, panel, host)
  }

  @Test func unchangedDisplayKeepsTheSameCanvasBetweenSpaces() async throws {
    let (controller, panel, canvas) = try makeOverlay(model: NotchModel())
    defer { withExtendedLifetime(controller) { panel.orderOut(nil) } }
    // Keep an empty panel at the physical notch so WindowServer can report its actual visibility.
    panel.contentView?.isHidden = true
    panel.orderFrontRegardless()
    let frame = panel.frame
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
    #expect(panel.contentView?.subviews.first === canvas)
    #expect(panel.isVisible)
    #expect(panel.frame == frame)
    #expect(panel.collectionBehavior.contains([
      .canJoinAllSpaces, .stationary, .canJoinAllApplications, .fullScreenAuxiliary,
    ]))
    #expect(!panel.canBecomeKey && !panel.canBecomeMain)
    // Notchord never becomes the active app, and AppKit hides tooltips in inactive apps by default.
    #expect(panel.allowsToolTipsWhenApplicationIsInactive)

    // A window on all user desktops can still slide away. Check that the compositor shows it
    // independently of the active desktop, including after playback stops and starts again.
    for _ in 0..<2 {
      panel.orderFrontRegardless()
      try await Task.sleep(for: .milliseconds(150))
      let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(panel.windowNumber))
        as? [[String: Any]]
      #expect(info?.first?[kCGWindowIsOnscreen as String] as? Bool == true)
      #expect(!panel.isOnActiveSpace)
      panel.orderOut(nil)
    }
  }

  @Test(.disabled(if: NSWorkspace.shared.isVoiceOverEnabled, "VoiceOver keeps the panel open"), arguments: [true, false])
  func aDisplayChangeClosesOnlyAPanelThatLeavesThePointer(_ leaves: Bool) async throws {
    let real = try #require(NotchScreen.current())
    let display = FakeDisplay(screen: real, pointer: CGPoint(x: real.frame.midX, y: real.frame.maxY - 60))
    let model = NotchModel()
    let (controller, panel, _) = try makeOverlay(model: model, display: display)
    defer { withExtendedLifetime(controller) { panel.orderOut(nil) } }
    let item = NowPlaying(
      track: Track(title: "Track"), clock: PlaybackClock(elapsed: 10, measuredAt: Date(), rate: 1, duration: 200),
      isPlaying: true)
    model.handle(.nowPlaying(item, artwork: nil))
    model.hoverChanged(true)
    try await Task.sleep(for: .milliseconds(400))
    #expect(model.presentation == .expanded)

    // The panel sits at the top, so a lower display takes it away from the pointer.
    display.screen = NotchScreen(
      displayID: real.displayID, frame: real.frame.offsetBy(dx: 0, dy: leaves ? -200 : -10), layout: real.layout)
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
    try await Task.sleep(for: .milliseconds(600))
    #expect(model.presentation == (leaves ? .compact : .expanded))
  }

  /// The controller builds its own views, so this test cannot override the system setting.
  @Test(.disabled(if: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, "Reduce motion holds the bars still"))
  func resizingTheOverlayKeepsTheBarsMovingWithoutControllingPlayback() async throws {
    let model = NotchModel()
    let sent = SentCommands()
    model.sendCommand = { sent.commands.append($0) }
    let (controller, panel, host) = try makeOverlay(model: model)
    defer { withExtendedLifetime(controller) { panel.orderOut(nil) } }
    // Keep Core Animation rendering the actual panel without covering the user's controls.
    panel.alphaValue = 0.01
    let item = NowPlaying(
      track: Track(title: "Track", sourceBundleID: "com.apple.Music"),
      clock: PlaybackClock(elapsed: 10, measuredAt: Date(), rate: 1, duration: 200),
      isPlaying: true)
    model.handle(.nowPlaying(item, artwork: nil))

    for expanded in [false, true, false] {
      host.onHover?(expanded)
      try await Task.sleep(for: .seconds(1))
      #expect(model.presentation == (expanded ? .expanded : .compact))
      let bars = try #require(host.first(EqualizerLayerView.self)?.layer?.sublayers)
      // Check the rendered heights. An installed animation can still be frozen.
      let before = bars.compactMap { $0.presentation()?.transform.m22 }
      try await Task.sleep(for: .milliseconds(140))
      let after = bars.compactMap { $0.presentation()?.transform.m22 }
      #expect(!before.isEmpty && !after.isEmpty && before != after)
      #expect(model.state.nowPlaying?.isPlaying == true)
      #expect(sent.commands.isEmpty)
    }
  }

  private func makeExpandedPanel() async throws -> (NotchModel, NSWindow, () -> [PlayerCommand]) {
    _ = NSApplication.shared
    let model = NotchModel()
    let sent = SentCommands()
    model.sendCommand = { sent.commands.append($0) }
    model.handle(
      .nowPlaying(
        NowPlaying(
          track: Track(title: "Track", artist: "Artist", sourceBundleID: "com.apple.Music"),
          clock: PlaybackClock(elapsed: 10, measuredAt: Date(), rate: 1, duration: 200),
          isPlaying: true),
        artwork: nil))
    model.hoverChanged(true)
    // Allow for the model's hover delay before clicking.
    try await Task.sleep(for: .milliseconds(400))
    #expect(model.presentation == .expanded)

    let size = layout.size(for: .expanded)
    // Use an offscreen window without focus so clicks behave as they do in the app.
    let window = NSPanel(
      contentRect: CGRect(x: -4000, y: -4000, width: size.width, height: size.height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    // Use the app's hosting view because it accepts the first click in an inactive window.
    let host = NotchHostingView(rootView: NotchView(model: model, layout: layout))
    host.sizingOptions = []
    window.contentView = host
    window.orderFrontRegardless()
    host.layoutSubtreeIfNeeded()
    // Wait for the first SwiftUI layout before hit testing.
    try await Task.sleep(for: .milliseconds(400))
    return (model, window, { sent.commands })
  }

  /// Send a mouse event at the given offsets from the left and bottom edges.
  private func send(_ type: NSEvent.EventType, to window: NSWindow, x: CGFloat, fromBottom: CGFloat) async throws {
    let event = try #require(
      NSEvent.mouseEvent(
        with: type, location: CGPoint(x: x, y: fromBottom), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
    window.sendEvent(event)
    try await Task.sleep(for: .milliseconds(60))
  }

  private func click(_ window: NSWindow, x: CGFloat, fromBottom: CGFloat) async throws {
    try await send(.leftMouseDown, to: window, x: x, fromBottom: fromBottom)
    try await send(.leftMouseUp, to: window, x: x, fromBottom: fromBottom)
  }

  /// The progress bar sits above the controls and 12 points of padding on either side of them.
  private let barFromBottom: CGFloat = 12 + 34 + 12 + 7

  @Test func controlButtonsSendTheirCommands() async throws {
    let (model, window, sent) = try await makeExpandedPanel()
    defer { window.close() }
    let width = layout.size(for: .expanded).width
    // The three centered controls are 38 points wide with 26-point gaps. Their centers sit 29
    // points from the bottom, including 12 points of padding.
    let centers = [width / 2 - 64, width / 2, width / 2 + 64]
    for x in centers { try await click(window, x: x, fromBottom: 29) }
    #expect(sent().map(\.wireLine) == ["previous", "pause", "next"])

    var paused = try #require(model.state.nowPlaying)
    paused.isPlaying = false
    paused.clock.rate = 0
    model.handle(.nowPlaying(paused, artwork: nil))
    try await Task.sleep(for: .milliseconds(250))
    try await click(window, x: width / 2, fromBottom: 29)
    #expect(sent().map(\.wireLine) == ["previous", "pause", "next", "play"])
  }

  @Test func clickingTheProgressBarSeeks() async throws {
    let (model, window, sent) = try await makeExpandedPanel()
    defer { window.close() }
    let size = layout.size(for: .expanded)
    // Click halfway between the time labels to seek to the middle of a 200-second track.
    try await click(window, x: size.width / 2, fromBottom: barFromBottom)
    let commands = sent()
    guard case .seek(let position)? = commands.first, commands.count == 1 else {
      Issue.record("Unexpected commands \(commands)")
      return
    }
    #expect(abs(position - 100) < 3)
    // The panel should update before the player replies.
    let shown = try #require(model.state.nowPlaying).clock.position(at: Date())
    #expect(abs(shown - position) < 1)
  }

  @Test func aPauseDuringADragStillSeeks() async throws {
    let (model, window, sent) = try await makeExpandedPanel()
    defer { window.close() }
    let middle = layout.size(for: .expanded).width / 2
    try await send(.leftMouseDown, to: window, x: middle - 40, fromBottom: barFromBottom)
    var paused = try #require(model.state.nowPlaying)
    paused.isPlaying = false
    paused.clock.rate = 0
    model.handle(.nowPlaying(paused, artwork: nil))
    try await Task.sleep(for: .milliseconds(200))
    try await send(.leftMouseDragged, to: window, x: middle, fromBottom: barFromBottom)
    try await send(.leftMouseUp, to: window, x: middle, fromBottom: barFromBottom)
    guard case .seek(let position)? = sent().first, sent().count == 1 else {
      Issue.record("Unexpected commands \(sent())")
      return
    }
    #expect(abs(position - 100) < 3)
  }

  @Test func aDragNeverSeeksInTheNextTrack() async throws {
    let (model, window, sent) = try await makeExpandedPanel()
    defer { window.close() }
    let middle = layout.size(for: .expanded).width / 2
    try await send(.leftMouseDown, to: window, x: middle - 40, fromBottom: barFromBottom)
    var next = try #require(model.state.nowPlaying)
    next.track.title = "Next"
    model.handle(.nowPlaying(next, artwork: nil))
    try await Task.sleep(for: .milliseconds(200))
    try await send(.leftMouseDragged, to: window, x: middle, fromBottom: barFromBottom)
    try await send(.leftMouseUp, to: window, x: middle, fromBottom: barFromBottom)
    #expect(sent().isEmpty)
    // The next drag belongs to the new track.
    try await click(window, x: middle, fromBottom: barFromBottom)
    #expect(sent().count == 1)
  }

  @Test func aDragOutsideThePanelKeepsItOpenUntilRelease() async throws {
    let (model, window, sent) = try await makeExpandedPanel()
    defer { window.close() }
    let host = try #require(window.contentView as? NotchHostingView)
    host.onHover = { model.hoverChanged($0) }
    let middle = layout.size(for: .expanded).width / 2
    try await send(.leftMouseDown, to: window, x: middle - 40, fromBottom: barFromBottom)
    try await send(.leftMouseDragged, to: window, x: middle, fromBottom: -30)
    // AppKit reports the exit during the drag, not when the button is released.
    let exit = try #require(
      NSEvent.enterExitEvent(
        with: .mouseExited, location: CGPoint(x: middle, y: -30), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, trackingNumber: 0, userData: nil))
    host.mouseExited(with: exit)
    try await Task.sleep(for: .milliseconds(500))
    #expect(model.presentation == .expanded)
    try await send(.leftMouseUp, to: window, x: middle, fromBottom: -30)
    #expect(sent().count == 1)
    try await Task.sleep(for: .milliseconds(500))
    #expect(model.presentation == .compact)
  }

  /// Send a two-finger scroll in three steps, as the system does with natural scrolling turned off.
  private func scroll(_ host: NotchHostingView, dx: Int32, momentum: Bool = false) throws {
    for (phase, step) in [(CGScrollPhase.began, 0), (.changed, dx), (.ended, 0)] {
      let event = try #require(
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: step, wheel3: 0))
      event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
      event.setIntegerValueField(
        momentum ? .scrollWheelEventMomentumPhase : .scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
      host.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
    }
  }

  @Test func aSwipeOverThePanelChangesTheTrack() async throws {
    let (model, window, sent) = try await makeExpandedPanel()
    defer { window.close() }
    let host = try #require(window.contentView as? NotchHostingView)
    host.onSwipe = { model.swiped($0) }
    // With natural scrolling off, fingers that move left report a positive distance.
    try scroll(host, dx: 200)
    #expect(sent().map(\.wireLine) == ["next"])
    // The momentum that follows a swipe must not skip another track.
    try scroll(host, dx: 200, momentum: true)
    #expect(sent().map(\.wireLine) == ["next"])
    try scroll(host, dx: -200)
    #expect(sent().map(\.wireLine) == ["next", "previous"])
  }

  /// A right-click or a Control-click must open the menu because there is no menu bar icon.
  ///
  /// scripts/test.sh runs this test in its own process for each click. After a real menu closes, the
  /// test process can exit at any later point with code 0, which hides every test that has not run yet.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["NOTCHORD_MENU_TEST"] != nil))
  func rightClickOpensTheAppMenu() async throws {
    let (_, window, _) = try await makeExpandedPanel()
    defer { window.close() }
    let host = try #require(window.contentView as? NotchHostingView)
    let menu = NSMenu()
    menu.addItem(withTitle: "Quit Notchord", action: nil, keyEquivalent: "")
    let opened = MenuOpenings()
    menu.delegate = opened
    host.contextMenu = menu
    // A menu runs its own event loop. Register the timer in common modes so it can dismiss the
    // menu.
    let dismiss: @MainActor @Sendable () -> Void = { menu.cancelTrackingWithoutAnimation() }
    let closer = Timer(timeInterval: 0.3, repeats: true) { _ in MainActor.assumeIsolated { dismiss() } }
    RunLoop.main.add(closer, forMode: .common)
    defer { closer.invalidate() }

    let isControlClick = ProcessInfo.processInfo.environment["NOTCHORD_MENU_TEST"] == "control"
    let event = try #require(
      NSEvent.mouseEvent(
        with: isControlClick ? .leftMouseDown : .rightMouseDown, location: CGPoint(x: 40, y: 40),
        modifierFlags: isControlClick ? .control : [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1))
    window.sendEvent(event)
    #expect(opened.count == 1)
  }
}

/// Bounds of the visible panel.
struct NotchLayoutTests {
  private let layout = NotchLayout(notch: CGSize(width: 185, height: 32))

  /// Keep the compact panel as tall as the notch. The bars need less room than the cover, leaving
  /// more space for menu bar icons on the right.
  @Test func compactShapeHugsTheNotch() {
    let notch = layout.rect(for: .hidden)
    let compact = layout.rect(for: .compact)
    #expect(compact.height == notch.height)
    #expect(compact.minX < notch.minX && compact.maxX > notch.maxX)
    #expect(compact.maxX - notch.maxX < notch.minX - compact.minX)
    // Both elements have 13 pixels of padding on each side at 2x.
    #expect(layout.rightWing - NotchLayout.equalizerSize.width == 13)
    #expect(layout.leftWing - layout.artworkSide == 13)
  }

  /// Every shape must fit inside the fixed canvas.
  @Test func canvasContainsEveryShape() {
    for presentation in [NotchPresentation.hidden, .compact, .expanded] {
      #expect(layout.canvas.contains(layout.rect(for: presentation)))
    }
  }
}

@MainActor
private final class MenuOpenings: NSObject, NSMenuDelegate {
  var count = 0
  func menuWillOpen(_ menu: NSMenu) { count += 1 }
}

/// Stand in for the display and the pointer that the window controller reads.
@MainActor
private final class FakeDisplay {
  var screen: NotchScreen
  let pointer: CGPoint

  init(screen: NotchScreen, pointer: CGPoint) {
    self.screen = screen
    self.pointer = pointer
  }
}

@MainActor
private final class SentCommands {
  var commands: [PlayerCommand] = []
}
