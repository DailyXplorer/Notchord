import AppKit
import NotchordCore
import SwiftUI

/// Fenêtre de l'encoche : sans bordure, au-dessus de la barre de menus, sur
/// tous les bureaux, et qui ne prend jamais le focus.
private final class NotchPanel: NSPanel {
  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isFloatingPanel = true
    // Au-dessus de la barre de menus, sinon elle recouvrirait l'aile.
    level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    hidesOnDeactivate = false
    isMovable = false
    isReleasedWhenClosed = false
    animationBehavior = .none
  }

  // Cliquer un bouton de l'encoche ne doit pas retirer le focus à l'app en
  // cours d'utilisation.
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// Vue hôte : relaie l'entrée et la sortie du curseur au modèle, et ouvre le
/// menu de l'app au clic droit.
final class NotchHostingView: NSHostingView<NotchView> {
  var onHover: ((Bool) -> Void)?
  /// Menu de l'app. L'encoche est le seul endroit où Notchord est visible :
  /// c'est donc là qu'on le trouve.
  var contextMenu: NSMenu?
  private var trackingArea: NSTrackingArea?

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let trackingArea { removeTrackingArea(trackingArea) }
    // `activeAlways` : l'app n'est jamais active, la fenêtre jamais clé.
    // `inVisibleRect` : la zone est la partie de la vue que montre la fenêtre,
    // donc la forme courante, et elle suit seule ses changements de taille.
    let area = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
    addTrackingArea(area)
    trackingArea = area
  }

  override func mouseEntered(with event: NSEvent) { onHover?(true) }
  override func mouseExited(with event: NSEvent) { onHover?(false) }

  override func rightMouseDown(with event: NSEvent) {
    guard let contextMenu else { return super.rightMouseDown(with: event) }
    NSMenu.popUpContextMenu(contextMenu, with: event, for: self)
  }

  // Le premier clic agit tout de suite, bien que la fenêtre ne soit pas clé.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Place et dimensionne la fenêtre selon la forme de l'encoche.
///
/// La fenêtre a toujours la taille de la forme dessinée, jamais plus : une
/// fenêtre transparente plus grande intercepterait les clics destinés à la
/// barre de menus et aux apps situées dessous. Hors de l'écran quand il n'y a
/// rien à montrer, elle ne coûte alors plus rien au compositeur.
///
/// La vue SwiftUI, elle, garde une taille et une position d'écran fixes (la
/// zone `NotchLayout.canvas`) : la fenêtre n'en découvre qu'une partie. Si la
/// vue suivait la taille de la fenêtre, SwiftUI animerait ce redimensionnement
/// avec le changement de forme, et la forme glisserait de côté à chaque
/// déploiement.
@MainActor
final class NotchPanelController {
  private let model: NotchModel
  private let contextMenu: NSMenu
  private let panel = NotchPanel()
  private var screen: NotchScreen?
  private var hostingView: NotchHostingView?
  private var settleWork: DispatchWorkItem?
  private var screenObserver: NSObjectProtocol?

  /// Temps laissé à l'animation de forme avant de rétrécir la fenêtre. Plus
  /// long que les ressorts de `NotchModel`.
  private static let settleDelay: TimeInterval = 0.7

  init(model: NotchModel, contextMenu: NSMenu) {
    self.model = model
    self.contextMenu = contextMenu
    model.onPresentationWillChange = { [weak self] presentation in
      self?.transition(to: presentation)
    }
    screenObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.rebuild() }
    }
    rebuild()
  }

  /// Point d'écran juste sous l'encoche, où ouvrir le menu quand la forme
  /// n'est pas affichée.
  var menuAnchor: CGPoint? {
    guard let screen else { return nil }
    let notch = screen.screenRect(screen.layout.rect(for: .hidden))
    return CGPoint(x: notch.minX, y: notch.minY - 4)
  }

  /// (Re)construit le contenu pour l'écran courant : au lancement, puis à
  /// chaque changement d'écran (branchement, résolution, capot).
  private func rebuild() {
    settleWork?.cancel()
    guard let screen = NotchScreen.current() else {
      panel.orderOut(nil)
      return
    }
    self.screen = screen
    let hostingView = NotchHostingView(rootView: NotchView(model: model, layout: screen.layout))
    // La taille de la vue est fixée ici, pas déduite de son contenu ni de la
    // fenêtre.
    hostingView.sizingOptions = []
    hostingView.autoresizingMask = []
    hostingView.onHover = { [weak model] in model?.hoverChanged($0) }
    hostingView.contextMenu = contextMenu
    let container = NSView()
    container.addSubview(hostingView)
    panel.contentView = container
    self.hostingView = hostingView
    settle(on: model.presentation)
  }

  private func transition(to presentation: NotchPresentation) {
    guard let screen else { return }
    settleWork?.cancel()
    if presentation != .hidden { panel.orderFrontRegardless() }
    // Pendant l'animation, la fenêtre couvre les deux formes : elle grandit
    // avant un déploiement, et ne rétrécit qu'une fois le repli terminé.
    setPanelFrame(panel.frame.union(screen.screenRect(screen.layout.rect(for: presentation))), on: screen)
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated { self?.settle(on: presentation) }
    }
    settleWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
  }

  private func settle(on presentation: NotchPresentation) {
    guard let screen else { return }
    if presentation == .hidden { panel.orderOut(nil) }
    // Cadre de repos, même cachée : la prochaine apparition repart de la
    // taille de l'encoche.
    setPanelFrame(screen.screenRect(screen.layout.rect(for: presentation)), on: screen)
    if presentation != .hidden { panel.orderFrontRegardless() }
  }

  /// Change le cadre de la fenêtre en gardant la vue immobile à l'écran.
  private func setPanelFrame(_ frame: CGRect, on screen: NotchScreen) {
    let canvas = screen.screenRect(screen.layout.canvas)
    panel.setFrame(frame, display: false)
    hostingView?.frame = CGRect(
      x: canvas.minX - frame.minX, y: canvas.minY - frame.minY, width: canvas.width, height: canvas.height)
    panel.displayIfNeeded()
  }
}
