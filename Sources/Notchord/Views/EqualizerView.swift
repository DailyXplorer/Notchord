import AppKit
import QuartzCore
import SwiftUI

/// Animated bars indicate playback.
///
/// Core Animation runs the only continuous animation in the render server. The app does not need to
/// wake up for every frame.
///
/// The bars are decorative. They require no access to system audio.
struct EqualizerView: NSViewRepresentable {
  var isAnimating: Bool
  var tint: Color

  func makeNSView(context: Context) -> EqualizerLayerView { EqualizerLayerView() }

  func updateNSView(_ view: EqualizerLayerView, context: Context) {
    view.update(isAnimating: isAnimating, color: NSColor(tint))
  }
}

final class EqualizerLayerView: NSView {
  private static let barCount = 4
  /// Relative height of each bar while paused.
  private static let restingScale: CGFloat = 0.28
  /// Different periods keep the bars from moving in lockstep.
  private static let periods: [CFTimeInterval] = [0.94, 0.72, 1.08, 0.83]
  private static let animationKey = "bounce"

  private let bars: [CALayer] = (0..<EqualizerLayerView.barCount).map { _ in CALayer() }
  private var isAnimating = false

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    for bar in bars {
      // Anchor each bar at the bottom so it grows upward.
      bar.anchorPoint = CGPoint(x: 0.5, y: 0)
      bar.transform = CATransform3DMakeScale(1, Self.restingScale, 1)
      layer?.addSublayer(bar)
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

  func update(isAnimating: Bool, color: NSColor) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for bar in bars { bar.backgroundColor = color.cgColor }
    CATransaction.commit()
    guard isAnimating != self.isAnimating else { return }
    self.isAnimating = isAnimating
    applyAnimations()
  }

  override func layout() {
    super.layout()
    let count = CGFloat(Self.barCount)
    // Give bars and gaps equal widths.
    let barWidth = (bounds.width / (2 * count - 1)).rounded(.down)
    let spacing = count > 1 ? (bounds.width - barWidth * count) / (count - 1) : 0
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (index, bar) in bars.enumerated() {
      bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: bounds.height)
      bar.position = CGPoint(x: CGFloat(index) * (barWidth + spacing) + barWidth / 2, y: 0)
      bar.cornerRadius = barWidth / 2
    }
    CATransaction.commit()
  }

  // Core Animation can remove animations when a layer goes offscreen. Restore them when the view
  // returns to a window.
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    applyAnimations()
  }

  private func applyAnimations() {
    for (index, bar) in bars.enumerated() {
      bar.removeAnimation(forKey: Self.animationKey)
      guard isAnimating, window != nil else { continue }
      let animation = CAKeyframeAnimation(keyPath: "transform.scale.y")
      animation.values = [0.3, 1.0, 0.5, 0.85, 0.3]
      animation.keyTimes = [0, 0.3, 0.55, 0.8, 1]
      animation.calculationMode = .cubic
      animation.duration = Self.periods[index % Self.periods.count]
      animation.repeatCount = .infinity
      animation.isRemovedOnCompletion = false
      // At 14 points tall, the bars need only 30 frames per second, even on a 120 Hz display.
      animation.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
      bar.add(animation, forKey: Self.animationKey)
    }
  }
}
