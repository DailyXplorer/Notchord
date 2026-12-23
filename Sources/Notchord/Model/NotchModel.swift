import AppKit
import NotchordCore
import Observation
import SwiftUI

/// All timers are one-shot delays for hover, dismissal, or playback confirmation.
@MainActor
@Observable
final class NotchModel {
  private(set) var state = NotchState()
  private(set) var artwork: Artwork?
  /// The menu explains why the panel is unavailable.
  private(set) var failure: String?

  var presentation: NotchPresentation { state.presentation }

  /// The user can keep the panel over full-screen apps.
  var hidesInFullScreen: Bool {
    didSet {
      defaults.set(hidesInFullScreen, forKey: Self.hidesInFullScreenKey)
      concealIfNeeded()
    }
  }
  @ObservationIgnored private var isDisplayFullScreen = false
  @ObservationIgnored private let defaults: UserDefaults
  private static let hidesInFullScreenKey = "HidesInFullScreen"

  /// Grow the window before the shape starts to animate.
  @ObservationIgnored var onPresentationWillChange: ((NotchPresentation) -> Void)?
  @ObservationIgnored var sendCommand: ((PlayerCommand) -> Void)?

  @ObservationIgnored private var hoverWork: DispatchWorkItem?
  @ObservationIgnored private var pauseGraceWork: DispatchWorkItem?
  @ObservationIgnored private var inferenceWork: DispatchWorkItem?
  /// A seek the player has yet to confirm, with the clock it last reported.
  @ObservationIgnored private var pendingSeek: (work: DispatchWorkItem, reported: PlaybackClock)?
  /// Detect players that report a pause while playback continues.
  @ObservationIgnored private var detector = PlaybackDetector()

  /// Ignore a pointer that crosses the notch on its way to the menu bar.
  private static let openDelay: TimeInterval = 0.15
  /// Allow a small slip outside the panel during a gesture.
  private static let closeDelay: TimeInterval = 0.25
  /// Leave a web player time to buffer the new position before giving up on a seek.
  private static let seekConfirmationDelay: TimeInterval = 3

