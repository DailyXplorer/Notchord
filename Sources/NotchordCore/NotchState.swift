import Foundation

/// The three panel presentations.
public enum NotchPresentation: Equatable, Sendable {
  /// Nothing to display or animate.
  case hidden
  /// Cover and bars on either side of the notch.
  case compact
  /// Track details, progress, and controls.
  case expanded
}

/// Derive the presentation from the state so the panel cannot expand without media.
public struct NotchState: Equatable, Sendable {
  public private(set) var nowPlaying: NowPlaying?
  public var isHovering = false
  /// Hide an abandoned track after the pause grace period expires.
  public private(set) var pauseGraceExpired = false

  /// How long a paused track stays visible.
  public static let pauseGrace: TimeInterval = 120

  public init() {}

  public var presentation: NotchPresentation {
    guard let nowPlaying else { return .hidden }
    // Hover can start only on a visible panel. Keep it open until the pointer leaves.
    if isHovering { return .expanded }
    return nowPlaying.isPlaying || !pauseGraceExpired ? .compact : .hidden
  }

  /// Count down only while paused and before the grace period expires.
  public var awaitsPauseGrace: Bool {
    guard let nowPlaying else { return false }
    return !nowPlaying.isPlaying && !pauseGraceExpired
  }

  public mutating func update(nowPlaying: NowPlaying?) {
    if let nowPlaying, !nowPlaying.isPlaying {
      // Only playback can start a session. A player can resend an old pause on launch,
      // after a disconnect or with different metadata long after the panel disappeared.
      if self.nowPlaying?.track.isSameItem(as: nowPlaying.track) != true {
        pauseGraceExpired = true
        isHovering = false
      }
    } else {
      pauseGraceExpired = false
      if nowPlaying == nil { isHovering = false }
    }
    self.nowPlaying = nowPlaying
  }

  public mutating func expirePauseGrace() {
    guard awaitsPauseGrace else { return }
    pauseGraceExpired = true
  }

  /// Reflect a seek immediately while waiting for the player to confirm it.
  public mutating func seek(to position: TimeInterval, at now: Date) {
    guard let current = nowPlaying else { return }
    nowPlaying?.clock = current.clock.seeking(to: position, at: now)
  }
}
