# Notchord

Control music and video from your Mac's notch. Hover over the notch to see what's playing, skip a track, or jump to a different part of a song.

<p align="center">
  <img src="docs/compact.png" width="48%" alt="Compact view while Ocean trip plays, with the cover on the left and blue bars on the right">
  <img src="docs/compact-paused.png" width="48%" alt="Compact view with dimmed artwork and still bars while Moonlight No. 1 is paused">
  <br>
  <img src="docs/expanded.png" width="48%" alt="Ocean trip by zero-project playing at 1:48, with the pause button visible">
  <img src="docs/expanded-paused.png" width="48%" alt="Moonlight No. 1 by zero-project paused at 2:52, with the play button visible">
</p>

Notchord follows music apps and websites you choose. The player stays at the physical notch while you swipe between desktops. On displays without a notch, it sits in the middle of the menu bar.

## Install from source

You need macOS 14 or later and Xcode with Swift 6. Run this command from the repository root.

```bash
./scripts/install.sh
```

The script builds and signs Notchord, installs it in `/Applications`, and launches it. Start playing a song or video to see the panel. Notchord has no Dock or menu bar icon.

To build without installing, run `./scripts/build-app.sh`. You'll find the app in `dist/Notchord.app`. Both scripts use an Apple Development certificate if one is available. Otherwise, they sign the app ad hoc. To force ad hoc signing, set `NOTCHORD_SIGN_IDENTITY=-` before the command.

## Controls

| Gesture | Result |
| --- | --- |
| Hover over the notch for 0.15 seconds | Show the title, progress bar, and playback controls |
| Move the pointer away | Collapse the panel |
| Click or drag the progress bar | Seek if the player reports a duration |
| Click the cover in the expanded panel | Open the source app |
| Right-click the panel | Choose allowed sources, toggle **Open at Login**, or quit Notchord |
| Reopen Notchord in Finder or Spotlight | Open the same menu even when the panel is hidden |

When you pause playback, the bars stop moving and the compact view dims. The panel hides after two minutes. If you hover over the panel, it stays open until you move away. Hovering does not restart the timer. A paused track cannot open the panel until playback resumes.

## Choose what appears

Right-click the panel or reopen Notchord in Finder. Changes take effect immediately and persist on this Mac.

- **Allowed Apps** includes Music, Spotify, Deezer, and TIDAL. Choose **Add App…** to select another player. Messaging apps are off by default.
- **Allowed Websites** includes common music services, YouTube, and YouTube Music. Choose **Add Website…** and enter a domain such as `music.example.com`. Each subdomain has its own setting, except for `www`. You can disable `youtube.com` and keep `music.youtube.com`.

Uncheck an entry to disable it. Unchecking a custom entry removes it. If an excluded player takes over, Notchord clears the panel and its controls.

Notchord hides unidentified sites. It never uses the foreground tab to guess which tab is playing. Lithium needs a version with media site support. Other browsers need to supply a page address in their Now Playing metadata.

## Privacy and player support

Notchord processes playback information on your Mac. It keeps no listening history and never downloads cover art. The bars reflect playback state without recording audio. If the player omits the cover, Notchord shows a music note.

While Lithium owns the system player, Notchord listens on a local Unix socket for the media site's domain and a fingerprint of the title. It checks the fingerprint against the system track. Lithium excludes private tabs.

Available controls depend on the player. If the active player changes just before a click, Notchord can ignore the command to avoid controlling the wrong app. Some web players report a pause while the track keeps advancing. Notchord compares positions for the same track and player. Without a confirming update within two seconds, it shows the track as paused.

Notchord uses MediaRemote, a private macOS framework. Notchord runs its Objective-C bridge in `/usr/bin/perl` and exchanges messages over two local pipes. A macOS update can break this integration. Reopen Notchord to check the menu for bridge errors.

To keep the player in place during desktop transitions, Notchord uses the private SkyLight framework to put its window on a separate layer. If the required functions are unavailable, the panel still appears on all desktops but may briefly disappear during a swipe.

## Tests

```bash
./scripts/test.sh
```

The test suite checks the Objective-C bridge with simulated player responses, then runs the Swift tests for playback, gestures, and controls. It leaves your active player alone.

For manual testing, the [silent test player](scripts/fake-player.swift) publishes a Now Playing session to macOS. To display it, run it as an app bundle with its own identifier and add it to **Allowed Apps**. It can simulate large covers, brief session dropouts, and incorrect pause reports.

To check the Spaces animation, swipe slowly between two desktops during playback. Hold the gesture halfway, reverse it, then complete a swipe in each direction. The cover and playback bars should stay on either side of the camera while the desktops move underneath.

To record the panel animations, quit Notchord first. The recording includes the surrounding desktop. Check the video before sharing it.

```bash
NOTCHORD_CAPTURE=/tmp/notchord.mov swift test --filter NotchAnimationCapture
```

## Source layout

- [NotchordCore](Sources/NotchordCore) decodes bridge messages, tracks panel state, and detects playback.
- [Notchord](Sources/Notchord) contains the SwiftUI views, AppKit window, and bridge launcher.
- [NowPlayingBridge](Sources/NowPlayingBridge/bridge.m) receives playback notifications and sends player commands.

## Licenses and credits

The original code uses the [MIT license](LICENSE). The app bundles [Libre Franklin](Support/Licenses/LibreFranklin-OFL.txt) and [Hubot Sans](Support/Licenses/HubotSans-OFL.txt) under the SIL Open Font License 1.1 and [Phosphor Icons](Support/Licenses/Phosphor-MIT.txt) under the MIT license.

The screenshots show two tracks by zero-project. Notchord scales the covers and rounds their corners. Each pair of screenshots uses the same license as its cover.

| Track | Original artwork by zero-project | Screenshot license |
| --- | --- | --- |
| [Ocean trip](https://www.zero-project.gr/music/albums/e-world/) | [e-world](https://commons.wikimedia.org/wiki/File:Zero-project_-_e-world.jpg) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) |
| [Moonlight No. 1](https://www.zero-project.gr/music/albums/untold-stories-of-a-dying-moon/) | [Untold stories of a dying moon](https://commons.wikimedia.org/wiki/File:Untold_stories_of_a_dying_moon_front_cover.jpg) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
