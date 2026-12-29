<div align="center">
  <img src="docs/icon.png" width="96" alt="">
  <h1>Tactra</h1>
  <p>Draw a shortcut to open an app. Slide along the trackpad edges to adjust sound and light.</p>
  <p><a href="#quick-start">Quick start</a> · <a href="#gesture-guide">Gesture guide</a> · <a href="#compatibility">Compatibility</a> · <a href="#development">Development</a></p>
</div>

Tactra gives your most frequent actions a fixed place on the trackpad. Hold **⌘ Command** to start. You can lower the volume, switch to another app, and adjust the display while keeping Command held.

![Tactra’s top strip with Finder, Notes and Calendar assigned to three sections and a central cancellation area](docs/app-strips.png)

## Quick start

On a Mac with a trackpad, install the [Rust toolchain](https://rustup.rs/) and Apple’s Command Line Tools with the macOS 26 SDK or newer. Run `xcode-select --install` if you need the Apple tools.

```sh
git clone https://github.com/Dharmit-Parmar/Tactra.git
cd Tactra
./build.sh
open build/Tactra.app
```

1. Turn on the switch beside **Tactra** and keep its window in front.
2. Hold **⌘** and draw a capital **L** with one finger near the center. Move down, then right, without clicking.
3. Release **⌘** to open Calculator. Fresh installations include this gesture.

For background use, open **General** and grant Tactra access in **System Settings → Privacy & Security → Accessibility**. Select the exact copy of `build/Tactra.app` you launched. Close the editor with **⌘W** and use the menu bar icon to reopen it, pause gestures, or quit.

## Updating on macOS

Open **Updates** to see the installed Git commit. Tactra checks the public GitHub main branch when the editor opens and the network reconnects. **Check for Updates** runs a manual check. A **New** badge appears beside Updates when a newer build is available.

Save your gesture edits and choose **Update the App**. Tactra builds the selected revision in a temporary folder, verifies its ad hoc signature, fast-forwards the local main branch, and restarts. Keep the app in the checkout’s build folder. Local edits or diverging commits can block installation.

Under **Updates → Version history**, choose **Load Versions** to list commits on GitHub main that contain a build script. Pick a date and commit ID, then choose **Build and Open Version**. The app builds a separate copy under `build/Versions` and highlights your current app in Finder. Both builds share preferences. Quit the older build and reopen the highlighted app to return.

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
| macOS 14+ | Primary implementation. The build targets the current Mac’s CPU architecture. Native Liquid Glass overlays require macOS 26+. Earlier versions use AppKit materials. |
| Windows x64 | Experimental Win32 launcher. Hold **Right Ctrl** and draw with the pointer to record or replay an app shortcut. Minimize to keep listening. |
| Hardware | Display brightness targets the built-in panel. Keyboard lighting and haptics require compatible hardware. Volume control depends on the active audio output. |

> [!IMPORTANT]
> Tactra uses private macOS interfaces for raw trackpad input, display brightness, and keyboard lighting. System updates can affect those features. The local build uses an ad hoc signature, so macOS may ask you to renew Accessibility access after a rebuild.

## Privacy and troubleshooting

Gesture matching runs locally. macOS stores rules and settings in the `dev.tactra.desktop` preferences domain. Windows saves gestures in `%LOCALAPPDATA%\Tactra\gestures.txt`.

- **Works only in front?** Check Accessibility access for the running copy and confirm gestures are enabled.
- **A strip opens while drawing?** Start closer to the center or reduce the strip depth. Tactra allows a small margin beyond each edge.
- **A shape misses?** Check the starting region and finger count, then compare your stroke with the preview. Adjust match tolerance in **General** if needed.

## Development

The [Rust library](src/lib.rs) scores gesture paths. The [macOS client](mac/) uses SwiftUI and AppKit for editing, input handling, and feedback. The [Windows client](windows/) uses Rust and Win32.

Run `./check.sh` on macOS for the Rust tests, Swift recognition checks, and simulated gesture sequences. Run `cargo test --lib` for the shared recognizer alone. Physical trackpad behavior, haptic feedback, and permission prompts need testing on a Mac.

<details>
<summary>Build the experimental Windows client</summary>

Install LLVM-MinGW and add its bin directory to your PATH. From a POSIX shell at the project root, run

```sh
rustup target add x86_64-pc-windows-gnullvm
./windows/build.sh
```

The executable is written to `build/Tactra.exe`. On Windows, select a program, hold Right Ctrl, draw, and release to save. Enable gestures and repeat to launch.

</details>

When reporting a missed gesture, include your OS version, trackpad model, starting edge, finger count, and whether the editor was open.
