import NotchordCore
import SwiftUI

/// The panel shape encloses either the compact or the expanded content.
struct NotchView: View {
  let model: NotchModel
  let layout: NotchLayout

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let presentation = model.presentation
    ZStack(alignment: .top) {
      panel(for: presentation)
        // With a new identity for each state, two still shapes crossfade instead of one that moves.
        .id(reduceMotion ? presentation : nil)
        .transition(.opacity)
    }
    // Keep the canvas fixed and the shape centered on the notch at the top of the screen.
    .frame(width: layout.canvas.width, height: layout.canvas.height, alignment: .top)
    // The panel deliberately occupies the area that the safe insets exclude.
    .ignoresSafeArea()
  }

  private func panel(for presentation: NotchPresentation) -> some View {
    let rect = layout.rect(for: presentation)
    let topRadius = layout.topRadius(for: presentation)
    let shape = NotchShape(topRadius: topRadius, bottomRadius: layout.bottomRadius(for: presentation))

    return ZStack(alignment: .topLeading) {
      shape.fill(.black)
      content(for: presentation)
        // Keep content clear of the concave corners.
        .padding(.horizontal, topRadius)
    }
    .frame(width: rect.width, height: rect.height)
    // Clip outgoing content as the panel changes shape.
    .clipShape(shape)
    // Only a physical notch can hide the idle shape. On other displays, make it transparent.
    .opacity(presentation == .hidden && !layout.hasPhysicalNotch ? 0 : 1)
    .offset(x: rect.midX - layout.canvas.midX)
  }

  @ViewBuilder
  private func content(for presentation: NotchPresentation) -> some View {
    if let nowPlaying = model.state.nowPlaying {
      switch presentation {
      case .hidden:
        EmptyView()
      case .compact:
        CompactContent(nowPlaying: nowPlaying, artwork: model.artwork, layout: layout)
          // VoiceOver has no pointer to hover with. Present the compact view as a button.
          .accessibilityElement(children: .ignore)
          .accessibilityLabel([nowPlaying.track.title, nowPlaying.track.artist].filter { !$0.isEmpty }.joined(separator: ", "))
          .accessibilityValue(nowPlaying.isPlaying ? "Playing" : "Paused")
          .accessibilityHint("Shows the playback controls")
          .accessibilityAddTraits(.isButton)
          .accessibilityAction { model.hoverChanged(true) }
          .transition(.opacity)
      case .expanded:
        ExpandedContent(model: model, nowPlaying: nowPlaying, layout: layout)
          // If a collapse is interrupted, SwiftUI can reuse the outgoing panel. Animate its
          // entrance but replace the title and cover together without a crossfade.
          .transaction { $0.animation = nil }
          // The pointer never leaves a panel that VoiceOver opened, so give it a way to close.
          .accessibilityElement(children: .contain)
          .accessibilityLabel("Playback controls")
          .accessibilityAction(named: "Hide the playback controls") { model.hoverChanged(false) }
          .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
      }
    }
  }
}

/// The cover and bars sit on opposite sides of the physical notch.
private struct CompactContent: View {
  let nowPlaying: NowPlaying
  let artwork: Artwork?
  let layout: NotchLayout

  var body: some View {
    HStack(spacing: 0) {
      ArtworkView(artwork: artwork, size: layout.artworkSide, cornerRadius: 5)
        .frame(width: layout.leftWing)
      Color.clear.frame(width: layout.notch.width)
      EqualizerView(isPlaying: nowPlaying.isPlaying, tint: artwork?.tint ?? .white)
        .frame(width: NotchLayout.equalizerSize.width, height: NotchLayout.equalizerSize.height)
        .frame(width: layout.rightWing)
    }
    .frame(height: layout.notch.height)
    // Dim both sides on pause so the state is visible even at a glance.
    .opacity(nowPlaying.isPlaying ? 1 : 0.55)
    .animation(.easeOut(duration: 0.25), value: nowPlaying.isPlaying)
  }
}

