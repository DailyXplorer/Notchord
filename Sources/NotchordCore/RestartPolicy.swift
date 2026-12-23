import Foundation

/// Decide when to start the bridge again after it quits.
public struct RestartPolicy: Sendable {
  /// A bridge that quits sooner than this is likely to quit the same way again. It can report the
  /// current track and then crash on it every time, so a report alone proves nothing.
  static let stableRun: Duration = .seconds(60)
  static let maxDelay: TimeInterval = 32
  static let shortRunsBeforeWarning = 5

  private var shortRuns = 0
  /// The menu explains the problem once this is true.
  public var keepsQuitting: Bool { shortRuns >= Self.shortRunsBeforeWarning }

  public init() {}

  /// Return the seconds to wait before the next launch. The delay doubles after each short run. It
  /// never becomes infinite, because the next track may work.
  public mutating func delay(afterRunOf duration: Duration) -> TimeInterval {
    shortRuns = duration < Self.stableRun ? shortRuns + 1 : 0
    return min(pow(2, Double(max(shortRuns, 1) - 1)), Self.maxDelay)
  }
}
