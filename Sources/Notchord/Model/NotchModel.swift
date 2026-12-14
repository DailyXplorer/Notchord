import AppKit
import NotchordCore
import Observation
import SwiftUI

/// État affiché par l'encoche, et les seuls minuteurs de l'app : des délais
/// ponctuels (ouverture, fermeture, grâce de pause, confirmation d'une lecture
/// déduite). Aucun n'est répétitif.
@MainActor
@Observable
final class NotchModel {
  private(set) var state = NotchState()
  private(set) var artwork: Artwork?
  /// Raison pour laquelle l'app ne peut rien afficher, montrée dans le menu.
  private(set) var failure: String?

  var presentation: NotchPresentation { state.presentation }

  /// Appelé avant chaque changement de forme, pour que la fenêtre s'agrandisse
  /// avant que l'animation ne commence.
  @ObservationIgnored var onPresentationWillChange: ((NotchPresentation) -> Void)?
  @ObservationIgnored var sendCommand: ((PlayerCommand) -> Void)?

  @ObservationIgnored private var hoverWork: DispatchWorkItem?
  @ObservationIgnored private var pauseGraceWork: DispatchWorkItem?
  @ObservationIgnored private var inferenceWork: DispatchWorkItem?
  /// Corrige les lecteurs qui se disent en pause alors qu'ils jouent.
  @ObservationIgnored private var detector = PlaybackDetector()

  /// Délai avant ouverture : traverser l'encoche pour atteindre la barre de
  /// menus ne doit pas déployer le panneau.
  private static let openDelay: TimeInterval = 0.15
  /// Délai avant fermeture : tolère une sortie d'un pixel pendant un geste.
  private static let closeDelay: TimeInterval = 0.25

  /// Ressort des formes qui grandissent (apparition, déploiement).
  static let grow = Animation.spring(response: 0.36, dampingFraction: 0.9)
  /// Ressort des formes qui rétrécissent, amorti critique : aucun rebond. Un
  /// rebond ferait remonter le bas de la forme au-dessus du bas de l'encoche
  /// physique, qui apparaîtrait alors dessous (mesuré : 2 pt pendant 0,2 s
  /// avec un amortissement de 0,8).
  static let shrink = Animation.spring(response: 0.3, dampingFraction: 1)

  // MARK: Évènements du pont

  func handle(_ event: BridgeEvent) {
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
      if case .failure(let reason) = event { failure = reason }
      detector.reset()
      // Une entrée différée du curseur appartient au panneau qui disparaît.
      hoverWork?.cancel()
      hoverWork = nil
      artwork = nil
      mutate { $0 = NotchState() }
    }
    scheduleInferenceConfirmation()
    schedulePauseGrace()
  }

  /// Une lecture déduite de la progression ne tient que tant que le lecteur
  /// continue de publier : sans message pendant le délai, on repasse en pause.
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
    // La pochette peut arriver après le titre. Une mise à jour sans image
    // du même morceau garde la vignette, jamais celle d'un autre lecteur.
    guard let id = nowPlaying.artworkID, id != artwork?.id else { return }
    artwork = data.flatMap { Artwork(id: id, data: $0) }
  }

  // MARK: Survol

  func hoverChanged(_ isHovering: Bool) {
    hoverWork?.cancel()
    guard state.nowPlaying != nil, isHovering != state.isHovering else { return }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.mutate { $0.isHovering = isHovering }
        self.schedulePauseGrace()
      }
    }
    hoverWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + (isHovering ? Self.openDelay : Self.closeDelay), execute: work)
  }

  // MARK: Actions

  // Le lecteur web peut annoncer « pause » pendant que sa position avance.
  // Une bascule dans cet état risquerait de relancer le son.
  func togglePlayPause() {
    guard let current = state.nowPlaying else { return }
    detector.reset()
    sendCommand?(current.isPlaying ? .pause : .play)
  }

  func next() { sendCommand?(.next) }
  func previous() { sendCommand?(.previous) }

  func seek(to position: TimeInterval) {
    guard state.nowPlaying != nil else { return }
    detector.reset()
    state.seek(to: position, at: Date())
    sendCommand?(.seek(position))
  }

  func openSourceApp() {
    guard let track = state.nowPlaying?.track else { return }
    let running = track.sourcePID.flatMap(NSRunningApplication.init(processIdentifier:))
    let url =
      running?.bundleURL
      ?? track.sourceBundleID.flatMap(NSWorkspace.shared.urlForApplication(withBundleIdentifier:))
    // Passer par NSWorkspace plutôt que `activate()` : Notchord n'est jamais
    // l'app active, et macOS refuse qu'une app d'arrière-plan en active une autre.
    guard let url else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }

  // MARK: Interne

  /// Point de passage unique des changements d'état : prévient la fenêtre si
  /// la forme change, puis anime.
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
    // Pas de compte à rebours sous le curseur : l'utilisateur regarde le
    // panneau. Le délai repart quand il le quitte.
    guard state.awaitsPauseGrace, !state.isHovering else {
      pauseGraceWork?.cancel()
      pauseGraceWork = nil
      return
    }
    // Une notification de pochette ou de position ne prolonge pas la pause.
    guard pauseGraceWork == nil else { return }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated { self?.mutate { $0.expirePauseGrace() } }
    }
    pauseGraceWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + NotchState.pauseGrace, execute: work)
  }
}
