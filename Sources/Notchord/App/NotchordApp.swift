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
  private let lithium = LithiumSiteReceiver()
  private lazy var sourceMenu = SourceMenu { [weak self] sources in
    guard let self else { return }
    model.sources = sources
    if let current = model.state.nowPlaying, !sources.allows(current.track) { model.handle(.idle) }
    bridge.refresh()
  }
  private var panelController: NotchPanelController?
  /// Open this menu on right-click or when the user reopens the app.
  private let menu = NSMenu()

  func applicationDidFinishLaunching(_ notification: Notification) {
    // A second instance would draw another panel over the first one.
    if let bundleID = Bundle.main.bundleIdentifier,
      NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1
    {
      NSApp.terminate(nil)
      return
    }

    // Build the menu on demand so the status reflects the current track and login settings.
    menu.delegate = self
    panelController = NotchPanelController(model: model, contextMenu: menu)
    model.sendCommand = { [bridge] in bridge.send($0) }
    model.sources = sourceMenu.sources
    lithium.onChange = { [weak self] in
      guard let self else { return }
      if let track = model.state.nowPlaying?.track, lithium.site?.website(for: track.title) != track.website {
        model.handle(.idle)
      }
      bridge.refresh()
    }
    bridge.onEvent = { [weak self] in self?.receive($0) }
    bridge.start()
  }

  private func receive(_ event: BridgeEvent) {
    guard case .nowPlaying(var item, let cover) = event else {
      lithium.stop()
      return model.handle(event)
    }
    let id = item.track.sourceBundleID
      ?? item.track.sourcePID.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
    item.track.sourceBundleID = id
    if id == LithiumSite.browserID {
      let browsers = NSRunningApplication.runningApplications(withBundleIdentifier: LithiumSite.browserID)
      guard let browser = browsers.first(where: { $0.processIdentifier == item.track.sourcePID })
        ?? (browsers.count == 1 ? browsers.first : nil) else {
        lithium.stop()
        return model.handle(.idle)
      }
      lithium.start(browserPID: browser.processIdentifier)
      // Private pages and older browsers provide no trustworthy website.
      guard let host = lithium.site?.website(for: item.track.title) else { return model.handle(.idle) }
      item.track.website = host
    } else {
      lithium.stop()
      if let id, BrowserApps.contains(id) {
        guard item.track.website != nil else { return model.handle(.idle) }
      } else {
        // A native app may supply an external link. Its app rule always takes precedence.
        item.track.website = nil
      }
    }
    model.handle(.nowPlaying(item, artwork: cover))
  }

  func applicationWillTerminate(_ notification: Notification) {
    lithium.stop()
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
    sourceMenu.addItems(to: menu)
    menu.addItem(.separator())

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
    guard model.presentation != .hidden, let nowPlaying = model.state.nowPlaying else { return "Nothing playing" }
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
      alert.messageText = "Couldn’t change the Open at Login setting"
      alert.informativeText = error.localizedDescription
      NSApp.activate(ignoringOtherApps: true)
      alert.runModal()
    }
  }
}
