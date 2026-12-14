import AppKit
import NotchordCore
import Observation
import ServiceManagement

@main
enum NotchordApp {
  @MainActor
  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // Ni Dock ni Cmd+Tab : l'app vit dans l'encoche.
    app.setActivationPolicy(.accessory)
    app.run()
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private let model = NotchModel()
  private let bridge = NowPlayingBridge()
  private var panelController: NotchPanelController?
  /// Menu de l'app, ouvert au clic droit sur l'encoche ou en rouvrant l'app.
  private let menu = NSMenu()

  func applicationDidFinishLaunching(_ notification: Notification) {
    // Une seule instance : une seconde (ouverture manuelle alors que l'app
    // est déjà lancée à la connexion) dessinerait une deuxième encoche.
    if let bundleID = Bundle.main.bundleIdentifier,
      NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1
    {
      NSApp.terminate(nil)
      return
    }

    // Le menu est reconstruit à l'ouverture : son contenu dépend de l'état
    // courant, et rien n'est à tenir à jour entre deux ouvertures.
    menu.delegate = self
    panelController = NotchPanelController(model: model, contextMenu: menu)
    model.sendCommand = { [bridge] in bridge.send($0) }
    bridge.onEvent = { [model] in model.handle($0) }
    bridge.start()
  }

  func applicationWillTerminate(_ notification: Notification) {
    bridge.stop()
  }

  // MARK: Menu

  /// Rouvrir l'app alors qu'elle tourne (Spotlight, Launchpad, dossier
  /// Applications) affiche son menu sous l'encoche. Notchord n'a ni icône de
  /// barre de menus ni fenêtre : quand rien ne joue, c'est le seul moyen de
  /// l'atteindre, notamment pour la quitter.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if let anchor = panelController?.menuAnchor {
      menu.popUp(positioning: nil, at: anchor, in: nil)
    }
    return false
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()

    let status = NSMenuItem(title: statusLine, action: nil, keyEquivalent: "")
    status.isEnabled = false
    menu.addItem(status)
    menu.addItem(.separator())

    let launchAtLogin = NSMenuItem(title: "Ouvrir à la connexion", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    launchAtLogin.target = self
    launchAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off
    menu.addItem(launchAtLogin)
    menu.addItem(.separator())

    let quit = NSMenuItem(title: "Quitter Notchord", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    menu.addItem(quit)
  }

  private var statusLine: String {
    if let failure = model.failure { return failure }
    guard let nowPlaying = model.state.nowPlaying else { return "Aucune lecture en cours" }
    let track = nowPlaying.track
    return track.artist.isEmpty ? track.title : "\(track.title) · \(track.artist)"
  }

  @objc private func toggleLaunchAtLogin() {
    do {
      if SMAppService.mainApp.status == .enabled {
        try SMAppService.mainApp.unregister()
      } else {
        try SMAppService.mainApp.register()
      }
    } catch {
      let alert = NSAlert()
      alert.messageText = "Impossible de modifier l'ouverture à la connexion"
      alert.informativeText = error.localizedDescription
      NSApp.activate(ignoringOtherApps: true)
      alert.runModal()
    }
  }
}
