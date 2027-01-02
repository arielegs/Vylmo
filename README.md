# Vylmo

Vylmo is a native media player for local files. Open a movie, pick a folder of episodes, or play music directly from Finder. The macOS app remembers where you stopped and can continue with the next file in the folder.

![Vylmo for macOS playing the bundled Evening Light demo](docs/vylmo-macos.png)

| Platform | Status | Interface | Playback |
| --- | --- | --- | --- |
| [macOS 15+](macOS/README.md) · Apple Silicon | 1.0.0 · tested locally | SwiftUI and AppKit | libmpv, VideoToolbox and Metal |
| [Windows 10 and 11](windows/README.md) · x64 and ARM64 | W1 prototype · Windows build and playback pending | C# and WinUI 3 | libmpv with D3D11VA requested |

## macOS

- Open local video or audio files with **⌘O**, drag and drop, or Finder’s **Open With** menu.
- Choose a folder with **⇧⌘O**. Vylmo scans subfolders, sorts episodes by number and stores progress by full path.
- Switch audio and subtitle tracks, adjust playback speed and compare HDR with SDR output.
- Press **⌘,** for English or Dutch, appearance, autoplay, resume and default file associations.

### Build and run

Install Apple's Command Line Tools and Homebrew first. Run these commands from the repository root on an Apple Silicon Mac. The build uses Swift Package Manager and the standalone Command Line Tools.

```bash
brew install mpv
cd macOS
./scripts/build.sh
open dist/Vylmo.app
```

To create a local installer, run `./scripts/package.sh` from `macOS/`. It builds the app and verifies the disk image. Local builds use ad hoc signing. Developer ID signing, notarization and a review of third-party distribution obligations are still pending.

See [macOS installation, shortcuts and tests](macOS/README.md) and the [M5 test report](macOS/M5-testverslag.md). The [saved results](docs/verification/) cover earlier development builds. New test runs write to the ignored `macOS/Tests/Results/` directory.

## Windows

The first Windows prototype has a native title bar, a NavigationView sidebar, a file picker, play and pause controls, and a decoder indicator. It opens one video at a time. The macOS library and history features are still pending on Windows.

On Windows 10 or 11 with the .NET 10 SDK and WinUI build tools, run from the repository root in PowerShell.

```powershell
cd windows
.\scripts\build.cmd
```

The batch file works without PowerShell scripts. It selects the host architecture and writes a self-contained build to `windows/dist/win-x64/` or `windows/dist/win-arm64/`. Keep the whole folder together. See the [Windows build guide](windows/README.md) for prerequisites and hardware checks.

## Development

The [macOS](.github/workflows/macos.yml) and [Windows](.github/workflows/windows-w1.yml) GitHub Actions workflows run manually. They check the builds without publishing a release. Playback tests require an interactive desktop.

The [original Electron project](legacy/electron/) is preserved for reference and migration. Its former GitHub Actions workflow is archived alongside it. The native apps do not use Electron. On macOS, select the same media folder and choose **Import Watch History…** in the sidebar menu to copy missing positions from the old player. The import leaves the original files unchanged.
