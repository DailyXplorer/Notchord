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
  /// A full-screen app covers the display. The session continues out of sight.
  public private(set) var isConcealed = false

  /// How long a paused track stays visible.
  public static let pauseGrace: TimeInterval = 60

  public init() {}

  public var presentation: NotchPresentation {
    guard hasSession, !isConcealed else { return .hidden }
    return isHovering ? .expanded : .compact
  }

  /// Whether there is something to show, even if a full-screen app conceals it.
  public var hasSession: Bool {
    guard let nowPlaying else { return false }
    return nowPlaying.isPlaying || !pauseGraceExpired
  }

  /// Count down only while paused and before the grace period expires.
  public var awaitsPauseGrace: Bool {
    guard let nowPlaying else { return false }
    return !nowPlaying.isPlaying && !pauseGraceExpired
  }

  public mutating func update(nowPlaying: NowPlaying?) {
    if let nowPlaying, !nowPlaying.isPlaying {
      // Only playback can start a session. A player can resend an old pause on launch or after a
      // disconnect, and another player's old pause can surface when the active one quits. A new
      // track in the same player continues the session, because the user can skip while paused and
      // some players report a pause while the next track loads.
      if self.nowPlaying?.track.isSamePlayer(as: nowPlaying.track) != true {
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
    // A hidden window may never receive a mouse exit. Resume in the compact view.
    isHovering = false
  }

  public mutating func conceal(_ isConcealed: Bool) {
    self.isConcealed = isConcealed
    // A hidden window may never receive a mouse exit. Return in the compact view.
    if isConcealed { isHovering = false }
  }

  /// Reflect a seek immediately while waiting for the player to confirm it.
  public mutating func seek(to position: TimeInterval, at now: Date) {
    guard let current = nowPlaying else { return }
    nowPlaying?.clock = current.clock.seeking(to: position, at: now)
  }

  /// Return to the player's own clock after it ignores a seek.
  public mutating func cancelSeek(restoring reported: PlaybackClock) {
    guard let current = nowPlaying else { return }
    nowPlaying?.clock = reported
    // Inferred playback can expire while the seek is pending. A paused track must stay still.
    nowPlaying?.clock.rate = current.clock.rate
  }
}
