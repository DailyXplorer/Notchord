// Lecteur factice : publie un « now playing » auprès de macOS sans émettre le
// moindre son, et journalise les commandes qu'il reçoit. Sert à vérifier
// l'app de bout en bout sans dépendre de Music ou d'un navigateur.
//
// Usage : swiftc -O -parse-as-library scripts/fake-player.swift -o /tmp/fake-player
//         /tmp/fake-player [secondes] [côté de la pochette en px] [intervalle de saut en s] [intervalle de clignotement en s] [intervalle de fausse pause en s]
// Sans arguments : tourne indéfiniment, pochette de 600 px, ne change de
// morceau que sur commande. Un intervalle de saut enchaîne les morceaux tout
// seul, pour mesurer le coût d'un changement de piste (avec une pochette de
// 3000 px, le cas le plus lourd qu'envoie un vrai lecteur).
// Un intervalle de clignotement retire la session pendant 0,3 s à intervalle
// fixe, comme macOS le fait parfois de lui-même : l'encoche ne doit pas
// broncher. Un intervalle de fausse pause republie la position à intervalle
// fixe en se déclarant « en pause, vitesse 0 » alors que le morceau avance,
// comme certains lecteurs web : l'encoche doit quand même afficher la lecture.
// Passer 0 pour un argument qu'on ne veut pas utiliser.
// Chaque commande reçue est écrite sur stdout (« got next », « got pause »...).

import AppKit
import MediaPlayer

let tracks: [(title: String, artist: String, album: String, duration: Double, hue: CGFloat)] = [
  ("Lumière du matin", "Les Exemples", "Premier essai", 214, 0.58),
  ("Un titre volontairement très long pour vérifier la troncature", "Jane Doe", "Deuxième essai", 187, 0.05),
  ("Nocturne", "Trio Fictif", "Troisième essai", 251, 0.78),
]

@MainActor
final class FakePlayer {
  private var index = 0
  private var isPlaying = true
  private var elapsed: Double = 12
  private var measuredAt = Date()
  private let center = MPNowPlayingInfoCenter.default()
  private let artworkSide: CGFloat
  private var skipTimer: Timer?
  private var flapTimer: Timer?
  private var falsePauseTimer: Timer?
  /// Vrai en mode « fausse pause » : le lecteur se déclare en pause quoi qu'il fasse.
  private var claimsPause = false

  init(artworkSide: CGFloat) {
    self.artworkSide = artworkSide
  }

  /// Enchaîne les morceaux à intervalle fixe.
  func skipAutomatically(every interval: TimeInterval) {
    skipTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { _ = self?.skip(by: 1, log: "auto next") }
    }
  }

  /// Retire la session 0,3 s, puis la republie, à intervalle fixe.
  func flap(every interval: TimeInterval) {
    flapTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.center.nowPlayingInfo = nil
        self.center.playbackState = .stopped
        self.log("flap")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.publish() }
      }
    }
  }

  /// Republie la position à intervalle fixe, en se déclarant en pause.
  func claimPause(every interval: TimeInterval) {
    claimsPause = true
    falsePauseTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.elapsed = self.currentPosition()
        self.measuredAt = Date()
        self.publish()
      }
    }
  }

  func start() {
    let commands = MPRemoteCommandCenter.shared()
    commands.playCommand.addTarget { [self] _ in set(playing: true, log: "play") }
    commands.pauseCommand.addTarget { [self] _ in set(playing: false, log: "pause") }
    commands.togglePlayPauseCommand.addTarget { [self] _ in set(playing: !isPlaying, log: isPlaying ? "pause" : "play") }
    commands.nextTrackCommand.addTarget { [self] _ in skip(by: 1, log: "next") }
    commands.previousTrackCommand.addTarget { [self] _ in skip(by: -1, log: "previous") }
    commands.changePlaybackPositionCommand.addTarget { [self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
      elapsed = event.positionTime
      measuredAt = Date()
      log("seek \(Int(event.positionTime))")
      publish()
      return .success
    }
    publish()
  }

  private func currentPosition() -> Double {
    isPlaying ? elapsed + Date().timeIntervalSince(measuredAt) : elapsed
  }

  private func set(playing: Bool, log message: String) -> MPRemoteCommandHandlerStatus {
    elapsed = currentPosition()
    measuredAt = Date()
    isPlaying = playing
    log(message)
    publish()
    return .success
  }

  private func skip(by offset: Int, log message: String) -> MPRemoteCommandHandlerStatus {
    index = (index + offset + tracks.count) % tracks.count
    elapsed = 0
    measuredAt = Date()
    log(message)
    publish()
    return .success
  }

  private func publish() {
    let track = tracks[index]
    let image = Self.artwork(hue: track.hue, side: artworkSide)
    center.nowPlayingInfo = [
      MPMediaItemPropertyTitle: track.title,
      MPMediaItemPropertyArtist: track.artist,
      MPMediaItemPropertyAlbumTitle: track.album,
      MPMediaItemPropertyPlaybackDuration: track.duration,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying && !claimsPause ? 1.0 : 0.0,
      MPMediaItemPropertyArtwork: MPMediaItemArtwork(boundsSize: image.size) { _ in image },
    ]
    center.playbackState = isPlaying && !claimsPause ? .playing : .paused
  }

  private func log(_ message: String) {
    print("got \(message)")
    fflush(stdout)
  }

  /// Pochette générée : un dégradé dont la teinte identifie le morceau.
  private static func artwork(hue: CGFloat, side: CGFloat) -> NSImage {
    let size = NSSize(width: side, height: side)
    return NSImage(size: size, flipped: false) { rect in
      NSGradient(
        starting: NSColor(hue: hue, saturation: 0.75, brightness: 0.95, alpha: 1),
        ending: NSColor(hue: hue + 0.08, saturation: 0.9, brightness: 0.45, alpha: 1)
      )?.draw(in: rect, angle: -60)
      NSColor.white.withAlphaComponent(0.85).setFill()
      NSBezierPath(ovalIn: rect.insetBy(dx: side * 0.32, dy: side * 0.32)).fill()
      return true
    }
  }
}

@main
enum FakePlayerApp {
  @MainActor
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let arguments = CommandLine.arguments.dropFirst().map { Double($0) }
    let player = FakePlayer(artworkSide: CGFloat((arguments.count > 1 ? arguments[1] : nil) ?? 600))
    player.start()
    if let seconds = arguments.first ?? nil, seconds > 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
    }
    if arguments.count > 2, let interval = arguments[2], interval > 0 {
      player.skipAutomatically(every: interval)
    }
    if arguments.count > 3, let interval = arguments[3], interval > 0 {
      player.flap(every: interval)
    }
    if arguments.count > 4, let interval = arguments[4], interval > 0 {
      player.claimPause(every: interval)
    }
    // `player` reste vivant : `run()` ne retourne jamais.
    app.run()
  }
}
