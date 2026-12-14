import NotchordCore
import SwiftUI

/// Racine de l'interface : la forme noire, et dedans le contenu compact ou
/// déployé selon l'état.
struct NotchView: View {
  let model: NotchModel
  let layout: NotchLayout

  var body: some View {
    let presentation = model.presentation
    let rect = layout.rect(for: presentation)
    let canvas = layout.canvas
    let topRadius = layout.topRadius(for: presentation)
    let shape = NotchShape(topRadius: topRadius, bottomRadius: layout.bottomRadius(for: presentation))

    ZStack(alignment: .topLeading) {
      shape.fill(.black)
      content(for: presentation)
        // Le contenu vit dans le corps de la forme, hors des raccords concaves.
        .padding(.horizontal, topRadius)
    }
    .frame(width: rect.width, height: rect.height)
    // Pendant le changement de forme, le contenu sortant ne déborde pas.
    .clipShape(shape)
    // Au repos la forme est cachée derrière l'encoche physique. Sans encoche,
    // ce serait un rectangle noir visible : on l'efface.
    .opacity(presentation == .hidden && !layout.hasPhysicalNotch ? 0 : 1)
    // La vue a la taille fixe de `canvas` ; la forme s'y place par rapport à
    // l'axe de l'encoche, collée en haut.
    .offset(x: rect.midX - canvas.midX)
    .frame(width: canvas.width, height: canvas.height, alignment: .top)
    // L'écran déclare l'encoche comme zone à éviter ; c'est précisément là
    // qu'on dessine.
    .ignoresSafeArea()
  }

  @ViewBuilder
  private func content(for presentation: NotchPresentation) -> some View {
    if let nowPlaying = model.state.nowPlaying {
      switch presentation {
      case .hidden:
        EmptyView()
      case .compact:
        CompactContent(nowPlaying: nowPlaying, artwork: model.artwork, layout: layout)
          .transition(.opacity)
      case .expanded:
        ExpandedContent(model: model, nowPlaying: nowPlaying, layout: layout)
          // Si le repli est interrompu, SwiftUI peut réutiliser le panneau
          // sortant. Le ressort anime la forme et l'entrée du panneau, mais
          // le titre et la pochette doivent changer ensemble, sans fondu.
          .transaction { $0.animation = nil }
          .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
      }
    }
  }
}

/// Pochette à gauche de l'encoche, égaliseur à droite.
private struct CompactContent: View {
  let nowPlaying: NowPlaying
  let artwork: Artwork?
  let layout: NotchLayout

  var body: some View {
    HStack(spacing: 0) {
      ArtworkView(artwork: artwork, size: layout.artworkSide, cornerRadius: 5)
        .frame(width: layout.leftWing)
      Color.clear.frame(width: layout.notch.width)
      EqualizerView(isAnimating: nowPlaying.isPlaying, tint: artwork?.tint ?? .white)
        .frame(width: NotchLayout.equalizerSize.width, height: NotchLayout.equalizerSize.height)
        .frame(width: layout.rightWing)
    }
    .frame(height: layout.notch.height)
    // En pause, les ailes s'estompent : l'état se lit sans regarder les barres.
    .opacity(nowPlaying.isPlaying ? 1 : 0.55)
    .animation(.easeOut(duration: 0.25), value: nowPlaying.isPlaying)
  }
}

