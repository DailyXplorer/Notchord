// Lab tool: drive the real pointer and report Notchord's windows.
import AppKit
func post(_ t: CGEventType, _ p: CGPoint, _ b: CGMouseButton = .left, flags: CGEventFlags = []) {
  let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: b)!
  e.flags = flags
  e.post(tap: .cghidEventTap)
}
func windows() {
  let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
  for (i, w) in list.enumerated() where (w["kCGWindowOwnerName"] as? String ?? "").contains("Notchord") {
    let b = w["kCGWindowBounds"] as? [String: Any] ?? [:]
    print("  z\(i) layer=\(w["kCGWindowLayer"] ?? "?") x=\(b["X"] ?? "") y=\(b["Y"] ?? "") w=\(b["Width"] ?? "") h=\(b["Height"] ?? "")")
  }
}
let a = CommandLine.arguments
func d(_ i: Int) -> Double { Double(a[i])! }
switch a[1] {
case "info":
  print("post=\(CGPreflightPostEventAccess()) screen=\(CGPreflightScreenCaptureAccess()) ax=\(AXIsProcessTrusted())")
  for s in NSScreen.screens { print("screen \(s.frame) visible \(s.visibleFrame) scale \(s.backingScaleFactor) safe \(s.safeAreaInsets.top)") }
case "windows": windows()
case "move":
  // Glide so that the window server sees a real path.
  let from = CGEvent(source: nil)!.location, to = CGPoint(x: d(2), y: d(3))
  for i in 1...12 {
    let t = CGFloat(i) / 12
    post(.mouseMoved, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)); usleep(8000)
  }
case "right":
  let p = CGPoint(x: d(2), y: d(3)); post(.rightMouseDown, p, .right); usleep(40000); post(.rightMouseUp, p, .right)
case "click":
  let p = CGPoint(x: d(2), y: d(3)); post(.leftMouseDown, p); usleep(40000); post(.leftMouseUp, p)
case "flags": print("control held:", CGEventSource.flagsState(.combinedSessionState).contains(.maskControl))
case "ctrlclick":
  // Press and release the real key. A flag on the click alone would stay set for later events.
  let p = CGPoint(x: d(2), y: d(3))
  func control(_ down: Bool) { CGEvent(keyboardEventSource: nil, virtualKey: 59, keyDown: down)!.post(tap: .cghidEventTap); usleep(40000) }
  control(true); post(.leftMouseDown, p, flags: .maskControl); usleep(40000); post(.leftMouseUp, p, flags: .maskControl); usleep(40000); control(false)
case "ctrlclick-flag-only":
  let p = CGPoint(x: d(2), y: d(3)); post(.leftMouseDown, p, flags: .maskControl); usleep(40000); post(.leftMouseUp, p, flags: .maskControl)
case "down": post(.leftMouseDown, CGEvent(source: nil)!.location)
case "up": post(.leftMouseUp, CGEvent(source: nil)!.location)
case "where": print("pointer", CGEvent(source: nil)!.location)
case "dragto":
  let from = CGEvent(source: nil)!.location, to = CGPoint(x: d(2), y: d(3))
  for i in 1...12 { let t = CGFloat(i) / 12
    post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)); usleep(8000) }
case "key":
  for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(a[2])!, keyDown: down)!.post(tap: .cghidEventTap); usleep(30000) }
case "modes":
  let modes = CGDisplayCopyAllDisplayModes(CGMainDisplayID(), nil) as! [CGDisplayMode]
  for m in modes { print(m.width, m.height, m.pixelWidth) }
case "setmode":
  let modes = CGDisplayCopyAllDisplayModes(CGMainDisplayID(), nil) as! [CGDisplayMode]
  let m = modes.first { $0.width == Int(a[2])! && $0.height == Int(a[3])! }!
  print("setmode", CGDisplaySetDisplayMode(CGMainDisplayID(), m, nil).rawValue)
  sleep(UInt32(a.count > 4 ? a[4] : "1")!)
default: break
}
