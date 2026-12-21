import AppKit

/// Tell whether a full-screen app covers a display.
///
/// AppKit only reports the full-screen state of the current app, so read the type of the desktop on
/// screen from SkyLight. If the private framework changes, report no full-screen app and leave the
/// panel visible.
enum FullScreenSpaces {
  /// SkyLight reports 0 for a desktop and 4 for a full-screen app or a split view.
  private static let fullScreenType = 4

  private typealias MainConnection = @convention(c) () -> Int32
  private typealias CopySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?

  private static let functions: (connection: MainConnection, copy: CopySpaces)? = {
    guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL),
      let connection = dlsym(library, "SLSMainConnectionID"),
      let copy = dlsym(library, "SLSCopyManagedDisplaySpaces")
    else { return nil }
    return (unsafeBitCast(connection, to: MainConnection.self), unsafeBitCast(copy, to: CopySpaces.self))
  }()

  static func covers(_ display: CGDirectDisplayID) -> Bool {
    guard let functions,
      let displays = functions.copy(functions.connection())?.takeRetainedValue() as? [[String: Any]],
      let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue()
    else { return false }
    return isFullScreen(CFUUIDCreateString(nil, uuid) as String, in: displays)
  }

  static func isFullScreen(_ display: String, in displays: [[String: Any]]) -> Bool {
    // When displays share their Spaces, SkyLight returns one entry with no display UUID.
    let entry = displays.first { $0["Display Identifier"] as? String == display }
      ?? (displays.count == 1 ? displays[0] : nil)
    let space = entry?["Current Space"] as? [String: Any]
    return space?["type"] as? Int == fullScreenType
  }
}
