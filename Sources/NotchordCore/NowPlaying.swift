import Foundation

/// Track details as the listener sees them.
public struct Track: Equatable, Sendable {
  public var title: String
  public var artist: String
  public var album: String
  /// Open the browser that owns the page when the user clicks a web player's cover.
  public var sourceBundleID: String?
  /// The media page's host, never its path, query, or the foreground tab's address.
  public var website: String?
  /// Prefer the process ID when available because macOS can omit the bundle identifier.
  public var sourcePID: Int32?
  /// The player macOS controls can differ from the browser that opens on click.
  public var clientPID: Int32?

  public init(
    title: String, artist: String = "", album: String = "", sourceBundleID: String? = nil,
    sourcePID: Int32? = nil, clientPID: Int32? = nil, website: String? = nil
  ) {
    self.title = title
    self.artist = artist
    self.album = album
    self.sourceBundleID = sourceBundleID
    self.website = website
    self.sourcePID = sourcePID
    self.clientPID = clientPID
  }

  /// macOS can supply the app name after the first message. A matching process identifies the
  /// source in the meantime.
  public func isSameItem(as other: Track) -> Bool {
    guard clientPID == other.clientPID, sourcePID == other.sourcePID, website == other.website, title == other.title,
      artist == other.artist, album == other.album else { return false }
    return sourcePID != nil || sourceBundleID == other.sourceBundleID
  }
}

/// A timestamp and rate let the view calculate the position without polling the player or running a
/// timer while the progress bar is hidden.
public struct PlaybackClock: Equatable, Sendable {
  /// Position in seconds at measuredAt.
  public var elapsed: TimeInterval
  public var measuredAt: Date
  /// Zero when paused and one at normal speed.
  public var rate: Double
  /// Live streams can have no known duration.
  public var duration: TimeInterval?

  public init(elapsed: TimeInterval, measuredAt: Date, rate: Double, duration: TimeInterval?) {
    self.elapsed = elapsed
    self.measuredAt = measuredAt
    self.rate = rate
    self.duration = duration
  }

  /// Clamp the projected position to the track bounds.
  public func position(at now: Date) -> TimeInterval {
    let raw = max(0, elapsed + now.timeIntervalSince(measuredAt) * rate)
    guard let duration else { return raw }
    return min(raw, duration)
  }

  /// Fraction of the track played, or nil if the duration is unknown.
  public func progress(at now: Date) -> Double? {
    guard let duration else { return nil }
    return position(at: now) / duration
  }

  /// Update the clock immediately after a seek, before the next player report.
  public func seeking(to position: TimeInterval, at now: Date) -> PlaybackClock {
    var clock = self
    clock.elapsed = min(max(0, position), duration ?? .greatestFiniteMagnitude)
    clock.measuredAt = now
    return clock
  }
}

public struct NowPlaying: Equatable, Sendable {
  public var track: Track
  public var clock: PlaybackClock
  public var isPlaying: Bool
  /// Artwork fingerprint, or nil if no cover is available.
  public var artworkID: String?

  public init(track: Track, clock: PlaybackClock, isPlaying: Bool, artworkID: String? = nil) {
    self.track = track
    self.clock = clock
    self.isPlaying = isPlaying
    self.artworkID = artworkID
  }
}

/// Commands for the active player.
public enum PlayerCommand: Equatable, Sendable {
  case play
  case pause
  case next
  case previous
  case seek(TimeInterval)

  /// The bridge also receives the process ID of the player shown in the panel.
  public var wireLine: String {
    switch self {
    case .play: "play"
    case .pause: "pause"
    case .next: "next"
    case .previous: "previous"
    // Use a decimal point because doubleValue ignores the user's locale.
    case .seek(let position): "seek " + String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), position)
    }
  }
}
