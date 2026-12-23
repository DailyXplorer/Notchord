import Foundation

/// Detect playback when a player reports a pause.
///
/// Some web players keep reporting advancing positions at zero playback rate. We observed updates
/// every 0.3 to 0.8 seconds with brief playing states in between. Compare the change in position
/// with elapsed time to distinguish playback from a real pause.
public struct PlaybackDetector: Sendable {
  private struct Report: Sendable {
    var elapsed: TimeInterval
    var at: Date
  }

  private var track: Track?
  private var lastPlaying: Report?
  /// Recent pause reports for this track, oldest first.
  private var pausedReports: [Report] = []

  /// Playback inferred from position alone needs another update before confirmationDelay expires.
  public private(set) var isInferringPlayback = false

  /// A wider window could mistake two separate pauses for continuous playback. Inferred playback
  /// expires after the same delay, so a later report could not confirm it anyway.
  static let window: TimeInterval = confirmationDelay
  /// Ignore samples close enough for measurement noise to dominate.
  static let minimumSpan: TimeInterval = 0.25
  /// Range of position changes relative to elapsed time that counts as playback. The upper bound
  /// leaves room for noise at 2x. A five-second skip on a paused player stays above it, because the
  /// window limits that skip to 2.5 times real time or more.
  static let realTimeRatio = 0.6...2.3

  /// A player may stop sending updates when it pauses. Expire inferred playback after this delay.
  public static let confirmationDelay: TimeInterval = 2

  public init() {}

  /// Correct the reported state when the position confirms playback.
  public mutating func resolve(_ reported: NowPlaying) -> NowPlaying {
    // Even a brief switch to another tab breaks the sequence.
    if track?.isSameItem(as: reported.track) != true { reset() }
    track = reported.track
    let report = Report(elapsed: reported.clock.elapsed, at: reported.clock.measuredAt)
    guard !reported.isPlaying else {
      // Keep pause reports across brief playing states from the same player.
      isInferringPlayback = false
      lastPlaying = report
      return reported
    }
    pausedReports.removeAll { !(0...Self.window).contains(report.at.timeIntervalSince($0.at)) }
    if let last = pausedReports.last, report.elapsed < last.elapsed
      || (report.elapsed == last.elapsed && report.at.timeIntervalSince(last.at) >= Self.minimumSpan)
    {
      // A stationary or decreasing position invalidates the inference.
      pausedReports.removeAll()
      lastPlaying = nil
    }

    var reference = pausedReports.first { report.at.timeIntervalSince($0.at) >= Self.minimumSpan }
    // Immediately after resuming, the playing report may be the only reference point. Later, even a
    // genuine pause would show progress relative to that report.
    if reference == nil, let lastPlaying {
      let span = report.at.timeIntervalSince(lastPlaying.at)
      if span > 0 && span < Self.minimumSpan { reference = lastPlaying }
    }
    // Artwork updates must not shift the timestamp of the last position sample.
    if pausedReports.last?.elapsed != report.elapsed { pausedReports.append(report) }

    guard let reference else {
      isInferringPlayback = false
      return reported
    }
    let ratio = (report.elapsed - reference.elapsed) / report.at.timeIntervalSince(reference.at)
    isInferringPlayback = Self.realTimeRatio.contains(ratio)
    guard isInferringPlayback else { return reported }

    var playing = reported
    playing.isPlaying = true
    playing.clock.rate = 1
    return playing
  }

  /// Return to paused if no update confirms playback before the deadline.
  public mutating func expireInference(of current: NowPlaying, at now: Date) -> NowPlaying {
    reset()
    var paused = current
    // Freeze at the last reported position instead of projecting it through the timeout.
    paused.clock.rate = 0
    paused.isPlaying = false
    return paused
  }

  public mutating func reset() {
    track = nil
    lastPlaying = nil
    isInferringPlayback = false
    pausedReports.removeAll()
  }
}
