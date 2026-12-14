import SwiftUI

/// Concave top corners join the screen edge. Convex bottom corners follow the physical notch.
///
/// Reserve topRadius on either side for the curved joins.
struct NotchShape: Shape {
  var topRadius: CGFloat
  var bottomRadius: CGFloat

  var animatableData: AnimatablePair<CGFloat, CGFloat> {
    get { AnimatablePair(topRadius, bottomRadius) }
    set {
      topRadius = newValue.first
      bottomRadius = newValue.second
    }
  }

  func path(in rect: CGRect) -> Path {
    // A spring can briefly shrink the frame below the corner radii. Clamp them to keep the path
    // valid.
    let top = max(0, min(topRadius, rect.width / 4, rect.height / 2))
    let bottom = max(0, min(bottomRadius, rect.width / 2 - top, rect.height - top))
    let left = rect.minX + top
    let right = rect.maxX - top

    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addArc(tangent1End: CGPoint(x: left, y: rect.minY), tangent2End: CGPoint(x: left, y: rect.minY + top), radius: top)
    path.addLine(to: CGPoint(x: left, y: rect.maxY - bottom))
    path.addArc(tangent1End: CGPoint(x: left, y: rect.maxY), tangent2End: CGPoint(x: left + bottom, y: rect.maxY), radius: bottom)
    path.addLine(to: CGPoint(x: right - bottom, y: rect.maxY))
    path.addArc(tangent1End: CGPoint(x: right, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.maxY - bottom), radius: bottom)
    path.addLine(to: CGPoint(x: right, y: rect.minY + top))
    path.addArc(tangent1End: CGPoint(x: right, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: top)
    path.closeSubpath()
    return path
  }
}
