// Lab: find what makes a very long title vanish. Compiled together with the app's MarqueeText.
import AppKit
import SwiftUI
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func ink(_ image: CGImage?, columns: Int = 200) -> Bool {
  guard let image, let crop = image.cropping(to: CGRect(x: 0, y: 0, width: min(columns, image.width), height: image.height)) else { return false }
  let rep = NSBitmapImageRep(cgImage: crop)
  for x in stride(from: 0, to: rep.pixelsWide, by: 1) { for y in 0..<rep.pixelsHigh { if (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { return true } } }
  return false
}
@MainActor func shoot(_ window: NSWindow, rows: Int) -> [Bool] {
  let file = NSTemporaryDirectory() + "b.png", h = Int(NSScreen.screens[0].frame.height)
  let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
  p.arguments = ["-x", "-R", "100,\(h - Int(window.frame.maxY)),300,\(rows * 24)", file]
  try! p.run(); p.waitUntilExit()
  let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: file)))!
  let s = rep.pixelsHigh / (rows * 24)
  return (0..<rows).map { r in
    for y in stride(from: r * 24 * s, to: (r + 1) * 24 * s, by: 1) { for x in stride(from: 4, to: rep.pixelsWide - 4, by: 1) { if rep.colorAt(x: x, y: y)!.brightnessComponent > 0.6 { return true } } }
    return false
  }
}
struct Rows: View {
  let texts: [String]
  var body: some View {
    VStack(spacing: 0) { ForEach(texts, id: \.self) { MarqueeText(text: $0, font: .system(size: 15, weight: .semibold), color: .white).frame(width: 220, height: 24) } }
  }
}
@MainActor func main() {
  for scale in [1.0, 2.0] {
    let counts = [300, 600, 900, 1050, 1100, 1300, 1700, 2100, 2200, 2400, 3300]
    let texts = counts.map { String(String(repeating: "Wide title ", count: 400).prefix($0)) }
    var line: [String] = []
    for t in texts {
      let r = ImageRenderer(content: Text(t).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1).fixedSize()); r.scale = scale
      let i = r.cgImage; line.append("\(t.count):\(i?.width ?? -1)px \(ink(i) ? "ink" : "EMPTY")")
    }
    print("ImageRenderer scale \(scale):", line.joined(separator: "  "))
    let window = NSPanel(contentRect: CGRect(x: 100, y: 200, width: 300, height: CGFloat(texts.count) * 24), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.level = .screenSaver; window.backgroundColor = .black
    let host = NSHostingView(rootView: Rows(texts: texts).environment(\.displayScale, scale)); host.sizingOptions = []
    window.contentView = host; window.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(1.2))
    print("on screen   scale \(scale):", zip(counts, shoot(window, rows: texts.count)).map { "\($0):\($1 ? "drawn" : "BLANK")" }.joined(separator: "  "))
    window.orderOut(nil)
  }
}
MainActor.assumeIsolated { main() }
