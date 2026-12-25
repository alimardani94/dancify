# Dancify

3D dancers who live on your Mac desktop and dance to whatever music is playing.

![The gallery](docs/gallery.png)

![Some of the dancers](docs/dancers.png)

Pick a dancer up and move them anywhere, or let go near the top of the screen: they fall, get back up and carry on dancing. Built with Swift, SwiftUI and SceneKit, with no third-party code.

## Features

- **Dances to your music.** Listens to the Mac's sound output, so it works with any player. It follows the beat, tempo, drums and mood, and notices drops and quiet passages.
- **19 dancers.** 17 characters modelled in code, and two realistic people.
- **67 moves in 15 styles:** pop and club, hip-hop, breakdancing, popping, locking and krump, disco and retro, K-pop, Afrobeats, Latin, swing and Lindy Hop, flamenco, Bollywood, classical Indian, folk, Arabic and Persian.
- **Recognises rhythms.** It picks out Arabic (maqsum, baladi, saidi), the Persian 6/8, reggaeton and swing by itself, and switches to matching moves. Choose any other style yourself.
- **Dancers from photos (experimental).** Turn a photo of yourself into a 3D dancer, with your own OpenAI key.
- **Your own dancers.** Add a rigged 3D person, or a recorded dance for everyone to perform.
- **Out of your way, if you like.** Turn on *Move to the corners* in Settings, and when you switch to another app they walk to the bottom corners and shrink. Back on the desktop, they return to their spots.
- **A life without music.** They nap, juggle, drink coffee, take selfies, do push-ups, meditate, or knock on your screen. Neighbours chat, fight, scare each other, blow kisses, or take each other by the hands and spin around.
- **They mind each other.** Bump one dancer into another and they back off with their hands up. Put them down gently next to each other and they spin around together.
- **Throws have consequences.** Throw a dancer too hard and they end up with a bandaged head, arm or leg. They limp and sit out the dancing until they feel better, in about half a minute at most.
- **They climb your desktop.** Turn on *Climb onto files and folders* in Settings, and they climb up your icons, sit on top with their legs dangling, and hop down again.

## Requirements

macOS 14.4 or later, on an Apple silicon or Intel Mac.

## Install

