import AppKit

extension NSView {
  /// The view itself or the first descendant of the given type.
  func first<View: NSView>(_ type: View.Type) -> View? {
    if let match = self as? View { return match }
    return subviews.lazy.compactMap { $0.first(type) }.first
  }
}
