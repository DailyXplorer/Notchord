import AppKit
import NotchordCore

/// The view and window share geometry derived from the physical notch.
///
/// Measure x from the center of the notch, negative to the left. Measure y down from the top of the
/// screen.
struct NotchLayout: Equatable {
  /// Size of the physical notch or its stand-in on other displays.
  let notch: CGSize
  /// Without a physical notch, the idle shape must be transparent.
  var hasPhysicalNotch = true

  // Equal margins leave 13 pixels on either side at 2x without enlarging the cover.
  static let equalizerSize = CGSize(width: 15, height: 13)
  private static let wingPadding: CGFloat = 6.5
  var artworkSide: CGFloat { notch.height - 12 }
  var leftWing: CGFloat { artworkSide + 2 * Self.wingPadding }
  var rightWing: CGFloat { Self.equalizerSize.width + 2 * Self.wingPadding }

  /// Height of the expanded content below the notch.
  private static let expandedContentHeight: CGFloat = 146
  private static let expandedMinWidth: CGFloat = 372

  /// Radius of the concave corners at the screen edge.
  func topRadius(for presentation: NotchPresentation) -> CGFloat {
    presentation == .expanded ? 10 : 6
  }

  func bottomRadius(for presentation: NotchPresentation) -> CGFloat {
    presentation == .expanded ? 26 : 10
  }

  /// Bounds of the black shape, including its curved joins.
  func rect(for presentation: NotchPresentation) -> CGRect {
    let half = notch.width / 2
    switch presentation {
    case .hidden:
      // The idle shape fits entirely behind the physical notch.
      return CGRect(x: -half, y: 0, width: notch.width, height: notch.height)
    case .compact:
      let radius = topRadius(for: .compact)
      return CGRect(
        x: -half - leftWing - radius, y: 0,
        width: notch.width + leftWing + rightWing + 2 * radius, height: notch.height)
    case .expanded:
      let width = max(Self.expandedMinWidth, notch.width + 2 * (leftWing + topRadius(for: .compact)))
      return CGRect(x: -width / 2, y: 0, width: width, height: notch.height + Self.expandedContentHeight)
    }
  }

  func size(for presentation: NotchPresentation) -> CGSize { rect(for: presentation).size }

  /// SwiftUI keeps the canvas fixed while the shape animates inside it.
  var canvas: CGRect {
    rect(for: .hidden).union(rect(for: .compact)).union(rect(for: .expanded))
  }
}

extension NSScreen {
  fileprivate var displayID: CGDirectDisplayID {
    deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? kCGNullDirectDisplay
  }
}

/// The display and its notch geometry.
struct NotchScreen: Equatable {
  let displayID: CGDirectDisplayID
  let frame: CGRect
  let layout: NotchLayout

  /// Prefer a built-in display with a notch. When the lid is closed or no display has a notch, use
  /// the height of the main display's menu bar.
  static func current(in screens: [NSScreen] = NSScreen.screens) -> NotchScreen? {
    if let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }),
      let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea
    {
      // The gap between the usable areas at the top defines the notch.
      let width = screen.frame.width - left.width - right.width
      return NotchScreen(
        displayID: screen.displayID,
        frame: screen.frame,
        layout: NotchLayout(notch: CGSize(width: width, height: screen.safeAreaInsets.top)))
    }
    // The first screen is the main display in System Settings. NSScreen.main follows the keyboard focus
    // instead, so the panel would land on whichever display was in use.
    guard let screen = screens.first else { return nil }
    let menuBarHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
    return NotchScreen(
      displayID: screen.displayID,
      frame: screen.frame,
      layout: NotchLayout(notch: CGSize(width: 185, height: menuBarHeight), hasPhysicalNotch: false))
  }

  /// Convert to AppKit screen coordinates, which start at the bottom left.
  func screenRect(_ rect: CGRect) -> CGRect {
    CGRect(
      x: (frame.midX + rect.minX).rounded(),
      y: frame.maxY - rect.maxY,
      width: rect.width,
      height: rect.height)
  }
}
