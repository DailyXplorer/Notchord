import Foundation
import Testing

@testable import NotchordCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func playing(_ isPlaying: Bool = true) -> NowPlaying {
  NowPlaying(
    track: Track(title: "Track"),
    clock: PlaybackClock(elapsed: 10, measuredAt: t0, rate: isPlaying ? 1 : 0, duration: 200),
    isPlaying: isPlaying
  )
}

@Suite struct PlaybackClockTests {
  @Test func advancesWhilePlaying() {
    let clock = PlaybackClock(elapsed: 10, measuredAt: t0, rate: 1, duration: 200)
    #expect(clock.position(at: t0.addingTimeInterval(30)) == 40)
    #expect(clock.progress(at: t0.addingTimeInterval(30)) == 0.2)
  }

  @Test func staysStillWhilePaused() {
    let clock = PlaybackClock(elapsed: 10, measuredAt: t0, rate: 0, duration: 200)
    #expect(clock.position(at: t0.addingTimeInterval(3600)) == 10)
  }

  @Test func neverRunsPastTheEnd() {
    let clock = PlaybackClock(elapsed: 190, measuredAt: t0, rate: 1, duration: 200)
    #expect(clock.position(at: t0.addingTimeInterval(60)) == 200)
    #expect(clock.progress(at: t0.addingTimeInterval(60)) == 1)
  }

  @Test func hasNoProgressWithoutDuration() {
    let clock = PlaybackClock(elapsed: 5, measuredAt: t0, rate: 1, duration: nil)
    #expect(clock.progress(at: t0) == nil)
    #expect(clock.position(at: t0.addingTimeInterval(10)) == 15)
  }

  @Test func seekRestartsFromTheNewPosition() {
    let clock = PlaybackClock(elapsed: 10, measuredAt: t0, rate: 1, duration: 200)
    let later = t0.addingTimeInterval(20)
    let sought = clock.seeking(to: 120, at: later)
    #expect(sought.position(at: later) == 120)
    #expect(sought.position(at: later.addingTimeInterval(5)) == 125)
    #expect(clock.seeking(to: 999, at: later).position(at: later) == 200)
  }
}

@Suite struct BridgeEventTests {
  private func decode(_ json: String) throws -> BridgeEvent {
    try BridgeEvent.decode(line: Data(json.utf8), receivedAt: t0)
  }

  @Test func decodesAPlayingTrackWithArtwork() throws {
    let artwork = Data([1, 2, 3, 4])
    let event = try decode(
      """
      {"type":"nowPlaying","title":"Song","artist":"Band","album":"LP","duration":180,"elapsed":12.5,\
      "rate":1,"timestamp":1800000100,"playing":true,"bundleID":"com.apple.Music","pid":4242,\
      "artworkID":"abc","artwork":"\(artwork.base64EncodedString())"}
      """)
    let expected = NowPlaying(
      track: Track(title: "Song", artist: "Band", album: "LP", sourceBundleID: "com.apple.Music", sourcePID: 4242),
      clock: PlaybackClock(elapsed: 12.5, measuredAt: t0.addingTimeInterval(100), rate: 1, duration: 180),
      isPlaying: true,
      artworkID: "abc"
    )
    #expect(event == .nowPlaying(expected, artwork: artwork))
  }

