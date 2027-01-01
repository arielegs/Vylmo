# Vylmo · M5 for macOS

Version 0.5.1 (build 10) for Apple Silicon. The local app is ad hoc signed.

## Installation and double-click playback

Open `dist/Vylmo-0.5.1-arm64.dmg` and drag Vylmo into Applications. A per-user installation in ~/Applications also works. Use the installed app when choosing a default. In **Vylmo → Settings → Open with Vylmo on double-click**, select MKV, MP4 or another type, then **Set as Default…**. Confirm in macOS. This setting applies to the selected content type, which may have several extensions. To switch back use Finder → Get Info → Open with → Change All.

The player declares 40 extensions in Info.plist. Finder, the library and the file picker use these declarations. See [registration results](../docs/verification/formats.txt) and [playback checks](../docs/verification/open-media.txt). Registration alone does not guarantee playback of every codec, encrypted track or DRM-protected file.

## Quick start

Run from the repository root with the Command Line Tools and Homebrew mpv installed.

```bash
cd macOS
./scripts/build.sh
open dist/Vylmo.app
```

Open **Vylmo → Settings…** (⌘,) to switch from English to Nederlands, choose System, Light or Dark appearance, and configure autoplay and resume. Vylmo updates its own labels immediately. macOS controls the language of system dialogs.

Choose a folder (⇧⌘O) or open one media file (⌘O). You can also drop a local file or a folder on the player. Finder can offer Vylmo under Open With. The app does not replace your default player. With a selection of several files Vylmo opens the first one.

The sidebar lists media files in natural order from one folder and its subfolders. The library refreshes every five seconds. The menu next to Choose Folder includes the last 20 files and an optional import from Local Video Player. Import reads config.json, progress.json and last_played.json under ~/Library/Application Support/Local-Video-Player and only fills missing positions for a matching folder. Test data was used for the import check.

Vylmo saves local progress every five seconds, on switching files and on normal exit. Completed files restart at the beginning. On launch the last readable selection opens paused, otherwise the bundled Evening Light demo plays. Right-click a sidebar item and choose **Show in Finder** to reveal the actual file, including the demo inside the app bundle. The audio and subtitle menus remember track choices where matching tracks are available.

| Action | Shortcut |
|---|---|
| Play or pause | Space or K |
| Back or forward 5 seconds | J or L, left or right arrow |
| Previous or next file | ⌘[ or ⌘] |
| Mute | M |
| Toggle subtitles | C |
| Full screen | F, ⌃⌘F or double-click the video |
| Toggle sidebar | ⌃⌘S |

In full screen, the title bar and playback controls fade out together without resizing the video after three seconds of playback without input. Move the pointer to bring them back.

Use the speed menu for 0.25× to 2× playback. Speed resets when opening a file. Scroll over the volume slider for 5% steps. Above 100% the slider turns red and audio may distort. The information popover includes decoder details and an SDR comparison for HDR sources.

The [M5 test report](M5-testverslag.md) covers the local installation and Finder checks.

## Developer notes in Dutch

## Opnieuw bouwen en testen

De release is gebouwd met de losse Command Line Tools, macOS-SDK 15.5 en Swift 6.1.2. Geen Xcode-project of Xcode-plug-in vereist. Het buildscript gebruikt de lokale Homebrew-installatie van mpv 0.42.0_1 met FFmpeg 9.1_1. Op deze Mac zijn de dependencies aanwezig. Installeer op een andere ontwikkelmachine zo nodig de losse Apple Command Line Tools en Homebrew mpv. De build neemt de lokaal beschikbare versies over.

Voer in de map met Package.swift de volgende commando’s uit. De grafische tests openen en sluiten eigen testvensters, dus voer ze na elkaar uit in een ingelogde Mac-sessie.

```bash
./scripts/package.sh
codesign --verify --deep --strict --verbose "dist/Vylmo.app"
./scripts/test-normal-launch.sh
swift Tests/Formats.swift
./scripts/test-open.sh
./scripts/test-launch.sh
./scripts/test-m3.sh
./scripts/reference.sh
./scripts/test-m2.sh
./scripts/test.sh
./scripts/test-ui.sh
./scripts/test-fullscreen.sh
```

