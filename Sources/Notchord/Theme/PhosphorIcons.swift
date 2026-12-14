// Généré par scripts/sync-phosphor-icons.py. Ne pas modifier : changer le
// manifeste du script et le relancer.

import SwiftUI

/// Icônes Phosphor de l'app, servies par le catalogue d'assets du bundle.
enum PhosphorIcon: String {
  case play = "ph-play-fill"
  case pause = "ph-pause-fill"
  case skipBack = "ph-skip-back-fill"
  case skipForward = "ph-skip-forward-fill"
  case musicNotes = "ph-music-notes-fill"

  var image: Image { Image(rawValue, bundle: .main) }
}
