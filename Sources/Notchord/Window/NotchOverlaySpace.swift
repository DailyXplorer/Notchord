import AppKit

/// A separate WindowServer layer keeps the player at the camera while the desktops slide beneath
/// it. AppKit's stationary windows can still disappear during an interactive Spaces transition.
final class NotchOverlaySpace {
  private let tearDown: () -> Void

  @MainActor
  init?(panel: NSPanel) {
    // Resolve the complete lifecycle before creating anything. If SkyLight changes, the panel
    // keeps its normal AppKit behavior on all desktops.
    let path = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    guard let window = CGWindowID(exactly: panel.windowNumber), window != kCGNullWindowID,
      let library = dlopen(path, RTLD_LAZY | RTLD_LOCAL)
    else { return nil }

    func symbol<T>(_ name: String, as type: T.Type) -> T? {
      dlsym(library, name).map { unsafeBitCast($0, to: type) }
    }

    typealias Connection = Int32
    typealias Space = UInt64
    typealias Visibility = @convention(c) (Connection, CFArray) -> Void
    guard
      let mainConnection = symbol("SLSMainConnectionID", as: (@convention(c) () -> Connection).self),
      let create = symbol("SLSSpaceCreate", as: (@convention(c) (Connection, Int32, CFDictionary?) -> Space).self),
      let setLevel = symbol("SLSSpaceSetAbsoluteLevel", as: (@convention(c) (Connection, Space, Int32) -> Void).self),
      let show = symbol("SLSShowSpaces", as: Visibility.self),
      let hide = symbol("SLSHideSpaces", as: Visibility.self),
      let attach = symbol("SLSAddWindowsToSpaces", as: (@convention(c) (Connection, CFArray, CFArray) -> Void).self),
      let destroy = symbol("SLSSpaceDestroy", as: (@convention(c) (Connection, Space) -> Void).self)
    else {
      dlclose(library)
      return nil
    }

    // Only the app's own panel goes into this layer. Level zero leaves ordering to the window
    // level, without moving or switching any of the user's desktops.
    let connection = mainConnection()
    let applicationSpace: Int32 = 1
    let space = create(connection, applicationSpace, nil)
    guard space != 0 else {
      dlclose(library)
      return nil
    }
    let spaces = [NSNumber(value: space)] as CFArray
    setLevel(connection, space, 0)
    show(connection, spaces)
    attach(connection, [NSNumber(value: window)] as CFArray, spaces)
    tearDown = {
      hide(connection, spaces)
      destroy(connection, space)
      dlclose(library)
    }
  }

  deinit { tearDown() }
}
