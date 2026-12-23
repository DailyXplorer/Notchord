import AppKit
import NotchordCore
import SwiftUI

/// A borderless panel stays above the menu bar on every Space without taking focus.
private final class NotchPanel: NSPanel {
  private var overlaySpace: NotchOverlaySpace?

  init() {
    // Allocate the window number now so the panel can join its own layer before first display.
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isFloatingPanel = false
    level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
    collectionBehavior = [.canJoinAllSpaces, .stationary, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    hidesOnDeactivate = false
    isMovable = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    // Notchord never becomes the active app, and AppKit hides tooltips in inactive apps by default.
    allowsToolTipsWhenApplicationIsInactive = true
    overlaySpace = NotchOverlaySpace(panel: self)
  }

  // Clicking a control must leave the current app in focus.
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// Forward pointer events to the model and open the menu on right-click.
final class NotchHostingView: NSHostingView<NotchView> {
  var onHover: ((Bool) -> Void)?
  var onSwipe: ((SwipeDetector.Direction) -> Void)?
  /// The notch is the only visible place to open the app menu.
  var contextMenu: NSMenu?
  private var trackingArea: NSTrackingArea?
  private var isMouseDown = false
  private var swipe = SwipeDetector()

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let trackingArea { removeTrackingArea(trackingArea) }
    // Use activeAlways because the panel never becomes key. With inVisibleRect, tracking follows
    // the visible part of the view as the window changes size.
    let area = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
    addTrackingArea(area)
    trackingArea = area
  }

  override func mouseEntered(with event: NSEvent) { onHover?(true) }
  override func mouseExited(with event: NSEvent) {
    // AppKit also reports the exit during a drag. Keep the panel open under a seek that drifts off
    // the progress bar, then let mouseUp decide.
    if !isMouseDown { onHover?(false) }
  }

  override func mouseDown(with event: NSEvent) {
    // On a Mac, a Control-click is a right-click.
    if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
    isMouseDown = true
    super.mouseDown(with: event)
  }

  override func mouseUp(with event: NSEvent) {
    super.mouseUp(with: event)
    isMouseDown = false
    if !visibleRect.contains(convert(event.locationInWindow, from: nil)) { onHover?(false) }
  }

  override func scrollWheel(with event: NSEvent) {
    // A mouse wheel reports no phase. Momentum follows a gesture that has already been decided.
    let phase: SwipeDetector.Phase
    if event.phase.contains(.began) {
      phase = .began
    } else if event.phase.contains(.changed) {
      phase = .changed
    } else if !event.phase.isDisjoint(with: [.ended, .cancelled]) {
      phase = .ended
    } else {
      return
    }
    // Natural scrolling reports the direction of the fingers. The other setting reverses it.
    let sign: Double = event.isDirectionInvertedFromDevice ? 1 : -1
    guard let direction = swipe.track(phase, dx: sign * event.scrollingDeltaX, dy: sign * event.scrollingDeltaY)
    else { return }
    // The cover can take a moment to change, so confirm the swipe on the trackpad.
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    onSwipe?(direction)
  }

  override func rightMouseDown(with event: NSEvent) {
    guard let contextMenu else { return super.rightMouseDown(with: event) }
    NSMenu.popUpContextMenu(contextMenu, with: event, for: self)
  }

  // A single click must work even when the window is inactive.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Position and size the window to match the panel.
///
/// A larger transparent window would intercept clicks meant for the menu bar or other apps. Remove
/// it from the screen when idle to avoid compositing an empty panel.
///
/// The window reveals part of a fixed SwiftUI canvas. Resizing the view with the window would
/// animate both changes and slide the notch sideways.
@MainActor
final class NotchPanelController {
  private let model: NotchModel
  private let contextMenu: NSMenu
  private let currentScreen: @MainActor () -> NotchScreen?
  private let pointerLocation: @MainActor () -> CGPoint
  private let panel = NotchPanel()
  private var screen: NotchScreen?
  private var hostingView: NotchHostingView?
  private var settleWork: DispatchWorkItem?
  private var screenObserver: NSObjectProtocol?
  private var spaceObserver: NSObjectProtocol?

  /// Wait for the springs in NotchModel to settle before shrinking the window.
  private static let settleDelay: TimeInterval = 0.7

  /// Tests supply their own display and pointer.
  init(
    model: NotchModel, contextMenu: NSMenu,
    currentScreen: @escaping @MainActor () -> NotchScreen? = { NotchScreen.current() },
    pointerLocation: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation }
  ) {
    self.model = model
    self.contextMenu = contextMenu
    self.currentScreen = currentScreen
    self.pointerLocation = pointerLocation
    model.onPresentationWillChange = { [weak self] presentation in
      self?.transition(to: presentation)
    }
    screenObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.rebuild() }
    }
    spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.checkFullScreen() }
    }
    rebuild()
  }

  private func checkFullScreen() {
    guard let screen else { return }
    model.displayFullScreenChanged(FullScreenSpaces.covers(screen.displayID))
  }

  /// Anchor the menu just below the notch even when the panel is hidden.
  var menuAnchor: CGPoint? {
    guard let screen else { return nil }
    let notch = screen.screenRect(screen.layout.rect(for: .hidden))
    return CGPoint(x: notch.minX, y: notch.minY - 4)
  }

  /// Rebuild for the current display at launch and after a display, resolution, or lid change.
  private func rebuild() {
    guard let screen = currentScreen() else {
      // AppKit can briefly have no screen during a transition. Keep the last valid frame.
      return
    }
    // A Space change can update the menu bar without moving the physical notch. Replacing the
    // hosting view clears its backing surface and interrupts any animation in flight.
    guard screen != self.screen else { return }
    settleWork?.cancel()
    self.screen = screen
    let hostingView = NotchHostingView(rootView: NotchView(model: model, layout: screen.layout))
    // Keep the canvas size independent of the window and its contents.
    hostingView.sizingOptions = []
    hostingView.autoresizingMask = []
    hostingView.onHover = { [weak model] in model?.hoverChanged($0) }
    hostingView.onSwipe = { [weak model] in model?.swiped($0) }
    hostingView.contextMenu = contextMenu
    let container = NSView()
    container.addSubview(hostingView)
    panel.contentView = container
    self.hostingView = hostingView
    // The panel can move to a display that shows a full-screen app, and Notchord can start on one.
    checkFullScreen()
    settle(on: model.presentation)
    // An open panel can move away from the pointer without a mouse exit. Close it, unless VoiceOver
    // could have opened it. VoiceOver leaves the pointer where it is and has its own action to close.
    if !NSMouseInRect(pointerLocation(), panel.frame, false), !NSWorkspace.shared.isVoiceOverEnabled {
      model.hoverChanged(false)
    }
  }

  private func transition(to presentation: NotchPresentation) {
    guard let screen else { return }
    settleWork?.cancel()
    if presentation != .hidden { panel.orderFrontRegardless() }
    // Cover both shapes during the transition. Grow before expanding and shrink after collapsing.
    setPanelFrame(panel.frame.union(screen.screenRect(screen.layout.rect(for: presentation))), on: screen)
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated { self?.settle(on: presentation) }
    }
    settleWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
  }

  private func settle(on presentation: NotchPresentation) {
    guard let screen else { return }
    if presentation == .hidden { panel.orderOut(nil) }
    // Keep the idle frame even when hidden so the next animation starts at the physical notch.
    setPanelFrame(screen.screenRect(screen.layout.rect(for: presentation)), on: screen)
    if presentation != .hidden { panel.orderFrontRegardless() }
  }

  /// Change the window frame without moving the view on screen.
  private func setPanelFrame(_ frame: CGRect, on screen: NotchScreen) {
    let canvas = screen.screenRect(screen.layout.canvas)
    panel.setFrame(frame, display: false)
    hostingView?.frame = CGRect(
      x: canvas.minX - frame.minX, y: canvas.minY - frame.minY, width: canvas.width, height: canvas.height)
    panel.displayIfNeeded()
  }
}
