import AppKit
import QuartzCore
import SwiftUI

/// Les barres animées qui signalent la lecture.
///
/// C'est la seule animation continue de l'app, donc celle qui décide de sa
/// consommation. Elle est confiée à Core Animation : une fois les animations
/// posées sur les calques, c'est le serveur de rendu du système qui les joue.
/// Le process de l'app n'est réveillé à aucune image, contrairement à une
/// animation SwiftUI ou à un `TimelineView`.
///
/// Les barres sont décoratives : elles ne suivent pas le signal audio, ce qui
/// demanderait de capter le son du système en permanence.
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
  /// Hauteur relative d'une barre au repos (en pause).
  private static let restingScale: CGFloat = 0.28
  /// Une période par barre : désaccordées, elles ne retombent jamais ensemble
  /// et le mouvement ne paraît pas mécanique.
  private static let periods: [CFTimeInterval] = [0.94, 0.72, 1.08, 0.83]
  private static let animationKey = "bounce"

  private let bars: [CALayer] = (0..<EqualizerLayerView.barCount).map { _ in CALayer() }
  private var isAnimating = false

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    for bar in bars {
      // Ancrage en bas : la barre grandit vers le haut.
      bar.anchorPoint = CGPoint(x: 0.5, y: 0)
      bar.transform = CATransform3DMakeScale(1, Self.restingScale, 1)
      layer?.addSublayer(bar)
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) n'est pas utilisé") }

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
    // Barres et intervalles de même largeur.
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

  // Core Animation retire les animations d'un calque qui quitte l'écran : on
  // les repose quand la vue revient dans une fenêtre.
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
      // 30 images par seconde suffisent à des barres de 14 points ; sur un
      // écran 120 Hz, cela divise par quatre le travail du compositeur.
      animation.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
      bar.add(animation, forKey: Self.animationKey)
    }
  }
}