  @Test func pausedTrackHasAFrozenClockWhateverTheReportedRate() throws {
    let event = try decode(#"{"type":"nowPlaying","title":"Song","rate":1,"elapsed":30,"playing":false}"#)
    guard case .nowPlaying(let nowPlaying, let artwork) = event else {
      Issue.record("Unexpected event \(event)")
      return
    }
    #expect(artwork == nil)
    #expect(nowPlaying.clock.rate == 0)
    #expect(nowPlaying.clock.position(at: t0.addingTimeInterval(60)) == 30)
  }

  @Test func playingTrackWithoutRateAdvancesAtNormalSpeed() throws {
    let event = try decode(#"{"type":"nowPlaying","title":"Song","rate":0,"playing":true,"duration":null}"#)
    guard case .nowPlaying(let nowPlaying, _) = event else {
      Issue.record("Unexpected event \(event)")
      return
    }
    #expect(nowPlaying.clock.rate == 1)
    // Use the receipt time when the player omits its timestamp.
    #expect(nowPlaying.clock.measuredAt == t0)
    #expect(nowPlaying.clock.duration == nil)
  }

  @Test func separateWebProcessesCannotShareTheSamePlaybackHistory() throws {
    let first = try decode(#"{"type":"nowPlaying","title":"A","pid":42,"clientPID":11,"elapsed":1,"timestamp":100}"#)
    let second = try decode(#"{"type":"nowPlaying","title":"A","pid":42,"clientPID":12,"elapsed":2,"timestamp":101}"#)
    guard case .nowPlaying(let a, _) = first, case .nowPlaying(let b, _) = second else {
      Issue.record("Expected two Now Playing events")
      return
    }
    var detector = PlaybackDetector()
    _ = detector.resolve(a)
    #expect(!detector.resolve(b).isPlaying)
  }

  @Test(arguments: [
    (#"First line\r\n\nSecond line"#, "First line Second line"), (#"\n      Indented name\n    "#, "Indented name"),
    (#"\n"#, "Untitled media"), (#"\n   \n"#, "Untitled media"),
  ])
  func aTitleBecomesASingleLine(_ sent: String, _ shown: String) throws {
    guard case .nowPlaying(let item, _) = try decode(#"{"type":"nowPlaying","title":"\#(sent)","artist":"\n \n"}"#) else {
      Issue.record("Expected a Now Playing event")
      return
    }
    #expect(item.track.title == shown)
    #expect(item.track.artist.isEmpty)
  }

  @Test func decodesIdleAndFailure() throws {
    #expect(try decode(#"{"type":"idle"}"#) == .idle)
    #expect(try decode(#"{"type":"failure","reason":"x"}"#) == .failure("x"))
  }

  @Test func rejectsWhatItDoesNotUnderstand() {
    #expect(throws: BridgeEvent.DecodingError.malformed) { try decode("not JSON") }
    #expect(throws: BridgeEvent.DecodingError.malformed) { try decode(#"{"type":"nowPlaying"}"#) }
    #expect(throws: BridgeEvent.DecodingError.unknownType("other")) { try decode(#"{"type":"other"}"#) }
  }
}

@Suite struct LineBufferTests {
  @Test func reassemblesLinesSplitAcrossChunks() {
    var buffer = LineBuffer()
    #expect(buffer.append(Data("{\"a\":".utf8)).isEmpty)
    #expect(buffer.append(Data("1}\n{\"b\":2}\n{\"c\"".utf8)) == [Data("{\"a\":1}".utf8), Data("{\"b\":2}".utf8)])
    #expect(buffer.append(Data(":3}\n\n".utf8)) == [Data("{\"c\":3}".utf8)])
  }
}

@Suite struct NotchStateTests {
  @Test func isHiddenWithoutMedia() {
    var state = NotchState()
    #expect(state.presentation == .hidden)
    state.isHovering = true
    #expect(state.presentation == .hidden)
  }

  @Test func showsCompactThenExpandsOnHover() {
    var state = NotchState()
    state.update(nowPlaying: playing())
    #expect(state.presentation == .compact)
    state.isHovering = true
    #expect(state.presentation == .expanded)
  }

  @Test func pausedTrackHidesOnceTheGraceExpires() {
    var state = NotchState()
    state.update(nowPlaying: playing())
    state.update(nowPlaying: playing(false))
    #expect(state.presentation == .compact)
    #expect(state.awaitsPauseGrace)
    state.expirePauseGrace()
    #expect(state.presentation == .hidden)
    #expect(!state.awaitsPauseGrace)
  }

  @Test func aPausedTrackExpiresEvenUnderTheCursor() {
    var state = NotchState()
    state.update(nowPlaying: playing())
    state.update(nowPlaying: playing(false))
    state.isHovering = true
    #expect(state.presentation == .expanded)
    state.expirePauseGrace()
    #expect(state.presentation == .hidden)
    #expect(!state.isHovering)
    state.update(nowPlaying: playing(false))
    #expect(state.presentation == .hidden)
    state.update(nowPlaying: playing())
    #expect(state.presentation == .compact)
  }

  @Test func resumingPlaybackBringsItBack() {
    var state = NotchState()
    state.update(nowPlaying: playing())
    state.update(nowPlaying: playing(false))
    state.expirePauseGrace()
    state.update(nowPlaying: playing(true))
    #expect(state.presentation == .compact)
    // A new pause gets a full grace period.
    state.update(nowPlaying: playing(false))
    #expect(state.presentation == .compact)
  }

  @Test func anUnplayedTrackCannotStartAPauseGracePeriod() {
    var state = NotchState()
    state.update(nowPlaying: playing(false))
    #expect(state.presentation == .hidden)
    var next = playing(false)
    next.track.title = "Other"
    state.update(nowPlaying: next)
    #expect(state.presentation == .hidden)
    #expect(!state.awaitsPauseGrace)
  }

  @Test func skippingWhilePausedKeepsTheOpenPanel() {
    var state = NotchState()
    state.update(nowPlaying: playing())
    state.isHovering = true
    state.update(nowPlaying: playing(false))
    var next = playing(false)
    next.track.title = "Next"
    state.update(nowPlaying: next)
    #expect(state.presentation == .expanded)
    // The new track still gets a grace period, so an abandoned pause cannot stay on screen.
    #expect(state.awaitsPauseGrace)
    state.expirePauseGrace()
    #expect(state.presentation == .hidden)
  }

  @Test func aTrackThatStartsWithAPauseKeepsTheOpenPanel() {
    var state = NotchState()
    state.update(nowPlaying: playing())
    state.isHovering = true
    // Some players report the next track as paused while it loads.
    var next = playing(false)
    next.track.title = "Next"
    state.update(nowPlaying: next)
    #expect(state.presentation == .expanded)
    next.isPlaying = true
    state.update(nowPlaying: next)
    #expect(state.presentation == .expanded)
  }

  @Test func anotherPlayersOldPauseCannotTakeOverThePanel() {
    var state = NotchState()
    state.update(nowPlaying: playing())
    state.isHovering = true
    var voice = playing(false)
    voice.track = Track(title: "Voice message", sourceBundleID: "net.whatsapp.WhatsApp", sourcePID: 43, clientPID: 43)
    state.update(nowPlaying: voice)
    #expect(state.presentation == .hidden)
    #expect(!state.isHovering)
  }

  @Test func graceDoesNotExpireWhilePlaying() {
    var state = NotchState()
    state.update(nowPlaying: playing(true))
    state.expirePauseGrace()
    #expect(state.presentation == .compact)
  }

  @Test func aFullScreenAppConcealsTheSessionWithoutEndingIt() {
    var state = NotchState()
    state.update(nowPlaying: playing())
    state.isHovering = true
    state.conceal(true)
    #expect(state.presentation == .hidden)
    #expect(state.hasSession)
    // The next track must not bring the panel back over the full-screen app.
    var next = playing()
    next.track.title = "Next"
    state.update(nowPlaying: next)
    #expect(state.presentation == .hidden)
    // The pointer has moved since. Return in the compact view.
    state.conceal(false)
    #expect(state.presentation == .compact)
  }

  @Test func aPauseStillExpiresBehindAFullScreenApp() {
    var state = NotchState()
    state.update(nowPlaying: playing())
    state.conceal(true)
    state.update(nowPlaying: playing(false))
    #expect(state.awaitsPauseGrace)
    state.expirePauseGrace()
    state.conceal(false)
    #expect(state.presentation == .hidden)
    #expect(!state.hasSession)
  }

  @Test func cancelingASeekDoesNotRestartAPausedClock() throws {
    var state = NotchState()
    state.update(nowPlaying: playing())
    let reported = try #require(state.nowPlaying).clock
    state.seek(to: 150, at: t0)
    state.update(nowPlaying: playing(false))
    state.cancelSeek(restoring: reported)
    #expect(try #require(state.nowPlaying).clock.position(at: t0.addingTimeInterval(30)) == 10)
  }
}

@Suite struct PlaybackDetectorTests {
  private let start = Date(timeIntervalSince1970: 1_000_000)

  private func report(playing: Bool, elapsed: TimeInterval, at offset: TimeInterval, title: String = "Track") -> NowPlaying {
    NowPlaying(
      track: Track(title: title),
      clock: PlaybackClock(elapsed: elapsed, measuredAt: start.addingTimeInterval(offset), rate: playing ? 1 : 0, duration: 200),
      isPlaying: playing)
  }

  /// Samples from a web player during audible playback. Each tuple holds the reported playing flag,
  /// position, and time.
  private let observed: [(Bool, TimeInterval, TimeInterval)] = [
    (true, 13.387, 0.000), (false, 13.515, 0.128), (false, 13.535, 0.149), (false, 14.058, 0.752),
    (false, 14.560, 1.254), (true, 14.812, 1.523), (false, 15.316, 2.011), (true, 15.316, 2.011),
    (false, 15.396, 2.163), (false, 15.515, 2.507), (false, 15.848, 2.892), (true, 16.098, 3.327),
  ]

  @Test func playerThatAdvancesWhileClaimingPauseIsPlaying() {
    var detector = PlaybackDetector()
    let resolved = observed.map { detector.resolve(report(playing: $0.0, elapsed: $0.1, at: $0.2)).isPlaying }
    // The first contradictory reports still advance at the rate the browser just confirmed.
    #expect(resolved.allSatisfy { $0 })
  }

  @Test func inferredPlaybackRunsTheClock() {
    var detector = PlaybackDetector()
    _ = detector.resolve(report(playing: false, elapsed: 10, at: 0))
    let resolved = detector.resolve(report(playing: false, elapsed: 10.5, at: 0.5))
    #expect(resolved.isPlaying)
    #expect(resolved.clock.rate == 1)
    #expect(detector.isInferringPlayback)
  }

  /// Late reports make the position look a little faster or slower than it is.
  @Test(arguments: [1.25, 1.5, 1.75, 2])
  func fasterPlaybackIsRecognized(_ speed: Double) {
    var detector = PlaybackDetector()
    let resolved = (0..<8).map { i in
      let time = Double(i) * 0.5
      let noise = i.isMultiple(of: 2) ? 0.02 : -0.02
      return detector.resolve(report(playing: false, elapsed: 10 + speed * time, at: time + noise)).isPlaying
    }
    // Two positions are needed before the first conclusion.
    #expect(resolved.dropFirst().allSatisfy { $0 })
  }

  @Test(arguments: [0.25, 1, 1.75, 2, 2.5]) func aSkipOnAPausedPlayerIsNotPlayback(_ delay: TimeInterval) {
    var detector = PlaybackDetector()
    _ = detector.resolve(report(playing: false, elapsed: 10, at: 0))
    #expect(!detector.resolve(report(playing: false, elapsed: 15, at: delay)).isPlaying)
  }

  @Test func realPauseIsShownAtOnce() {
    var detector = PlaybackDetector()
    _ = detector.resolve(report(playing: true, elapsed: 10, at: 0))
    // A later pause can legitimately have a higher position than the last playing report.
    #expect(!detector.resolve(report(playing: false, elapsed: 14, at: 4)).isPlaying)
    // The player repeats the same paused position.
    #expect(!detector.resolve(report(playing: false, elapsed: 14, at: 4.6)).isPlaying)
    #expect(!detector.isInferringPlayback)
  }

  @Test func aQuickPauseAtTheSamePositionIsNotMotion() {
    var detector = PlaybackDetector()
    _ = detector.resolve(report(playing: true, elapsed: 10, at: 0))
    #expect(!detector.resolve(report(playing: false, elapsed: 10, at: 0.12)).isPlaying)
  }

  @Test func pausesFarApartAreNotCompared() {
    var detector = PlaybackDetector()
    _ = detector.resolve(report(playing: false, elapsed: 10, at: 0))
    _ = detector.resolve(report(playing: true, elapsed: 10, at: 1))
    // After 30 seconds the position matches elapsed time, but the prior pause is too old to
    // compare.
    #expect(!detector.resolve(report(playing: false, elapsed: 40, at: 31)).isPlaying)
  }

  @Test func anotherTrackStartsFromScratch() {
    var detector = PlaybackDetector()
    _ = detector.resolve(report(playing: false, elapsed: 10, at: 0))
    #expect(!detector.resolve(report(playing: false, elapsed: 10.5, at: 0.5, title: "Other")).isPlaying)
  }

  @Test func changingPlayersEvenBrieflyInvalidatesOldPositions() {
    var detector = PlaybackDetector()
    _ = detector.resolve(report(playing: false, elapsed: 10, at: 0))
    _ = detector.resolve(report(playing: true, elapsed: 3, at: 0.2, title: "Other"))
    #expect(!detector.resolve(report(playing: false, elapsed: 10.5, at: 0.5)).isPlaying)
  }

  @Test func aStationaryPlayerStopsEvenAfterAdvancing() {
    var detector = PlaybackDetector()
    for i in 0...4 {
      _ = detector.resolve(report(playing: false, elapsed: 10 + Double(i) / 2, at: Double(i) / 2))
    }
    #expect(detector.isInferringPlayback)
    #expect(!detector.resolve(report(playing: false, elapsed: 12, at: 2.5)).isPlaying)
  }

  @Test func incompleteSourceMetadataDoesNotInterruptProgress() {
    var detector = PlaybackDetector()
    var first = report(playing: false, elapsed: 10, at: 0)
    first.track.sourcePID = 42
    _ = detector.resolve(first)
    var second = report(playing: false, elapsed: 10.5, at: 0.5)
    second.track.sourcePID = 42
    second.track.sourceBundleID = "com.example.browser"
    #expect(detector.resolve(second).isPlaying)
  }

  @Test func inferenceExpiresIntoAPausedTrack() {
    var detector = PlaybackDetector()
    _ = detector.resolve(report(playing: false, elapsed: 10, at: 0))
    let playing = detector.resolve(report(playing: false, elapsed: 10.5, at: 0.5))
    let paused = detector.expireInference(of: playing, at: start.addingTimeInterval(2.5))
    #expect(!paused.isPlaying)
    #expect(paused.clock.position(at: start.addingTimeInterval(60)) == 10.5)
    #expect(!detector.isInferringPlayback)
  }
}

@Suite struct PlayerCommandTests {
  @Test func wireLines() {
    #expect(PlayerCommand.play.wireLine == "play")
    #expect(PlayerCommand.pause.wireLine == "pause")
    #expect(PlayerCommand.next.wireLine == "next")
    #expect(PlayerCommand.previous.wireLine == "previous")
    #expect(PlayerCommand.seek(12.5).wireLine == "seek 12.500")
  }
}

@Suite struct RestartPolicyTests {
  @Test func theDelayGrowsAfterShortRunsAndNeverEnds() {
    var policy = RestartPolicy()
    #expect((0..<8).map { _ in policy.delay(afterRunOf: .seconds(3)) } == [1, 2, 4, 8, 16, 32, 32, 32])
  }

  @Test func theWarningAppearsWithTheFifthShortRun() {
    var policy = RestartPolicy()
    let warnings = (0..<6).map { _ in
      _ = policy.delay(afterRunOf: .seconds(3))
      return policy.keepsQuitting
    }
    #expect(warnings == [false, false, false, false, true, true])
  }

  @Test func aLongRunStartsOver() {
    var policy = RestartPolicy()
    for _ in 0..<6 { _ = policy.delay(afterRunOf: .seconds(3)) }
    #expect(policy.delay(afterRunOf: .seconds(3600)) == 1)
    #expect(!policy.keepsQuitting)
    #expect(policy.delay(afterRunOf: .seconds(3)) == 1)
  }
}
