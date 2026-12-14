import AppKit
import NotchordCore

/// Toutes les dimensions de l'encoche, dérivées de la taille de l'encoche
/// physique. La vue et la fenêtre lisent les mêmes valeurs.
///
/// Les rectangles sont exprimés dans un repère propre à l'encoche : `x` compté
/// depuis l'axe vertical de l'encoche (négatif à gauche), `y` depuis le haut de
/// l'écran vers le bas.
struct NotchLayout: Equatable {
  /// Taille de l'encoche physique (ou simulée sur un écran qui n'en a pas).
  let notch: CGSize
  /// Faux sur un écran sans encoche : la forme de repos n'a alors rien derrière
  /// quoi se cacher, et doit s'effacer.
  var hasPhysicalNotch = true

  // Même marge sur les deux ailes. À 2×, les 13 pixels de chaque côté
  // laissent respirer l'égaliseur sans agrandir la pochette.
  static let equalizerSize = CGSize(width: 15, height: 13)
  private static let wingPadding: CGFloat = 6.5
  var artworkSide: CGFloat { notch.height - 12 }
  var leftWing: CGFloat { artworkSide + 2 * Self.wingPadding }
  var rightWing: CGFloat { Self.equalizerSize.width + 2 * Self.wingPadding }

  /// Hauteur du contenu du panneau déployé, sous l'encoche.
  private static let expandedContentHeight: CGFloat = 146
  private static let expandedMinWidth: CGFloat = 372

  /// Rayon des coins concaves qui raccordent la forme au bord de l'écran.
  func topRadius(for presentation: NotchPresentation) -> CGFloat {
    presentation == .expanded ? 10 : 6
  }

  func bottomRadius(for presentation: NotchPresentation) -> CGFloat {
    presentation == .expanded ? 26 : 10
  }

  /// Rectangle de la forme noire, raccords concaves compris.
  func rect(for presentation: NotchPresentation) -> CGRect {
    let half = notch.width / 2
    switch presentation {
    case .hidden:
      // Exactement l'encoche : la forme est alors entièrement cachée
      // derrière elle.
      return CGRect(x: -half, y: 0, width: notch.width, height: notch.height)
    case .compact:
      let radius = topRadius(for: .compact)
      return CGRect(
        x: -half - leftWing - radius, y: 0,
        width: notch.width + leftWing + rightWing + 2 * radius, height: notch.height)
    case .expanded:
      let width = max(Self.expandedMinWidth, notch.width + 2 * (leftWing + topRadius(for: .compact)))
      return CGRect(x: -width / 2, y: 0, width: width, height: notch.height + Self.expandedContentHeight)
    }
  }

  func size(for presentation: NotchPresentation) -> CGSize { rect(for: presentation).size }

  /// Zone fixe dans laquelle toutes les formes sont dessinées. La vue SwiftUI
  /// a toujours cette taille : seule la forme bouge dedans.
  var canvas: CGRect {
    rect(for: .hidden).union(rect(for: .compact)).union(rect(for: .expanded))
  }
}

/// L'écran qui porte l'encoche, et la géométrie qu'on en tire.
struct NotchScreen {
  let frame: CGRect
  let layout: NotchLayout

  /// Écran intégré à encoche s'il y en a un ; sinon l'écran principal, avec
  /// une encoche simulée de la hauteur de la barre de menus, pour que l'app
  /// reste utilisable sur un Mac sans encoche ou capot fermé.
  static func current() -> NotchScreen? {
    if let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }),
      let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea
    {
      // L'encoche est ce qui reste entre les deux zones utilisables du haut.
      let width = screen.frame.width - left.width - right.width
      return NotchScreen(
        frame: screen.frame,
        layout: NotchLayout(notch: CGSize(width: width, height: screen.safeAreaInsets.top)))
    }
    guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
    let menuBarHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
    return NotchScreen(
      frame: screen.frame,
      layout: NotchLayout(notch: CGSize(width: 185, height: menuBarHeight), hasPhysicalNotch: false))
  }

  /// Passe du repère de l'encoche aux coordonnées d'écran d'AppKit (origine en
  /// bas à gauche).
  func screenRect(_ rect: CGRect) -> CGRect {
    CGRect(
      x: (frame.midX + rect.minX).rounded(),
      y: frame.maxY - rect.maxY,
      width: rect.width,
      height: rect.height)
  }
}