- **package.sh** roept build.sh aan, maakt een DMG met Applications-koppeling, controleert de schijfkopie en de handtekening van de app en maakt een SHA-256-controlebestand. Alleen voor lokaal gebruik. Een volledige licentiecontrole en de bijbehorende broncode van afhankelijkheden zijn nog nodig voor publieke verspreiding.
- **test-open.sh** gebruikt FFmpeg en een geïsoleerde kopie met een eigen bundel-ID. Het script opent tien lokale bestanden via NSWorkspace en controleert het proces en de opgeslagen afspeeltijd. Geef optioneel een pad naar een geïnstalleerde Vylmo.app mee.
- **build.sh** bouwt met SwiftPM, maakt de bundel met Info.plist en pictogram, past de laadpaden aan en ondertekent alle libraries en de app ad hoc. De waarschuwingen van install_name_tool over handtekeningen verschijnen vóór het opnieuw ondertekenen.
- **test-normal-launch.sh** start de app drie keer via macOS zonder argumenten of gesimuleerde invoer. De test controleert of het venster op het scherm staat en de app vooraan staat. Elke ronde sluit alleen de eigen testinstantie.
- **test-launch.sh** opent de app via `open` met de 4K HDR-zelftest en controleert het actieve hoofdvenster, de decoder en de weergave.
- **test-m3.sh** maakt een aparte testapp met eigen voorkeuren en test de bibliotheek, import, voortgang, automatisch doorspelen en herstart. Zie [testresultaten](../docs/verification/m3.txt).
- **reference.sh** leest de vier neutrale meetvlakken uit HDR10.mp4 met AVFoundation en rekent de 10-bit videowaarden terug naar de luminantie van de bron volgens ST 2084.
- **test-m2.sh** controleert 4K HEVC in MKV en MP4, geforceerde SDR-weergave en 4K AV1. Voor één geval kun je bijvoorbeeld `./scripts/test-m2.sh hdr-mkv` uitvoeren. Een scherm zonder actieve EDR-ruimte kan de HDR-uitvoertest niet afronden. De test bewaakt ook vensterzichtbaarheid en signaleert een start van meer dan vijf seconden.
- **test.sh** herhaalt de 1080p-test met hardware en met geforceerde softwaredecodering, controleert de bundel en controleert met dyld of de speler bij normaal laden afhankelijk is van Homebrew.
- **test-ui.sh** bouwt een aparte testkopie en controleert de echte bediening. De test wisselt tussen Engels en Nederlands en controleert ook sneltoetsen, volledig scherm en spoorkeuze. Hij controleert het openen en annuleren van de bestandskiezer en laadt het tweede bestand rechtstreeks via het spelermodel. Vensterbeelden worden uitsluitend van het eigen testvenster gemaakt.
- **demo.sh** en **media.sh** zijn alleen nodig voor het opnieuw genereren van de meegeleverde testbestanden. Hiervoor is FFmpeg met libx264, libx265 en libsvtav1 nodig. De clips bevatten zelfgemaakte animatie of testpatronen en zachte testsignalen. Tests/Results wordt bij nieuwe metingen bijgewerkt.

## Pictogrammen

De build zet [het transparante macOS-pictogram](Resources/Icon.png) om naar Player.icns en neemt het op in de ondertekende app. De [Windows-map](../windows/README.md) bevat het afzonderlijke origineel en een ICO met tien resoluties.

## Beeldketen en beperkingen

libmpv gebruikt voor zijn macOS-renderinterface een OpenGL-context. De app deelt een 16-bits floatbeeld via IOSurface met Metal. De Metal-kernel wordt tijdens het starten via de systeembibliotheek gecompileerd. Bij PQ voert de kernel ST 2084-decodering en een kleurconversie uit, met 203 cd/m² als referentiewit. Hooglichten worden afhankelijk van de beschikbare schermruimte gecomprimeerd. De CAMetalLayer gebruikt RGBA16Float en extended linear sRGB. De test leest alleen op meetmomenten pixels uit het uiteindelijke Metal-beeld terug. De gewone weergave doet die uitlezing niet.

Apple heeft OpenGL verouderd verklaard. De publieke [libmpv-renderinterface van 0.42](https://github.com/mpv-player/mpv/blob/v0.42.0/include/mpv/render.h) heeft geen rechtstreekse Metal-ingang. De gedeelde framebuffer en de GL-synchronisatie verdienen langdurige prestatie- en energietests. [Apple over EDR en HDR-video](https://developer.apple.com/videos/play/wwdc2022/110565/) en [mpv over decoder- en kleurinstellingen](https://mpv.io/manual/stable/) beschrijven de gebruikte concepten.

De app reageert op slaap- en ontwaakmeldingen van NSWorkspace. Hij bewaart de tijd en de afspeelstatus en heropent de video bij ontwaken met dezelfde spoorkeuze. De test simuleert deze meldingen uitsluitend binnen de testapp. De fysieke slaapstand, vergrendeling, externe schermwissels en langdurig gebruik zijn nog niet gevalideerd. Er is geen fysieke lichtmeting gedaan. De geluidscontrole betreft de actieve codec, CoreAudio en de tijdlijn. Dolby Vision, HDR10+, HLG en 4K60 vallen buiten de hier gemeten gevallen.

De originele Electron-data zijn niet gewijzigd. De app heeft geen Developer ID of notarization. Controleer vóór verspreiding de licenties en broncodeverplichtingen van alle meegeleverde libraries, waaronder [mpv](https://github.com/mpv-player/mpv/blob/v0.42.0/Copyright) en [FFmpeg](https://ffmpeg.org/legal.html).

Bekijk het [eerdere M2-testrapport](M2-testverslag.md) voor de meetresultaten.