/// Track details, progress, and playback controls.
private struct ExpandedContent: View {
  let model: NotchModel
  let nowPlaying: NowPlaying
  let layout: NotchLayout

  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 12) {
        Button(action: model.openSourceApp) {
          ArtworkView(artwork: model.artwork, size: 52, cornerRadius: 11)
        }
        .buttonStyle(PressScaleButtonStyle())
        .help("Open the app playing this track")
        .accessibilityLabel("Open the app playing this track")

        VStack(alignment: .leading, spacing: 3) {
          // A new identity restarts the scroll from the first word of the new track.
          MarqueeText(text: nowPlaying.track.title, font: Typography.title(15), color: .white)
            .id(nowPlaying.track.title)
          if !subtitle.isEmpty {
            MarqueeText(text: subtitle, font: Typography.text(12.5), color: .white.opacity(0.6))
              .id(subtitle)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        EqualizerView(isPlaying: nowPlaying.isPlaying, tint: model.artwork?.tint ?? .white)
          .frame(width: 17, height: 15)
          .opacity(nowPlaying.isPlaying ? 1 : 0.5)
      }

      Scrubber(
        track: nowPlaying.track, clock: nowPlaying.clock, isPlaying: nowPlaying.isPlaying, onSeek: model.seek(to:))

      HStack(spacing: 26) {
        IconButton(icon: .skipBack, iconSize: 20, label: "Previous track", action: model.previous)
        IconButton(
          icon: nowPlaying.isPlaying ? .pause : .play, iconSize: 26,
          label: nowPlaying.isPlaying ? "Pause" : "Play", action: model.togglePlayPause)
        IconButton(icon: .skipForward, iconSize: 20, label: "Next track", action: model.next)
      }
    }
    .padding(.horizontal, 18)
    .frame(width: layout.size(for: .expanded).width - 2 * layout.topRadius(for: .expanded))
    // Keep controls below the physical notch.
    .padding(.top, layout.notch.height + 6)
    .padding(.bottom, 12)
  }

  private var subtitle: String {
    [nowPlaying.track.artist, nowPlaying.track.album].filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

/// Show a music note until the player supplies artwork.
private struct ArtworkView: View {
  let artwork: Artwork?
  let size: CGFloat
  let cornerRadius: CGFloat

  var body: some View {
    Group {
      if let artwork {
        Image(decorative: artwork.image, scale: 1)
          .resizable()
          .aspectRatio(contentMode: .fill)
      } else {
        ZStack {
          Color.white.opacity(0.12)
          PhosphorIcon.musicNotes.image
            .resizable()
            .frame(width: size * 0.5, height: size * 0.5)
            .foregroundStyle(.white.opacity(0.55))
        }
      }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    // A fine border separates dark covers from the black panel.
    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
  }
}

/// Drag the progress bar to seek.
private struct Scrubber: View {
  let track: Track
  let clock: PlaybackClock
  let isPlaying: Bool
  let onSeek: @MainActor (TimeInterval) -> Void

  private struct Drag {
    /// The track under the pointer when the drag began.
    let track: Track
    var fraction: Double
  }

  @State private var drag: Drag?
  @State private var isHovering = false

  /// While dragging, the pointer sets the fraction of the track to display. A drag that outlives its
  /// track has no meaning in the next one.
  private var dragFraction: Double? {
    guard let drag, drag.track.isSameItem(as: track) else { return nil }
    return drag.fraction
  }

  var body: some View {
    // Refresh once per second only while the panel is open and playback is active. A paused clock
    // needs no refresh, but a separate view for it would cancel a drag whenever playback stops or
    // resumes, so use an interval long enough never to fire.
    TimelineView(.periodic(from: .now, by: isPlaying ? 1 : 86_400)) { context in
      row(at: context.date)
    }
  }

  private func row(at now: Date) -> some View {
    let fraction = dragFraction ?? clock.progress(at: now) ?? 0
    let position = clock.duration.map { $0 * fraction } ?? clock.position(at: now)
    // The remaining time at the start of the track is the longest label.
    let longest = "-" + Self.format(clock.duration ?? position)
    return HStack(spacing: 10) {
      TimeLabel(text: Self.format(position), longest: longest, alignment: .trailing)
      bar(fraction: fraction)
      TimeLabel(
        text: clock.duration.map { "-" + Self.format($0 - position) } ?? "", longest: longest, alignment: .leading)
    }
    // VoiceOver reads and adjusts a standard slider instead of a drawing between two labels.
    .accessibilityRepresentation {
      if let duration = clock.duration {
        Slider(value: Binding(get: { position }, set: { onSeek($0) }), in: 0...duration) { Text("Position") }
          .accessibilityValue("\(Self.format(position)) of \(Self.format(duration))")
          .accessibilityAddTraits(.updatesFrequently)
      } else {
        Text("Position").accessibilityValue(Self.format(position))
      }
    }
  }

  private func bar(fraction: Double) -> some View {
    GeometryReader { geometry in
      let active = isHovering || dragFraction != nil
      ZStack(alignment: .leading) {
        Capsule().fill(.white.opacity(0.18))
        Capsule().fill(.white.opacity(active ? 1 : 0.85))
          // One second advances the bar about one point on a four-minute track. Animating between
          // ticks would redraw the view up to 120 times a second.
          .frame(width: max(0, geometry.size.width * fraction))
      }
      .frame(height: active ? 7 : 5)
      .frame(maxHeight: .infinity)
      .animation(.easeOut(duration: 0.15), value: active)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            guard clock.duration != nil else { return }
            drag = Drag(
              track: drag?.track ?? track, fraction: min(1, max(0, value.location.x / geometry.size.width)))
          }
          .onEnded { _ in
            if let dragFraction, let duration = clock.duration { onSeek(duration * dragFraction) }
            drag = nil
          }
      )
      .onHover { isHovering = $0 && clock.duration != nil }
    }
    .frame(height: 14)
  }

  private static func format(_ seconds: TimeInterval) -> String {
    // A player can report a duration outside the range of Int.
    guard let total = Int(exactly: max(0, seconds).rounded(.down)) else { return "" }
    let (hours, minutes, secs) = (total / 3600, total / 60 % 60, total % 60)
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, secs)
      : String(format: "%d:%02d", minutes, secs)
  }
}

