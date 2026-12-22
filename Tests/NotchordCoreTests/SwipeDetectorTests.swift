import Testing

@testable import NotchordCore

@Suite struct SwipeDetectorTests {
  /// Send a gesture in equal steps and collect every direction it reports.
  private func swipe(dx: Double, dy: Double = 0, steps: Int = 10) -> [SwipeDetector.Direction] {
    var detector = SwipeDetector()
    var found = [detector.track(.began, dx: 0, dy: 0)]
    for _ in 0..<steps { found.append(detector.track(.changed, dx: dx / Double(steps), dy: dy / Double(steps))) }
    found.append(detector.track(.ended, dx: 0, dy: 0))
    return found.compactMap { $0 }
  }

  @Test func aSwipeReportsItsDirectionOnce() {
    #expect(swipe(dx: -100) == [.left])
    #expect(swipe(dx: 100) == [.right])
    // A long swipe must not skip several tracks.
    #expect(swipe(dx: -900) == [.left])
  }

  @Test func smallVerticalAndDiagonalMovementsAreIgnored() {
    #expect(swipe(dx: 40).isEmpty)
    #expect(swipe(dx: 0, dy: 300).isEmpty)
    #expect(swipe(dx: 200, dy: 150).isEmpty)
  }

  @Test func eachGestureStartsFromZero() {
    var detector = SwipeDetector()
    for _ in 0..<3 {
      #expect(detector.track(.began, dx: 0, dy: 0) == nil)
      #expect(detector.track(.changed, dx: 40, dy: 0) == nil)
      #expect(detector.track(.ended, dx: 0, dy: 0) == nil)
    }
    // Late events belong to the gesture that has just ended.
    #expect(detector.track(.changed, dx: 500, dy: 0) == nil)
    #expect(detector.track(.began, dx: 0, dy: 0) == nil)
    #expect(detector.track(.changed, dx: 80, dy: 0) == .right)
  }
}
