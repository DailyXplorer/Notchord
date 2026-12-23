// Lab: from which picture width does a layer stop drawing? Reads the screen back.
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let widths = [8000, 12000, 16000, 16384, 16385, 17000, 20000, 33000]
let window = NSPanel(contentRect: CGRect(x: 100, y: 100, width: 300, height: CGFloat(widths.count) * 20), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
window.level = .screenSaver; window.backgroundColor = .black
let view = NSView(); view.wantsLayer = true; window.contentView = view
for scale in [1.0, 2.0] {
  view.layer!.sublayers = nil
  for (i, w) in widths.enumerated() {
    let c = CGContext(data: nil, width: w, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(red: 0, green: 1, blue: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: 16))
    let l = CALayer(); l.contents = c.makeImage(); l.contentsScale = scale
    l.frame = CGRect(x: 0, y: CGFloat(i) * 20, width: CGFloat(w) / scale, height: 16 / scale)
    view.layer!.addSublayer(l)
  }
  window.orderFrontRegardless()
  RunLoop.main.run(until: Date().addingTimeInterval(1.5))
  let file = NSTemporaryDirectory() + "t.png"
  let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
  let f = NSScreen.screens[0].frame
  p.arguments = ["-x", "-R", "100,\(Int(f.height) - 100 - widths.count * 20),300,\(widths.count * 20)", file]
  try! p.run(); p.waitUntilExit()
  let shot = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: file)))!
  for (i, w) in widths.enumerated() {
    let y = shot.pixelsHigh - (i * 20 + 3) * shot.pixelsHigh / (widths.count * 20)
    let color = shot.colorAt(x: 100, y: y)!
    print("scale \(scale) width \(w): \(color.greenComponent > 0.5 ? "drawn" : "BLANK")")
  }
}
