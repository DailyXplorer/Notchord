import AppKit
import QuartzCore
import SwiftUI

/// Scroll a line of text that does not fit, then start over.
struct MarqueeText: View {
  let text: String
  let font: Font
  let color: Color

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.displayScale) private var displayScale
  @State private var textWidth: CGFloat = 0
  @State private var availableWidth: CGFloat = 0

  /// `ImageRenderer` returns an empty picture beyond about this width. Cut the few titles that long,
  /// such as a whole post, instead of scrolling them.
  private static let maxPixelWidth: CGFloat = 16_384

  var body: some View {
    let scrolls =
      !reduceMotion && textWidth > availableWidth && availableWidth > 0
      && textWidth * displayScale < Self.maxPixelWidth
    // The truncated line sets the size. It also stays on screen when the user reduces motion.
    line
      .truncationMode(.tail)
      .frame(maxWidth: .infinity, alignment: .leading)
      .opacity(scrolls ? 0 : 1)
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { availableWidth = $0 }
      .background(alignment: .leading) {
        line.fixedSize().hidden().onGeometryChange(for: CGFloat.self, of: \.size.width) { textWidth = $0 }
      }
      .overlay {
        if scrolls { ScrollingLine(line: line, scale: displayScale, startsOnRight: startsOnRight) }
      }
      // Present one text, whichever copies are on screen.
      .accessibilityRepresentation { Text(text) }
  }

  private var line: some View { Text(text).font(font).foregroundStyle(color).lineLimit(1) }

  /// Arabic and Hebrew titles start at the right end of the line. In a title that mixes them with
  /// English, follow the longer part, so that most words come in the order in which people read them.
  private var startsOnRight: Bool {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text))
    let rightToLeft = (CTLineGetGlyphRuns(line) as! [CTRun]).filter { CTRunGetStatus($0).contains(.rightToLeft) }
    let width = rightToLeft.reduce(0) { $0 + CTRunGetTypographicBounds($1, CFRange(), nil, nil, nil) }
    return width > CTLineGetTypographicBounds(line, nil, nil, nil) / 2
  }
}

/// The parent gives each text its own identity, so the line never changes after creation.
private struct ScrollingLine<Line: View>: NSViewRepresentable {
  let line: Line
  let scale: CGFloat
  let startsOnRight: Bool

  func makeNSView(context: Context) -> MarqueeLayerView {
    let renderer = ImageRenderer(content: line.fixedSize())
    renderer.scale = scale
    return MarqueeLayerView(image: renderer.cgImage, scale: scale, startsOnRight: startsOnRight)
  }

  func updateNSView(_ view: MarqueeLayerView, context: Context) {}
}

/// Core Animation scrolls a picture of the line in the render server. Redrawing the text for every
/// frame in SwiftUI kept a processor core busy.
final class MarqueeLayerView: NSView {
  /// Space between the end of the text and its next copy.
  private static let gap: CGFloat = 36
  private static let fade: CGFloat = 14
  /// Rest at the start of each pass so the first words are legible.
  private static let rest: CFTimeInterval = 2
  private static let pointsPerSecond: CGFloat = 30
  private static let animationKey = "scroll"

  let strip = CALayer()
  private let edges = CAGradientLayer()
  private let lineSize: CGSize
  /// Rest on the right end of the line and scroll to the right.
  private let startsOnRight: Bool

  init(image: CGImage?, scale: CGFloat, startsOnRight: Bool) {
    self.startsOnRight = startsOnRight
    lineSize = image.map { CGSize(width: CGFloat($0.width) / scale, height: CGFloat($0.height) / scale) } ?? .zero
    super.init(frame: .zero)
    wantsLayer = true
    for index in 0..<2 {
      let copy = CALayer()
      copy.contents = image
      copy.contentsScale = scale
      let offset = CGFloat(index) * (lineSize.width + Self.gap)
      copy.frame = CGRect(origin: CGPoint(x: startsOnRight ? -offset : offset, y: 0), size: lineSize)
      strip.addSublayer(copy)
    }
    layer?.addSublayer(strip)
    edges.startPoint = CGPoint(x: startsOnRight ? 1 : 0, y: 0.5)
    edges.endPoint = CGPoint(x: startsOnRight ? 0 : 1, y: 0.5)
    // The first letter stays sharp while the line is at rest.
    edges.colors = Self.edgeColors(leading: 1)
    layer?.mask = edges
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

  // The text is not a control. Leave hovering, clicks, and swipes to the panel.
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func layout() {
    super.layout()
    guard bounds.width > 0 else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    strip.frame = CGRect(
      x: startsOnRight ? bounds.width - lineSize.width : 0, y: (bounds.height - lineSize.height) / 2,
      width: bounds.width, height: lineSize.height)
    edges.frame = bounds
    let fade = NSNumber(value: Double(min(0.5, Self.fade / bounds.width)))
    edges.locations = [0, fade, NSNumber(value: 1 - fade.doubleValue), 1]
    CATransaction.commit()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    strip.removeAnimation(forKey: Self.animationKey)
    edges.removeAnimation(forKey: Self.animationKey)
    guard window != nil else { return }

    let travel = lineSize.width + Self.gap
    let duration = Self.rest + travel / Self.pointsPerSecond
    let restEnd = Self.rest / duration
    let scroll = CAKeyframeAnimation(keyPath: "transform.translation.x")
    scroll.values = [0, 0, startsOnRight ? travel : -travel]
    scroll.keyTimes = [0, NSNumber(value: restEnd), 1]
    add(scroll, to: strip, duration: duration)

    // Fade the first letters in and out over a third of a second, once they start to leave.
    let blend = 0.35 / duration
    let leading = CAKeyframeAnimation(keyPath: "colors")
    leading.values = [1, 1, 0, 0, 1].map { Self.edgeColors(leading: $0) }
    leading.keyTimes = [0, restEnd, restEnd + blend, 1 - blend, 1].map { NSNumber(value: $0) }
    add(leading, to: edges, duration: duration)
  }

  private func add(_ animation: CAKeyframeAnimation, to layer: CALayer, duration: CFTimeInterval) {
    animation.duration = duration
    animation.repeatCount = .infinity
    animation.isRemovedOnCompletion = false
    // At this speed, 60 frames per second move the text by one pixel at 2x.
    animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    layer.add(animation, forKey: Self.animationKey)
  }

  private static func edgeColors(leading: CGFloat) -> [CGColor] {
    [CGColor(gray: 0, alpha: leading), .black, .black, .clear]
  }
}