1. Download `Dancify-1.3.dmg` from the [latest release](https://github.com/alimardani94/dancify/releases/latest).
2. Open it and drag **Dancify** to **Applications**.
3. Open Dancify. The app isn't notarised by Apple, so macOS blocks it the first time. Go to **System Settings → Privacy & Security**, scroll down to the message about Dancify, and click **Open Anyway**.

The first time, macOS also asks for permission to record system audio. Dancify needs it to hear your music. The sound is analysed live, and is never saved or sent anywhere. If you said no, turn it on under **System Settings → Privacy & Security → Screen & System Audio Recording**.

If you turn on climbing, macOS asks whether Dancify may control Finder. It only asks Finder where the icons are. It never opens, moves or reads your files.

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
| Throw them hard | They get hurt, and need a while to recover |
| Carry one into another | The other backs off, hands up |
| Put one down gently after that | The two spin around together |
| Click | They react to the poke |
| Double-click | High five |
| Stroke their head | They lean into it |
| Wave the pointer near them | They wave back |
| Scroll or Option-drag | Turns them round |
| Right-click | Ask for a move, a pastime such as a nap or juggling, or something with a neighbour: a fight, a scare, a chat, a blown kiss or a spin |
| ⌃⌥D | Hides or shows everyone, from any app |

**How to Play**, the question mark in the gallery, shows this list in the app. **Line Up and Dance Together**, in the menu bar and under **Everyone** in the gallery, puts everyone in a row doing the same routine.

## Settings

Dance style and size are at the bottom of the gallery. For everything else, open Settings from the gear button or the menu bar (⌘,):

- the size of the dancers, and whether they stay in front of windows
- when they dance, and in which style: matched to the music, or one of the 15 styles
- whether they all dance the same routine
- gravity, and extra-smooth dancing
- climbing onto files and folders (off until you turn it on)
- moving to the corners while you work in another app (off until you turn it on), or hiding in full-screen apps
- pausing when the battery is below 15%
- opening at login

## Adding your own dancers

Click **Add** in the gallery, or drop a file onto it.

- **Formats:** `.glb`, Collada (`.dae`) and USD (`.usdz`, `.usdc`, `.usda`), or a folder, `.zip` or `.rar` with one inside.
- **People** need a human skeleton with skin weights. [Mixamo](https://www.mixamo.com) characters downloaded as Collada work well.
- **Recorded dances** are files with an animated skeleton. Everyone can perform them.
- **FBX isn't supported.** Convert it to `.glb` first, for example in Blender.

Files are copied to `~/Library/Application Support/Dancify`, so the originals can be moved or deleted.

## Making a dancer from a photo

Click **From a Photo** in the gallery, or drop a photo onto it. You can use up to four photos of the same person, and ask for changes such as other clothes.

You need an [OpenAI API key](https://platform.openai.com/api-keys) with credit on it. API use is billed by OpenAI and isn't part of a ChatGPT subscription. OpenAI may also ask you to [verify your organisation](https://help.openai.com/en/articles/10910291-api-organization-verification) before you can use its image models.

1. OpenAI's image model draws the person from the front, back and side in a T-pose. It can't make 3D files itself.
2. Dancify finds the joints, builds a closed 3D body from the outlines, paints the drawings onto it and attaches a skeleton. This happens on your Mac.

The result is a rigged `.glb` with Mixamo bone names, kept in `~/Library/Application Support/Dancify/Models`. If something fails, trying again reuses the drawings you already paid for, as long as the window's photos and settings stay the same.

- **Your key** is stored in the macOS Keychain and sent only to `api.openai.com`.
- **Your photos** go to OpenAI, without their location and other details. Only use photos of yourself, or of people who agreed to it.
- **What to expect:** the front looks best. Fingers are joined, faces don't move, and wide skirts or loose long hair can look stiff.

## How it works

| Folder | What's inside |
| --- | --- |
| `Dancify/Audio` | System audio tap, beat and tempo tracking, mood, and rhythm style |
| `Dancify/Dance` | The moves, choosing between them, fights and other pastimes |
| `Dancify/Character` | The characters modelled in code, skeleton, and hair |
| `Dancify/Create` | Making a dancer from photos: the OpenAI client, the prompt, and the 3D body |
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

### Making a release

```bash
./release.sh
```

This builds the app and packs it into `build/Dancify-<version>.dmg`, a window where Dancify is dragged onto Applications.

macOS opens a downloaded app without a warning only if it is signed with a Developer ID and notarised by Apple. That takes a paid [Apple Developer Program](https://developer.apple.com/programs/) membership. With one, create a *Developer ID Application* certificate in Xcode, save your notary login once with `xcrun notarytool store-credentials`, and run:

```bash
DANCIFY_IDENTITY="Developer ID Application: …" DANCIFY_NOTARY="<profile name>" ./release.sh
```

## Known limits

- Style detection goes by rhythm alone. It has been tested on generated drum patterns, not on a collection of real songs, so expect some wrong guesses. You can always choose the style yourself.
- Climbing works on the main display. Icons behind a window are left alone. If the desktop is sorted, only the column at the right edge is used, and with Stacks on there is nothing to climb.
- The app isn't notarised by Apple, so the first launch needs the extra step under [Install](#install).

## 3D model credits

The models in `Dancify/Cast` were made by other people and aren't covered by any licence for this code.

| Dancer | Source | Licence |
| --- | --- | --- |
| Officer Reed | "High-Quality Female Character Model Rigged", CGTrader | Listed as Royalty Free (no AI) |
| Elara | "Elara 4K Rigged" | Not confirmed |

Officer Reed's hair was made for this project and isn't part of the original model.

Check these licences before making this repository public or sharing the app. Royalty-free licences often don't allow passing on the model files themselves.
