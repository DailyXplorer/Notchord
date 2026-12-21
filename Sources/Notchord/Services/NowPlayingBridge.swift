import NotchordCore
import Foundation

/// Run the Now Playing bridge in /usr/bin/perl and decode each JSON line as a BridgeEvent.
///
/// The pipe wakes the app only when the bridge writes an update.
@MainActor
final class NowPlayingBridge {
  var onEvent: ((BridgeEvent) -> Void)?

  private var process: Process?
  private var commands: FileHandle?
  private var clientPID: Int32?
  private var lines = LineBuffer()
  private var failedLaunches = 0
  private var isStopped = false

  /// Stop retrying if the bridge repeatedly fails at startup.
  private static let maxFailedLaunches = 5

  /// Perl loads the library and hands control to the bridge.
  private static let launcher = """
    use DynaLoader;
    my $lib = DynaLoader::dl_load_file($ARGV[0]) or die DynaLoader::dl_error();
    my $entry = DynaLoader::dl_find_symbol($lib, "notchord_bridge_main") or die "Bridge entry point not found";
    DynaLoader::dl_install_xsub("main::bridge", $entry);
    main::bridge();
    """

  func start() {
    guard process == nil, !isStopped else { return }
    guard let library = Bundle.main.privateFrameworksURL?.appendingPathComponent("libNowPlayingBridge.dylib"),
      FileManager.default.fileExists(atPath: library.path)
    else {
      onEvent?(.failure("The Now Playing bridge is missing from the app bundle"))
      return
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
    process.arguments = ["-e", Self.launcher, library.path]
    let output = Pipe()
    let input = Self.commandPipe()
    process.standardOutput = output
    process.standardInput = input
    process.standardError = FileHandle.nullDevice

    output.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let chunk = handle.availableData
      guard !chunk.isEmpty else {
        // Remove the handler at EOF to prevent repeated callbacks.
        handle.readabilityHandler = nil
        return
      }
      // The main queue processes chunks in the order they arrive.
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
      onEvent?(.failure("Couldn’t start the Now Playing bridge. \(error.localizedDescription)"))
      return
    }
    self.process = process
    self.commands = input.fileHandleForWriting
  }

  /// Writing to a pipe whose reader has quit raises SIGPIPE, which would end the app before
  /// processDidExit can restart the bridge. Report an error from the write instead.
  static func commandPipe() -> Pipe {
    let pipe = Pipe()
    _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    return pipe
  }

  func stop() {
    isStopped = true
    // Closing stdin normally stops the bridge. Terminate it as a fallback if it hangs.
    try? commands?.close()
    process?.terminate()
    commands = nil
    process = nil
  }

  func send(_ command: PlayerCommand) {
    guard let commands, let clientPID, clientPID > 0 else { return }
    // Commands are small and the bridge drains the pipe continuously. If the bridge exits during a
    // write, processDidExit handles recovery.
    try? commands.write(contentsOf: Data("\(clientPID) \(command.wireLine)\n".utf8))
  }

  private func consume(_ chunk: Data) {
    for line in lines.append(chunk) {
      // Each message contains a complete state, so skip malformed lines.
      guard let event = try? BridgeEvent.decode(line: line, receivedAt: Date()) else { continue }
      // Target the last player the app saw. An update for a new player may still be in the pipe.
      if case .nowPlaying(let item, _) = event { clientPID = item.track.clientPID }
      else { clientPID = nil }
      if case .failure = event {
        // Retrying cannot restore missing MediaRemote symbols.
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
    // Clear the panel so a failed bridge cannot leave a stale track on screen.
    onEvent?(.idle)
    failedLaunches += 1
    guard failedLaunches <= Self.maxFailedLaunches else {
      onEvent?(.failure("The Now Playing bridge keeps quitting at startup"))
      return
    }
    // Double the delay after each failure to avoid a tight restart loop.
    let delay = pow(2, Double(failedLaunches - 1))
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      MainActor.assumeIsolated { self?.start() }
    }
  }
}
