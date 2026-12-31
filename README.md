<div align="center">
  <img src="docs/icon.png" width="96" alt="">
  <h1>Tactra</h1>
  <p>By <a href="https://github.com/Dharmit-Parmar">Dharmit Parmar</a></p>
  <p>Draw a shortcut to open an app. Slide along the trackpad edges to adjust sound and light.</p>
  <p><a href="#quick-start">Quick start</a> · <a href="#gesture-guide">Gesture guide</a> · <a href="#compatibility">Compatibility</a> · <a href="#development">Development</a></p>
</div>

Tactra gives your most frequent actions a fixed place on the trackpad. Hold **⌘ Command** to start. You can lower the volume, switch to another app, and adjust the display while keeping Command held.

![Tactra’s top strip with Finder, Notes and Calendar assigned to three sections and a central cancellation area](docs/app-strips.png)

## Quick start

| Download | Install |
| --- | --- |
| [Mac · Apple silicon and Intel](https://github.com/Dharmit-Parmar/Tactra/releases/latest/download/Tactra.dmg) | Open the disk image, drag **Tactra** onto **Applications**, eject the image and launch Tactra from Applications. |
| [Windows · x64](https://github.com/Dharmit-Parmar/Tactra/releases/latest/download/Tactra-Setup-x64.exe) | Run setup, finish installation and open **Tactra** from Start. See the [Windows quick start](#windows-quick-start). |

These preview builds are ad hoc signed on macOS and unsigned on Windows. Gatekeeper or SmartScreen may block installation. Only use downloads you trust from the [official releases](https://github.com/Dharmit-Parmar/Tactra/releases).

### First gesture on Mac

1. Turn on the switch beside **Tactra** and keep its window in front.
2. Hold **⌘** and draw a capital **L** with one finger near the center. Move down, then right, without clicking.
3. Release **⌘** to open Calculator. Fresh installations include this gesture.

For background control, choose **General → Open Accessibility Settings**. Turn Tactra on or off in **Privacy & Security → Accessibility**. The shortcut stays visible after approval. Close the editor with **⌘W** and use the menu bar icon to reopen it, pause gestures or quit.

## Updates

Tactra checks GitHub Releases when it opens and reconnects. In **Updates**, use **Check for Updates** at any time. Save your edits and choose **Update the App**. The app verifies the download against GitHub’s SHA-256 digest. On Mac it replaces the app in a writable folder and restarts. On Windows it opens setup. Complete the installer to reopen Tactra. No Git checkout, developer tools or administrator installation is needed for a per-user copy.

**Version history** lets you install an earlier compatible release from the most recent 50 releases. Versions share local preferences. New settings may be unreadable by older builds. The oldest supported release is `0a0be97`. Earlier builds can miss newer releases after rollback. If stuck on one, install the [latest release](https://github.com/Dharmit-Parmar/Tactra/releases/latest) over the existing copy. Select a build and choose **Roll Back**. The transfer shows download size and percentage. Retry to resume a partial download. Tactra keeps up to three recent packages locally and verifies each before installation.

## Gesture guide

These are the default assignments. Hold the configured modifier for each action. Command is the default.

| Where | Gesture | Result |
| --- | --- | --- |
| Center | Draw a saved shape or short word | Release the modifier to launch or focus its app |
| Left edge | Slide one finger up or down | Raise or lower volume continuously |
| Left edge | Tap once | Play or pause media |
| Right edge | Slide one finger up or down | Adjust the built-in display |
| Right edge | Slide two fingers up or down | Adjust the keyboard backlight when enabled |
| Top or bottom strip | Slide across the app icons | Lift your finger to open the highlighted app |
| From a strip | Move into the center | Cancel the selection, then lift to start again |

### Teach a shortcut

Press **⌘N**, choose **Open app**, and pick an application. Select **Record gesture**, hold the modifier, draw, and release. Set the starting region and finger count, then press **⌘S**. Tactra compares the path with your saved example, so repeat the same stroke order and direction.

### Set up the edges

- **App strips** can run together. Choose **Top** or **Bottom**, assign 1–8 sections independently, or turn either strip off. Reducing the count keeps hidden assignments for later. Each strip has its own finger count. Use **Appearance & speed** to change icon size, spacing, and how far a swipe moves the selection.
- **Volume** and **Brightness** each support one, two or three fingers. Changing one edge swaps both controls. Each edge can occupy 8–32% of its trackpad dimension. Side controls take priority at the corners.
- **Keyboard lights** follows the display brightness edge and uses a different finger count. Choose a separate sensitivity.
- **General** lets you change the modifier, adjust matching tolerance, and pause pointer movement during gestures. Turn pointer pause off if you need to move an attached mouse while holding the modifier.

Floating indicators show the current level or selected app. Haptics are optional and start disabled.

## Compatibility

| Platform | Support |
| --- | --- |
| macOS 14+ | Primary implementation. Release downloads are universal. Native Liquid Glass overlays require macOS 26+. Earlier versions use AppKit materials. |
| Windows 10 build 19041+ or 11, x64 | Experimental desktop build. Precision Touchpad reports are required for physical zones and finger counts. Relative mouse input supports drawings. Windows 11 can use Mica. |
| Hardware | Display brightness targets the built-in panel. Keyboard lighting and haptics require compatible hardware. Volume control depends on the active audio output. |

> [!IMPORTANT]
> Tactra uses private macOS interfaces for raw trackpad input, display brightness, and keyboard lighting. System updates can affect those features. The local build uses an ad hoc signature, so macOS may ask you to renew Accessibility access after a rebuild.

## Windows quick start

Open `Tactra.exe` and enable gestures. On a fresh profile, hold **Right Ctrl**, draw an L starting near the center, and release the key to open Calculator. Use **Record gesture** to teach your own shortcut. Choose an executable or media action, then save.

- Slide vertically along the left edge for volume and the right edge for screen brightness. Changing one side swaps the other. Keyboard lights share the brightness edge with a different finger count.
- Start near the top center to select an app. Slide sideways and lift to open it. Move inward to cancel, or press Escape. Configure the bottom strip separately in **App strips**.
- **Ctrl+W** hides the editor. Double-click the tray icon to reopen it or use its menu to pause or quit.

Touchpad support depends on the driver exposing contact reports. The display must support WMI brightness. Keyboard lighting requires a compatible LampArray keyboard and haptics require an exposed touchpad click actuator. The Windows build is unsigned and still needs hardware testing.

## Privacy and troubleshooting

Gesture matching runs locally. macOS stores rules and settings in the `dev.tactra.desktop` preferences domain. Windows saves settings in `%LOCALAPPDATA%\Tactra\settings.json` and imports older `gestures.txt` rules on first use. Both clients contact GitHub for release metadata and downloads.

- **Works only in front?** Check Accessibility access for the running copy and confirm gestures are enabled.
- **A strip opens while drawing?** Start closer to the center or reduce the strip depth. Tactra allows a small margin beyond each edge.
- **A shape misses?** Check the starting region and finger count, then compare your stroke with the preview. Adjust match tolerance in **General** if needed.

## Development

On a Mac with a trackpad, install the [Rust toolchain](https://rustup.rs/) and Apple’s Command Line Tools with the macOS 26 SDK or newer. Run `xcode-select --install` if you need the Apple tools.

```sh
git clone https://github.com/Dharmit-Parmar/Tactra.git
cd Tactra
./build.sh
open build/Tactra.app
```


The [Rust library](src/lib.rs) scores gesture paths. The [macOS client](mac/) uses SwiftUI and AppKit for editing, input handling, and feedback. The [Windows client](windows/) uses WPF on .NET 10, Win32 Raw Input and the same Rust library.

Run `./check.sh` on macOS for the Rust tests, Swift recognition checks, and simulated gesture sequences. Run `cargo test --lib` for the shared recognizer alone. Physical trackpad behavior, haptic feedback, and permission prompts need testing on a Mac.

<details>
<summary>Build the experimental Windows client</summary>

On Windows, install the .NET 10 SDK, Rust for x64 MSVC, and Visual Studio Build Tools with the C++ workload and Windows SDK. Run `./windows/build.ps1` in PowerShell from the repository root. The app itself contains no C++ source.

To cross-compile on macOS, install the .NET 10 SDK, Rust and LLVM-MinGW. Add LLVM-MinGW's bin directory to PATH, then run

```sh
rustup target add x86_64-pc-windows-gnullvm
./windows/build.sh
```

The self-contained executable is written to `build/Tactra.exe`. On macOS, run `./windows/check.sh` to exercise the Windows gesture logic with the Rust matcher.

Run `makensis windows/setup.nsi` after building the Windows executable to create setup. For a universal Mac installer, add the second Rust target and run `./mac/package.sh`, then `./tests/update-mac.sh`.

</details>

### Publishing

The [release workflow](.github/workflows/release.yml) builds both platforms on pushes to main. Once checks pass for the current tip, it publishes the DMG, Windows setup and Mac update ZIP together. A failed build leaves the existing release available.

When reporting a missed gesture, include your OS version, trackpad model, starting edge, finger count, and whether the editor was open.
