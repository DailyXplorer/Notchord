import Foundation

/// Keep app identifiers separate from web hosts. Trusting a browser as an app would enable
/// every tab, including messages and calls.
public struct PlaybackSources: Codable, Equatable, Sendable {
  public static let apps = [
    "com.apple.Music": "Music", "com.spotify.client": "Spotify",
    "com.deezer.deezer-desktop": "Deezer", "com.tidal.desktop": "TIDAL",
  ]
  public static let sites: Set<String> = [
    "music.apple.com", "open.spotify.com", "deezer.com", "listen.tidal.com", "play.qobuz.com",
    "soundcloud.com", "music.amazon.com", "music.amazon.fr", "music.youtube.com", "youtube.com",
  ]

  public var apps = Self.apps
  public var sites = Self.sites

  public init() {}

  public func allows(_ track: Track) -> Bool {
    if let host = track.website {
      guard let site = Self.domain(host) else { return false }
      return sites.contains(site)
    }
    guard let id = track.sourceBundleID else { return false }
    return apps[id] != nil
  }

  /// Treat www as an alias, but keep music.youtube.com independent of youtube.com.
  public static func domain(_ input: String) -> String? {
    var value = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if value.hasSuffix(".") { value.removeLast() }
    if value.hasPrefix("www.") { value.removeFirst(4) }
    let labels = value.split(separator: ".", omittingEmptySubsequences: false)
    guard value.utf8.count <= 253, labels.count > 1, labels.allSatisfy({ label in
      (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
        && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }) else { return nil }
    return value
  }
}
