# Dancify

3D dancers who live on your Mac desktop and dance to whatever music is playing.

![The gallery](docs/gallery.png)

![Some of the dancers](docs/dancers.png)

Pick a dancer up and move them anywhere, or let go near the top of the screen: they fall, get back up and carry on dancing. Built with Swift, SwiftUI and SceneKit, with no third-party code.

## Features

- **Dances to your music.** Listens to the Mac's sound output, so it works with any player. It follows the beat, tempo, drums and mood, and notices drops and quiet passages.
- **20 dancers.** 17 characters modelled in code come with the app. Three realistic people, Officer Vance, Bride and Rani, are one click away in the gallery.
- **71 moves in 15 styles:** pop and club, hip-hop, breakdancing, popping, locking and krump, disco and retro, K-pop, Afrobeats, Latin, swing and Lindy Hop, flamenco, Bollywood, classical Indian, folk, Arabic and Persian.
- **The splits and a pole.** They slide all the way down into the splits, sideways and front to back. Now and then a pole comes up out of the floor for a whole routine: Chair Spin, Fireman Spin, a climb, a Pole Sit, hanging upside down by the knees, and splits on the floor. A second one is mostly upside down: Martini Spin, Straddle Spin, Invert, Outside Leg Hang, Inverted Crucifix, and the Superman.
- **Recognises rhythms.** It picks out Arabic (maqsum, baladi, saidi), the Persian 6/8, reggaeton and swing by itself, and switches to matching moves. Choose any other style yourself.
- **Dancers from photos (experimental).** Turn a photo of yourself into a 3D dancer, with your own OpenAI key.
- **Your own dancers.** Add a rigged 3D person, or a recorded dance for everyone to perform.
- **A wardrobe.** Give the dancers you added another name, a favourite move, and new outfits drawn by AI. Switch between outfits whenever you like.
- **Share them.** Send a dancer to a friend with all their outfits, or export the 3D model.
- **Clips.** Film any dancer as a video, a GIF or a picture, in front of a synthwave sunset, under a mirror ball, or with no background at all.
- **Party Lights.** Coloured lights and a glowing floor that pump with the drums, and confetti when the drop comes.
- **They tell you when something needs you.** When a Claude Code or Codex session on your Mac waits for your permission or finishes a longer task, a dancer knocks on the screen and says so. They can also watch the apps that matter to you, such as Mail or Slack, for new messages. All of it is off until you turn it on.
- **They remind you of meetings.** A dancer knocks on the screen five minutes before anything in your calendar, and again when it starts. One click joins the call. Off until you turn it on.
- **A focus timer.** Start it from the menu bar. The dancers keep quiet while you work, then knock when it's time for a break and dance through it.
- **They notice the day.** Sleepy late at night, pleased when you plug in the charger, and in a hat on special days.
- **Out of your way, if you like.** Turn on *Move to the corners* in Settings, and when you switch to another app they walk to the bottom corners and shrink. Back on the desktop, they return to their spots.
- **They dance without music too.** When it’s quiet, one of them calls “Let’s start dancing!” now and then, and everybody joins in. Ask for it yourself with a right-click, or turn it off in Settings.
- **A life without music.** They nap, juggle, drink coffee, do push-ups, meditate, or knock on your screen. Neighbours chat, fight, scare each other, blow kisses, or take each other by the hands and spin around.
- **They mind each other.** Bump one dancer into another and they back off with their hands up. Put them down gently next to each other and they spin around together.
- **They land on each other.** Drop a dancer on somebody who is doing push-ups or napping and they sit on their back. Drop them on somebody standing and they end up on their shoulders. They stay there until the one below gets up or you ask them down.
- **Throws have consequences.** Throw a dancer too hard and they end up with a bandaged head, arm or leg. They limp and sit out the dancing until they feel better, in about half a minute at most.
- **They climb your desktop.** Turn on *Climb onto files and folders* in Settings, and they climb up your icons, sit on top with their legs dangling, and hop down again.

## Requirements

macOS 14.4 or later, on an Apple silicon or Intel Mac.

## Install

