import AppKit
import Testing

@testable import Notchord

@MainActor
struct NotchScreenTests {
  @Test func withoutANotchThePanelUsesTheMainDisplay() throws {
    let main = FakeScreen(id: 1, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440))
    let second = FakeScreen(id: 2, frame: CGRect(x: 2560, y: 0, width: 1920, height: 1080))
    let screen = try #require(NotchScreen.current(in: [main, second]))
    #expect(screen.displayID == 1)
    #expect(screen.frame == main.frame)
    #expect(!screen.layout.hasPhysicalNotch)
    #expect(screen.layout.notch.height == 30)
  }

  @Test func aMissingDisplayGivesNoPanel() {
    #expect(NotchScreen.current(in: []) == nil)
  }
}

/// A display without a notch and with a menu bar 30 points tall.
private final class FakeScreen: NSScreen {
  private let id: CGDirectDisplayID
  private let bounds: CGRect

  init(id: CGDirectDisplayID, frame: CGRect) {
    self.id = id
    bounds = frame
    super.init()
  }

  override var frame: NSRect { bounds }
  override var visibleFrame: NSRect { bounds.divided(atDistance: 30, from: .maxYEdge).remainder }
  override var deviceDescription: [NSDeviceDescriptionKey: Any] { [NSDeviceDescriptionKey("NSScreenNumber"): id] }
  override var safeAreaInsets: NSEdgeInsets { NSEdgeInsetsZero }
}
