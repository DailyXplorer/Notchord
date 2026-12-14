import NotchordCore
import Foundation

/// Fait tourner le pont « now playing » (Sources/NowPlayingBridge/bridge.m)
/// dans un process /usr/bin/perl et traduit ses lignes JSON en `BridgeEvent`.
///
/// Rien ici ne tourne en boucle : l'app est réveillée par le tube quand le
/// pont écrit, c'est-à-dire quand le média change.
@MainActor
final class NowPlayingBridge {
  var onEvent: ((BridgeEvent) -> Void)?

  private var process: Process?
  private var commands: FileHandle?
  private var clientPID: Int32?
  private var lines = LineBuffer()
  private var failedLaunches = 0
  private var isStopped = false

  /// Au-delà, le pont est considéré comme inutilisable sur ce système : on
  /// arrête de le relancer plutôt que de boucler indéfiniment.
  private static let maxFailedLaunches = 5

  /// perl ne sert que d'hôte : il charge la bibliothèque et lui passe la main.
  private static let launcher = """
    use DynaLoader;
    my $lib = DynaLoader::dl_load_file($ARGV[0]) or die DynaLoader::dl_error();
    my $entry = DynaLoader::dl_find_symbol($lib, "notchord_bridge_main") or die "symbole introuvable";
    DynaLoader::dl_install_xsub("main::bridge", $entry);
    main::bridge();
    """

  func start() {
    guard process == nil, !isStopped else { return }
    guard let library = Bundle.main.privateFrameworksURL?.appendingPathComponent("libNowPlayingBridge.dylib"),
      FileManager.default.fileExists(atPath: library.path)
    else {
      onEvent?(.failure("Pont « now playing » absent du bundle"))
      return
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
    process.arguments = ["-e", Self.launcher, library.path]
    let output = Pipe()
    let input = Pipe()
    process.standardOutput = output
    process.standardInput = input
    process.standardError = FileHandle.nullDevice

    output.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let chunk = handle.availableData
      guard !chunk.isEmpty else {
        // Fin de fichier : sans ce retrait, le handler serait rappelé en boucle.
        handle.readabilityHandler = nil
        return
      }
      // File principale : FIFO garantie, donc les morceaux restent dans l'ordre.
      DispatchQueue.main.async {
        MainActor.assumeIsolated { self?.consume(chunk) }
      }
    }
    process.terminationHandler = { [weak self] _ in
      DispatchQueue.main.async {
        MainActor.assumeIsolated { self?.processDidExit() }
      }
    }

    do {
      try process.run()
    } catch {
      onEvent?(.failure("Impossible de lancer le pont : \(error.localizedDescription)"))
      return
    }
    self.process = process
    self.commands = input.fileHandleForWriting
  }

  func stop() {
    isStopped = true
    // Fermer son entrée standard suffit : le pont s'arrête de lui-même à la
    // fin de stdin. `terminate` couvre le cas où il serait bloqué.
    try? commands?.close()
    process?.terminate()
    commands = nil
    process = nil
  }

  func send(_ command: PlayerCommand) {
    guard let commands, let clientPID, clientPID > 0 else { return }
    // Écriture non bloquante en pratique : quelques octets dans un tube que
    // le pont lit en continu. Une erreur signifie qu'il vient de mourir ;
    // `processDidExit` s'en occupe.
    try? commands.write(contentsOf: Data("\(clientPID) \(command.wireLine)\n".utf8))
  }

  private func consume(_ chunk: Data) {
    for line in lines.append(chunk) {
      // Une ligne illisible est ignorée : le message suivant redonne l'état
      // complet, il n'y a rien à rattraper.
      guard let event = try? BridgeEvent.decode(line: line, receivedAt: Date()) else { continue }
      // Associer la commande au dernier message lu, même si le pont a déjà
      // publié une nouvelle source encore en attente dans le tube.
      if case .nowPlaying(let item, _) = event { clientPID = item.track.clientPID }
      else { clientPID = nil }
      if case .failure = event {
        // Refus définitif (symboles MediaRemote absents) : inutile de relancer.
        isStopped = true
      } else {
        failedLaunches = 0
      }
      onEvent?(event)
    }
  }

  private func processDidExit() {
    process = nil
    commands = nil
    lines = LineBuffer()
    clientPID = nil
    guard !isStopped else { return }
    // Sans pont, plus aucune information fiable : on efface l'affichage
    // plutôt que de laisser un morceau figé à l'écran.
    onEvent?(.idle)
    failedLaunches += 1
    guard failedLaunches <= Self.maxFailedLaunches else {
      onEvent?(.failure("Le pont « now playing » s'arrête dès son lancement"))
      return
    }
    // Délai croissant (1, 2, 4... s) pour ne pas marteler un système qui
    // refuse le pont.
    let delay = pow(2, Double(failedLaunches - 1))
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      MainActor.assumeIsolated { self?.start() }
    }
  }
}
