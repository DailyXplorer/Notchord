import AppKit
import NotchordCore
import UniformTypeIdentifiers

@MainActor
enum BrowserApps {
  // Ask Launch Services which apps handle web links. This lookup never opens the URL.
  private static let browsers = Set(
    NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
      .compactMap { Bundle(url: $0)?.bundleIdentifier }
  )

  static func contains(_ id: String) -> Bool {
    id == LithiumSite.browserID || browsers.contains(id)
  }
}

@MainActor
final class SourceMenu: NSObject {
  private static let key = "playbackSources"
  private let defaults: UserDefaults
  private let onChange: (PlaybackSources) -> Void
  private(set) var sources: PlaybackSources

  init(defaults: UserDefaults = .standard, onChange: @escaping (PlaybackSources) -> Void) {
    self.defaults = defaults
    self.onChange = onChange
    sources = defaults.data(forKey: Self.key).flatMap {
      try? JSONDecoder().decode(PlaybackSources.self, from: $0)
    } ?? PlaybackSources()
  }

  func addItems(to menu: NSMenu) {
    let apps = submenu("Allowed Apps", in: menu)
    let names = PlaybackSources.apps.merging(sources.apps) { _, custom in custom }
    for (id, name) in names.sorted(by: { $0.value < $1.value }) {
      add(name, to: apps, action: #selector(toggleApp), key: id, checked: sources.apps[id] != nil)
    }
    apps.addItem(.separator())
    add("Add App…", to: apps, action: #selector(addApp))

    let sites = submenu("Allowed Websites", in: menu)
    for host in PlaybackSources.sites.union(sources.sites).sorted() {
      add(host, to: sites, action: #selector(toggleSite), key: host, checked: sources.sites.contains(host))
    }
    sites.addItem(.separator())
    add("Add Website…", to: sites, action: #selector(addSite))
  }

  private func submenu(_ title: String, in menu: NSMenu) -> NSMenu {
    let item = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
    let submenu = NSMenu(title: title)
    item.submenu = submenu
    return submenu
  }

  private func add(_ title: String, to menu: NSMenu, action: Selector, key: String? = nil, checked: Bool = false) {
    let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
    item.target = self
    item.representedObject = key
    item.state = checked ? .on : .off
  }

  @objc private func toggleApp(_ item: NSMenuItem) {
    guard let id = item.representedObject as? String else { return }
    sources.apps[id] = sources.apps[id] == nil ? item.title : nil
    save()
  }

  @objc private func toggleSite(_ item: NSMenuItem) {
    guard let host = item.representedObject as? String else { return }
    sources.sites.formSymmetricDifference([host])
    save()
  }

  @objc private func addApp() {
    NSApp.activate()
    let panel = NSOpenPanel()
    panel.title = "Allow playback from an app"
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.allowedContentTypes = [.applicationBundle]
    guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
    if BrowserApps.contains(id) {
      let alert = NSAlert()
      alert.messageText = "Choose a website in Allowed Websites"
      alert.informativeText = "Browser tabs are filtered by site. Adding a browser would allow every tab."
      alert.runModal()
      return
    }
    sources.apps[id] = FileManager.default.displayName(atPath: url.path)
    save()
  }

  @objc private func addSite() {
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = "Allow playback from a website"
    alert.informativeText = "Enter the domain only. The browser must identify the site playing the media."
    let text = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    text.placeholderString = "music.example.com"
    alert.accessoryView = text
    alert.window.initialFirstResponder = text
    alert.addButton(withTitle: "Allow")
    alert.addButton(withTitle: "Cancel")
    while alert.runModal() == .alertFirstButtonReturn {
      if let host = PlaybackSources.domain(text.stringValue) {
        sources.sites.insert(host)
        save()
        return
      }
      alert.informativeText = "Enter a domain such as music.example.com without a protocol or path."
    }
  }

  private func save() {
    defaults.set(try? JSONEncoder().encode(sources), forKey: Self.key)
    onChange(sources)
  }
}
