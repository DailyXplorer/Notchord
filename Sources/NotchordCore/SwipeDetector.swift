import Foundation

/// Recognize one horizontal two-finger swipe per gesture.
public struct SwipeDetector: Sendable {
  public enum Phase: Sendable {
    case began, changed, ended
  }

  /// The direction in which the fingers move on the trackpad.
  public enum Direction: Equatable, Sendable {
    case left, right
  }

  /// A deliberate swipe covers this distance within a few events. Resting fingers do not.
  static let threshold: Double = 60

  private var x: Double = 0
  private var y: Double = 0
  /// Without this, a long swipe would skip several tracks.
  private var isDecided = true

  public init() {}

  /// Return a direction once, as soon as the gesture crosses the threshold.
  public mutating func track(_ phase: Phase, dx: Double, dy: Double) -> Direction? {
    if phase == .began {
      (x, y) = (0, 0)
      isDecided = false
    }
    guard !isDecided else { return nil }
    x += dx
    y += dy
    if phase == .ended { isDecided = true }
    guard max(abs(x), abs(y)) >= Self.threshold else { return nil }
    isDecided = true
    // A diagonal movement is more likely a scroll that started over the panel.
    guard abs(x) > 2 * abs(y) else { return nil }
    return x < 0 ? .left : .right
  }
}