1. Download `Dancify-2.0.dmg` from the [latest release](https://github.com/alimardani94/dancify/releases/latest).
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
| Drag | They swing from wherever you hold them |
| Drag an arm or a leg | It follows the pointer while they balance on the other foot; pull further and they come along. Lifted high by a leg, they slowly tip over and hang head down |
| Let go in the air | They fall, then get back up |
| Throw them hard | They get hurt, and need a while to recover |
| Carry one into another | The other backs off, hands up |
| Put one down gently after that | The two spin around together |
| Drop one on top of another | They land on the shoulders, or on the back of somebody doing push-ups or napping, and stay there |
| Click | They react to where you clicked: the top of the head, face, shoulder, arm, hand, chest, belly, waist, back, hips, thigh, knee and foot each get their own answer |
| Double-click | High five |
| Stroke their head | They lean into it |
| Wave the pointer near them | They wave back |
| Scroll or Option-drag | Turns them round |
| Right-click | Ask for a move, a pastime such as a nap or juggling, or something with a neighbour: a fight, a scare, a chat, a blown kiss or a spin. Also changes their outfit and makes a clip |
| ⌃⌥D | Hides or shows everyone, from any app |

**How to Play**, the question mark in the gallery, shows this list in the app. **Line Up and Dance Together**, in the menu bar and under **Everyone** in the gallery, puts everyone in a row doing the same routine.

## Settings

Dance style and size are at the bottom of the gallery. For everything else, open Settings from the gear button or the menu bar (⌘,):

- the size of the dancers, and whether they stay in front of windows
- when they dance, whether they also dance without music now and then, and in which style: matched to the music, or one of the 15 styles
- whether they all dance the same routine
- gravity, and extra-smooth dancing, which uses more power
- climbing onto files and folders (off until you turn it on)
- what the dancers tell you about: Claude Code, Codex, apps you choose, and meetings
- how long the focus timer runs, and the break after it
- whether they notice the time of day
- moving to the corners while you work in another app (off until you turn it on), or hiding in full-screen apps
- pausing when the battery is below 15%
- opening at login
- looking for new versions

## Officer Vance, Bride and Rani

These three aren't part of the app, which keeps it small. Click their card in the gallery and Dancify downloads them from this repository, checks that the file is the right one, and brings them to your desktop. Click again while it is downloading to stop.

| Dancer | Download |
| --- | --- |
| Officer Vance | 15 MB |
| Bride | 45 MB |
| Rani | 59 MB |

They are kept in `~/Library/Application Support/Dancify/Cast`, so this happens only once. To free the space, point at the card, click **…** and choose **Remove Download**. If you had Officer Reed from an earlier version, that is Officer Vance now, and needs downloading once.

## Adding your own dancers

Click **Add** in the gallery, or drop a file onto it.

- **From a friend:** a `.dancer` file. Double-clicking it in the Finder works too.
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

## New outfits

Point at a dancer you added, click **…** and choose **Edit and Change Clothes…**. Pick an idea such as *Disco Night*, or describe the clothes yourself, and click **Make Outfit**.

This works like making a dancer from a photo, with the same OpenAI key: three drawings, billed to your OpenAI account, and a new body built on your Mac. It takes a few minutes. Each outfit is kept next to the original, which never changes. Deleting an outfit moves it to the Trash.

- **Pictures of the dancer go to OpenAI**: their drawings, or if they have none, pictures Dancify takes of them. Only do this with yourself, or with adults who agreed to it.
- **The clothes are always ordinary, complete ones.** Dancify asks for nothing see-through or revealing.
- **The face stays the same.** Only the clothes and body come from the new drawings; the dancer keeps their own head and hair, and gets a hat on top if you ask for one. New glasses, make-up or hairstyles don't show.
- **Officer Vance, Bride and Rani** have no wardrobe and can't be shared. The licence of one rules out AI, and those of the others aren't confirmed.

## Sharing dancers and clips

- **Share…** sends a `.dancer` file over AirDrop, Messages or Mail. It holds the 3D models, pictures, name and favourite move. Your photos, the drawings and your key stay on your Mac. The other person needs Dancify too.
- **Export** saves the same file, or the 3D model for apps such as Blender.
- **Make a Clip…** films any dancer for 4, 8 or 15 seconds, tall for stories or square. Videos follow the tempo of what is playing and have no sound, so you can put your own song under them.

A dancer made from a photo looks like the person in it. Ask them before you pass it on.

## When something needs you

Open Settings and look under **Tell Me When Something Needs Me**. A dancer you can see gets a speech bubble, and a click on it brings the right app to the front. With nobody in sight, the bubble appears in the corner of the screen.

- **Claude Code:** a session needs your permission, has a question or a plan for you, had to stop, or finished a task that took longer than 20 seconds. This adds hooks to `~/.claude/settings.json`, next to anything already in there. The first time, a copy of the old file is kept beside it.
- **Codex:** a session needs your approval, or finished a task that took longer than 20 seconds. This adds hooks to `~/.codex/hooks.json`. Codex runs them only after you trust them: type `/hooks` in Codex, or look under Hooks in the settings of its app.
- **Other apps:** the number on an app's icon in the Dock went up. Dancify sees that number and nothing else. Apps that show no number can't be watched.

- **Meetings:** five minutes before anything in the Mac's Calendar app, and again when it starts. A click opens the call if there is a link to one in the invitation (Zoom, Google Meet, Teams, Webex, FaceTime, Whereby or Jitsi), and Calendar if not. All-day events and invitations you declined are left out. For a Google or Outlook calendar, first add the account under **System Settings → Internet Accounts**. macOS asks whether Dancify may see your calendar. After an update it may ask again, and if it keeps the calendar closed, a dancer tells you.

Turning a switch off takes its hooks out again. The hooks leave a short note in Dancify's own folder, which is read once and deleted. Nothing leaves your Mac. Sessions in the cloud can't be followed, because neither Claude Code nor Codex runs these hooks there.

## The focus timer

Choose **Focus for 25 Minutes** in the menu bar, or press the timer button in the gallery. The time left is shown next to the icon.

- **While you work**, the dancers sit, nap, meditate or drink coffee, even with music on. News from other apps waits. Meetings, Claude Code and Codex still get through.
- **When the time is up**, somebody knocks, and they dance through your break. When that is over they knock again, and a click starts the next round.

Both lengths can be changed in Settings. If the Mac sleeps through the end, the timer stops quietly.

## New versions

Once a day, Dancify asks GitHub whether there is a newer version, and a dancer tells you if so. It sends nothing about you or your Mac beyond what any visit to GitHub does, and never installs anything by itself. Turn it off in Settings under **Look for new versions**.

## How it works

| Folder | What's inside |
| --- | --- |
| `Dancify/Audio` | System audio tap, beat and tempo tracking, mood, and rhythm style |
| `Dancify/Dance` | The moves, choosing between them, fights and other pastimes |
| `Dancify/Character` | The characters modelled in code, skeleton, and hair |
| `Dancify/Create` | Making a dancer from photos and new outfits: the OpenAI client, the prompts, and the 3D body |
| `Dancify/Clip` | Filming a dancer: the backgrounds, and writing videos, GIFs and pictures |
| `Dancify/Models` | Downloading people from GitHub, loading models, fitting them to the dancers' skeleton, `.dancer` files, and recorded dances |
| `Dancify/Stage` | The transparent windows, drawing, falling, landing on each other, dragging, gestures and party lights |
| `Dancify/Day` | The focus timer, meetings, new versions, and what day it is |
| `Dancify/News` | Following Claude Code, Codex and other apps, and the speech bubble |
| `Dancify/UI`, `Dancify/App` | The gallery, settings, menu bar and app setup |
| `Dancify/Cast` | The gallery pictures of the people who are downloaded |
| `Dancers` | Their 3D files. Not part of the build: the app downloads them from here |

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

Add `--everybody` to include the people who are downloaded, straight from `Dancers`.

### Adding a dancer to download

1. Run `swift tools/pack-dancer.swift Some.dancer Dancers/cast-some.glb`, which also makes oversized textures smaller. Put a 512 × 512 picture with the same name in `Dancify/Cast`. `--portraits <folder> --everybody` can draw the picture.
2. Add them to `CharacterSpec.realistic`, and the size and SHA-256 it printed to `CastFile.all`.
3. Push the file to `main` before you release the app.

Never change or remove a file that is already there. Versions of Dancify that people have installed look for exactly that one, so give a new file a new name.

### Changing the logo

[`tools/logo.swift`](tools/logo.swift) is the source of the logo. It draws every size of the app icon and the figure in the menu bar, straight into the asset catalog:

```bash
swift tools/logo.swift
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

The models in `Dancers` were made by other people and aren't covered by any licence for this code.

| Dancer | Source | Licence |
| --- | --- | --- |
| Officer Vance | "High-Quality Female Character Model Rigged", CGTrader | Listed as Royalty Free (no AI) |
| Bride | "White Wedding Dress" | Not confirmed |
| Rani | "Rani Flow" | Not confirmed |

Officer Vance's hair was made for this project and isn't part of the original model.

Check these licences before making this repository public or sharing the app. Royalty-free licences often don't allow passing on the model files themselves.
