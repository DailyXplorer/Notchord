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
    // Keep this accessory app out of the Dock and the app switcher.
    app.setActivationPolicy(.accessory)
    app.run()
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private let model = NotchModel()
  private let bridge = NowPlayingBridge()
  private var panelController: NotchPanelController?
  /// Open this menu on right-click or when the user reopens the app.
  private let menu = NSMenu()

  func applicationDidFinishLaunching(_ notification: Notification) {
    // A second instance would draw another panel over the first one.
    if anotherCopyStartedFirst {
      NSApp.terminate(nil)
      return
    }

    // Build the menu on demand so the status reflects the current track and login settings.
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

  /// Reopening Notchord is the only way to reach the menu when nothing is playing. The app has no
  /// Dock or menu bar icon.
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

    let hideInFullScreen = NSMenuItem(
      title: "Hide in Full Screen", action: #selector(toggleHideInFullScreen), keyEquivalent: "")
    hideInFullScreen.target = self
    hideInFullScreen.state = model.hidesInFullScreen ? .on : .off
    menu.addItem(hideInFullScreen)

    let launchAtLogin = NSMenuItem(title: "Open at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    launchAtLogin.target = self
    launchAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off
    menu.addItem(launchAtLogin)
    menu.addItem(.separator())

    let quit = NSMenuItem(title: "Quit Notchord", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    menu.addItem(quit)
  }

  private var statusLine: String {
    if let failure = model.failure { return failure }
    guard model.state.hasSession, let nowPlaying = model.state.nowPlaying else { return "Nothing playing" }
    let track = nowPlaying.track
    return track.artist.isEmpty ? track.title : "\(track.title) · \(track.artist)"
  }

  private var anotherCopyStartedFirst: Bool {
    guard let bundleID = Bundle.main.bundleIdentifier else { return false }
    let this = NSRunningApplication.current
    return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains { other in
      other != this
        && Self.startedFirst(
          (other.launchDate, other.processIdentifier), before: (this.launchDate, this.processIdentifier))
    }
  }

  /// Two copies that start together see each other. Both must agree on the one that quits, or none would
  /// remain.
  static func startedFirst(_ other: (date: Date?, pid: pid_t), before this: (date: Date?, pid: pid_t)) -> Bool {
    // The date is missing if a shell started the executable. Assume that the other copy was here first.
    guard let otherDate = other.date, let date = this.date else { return true }
    return (otherDate, other.pid) < (date, this.pid)
  }

  @objc private func toggleHideInFullScreen() { model.hidesInFullScreen.toggle() }

  @objc private func toggleLaunchAtLogin() {
    let service = SMAppService.mainApp
    do {
      if service.status == .enabled {
        try service.unregister()
      } else {
        try service.register()
      }
    } catch where service.status != .requiresApproval {
      let alert = NSAlert()
      alert.messageText = "Couldn’t change the Open at Login setting"
      alert.informativeText = error.localizedDescription
      NSApp.activate(ignoringOtherApps: true)
      alert.runModal()
    } catch {
      // Only the user can finish the change, in the settings that open below.
    }
    // An app that was turned off in System Settings can only be turned on again there.
    if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
  }
}
