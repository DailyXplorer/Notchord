import AppKit
import NotchordCore
import Testing

@testable import Notchord

/// Banc d'essai visuel, hors de la suite normale : affiche la vraie fenêtre de
/// l'encoche à l'écran, enchaîne apparition, survols et disparition, et filme
/// le tout. Les défauts d'animation (rebond, clignotement de la fenêtre) ne se
/// voient que sur l'écran réel, pas dans l'arbre de vues.
///
///     NOTCHORD_CAPTURE=/chemin/film.mov swift test --filter NotchAnimationCapture
///
/// Quitter Notchord avant : deux encoches se superposeraient.
/// Chemin du film à écrire ; le banc d'essai ne tourne que s'il est donné.
private let captureOutput = ProcessInfo.processInfo.environment["NOTCHORD_CAPTURE"]

@MainActor
@Suite(.serialized) struct NotchAnimationCapture {
  @Test(.enabled(if: captureOutput != nil))
  func recordHoverCycle() async throws {
    let output = try #require(captureOutput)
    let screen = try #require(NotchScreen.current())
    _ = NSApplication.shared
    let model = NotchModel()
    let controller = NotchPanelController(model: model, contextMenu: NSMenu())

    // Bande filmée : le panneau déployé et une marge, autour de l'encoche.
    let band = CGRect(x: screen.frame.midX - 240, y: 0, width: 480, height: 200)
    let recorder = Process()
    recorder.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    recorder.arguments = [
      "-x", "-v", "-V", "12",
      "-R", "\(Int(band.minX)),\(Int(band.minY)),\(Int(band.width)),\(Int(band.height))", output,
    ]
    try recorder.run()
    try await pause(1.5)

    func show(_ title: String) {
      model.handle(
        .nowPlaying(
          NowPlaying(
            track: Track(title: title, artist: "Jane Doe", album: "Album"),
            clock: PlaybackClock(elapsed: 10, measuredAt: Date(), rate: 1, duration: 200),
            isPlaying: true),
          artwork: nil))
    }
    show("Première piste")
    try await pause(1.2)
    for title in ["Deuxième piste", "Troisième piste"] {
      model.hoverChanged(true)
      // Une mise à jour au milieu de l'ouverture ne doit pas dédoubler le titre.
      try await pause(0.27)
      show(title)
      try await pause(1.13)
      model.hoverChanged(false)
      try await pause(1.6)
    }
    // Sortie puis retour avant la fin du repli : l'animation est interrompue
    // en plein mouvement.
    model.hoverChanged(true)
    try await pause(0.5)
    model.hoverChanged(false)
    try await pause(0.36)
    show("Dernière piste")
    model.hoverChanged(true)
    try await pause(0.3)
    model.hoverChanged(false)
    try await pause(1.2)
    model.handle(.idle)
    try await pause(1.2)
    recorder.waitUntilExit()
    #expect(recorder.terminationStatus == 0)
    #expect(FileManager.default.fileExists(atPath: output))
    withExtendedLifetime(controller) {}
  }

  /// Rend la main à la boucle principale : c'est elle qui exécute les
  /// minuteurs du modèle et laisse Core Animation afficher les images. (La
  /// faire tourner depuis le test ne suffit pas : la file principale, sur
  /// laquelle le modèle programme ses délais, n'est pas réentrante.)
  private func pause(_ seconds: TimeInterval) async throws {
    try await Task.sleep(for: .seconds(seconds))
  }
}
