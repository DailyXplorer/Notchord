import Foundation

/// Decode and validate messages from the Now Playing bridge before they reach the model.
public enum BridgeEvent: Equatable, Sendable {
  /// The bridge only sends new artwork bytes when needed. NowPlaying.artworkID identifies the image
  /// to display.
  case nowPlaying(NowPlaying, artwork: Data?)
  /// No active media.
  case idle
  /// The bridge cannot run on this system.
  case failure(String)

  public enum DecodingError: Error, Equatable {
    case malformed
    case unknownType(String)
  }

  /// Decode one JSON line. Use receivedAt when the player omits the position timestamp.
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
      // Some players report a zero or missing rate during playback. Use the playback flag in that
      // case.
      let rate: Double = isPlaying ? (wire.rate.flatMap { $0 > 0 ? $0 : nil } ?? 1) : 0
      let clock = PlaybackClock(
        elapsed: max(0, wire.elapsed ?? 0),
        measuredAt: wire.timestamp.map(Date.init(timeIntervalSince1970:)) ?? receivedAt,
        rate: rate,
        // A missing or zero duration can indicate a live stream.
        duration: wire.duration.flatMap { $0 > 0 ? $0 : nil }
      )
      let track = Track(
        // Dropping the whole message instead would leave the previous track on screen.
        title: singleLine(title) ?? "Untitled media",
        artist: wire.artist.flatMap(singleLine) ?? "",
        album: wire.album.flatMap(singleLine) ?? "",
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

  /// A web page can supply a whole post as the title. The panel has room for a single line, so the
  /// text after a line break would never appear.
  private static func singleLine(_ text: String) -> String? {
    let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
    let line = lines.filter { !$0.isEmpty }.joined(separator: " ")
    return line.isEmpty ? nil : line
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

/// Split the stream into complete lines. A message with artwork can span many pipe reads.
public struct LineBuffer: Sendable {
  private var pending = Data()

  public init() {}

  /// Append a chunk and return any completed lines.
  public mutating func append(_ chunk: Data) -> [Data] {
    // Search only the incoming chunk to avoid rescanning large images on the main queue.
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
