import Foundation

/// Les trois formes que prend l'encoche.
public enum NotchPresentation: Equatable, Sendable {
  /// Rien à l'écran : l'app ne dessine ni n'anime quoi que ce soit.
  case hidden
  /// Pochette et égaliseur de part et d'autre de l'encoche.
  case compact
  /// Panneau déployé avec titre, progression et contrôles.
  case expanded
}

/// État dont découle la forme de l'encoche. La forme n'est jamais stockée :
/// elle se calcule, ce qui interdit les combinaisons incohérentes (panneau
/// déployé sans média, par exemple).
public struct NotchState: Equatable, Sendable {
  public private(set) var nowPlaying: NowPlaying?
  public var isHovering = false
  /// Vrai quand la lecture est en pause depuis plus longtemps que
  /// `pauseGrace` : l'encoche s'efface au lieu de rester affichée sur un
  /// morceau abandonné.
  public private(set) var pauseGraceExpired = false

  /// Durée pendant laquelle un morceau en pause reste visible.
  public static let pauseGrace: TimeInterval = 120

  public init() {}

  public var presentation: NotchPresentation {
    guard let nowPlaying else { return .hidden }
    // Le survol n'est possible que si l'encoche était déjà visible : tant que
    // le curseur est dessus, on ne la retire pas sous la main de l'utilisateur.
    if isHovering { return .expanded }
    return nowPlaying.isPlaying || !pauseGraceExpired ? .compact : .hidden
  }

  /// Vrai quand il faut compter le délai de grâce : en pause, pas encore échu.
  public var awaitsPauseGrace: Bool {
    guard let nowPlaying else { return false }
    return !nowPlaying.isPlaying && !pauseGraceExpired
  }

  public mutating func update(nowPlaying: NowPlaying?) {
    if let nowPlaying, !nowPlaying.isPlaying {
      if self.nowPlaying?.track.isSameItem(as: nowPlaying.track) != true { pauseGraceExpired = false }
    } else {
      pauseGraceExpired = false
    }
    self.nowPlaying = nowPlaying
  }

  public mutating func expirePauseGrace() {
    guard awaitsPauseGrace else { return }
    pauseGraceExpired = true
  }

  /// Applique un saut tout de suite, sans attendre la confirmation du lecteur.
  public mutating func seek(to position: TimeInterval, at now: Date) {
    guard let current = nowPlaying else { return }
    nowPlaying?.clock = current.clock.seeking(to: position, at: now)
  }
}