  /// Use a spring when the panel appears or expands.
  static let grow = Animation.spring(response: 0.36, dampingFraction: 0.9)
  /// Critical damping keeps the panel from bouncing above the physical notch as it shrinks. At 0.8
  /// damping, the bottom of the notch showed through by 2 points for 0.2 seconds.
  static let shrink = Animation.spring(response: 0.3, dampingFraction: 1)

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    hidesInFullScreen = defaults.object(forKey: Self.hidesInFullScreenKey) as? Bool ?? true
  }

  // MARK: Full screen

  func displayFullScreenChanged(_ isFullScreen: Bool) {
    isDisplayFullScreen = isFullScreen
    concealIfNeeded()
  }

  private func concealIfNeeded() {
    mutate { $0.conceal(isDisplayFullScreen && hidesInFullScreen) }
  }

  // MARK: Bridge events

  func handle(_ event: BridgeEvent) {
    // Any report carries the player's actual position and replaces the one set by the seek.
    pendingSeek?.work.cancel()
    pendingSeek = nil
    switch event {
    case .nowPlaying(let reported, let artworkData):
      failure = nil
      let nowPlaying = detector.resolve(reported)
      if state.nowPlaying?.track.isSameItem(as: nowPlaying.track) != true {
        pauseGraceWork?.cancel()
        pauseGraceWork = nil
        artwork = nil
      }
      updateArtwork(for: nowPlaying, data: artworkData)
      mutate { $0.update(nowPlaying: nowPlaying) }
    case .idle, .failure:
      // An idle report also shows that the bridge works again.
      failure = if case .failure(let reason) = event { reason } else { nil }
      detector.reset()
      // A pending hover belongs to the panel that just disappeared.
      hoverWork?.cancel()
      hoverWork = nil
      artwork = nil
      mutate { $0.update(nowPlaying: nil) }
    }
    scheduleInferenceConfirmation()
    schedulePauseGrace()
  }

  /// Inferred playback needs fresh position updates. Revert to paused when the player goes quiet.
  private func scheduleInferenceConfirmation() {
    inferenceWork?.cancel()
    inferenceWork = nil
    guard detector.isInferringPlayback else { return }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self, let current = self.state.nowPlaying else { return }
        let paused = self.detector.expireInference(of: current, at: Date())
        self.mutate { $0.update(nowPlaying: paused) }
        self.schedulePauseGrace()
      }
    }
    inferenceWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + PlaybackDetector.confirmationDelay, execute: work)
  }

  private func updateArtwork(for nowPlaying: NowPlaying, data: Data?) {
    // Artwork can arrive after the title. Keep a thumbnail only for the same track and player.
    guard let id = nowPlaying.artworkID, id != artwork?.id else { return }
    artwork = data.flatMap { Artwork(id: id, data: $0) }
  }

  // MARK: Hover

  func hoverChanged(_ isHovering: Bool) {
    hoverWork?.cancel()
    guard presentation != .hidden, isHovering != state.isHovering else { return }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self, self.presentation != .hidden else { return }
        self.mutate { $0.isHovering = isHovering }
      }
    }
    hoverWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + (isHovering ? Self.openDelay : Self.closeDelay), execute: work)
  }

  // MARK: Actions

  // A web player may report a pause while its position advances. A toggle could restart playback.
  func togglePlayPause() {
    guard presentation != .hidden, let current = state.nowPlaying else { return }
    detector.reset()
    sendCommand?(current.isPlaying ? .pause : .play)
  }

  func next() { if presentation != .hidden { sendCommand?(.next) } }
  func previous() { if presentation != .hidden { sendCommand?(.previous) } }

  /// Follow the fingers like a page. A swipe to the left brings in the next track.
  func swiped(_ direction: SwipeDetector.Direction) {
    switch direction {
    case .left: next()
    case .right: previous()
    }
  }

  func seek(to position: TimeInterval) {
    guard presentation != .hidden, let current = state.nowPlaying else { return }
    detector.reset()
    state.seek(to: position, at: Date())
    sendCommand?(.seek(position))

    // The bridge sends nothing when the player ignores a seek, because its state never changed.
    // During a run of seeks, keep the last reported clock instead of an unconfirmed one.
    let reported = pendingSeek?.reported ?? current.clock
    pendingSeek?.work.cancel()
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        self?.pendingSeek = nil
        self?.mutate { $0.cancelSeek(restoring: reported) }
      }
    }
    pendingSeek = (work, reported)
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.seekConfirmationDelay, execute: work)
  }

  func openSourceApp() {
    guard presentation != .hidden, let track = state.nowPlaying?.track else { return }
    let running = track.sourcePID.flatMap(NSRunningApplication.init(processIdentifier:))
    let url =
      running?.bundleURL
      ?? track.sourceBundleID.flatMap(NSWorkspace.shared.urlForApplication(withBundleIdentifier:))
    // Use NSWorkspace because macOS can reject activate() calls from a background app.
    guard let url else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }

  // MARK: State changes

  /// Notify the window before animating any change to the panel shape.
  private func mutate(_ change: (inout NotchState) -> Void) {
    var next = state
    change(&next)
    guard next != state else { return }
    if next.presentation != state.presentation {
      onPresentationWillChange?(next.presentation)
      let grows = next.presentation == .expanded || state.presentation == .hidden
      withAnimation(grows ? Self.grow : Self.shrink) { state = next }
    } else {
      state = next
    }
  }

  private func schedulePauseGrace() {
    guard state.awaitsPauseGrace else {
      pauseGraceWork?.cancel()
      pauseGraceWork = nil
      return
    }
    // Position and artwork updates must not extend the pause grace period.
    guard pauseGraceWork == nil else { return }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated { self?.mutate { $0.expirePauseGrace() } }
    }
    pauseGraceWork = work
    DispatchQueue.main.asyncAfter(wallDeadline: .now() + NotchState.pauseGrace, execute: work)
  }
}
