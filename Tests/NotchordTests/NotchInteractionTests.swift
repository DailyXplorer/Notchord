import AppKit
import NotchordCore
import SwiftUI
import Testing

@testable import Notchord

/// Clique réellement dans le panneau déployé et vérifie la commande envoyée au
/// lecteur : couvre le câblage vue -> modèle -> commande, que les tests du
/// cœur ne voient pas.
@MainActor
// En série : chaque test ouvre une fenêtre et y envoie des évènements datés.
@Suite(.serialized) struct NotchInteractionTests {
  private let layout = NotchLayout(notch: CGSize(width: 185, height: 32))

  private func makeExpandedPanel() async throws -> (NotchModel, NSWindow, () -> [PlayerCommand]) {
    _ = NSApplication.shared
    let model = NotchModel()
    let sent = SentCommands()
    model.sendCommand = { sent.commands.append($0) }
    model.handle(
      .nowPlaying(
        NowPlaying(
          track: Track(title: "Titre", artist: "Artiste"),
          clock: PlaybackClock(elapsed: 10, measuredAt: Date(), rate: 1, duration: 200),
          isPlaying: true),
        artwork: nil))
    model.hoverChanged(true)
    // Le déploiement attend le délai d'ouverture du modèle.
    try await Task.sleep(for: .milliseconds(400))
    #expect(model.presentation == .expanded)

    let size = layout.size(for: .expanded)
    // Fenêtre non clé, comme le panneau de l'app : un clic doit agir sans
    // que la fenêtre ait le focus. Placée hors écran pour ne rien afficher.
    let window = NSPanel(
      contentRect: CGRect(x: -4000, y: -4000, width: size.width, height: size.height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    // La vue hôte de l'app, pas un NSHostingView nu : c'est elle qui accepte
    // le premier clic dans une fenêtre sans focus.
    let host = NotchHostingView(rootView: NotchView(model: model, layout: layout))
    host.sizingOptions = []
    window.contentView = host
    window.orderFrontRegardless()
    host.layoutSubtreeIfNeeded()
    // Laisse SwiftUI finir son premier rendu : avant cela, la vue ne sait
    // pas encore quel contrôle se trouve sous un point donné.
    try await Task.sleep(for: .milliseconds(400))
    return (model, window, { sent.commands })
  }

  /// Clic gauche complet à `x` points du bord gauche et `fromBottom` du bas.
  private func click(_ window: NSWindow, x: CGFloat, fromBottom: CGFloat) async throws {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(
        NSEvent.mouseEvent(
          with: type, location: CGPoint(x: x, y: fromBottom), modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
          eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
      window.sendEvent(event)
      try await Task.sleep(for: .milliseconds(60))
    }
  }

  @Test func controlButtonsSendTheirCommands() async throws {
    let (model, window, sent) = try await makeExpandedPanel()
    defer { window.close() }
    let width = layout.size(for: .expanded).width
    // Rangée de contrôles : trois boutons de 38 pt espacés de 26, centrés,
    // dont le milieu est à 29 pt du bas (12 de marge + demi-hauteur).
    let centers = [width / 2 - 64, width / 2, width / 2 + 64]
    for x in centers { try await click(window, x: x, fromBottom: 29) }
    #expect(sent().map(\.wireLine) == ["previous", "pause", "next"])

    var paused = try #require(model.state.nowPlaying)
    paused.isPlaying = false
    paused.clock.rate = 0
    model.handle(.nowPlaying(paused, artwork: nil))
    try await Task.sleep(for: .milliseconds(250))
    try await click(window, x: width / 2, fromBottom: 29)
    #expect(sent().map(\.wireLine) == ["previous", "pause", "next", "play"])
  }

  @Test func clickingTheProgressBarSeeks() async throws {
    let (model, window, sent) = try await makeExpandedPanel()
    defer { window.close() }
    let size = layout.size(for: .expanded)
    // La barre s'étend entre les deux libellés de temps ; on clique en son
    // milieu, donc vers la moitié des 200 s du morceau.
    try await click(window, x: size.width / 2, fromBottom: 12 + 34 + 12 + 7)
    let commands = sent()
    guard case .seek(let position)? = commands.first, commands.count == 1 else {
      Issue.record("commandes inattendues : \(commands)")
      return
    }
    #expect(abs(position - 100) < 3)
    // L'affichage suit tout de suite, sans attendre le lecteur.
    let shown = try #require(model.state.nowPlaying).clock.position(at: Date())
    #expect(abs(shown - position) < 1)
  }

  /// L'app n'a pas d'icône de barre de menus : son menu s'ouvre au clic droit
  /// sur l'encoche.
  @Test func rightClickOpensTheAppMenu() async throws {
    let (_, window, _) = try await makeExpandedPanel()
    defer { window.close() }
    let host = try #require(window.contentView as? NotchHostingView)
    let menu = NSMenu()
    menu.addItem(withTitle: "Quitter Notchord", action: nil, keyEquivalent: "")
    let opened = MenuOpenings()
    menu.delegate = opened
    host.contextMenu = menu
    // Un menu ouvert bloque dans sa propre boucle d'évènements : ce minuteur,
    // inscrit dans les modes communs, y tourne et le referme.
    let dismiss: @MainActor @Sendable () -> Void = { menu.cancelTrackingWithoutAnimation() }
    let closer = Timer(timeInterval: 0.3, repeats: true) { _ in MainActor.assumeIsolated { dismiss() } }
    RunLoop.main.add(closer, forMode: .common)
    defer { closer.invalidate() }

    let event = try #require(
      NSEvent.mouseEvent(
        with: .rightMouseDown, location: CGPoint(x: 40, y: 40), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1))
    window.sendEvent(event)
    #expect(opened.count == 1)
  }
}

/// Géométrie : ce que la forme a le droit de recouvrir.
struct NotchLayoutTests {
  private let layout = NotchLayout(notch: CGSize(width: 185, height: 32))

  /// La forme compacte encadre l'encoche sans la dépasser en hauteur, et son
  /// aile droite ne porte que l'égaliseur : elle reste plus étroite que la
  /// gauche, côté icônes de la barre de menus.
  @Test func compactShapeHugsTheNotch() {
    let notch = layout.rect(for: .hidden)
    let compact = layout.rect(for: .compact)
    #expect(compact.height == notch.height)
    #expect(compact.minX < notch.minX && compact.maxX > notch.maxX)
    #expect(compact.maxX - notch.maxX < notch.minX - compact.minX)
    // Sur l'écran Retina de référence, 13 pixels de chaque côté des deux éléments.
    #expect(layout.rightWing - NotchLayout.equalizerSize.width == 13)
    #expect(layout.leftWing - layout.artworkSide == 13)
  }

  /// La vue a la taille du canevas : toute forme doit y tenir.
  @Test func canvasContainsEveryShape() {
    for presentation in [NotchPresentation.hidden, .compact, .expanded] {
      #expect(layout.canvas.contains(layout.rect(for: presentation)))
    }
  }
}

@MainActor
private final class MenuOpenings: NSObject, NSMenuDelegate {
  var count = 0
  func menuWillOpen(_ menu: NSMenu) { count += 1 }
}

@MainActor
private final class SentCommands {
  var commands: [PlayerCommand] = []
}
