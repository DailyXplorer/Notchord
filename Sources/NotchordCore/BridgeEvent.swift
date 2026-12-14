import Foundation

/// Un message du pont « now playing » (Sources/NowPlayingBridge/bridge.m),
/// décodé et validé. C'est la seule frontière avec des données externes : au
/// delà, le reste de l'app manipule des types sûrs.
public enum BridgeEvent: Equatable, Sendable {
  /// `artwork` n'est présent que lorsque la pochette change : le pont ne la
  /// renvoie pas à chaque message, `NowPlaying.artworkID` dit laquelle afficher.
  case nowPlaying(NowPlaying, artwork: Data?)
  /// Aucun média à afficher.
  case idle
  /// Le pont ne peut pas fonctionner sur ce système.
  case failure(String)

  public enum DecodingError: Error, Equatable {
    case malformed
    case unknownType(String)
  }

  /// Décode une ligne JSON du pont. `receivedAt` date la mesure de position
  /// quand le lecteur ne fournit pas son propre horodatage.
  public static func decode(line: Data, receivedAt: Date) throws -> BridgeEvent {
    guard let wire = try? JSONDecoder().decode(Wire.self, from: line) else {
      throw DecodingError.malformed
    }
    switch wire.type {
    case "idle":
      return .idle
    case "failure":
      return .failure(wire.reason ?? "")
    case "nowPlaying":
      guard let title = wire.title, !title.isEmpty else { throw DecodingError.malformed }
      let isPlaying = wire.playing ?? false
      // Certains lecteurs annoncent une vitesse de 0 alors qu'ils jouent, ou
      // n'en annoncent aucune : l'état lecture/pause fait foi.
      let rate: Double = isPlaying ? (wire.rate.flatMap { $0 > 0 ? $0 : nil } ?? 1) : 0
      let clock = PlaybackClock(
        elapsed: max(0, wire.elapsed ?? 0),
        measuredAt: wire.timestamp.map(Date.init(timeIntervalSince1970:)) ?? receivedAt,
        rate: rate,
        // Une durée nulle ou absente signale un flux en direct.
        duration: wire.duration.flatMap { $0 > 0 ? $0 : nil }
      )
      let track = Track(
        title: title,
        artist: wire.artist ?? "",
        album: wire.album ?? "",
        sourceBundleID: wire.bundleID,
        sourcePID: wire.pid,
        clientPID: wire.clientPID
      )
      let nowPlaying = NowPlaying(track: track, clock: clock, isPlaying: isPlaying, artworkID: wire.artworkID)
      return .nowPlaying(nowPlaying, artwork: wire.artwork.flatMap { Data(base64Encoded: $0) })
    default:
      throw DecodingError.unknownType(wire.type)
    }
  }

  private struct Wire: Decodable {
    var type: String
    var reason: String?
    var title: String?
    var artist: String?
    var album: String?
    var duration: Double?
    var elapsed: Double?
    var rate: Double?
    var timestamp: Double?
    var playing: Bool?
    var bundleID: String?
    var pid: Int32?
    var clientPID: Int32?
    var artworkID: String?
    var artwork: String?
  }
}

/// Découpe le flux d'octets du pont en lignes complètes. Un message avec
/// pochette dépasse la taille d'une lecture du tube : il arrive en morceaux.
public struct LineBuffer: Sendable {
  private var pending = Data()

  public init() {}

  /// Ajoute un morceau et renvoie les lignes désormais complètes.
  public mutating func append(_ chunk: Data) -> [Data] {
    // Une pochette arrive en dizaines de morceaux. Chercher dans le morceau
    // entrant évite de rescanner toute l'image sur la file de l'interface.
    var lines: [Data] = []
    var remaining = chunk[...]
    while let newline = remaining.firstIndex(of: UInt8(ascii: "\n")) {
      pending.append(remaining[..<newline])
      if !pending.isEmpty { lines.append(pending) }
      pending = Data()
      remaining = remaining[remaining.index(after: newline)...]
    }
    pending.append(remaining)
    return lines
  }
}
