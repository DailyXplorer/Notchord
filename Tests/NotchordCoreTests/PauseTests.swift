import Testing
@testable import NotchordCore

struct PauseTests {
  @Test func stalePauseDoesNotReopenAfterMetadataChangesOrIdle() {
    var state = NotchState()
    var report = NowPlaying(
      track: Track(title: "Song", sourceBundleID: "com.apple.Music"),
      clock: PlaybackClock(elapsed: 42, measuredAt: .now, rate: 1, duration: 180), isPlaying: true)
    state.update(nowPlaying: report)
    report.isPlaying = false
    state.update(nowPlaying: report)
    #expect(state.presentation == .compact)
    #expect(NotchState.pauseGrace == 120)
    state.expirePauseGrace()
    report.track.album = "Late metadata"
    state.update(nowPlaying: report)
    #expect(state.presentation == .hidden)
    state.update(nowPlaying: nil)
    state.update(nowPlaying: report)
    #expect(state.presentation == .hidden)
    report.isPlaying = true
    state.update(nowPlaying: report)
    #expect(state.presentation == .compact)
  }
}
