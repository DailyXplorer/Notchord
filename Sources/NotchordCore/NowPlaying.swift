import Foundation

/// Ce qui identifie un morceau aux yeux de l'utilisateur.
public struct Track: Equatable, Sendable {
  public var title: String
  public var artist: String
  public var album: String
  /// App à ouvrir quand on clique sur la pochette (pour un site web : le
  /// navigateur, pas son process de rendu).
  public var sourceBundleID: String?
  /// Process de cette app, quand il est connu : plus fiable que
  /// l'identifiant, que le système ne renseigne pas toujours.
  public var sourcePID: Int32?
  /// Le lecteur que macOS pilote, distinct du navigateur à ouvrir au clic.
  public var clientPID: Int32?

  public init(
    title: String, artist: String = "", album: String = "", sourceBundleID: String? = nil,
    sourcePID: Int32? = nil, clientPID: Int32? = nil
  ) {
    self.title = title
    self.artist = artist
    self.album = album
    self.sourceBundleID = sourceBundleID
    self.sourcePID = sourcePID
    self.clientPID = clientPID
  }

  /// macOS complète parfois le nom de l'app après le premier message.
  /// Un même processus suffit à reconnaître la source dans cet intervalle.
  public func isSameItem(as other: Track) -> Bool {
    guard clientPID == other.clientPID, sourcePID == other.sourcePID, title == other.title,
      artist == other.artist, album == other.album else { return false }
    return sourcePID != nil || sourceBundleID == other.sourceBundleID
  }
}

/// Position de lecture sous forme extrapolable : une mesure datée et une
/// vitesse. L'interface calcule la position à n'importe quel instant sans
/// interroger le lecteur, donc sans timer ni polling tant qu'elle n'affiche
/// pas la barre de progression.
public struct PlaybackClock: Equatable, Sendable {
  /// Position, en secondes, à l'instant `measuredAt`.
  public var elapsed: TimeInterval
  public var measuredAt: Date
  /// 0 en pause, 1 en lecture normale.
  public var rate: Double
  /// `nil` pour un flux sans durée (direct, radio).
  public var duration: TimeInterval?

  public init(elapsed: TimeInterval, measuredAt: Date, rate: Double, duration: TimeInterval?) {
    self.elapsed = elapsed
    self.measuredAt = measuredAt
    self.rate = rate
    self.duration = duration
  }

  /// Position extrapolée, bornée à [0, durée].
  public func position(at now: Date) -> TimeInterval {
    let raw = max(0, elapsed + now.timeIntervalSince(measuredAt) * rate)
    guard let duration else { return raw }
    return min(raw, duration)
  }

  /// Avancement entre 0 et 1, ou `nil` sans durée connue.
  public func progress(at now: Date) -> Double? {
    guard let duration else { return nil }
    return position(at: now) / duration
  }

  /// Horloge après un saut demandé par l'utilisateur : l'interface l'applique
  /// tout de suite, sans attendre que le lecteur confirme la nouvelle position.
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
  /// Empreinte de la pochette ; `nil` si le lecteur n'en fournit pas.
  public var artworkID: String?

  public init(track: Track, clock: PlaybackClock, isPlaying: Bool, artworkID: String? = nil) {
    self.track = track
    self.clock = clock
    self.isPlaying = isPlaying
    self.artworkID = artworkID
  }
}

/// Commandes envoyées au lecteur actif.
public enum PlayerCommand: Equatable, Sendable {
  case play
  case pause
  case next
  case previous
  case seek(TimeInterval)

  /// Commande texte. Le pont reçoit aussi le PID du lecteur affiché.
  public var wireLine: String {
    switch self {
    case .play: "play"
    case .pause: "pause"
    case .next: "next"
    case .previous: "previous"
    // Point décimal imposé : le pont lit le nombre avec `doubleValue`, qui
    // ignore la locale, alors qu'un formatage localisé écrirait « 12,5 ».
    case .seek(let position): "seek " + String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), position)
    }
  }
}
