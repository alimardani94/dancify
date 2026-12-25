# Dancify

3D dancers who live on your Mac desktop and dance to whatever music is playing.

![The gallery](docs/gallery.png)

![Some of the dancers](docs/dancers.png)

Pick a dancer up and move them anywhere, or let go near the top of the screen: they fall, get back up and carry on dancing. Built with Swift, SwiftUI and SceneKit, with no third-party code.

## Features

- **Dances to your music.** Listens to the Mac's sound output, so it works with any player. It follows the beat, tempo, drums and mood, and notices drops and quiet passages.
- **20 dancers.** 17 characters modelled in code, and three realistic people.
- **30 moves**, from salsa, disco and the moonwalk to dabke, baba karam and bandari.
- **Arabic and Persian rhythms.** Recognises maqsum, baladi, saidi and the Persian 6/8, and switches to matching moves.
- **Your own dancers.** Add a rigged 3D person, or a recorded dance for everyone to perform.
- **Out of your way.** Switch to another app and they walk to the bottom corners and shrink. Back on the desktop, they return to their spots.
- **A life without music.** They fetch a chair and sit, yawn, stretch, or pick a fight with a neighbour.

## Requirements

macOS 14.4 or later, on an Apple silicon or Intel Mac.

## Install

1. Download `Dancify-1.1.dmg` from the [latest release](https://github.com/alimardani94/dancify/releases/latest).
2. Open it and drag **Dancify** to **Applications**.
3. Open Dancify. The app isn't notarised by Apple, so macOS blocks it the first time. Go to **System Settings → Privacy & Security**, scroll down to the message about Dancify, and click **Open Anyway**.

The first time, macOS also asks for permission to record system audio. Dancify needs it to hear your music. The sound is analysed live, and is never saved or sent anywhere. If you said no, turn it on under **System Settings → Privacy & Security → Screen & System Audio Recording**.

Dancify has no Dock icon. Look for the dancing figure in the menu bar.

## Build it yourself

You need Xcode with Swift 6 (developed with Xcode 27.3).

```bash
git clone git@github.com:alimardani94/dancify.git
cd dancify
./build.sh Release
open build/Build/Products/Release/Dancify.app
```

Or open `Dancify.xcodeproj` in Xcode and press Run.

## Playing with the dancers

| Do this | What happens |
| --- | --- |
| Drag | They go limp and swing from wherever you hold them |
| Let go in the air | They fall, then get back up |
| Click | They react to the poke |
| Double-click | High five |
| Stroke their head | They lean into it |
| Wave the pointer near them | They wave back |
| Scroll or Option-drag | Turns them round |
| Right-click | Ask for a move, a bow, a seat, or a fight |
| ⌃⌥D | Hides or shows everyone, from any app |

**How to Play**, the question mark in the gallery, shows this list in the app. **Line Up and Dance Together**, in the menu bar and under **Everyone** in the gallery, puts everyone in a row doing the same routine.

## Settings

Dance style and size are at the bottom of the gallery. For everything else, open Settings from the gear button or the menu bar (⌘,):

- the size of the dancers, and whether they stay in front of windows
- when they dance, and in which style: matched to the music, pop and club, Arabic, or Persian
- whether they all dance the same routine
- gravity, and extra-smooth dancing
- moving to the corners while you work in another app, or hiding in full-screen apps
- pausing when the battery is below 15%
- opening at login

## Adding your own dancers

Click **Add** in the gallery, or drop a file onto it.

- **Formats:** `.glb`, Collada (`.dae`) and USD (`.usdz`, `.usdc`, `.usda`), or a folder, `.zip` or `.rar` with one inside.
- **People** need a human skeleton with skin weights. [Mixamo](https://www.mixamo.com) characters downloaded as Collada work well.
- **Recorded dances** are files with an animated skeleton. Everyone can perform them.
- **FBX isn't supported.** Convert it to `.glb` first, for example in Blender.

Files are copied to `~/Library/Application Support/Dancify`, so the originals can be moved or deleted.

## How it works

| Folder | What's inside |
| --- | --- |
| `Dancify/Audio` | System audio tap, beat and tempo tracking, mood, and rhythm style |
| `Dancify/Dance` | The moves, choosing between them, fights and other pastimes |
| `Dancify/Character` | The characters modelled in code, skeleton, and hair |
| `Dancify/Models` | Loading models, fitting them to the dancers' skeleton, and recorded dances |
| `Dancify/Stage` | The transparent windows, falling, dragging and gestures |
| `Dancify/UI`, `Dancify/App` | The gallery, settings, menu bar and app setup |

Each move is a function from the beat to a pose, so everything stays on the beat at any tempo.

### Tests

```bash
xcodebuild test -project Dancify.xcodeproj -scheme Dancify -destination 'platform=macOS'
```

### Developer tools

Debug builds can draw contact sheets of every character and move:

```bash
./build.sh Debug
build/Build/Products/Debug/Dancify.app/Contents/MacOS/Dancify --render-sheet ~/Desktop/sheets
```

## Known limits

- Style detection goes by rhythm alone. It has been tested on generated drum patterns, not on a collection of real songs, so expect some wrong guesses. You can always choose the style in Settings.
- The app isn't notarised by Apple, so the first launch needs the extra step under [Install](#install).

## 3D model credits

The models in `Dancify/Cast` were made by other people and aren't covered by any licence for this code.

| Dancer | Source | Licence |
| --- | --- | --- |
| Officer Reed | "High-Quality Female Character Model Rigged", CGTrader | Listed as Royalty Free (no AI) |
| Elara | "Elara 4K Rigged" | Not confirmed |
| Nima | "Nima 4K Rigged" | Not confirmed |

Officer Reed's hair was made for this project and isn't part of the original model.

Check these licences before making this repository public or sharing the app. Royalty-free licences often don't allow passing on the model files themselves.
