import Foundation

/// Décide si un morceau joue vraiment, quand le lecteur se dit en pause.
///
/// Certains lecteurs web annoncent « en pause, vitesse 0 » à macOS alors que
/// le son sort : la position qu'ils publient continue d'avancer en temps réel,
/// plusieurs fois par seconde (mesuré : un message toutes les 0,3 à 0,8 s,
/// avec de brefs « en lecture » intercalés). Un lecteur réellement en pause ne
/// peut pas publier deux positions qui s'écartent comme le temps écoulé entre
/// elles : c'est ce signe qu'on cherche.
public struct PlaybackDetector: Sendable {
  private struct Report: Sendable {
    var elapsed: TimeInterval
    var at: Date
  }

  private var track: Track?
  private var lastPlaying: Report?
  /// Annonces « en pause » récentes du morceau courant, de la plus ancienne à
  /// la plus récente.
  private var pausedReports: [Report] = []

  /// Vrai quand la dernière réponse disait « en lecture » sur la seule foi de
  /// la progression. Cette déduction doit être confirmée par un nouveau
  /// message : voir `confirmationDelay`.
  public private(set) var isInferringPlayback = false

  /// Fenêtre de comparaison. Plus large, deux vraies pauses rapprochées
  /// pourraient passer pour une lecture.
  static let window: TimeInterval = 2.5
  /// Écart minimal entre deux annonces comparées : en dessous, le bruit de
  /// mesure domine.
  static let minimumSpan: TimeInterval = 0.25
  /// Rapport position/temps accepté comme « avance en temps réel ».
  static let realTimeRatio = 0.6...1.5

  /// Sans nouveau message pendant ce délai, une lecture déduite est tenue
  /// pour terminée : un lecteur qui se met réellement en pause cesse
  /// simplement de publier.
  public static let confirmationDelay: TimeInterval = 2

  public init() {}

  /// Renvoie `reported`, corrigé en « en lecture » si la progression le prouve.
  public mutating func resolve(_ reported: NowPlaying) -> NowPlaying {
    // Même une brève lecture d'un autre onglet interrompt la comparaison.
    if track?.isSameItem(as: reported.track) != true { reset() }
    track = reported.track
    let report = Report(elapsed: reported.clock.elapsed, at: reported.clock.measuredAt)
    guard !reported.isPlaying else {
      // Les annonces de pause sont gardées : chez ces lecteurs, « en lecture »
      // n'est qu'un intermède entre deux « en pause ».
      isInferringPlayback = false
      lastPlaying = report
      return reported
    }
    pausedReports.removeAll { !(0...Self.window).contains(report.at.timeIntervalSince($0.at)) }
    if let last = pausedReports.last, report.elapsed < last.elapsed
      || (report.elapsed == last.elapsed && report.at.timeIntervalSince(last.at) >= Self.minimumSpan)
    {
      // Une position figée ou un retour en arrière invalide la progression.
      pausedReports.removeAll()
      lastPlaying = nil
    }

    var reference = pausedReports.first { report.at.timeIntervalSince($0.at) >= Self.minimumSpan }
    // Dans la rafale qui suit une reprise, le seul point de comparaison
    // peut être l'annonce de lecture. Au-delà, une vraie pause aurait
    // elle aussi progressé depuis la reprise et serait indiscernable.
    if reference == nil, let lastPlaying {
      let span = report.at.timeIntervalSince(lastPlaying.at)
      if span > 0 && span < Self.minimumSpan { reference = lastPlaying }
    }
    // Une mise à jour de la pochette ne décale pas la mesure précédente.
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

  /// Le délai de confirmation est passé sans nouveau message : renvoie le
  /// morceau en pause.
  public mutating func expireInference(of current: NowPlaying, at now: Date) -> NowPlaying {
    reset()
    var paused = current
    // Position figée là où elle avait été publiée en dernier, pas là où
    // l'horloge l'aurait extrapolée depuis.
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