/// Panneau déployé : morceau, progression, contrôles.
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
        .help("Ouvrir l'app qui joue ce morceau")

        VStack(alignment: .leading, spacing: 3) {
          Text(nowPlaying.track.title)
            .font(Typography.title(15))
            .foregroundStyle(.white)
          if !subtitle.isEmpty {
            Text(subtitle)
              .font(Typography.text(12.5))
              .foregroundStyle(.white.opacity(0.6))
          }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)

        EqualizerView(isAnimating: nowPlaying.isPlaying, tint: model.artwork?.tint ?? .white)
          .frame(width: 17, height: 15)
          .opacity(nowPlaying.isPlaying ? 1 : 0.5)
      }

      Scrubber(clock: nowPlaying.clock, isPlaying: nowPlaying.isPlaying, onSeek: model.seek(to:))

      HStack(spacing: 26) {
        IconButton(icon: .skipBack, iconSize: 20, label: "Morceau précédent", action: model.previous)
        IconButton(
          icon: nowPlaying.isPlaying ? .pause : .play, iconSize: 26,
          label: nowPlaying.isPlaying ? "Pause" : "Lecture", action: model.togglePlayPause)
        IconButton(icon: .skipForward, iconSize: 20, label: "Morceau suivant", action: model.next)
      }
    }
    .padding(.horizontal, 18)
    .frame(width: layout.size(for: .expanded).width - 2 * layout.topRadius(for: .expanded))
    // Sous l'encoche physique, qui masque le haut du panneau.
    .padding(.top, layout.notch.height + 6)
    .padding(.bottom, 12)
  }

  private var subtitle: String {
    [nowPlaying.track.artist, nowPlaying.track.album].filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

/// Pochette, ou un emplacement neutre quand le lecteur n'en fournit pas.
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
    // Liseré : détache une pochette sombre du fond noir.
    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
  }
}

/// Barre de progression, déplaçable pour se positionner dans le morceau.
private struct Scrubber: View {
  let clock: PlaybackClock
  let isPlaying: Bool
  let onSeek: (TimeInterval) -> Void

  /// Position sous le doigt pendant un glissement, entre 0 et 1.
  @State private var dragFraction: Double?
  @State private var isHovering = false

  var body: some View {
    if isPlaying {
      // Une mise à jour par seconde, uniquement tant que le panneau est
      // déployé (cette vue n'existe pas sinon).
      TimelineView(.periodic(from: .now, by: 1)) { context in
        row(at: context.date)
      }
    } else {
      // En pause l'horloge est figée : rien à rafraîchir, donc aucun minuteur.
      row(at: Date())
    }
  }

  private func row(at now: Date) -> some View {
    let fraction = dragFraction ?? clock.progress(at: now) ?? 0
    let position = clock.duration.map { $0 * fraction } ?? clock.position(at: now)
    return HStack(spacing: 10) {
      timeLabel(Self.format(position), alignment: .trailing)
      bar(fraction: fraction)
      timeLabel(clock.duration.map { "-" + Self.format($0 - position) } ?? "", alignment: .leading)
    }
  }

  private func bar(fraction: Double) -> some View {
    GeometryReader { geometry in
      let active = isHovering || dragFraction != nil
      ZStack(alignment: .leading) {
        Capsule().fill(.white.opacity(0.18))
        Capsule().fill(.white.opacity(active ? 1 : 0.85))
          // La barre avance par pas d'une seconde (environ un point pour un
          // morceau de quatre minutes), sans animation entre deux pas : une
          // animation continue ferait recalculer la vue à chaque image,
          // 120 fois par seconde, tant que le panneau est ouvert.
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
            dragFraction = min(1, max(0, value.location.x / geometry.size.width))
          }
          .onEnded { _ in
            if let dragFraction, let duration = clock.duration { onSeek(duration * dragFraction) }
            dragFraction = nil
          }
      )
      .onHover { isHovering = $0 && clock.duration != nil }
    }
    .frame(height: 14)
  }

  private func timeLabel(_ text: String, alignment: Alignment) -> some View {
    Text(text)
      .font(Typography.text(10.5, weight: 500))
      // Chiffres à chasse fixe : le libellé ne tremble pas à chaque seconde.
      .monospacedDigit()
      .foregroundStyle(.white.opacity(0.55))
      .frame(width: 40, alignment: alignment)
  }

  private static func format(_ seconds: TimeInterval) -> String {
    // Une durée fournie par un lecteur peut dépasser la capacité d'un Int.
    guard let total = Int(exactly: max(0, seconds).rounded(.down)) else { return "" }
    let (hours, minutes, secs) = (total / 3600, total / 60 % 60, total % 60)
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, secs)
      : String(format: "%d:%02d", minutes, secs)
  }
}

/// Bouton rond à icône Phosphor.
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

/// Retour visuel au clic : le contrôle s'enfonce légèrement.
private struct PressScaleButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.9 : 1)
      .opacity(configuration.isPressed ? 0.7 : 1)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}