/// Reserve room for the longest time of the track so the progress bar keeps its width.
struct TimeLabel: View {
  let text: String
  let longest: String
  let alignment: Alignment

  var body: some View {
    Text(longest)
      .hidden()
      .frame(minWidth: 40)
      .overlay(alignment: alignment) { Text(text) }
      .font(Typography.text(10.5, weight: 500))
      // Fixed-width digits keep the time labels steady.
      .monospacedDigit()
      .lineLimit(1)
      .fixedSize()
      .foregroundStyle(.white.opacity(0.55))
  }
}

/// Playback button with a Phosphor icon.
private struct IconButton: View {
  let icon: PhosphorIcon
  let iconSize: CGFloat
  let label: String
  let action: () -> Void

  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      icon.image
        .resizable()
        .frame(width: iconSize, height: iconSize)
        .foregroundStyle(.white)
        .frame(width: 38, height: 34)
        .background(Circle().fill(.white.opacity(isHovering ? 0.14 : 0)).frame(width: 38, height: 38))
        .contentShape(Rectangle())
    }
    .buttonStyle(PressScaleButtonStyle())
    .animation(.easeOut(duration: 0.12), value: isHovering)
    .onHover { isHovering = $0 }
    .accessibilityLabel(label)
    .help(label)
  }
}

/// Shrink the control slightly on press.
private struct PressScaleButtonStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
      .opacity(configuration.isPressed ? 0.7 : 1)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}
