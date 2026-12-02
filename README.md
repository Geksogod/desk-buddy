<p align="center">
  <img src="docs/media/banner.jpg" alt="Desk Buddy: a tiny 3D friend that lives on your Mac" width="100%">
</p>

<p align="center">
  <a href="https://github.com/Geksogod/desk-buddy/releases/latest"><img alt="Download for macOS" src="https://img.shields.io/badge/download-macOS-7C6CF2?style=for-the-badge&logo=apple&logoColor=white"></a>
</p>

<p align="center">
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-2B2D5A">
  <img alt="Apple silicon and Intel" src="https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-2B2D5A">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SceneKit-F05138?logo=swift&logoColor=white">
  <img alt="Blender" src="https://img.shields.io/badge/Blender-Cycles-E87D0D?logo=blender&logoColor=white">
  <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-none-5BB98C">
  <a href="https://github.com/Geksogod/desk-buddy/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/Geksogod/desk-buddy/actions/workflows/ci.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="Code: MIT" src="https://img.shields.io/badge/code-MIT-6F7BF7"></a>
</p>

**Desk Buddy** is a small 3D character that lives on your Mac, above all your windows. It walks along the bottom of the
screen and the tops of your windows, jumps, flies to your other screen on its little ear-wings, follows your pointer
with its eyes, keeps you company while you focus, and curls up for a nap when you step away.

It is not a video loop. Every move is worked out live, at your display's refresh rate, so it reacts the instant you
touch it, and it never does quite the same thing twice.

## Meet your buddy

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/media/hello.gif" alt="Waving hello and giggling" width="100%"><br><b>Says hi</b></td>
    <td align="center" width="33%"><img src="docs/media/walk.gif" alt="A bouncy walk, then a curious head tilt" width="100%"><br><b>Struts around your desktop</b></td>
    <td align="center" width="33%"><img src="docs/media/jump.gif" alt="A star jump and a soft landing" width="100%"><br><b>Jumps onto your windows</b></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/media/hold.gif" alt="Reaching up for a file, catching it and hugging it" width="100%"><br><b>Holds the files you give it</b></td>
    <td align="center"><img src="docs/media/fall.gif" alt="Thrown, landing on its side with dizzy stars, getting back up" width="100%"><br><b>Falls over… and gets back up</b></td>
    <td align="center"><img src="docs/media/focus.gif" alt="Typing on a little laptop, glancing up and smiling" width="100%"><br><b>Focuses with you</b></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/media/pet.gif" alt="Blushing with hearts while being petted" width="100%"><br><b>Loves a pat on the head</b></td>
    <td align="center"><img src="docs/media/sleep.gif" alt="Curled up asleep with a nose bubble and floating Zs" width="100%"><br><b>Naps when you're away</b></td>
    <td align="center"><img src="docs/media/party.gif" alt="Confetti, a spin and happy bounces" width="100%"><br><b>Celebrates your wins</b></td>
  </tr>
</table>

## What it does

**🫧 It's alive**
- A mind of its own: it wanders, picks a window to visit, glances where it's going and then goes. Far-off places are
  flown to; nowhere is it ever teleported.
- Never the same twice: several styles for everything it does (a bouncy walk or a tired shuffle, legs swinging or
  knees hugged while sitting), every gesture done with either hand, a little bigger or smaller, quicker or slower.
- Never quite still: a slow, never-repeating sway, little fidgets, ears that flick and perk up or droop with its mood,
  eyes that dart and meet yours.
- Knows your day: groggy in the morning, lively in the afternoon, tired at night. It knows the weather outside too:
  raindrops on its head, snowflakes, rosy cheeks in the cold, fanning itself in the heat.

**🫶 It's playful**
- Click it to make it giggle, twice to make it hop, three times for a celebration. Stroke its head to pet it.
- Pick it up and it dangles from your pointer. Fling it and it tumbles, bounces off the screen edges, lands on its
  side, sees stars, and gets back up.
- It stands on your windows and rides along when you move them; hide one and down it goes.

**✅ It's helpful**
- Focus sessions of 25 or 50 minutes: it sits down with its laptop and types along with you, then celebrates and leads
  a short workout break.
- Today's progress, a nudge to stretch after 50 minutes without a pause, and a menu-bar icon for everything.
- A pocket for your files: drop files on it, carry them around, drag them out wherever you need them.

All of it in detail: **[Features](docs/FEATURES.md)**.

## Install

1. Download **Desk-Buddy.zip** from the [latest release](https://github.com/Geksogod/desk-buddy/releases/latest) and unzip it.
2. Move **Desk Buddy.app** to your Applications folder.
3. The app is not notarized yet, so the first time, **right-click it and choose Open**, then Open again.
   (Or run `xattr -dr com.apple.quarantine "/Applications/Desk Buddy.app"`.)

Desk Buddy needs macOS 14 Sonoma or later, on Apple silicon or Intel. It asks for no permissions.
Right-click it, or click the smiling face in the menu bar, for everything else, including **Launch at Login**.

### Build it yourself

All you need are the Xcode command line tools (`xcode-select --install`). No Xcode project, no packages.

```bash
git clone https://github.com/Geksogod/desk-buddy.git
cd desk-buddy
./build.sh        # builds a universal app, installs it to ~/Applications and starts it
```

## How it's made

<table>
  <tr>
    <td width="50%"><img src="Art/character-sheet.png" alt="The concept sheet the character was built from"></td>
    <td width="50%">
      <b>The look comes from Blender, the life from code.</b><br><br>
      The character started as a concept sheet. In Blender, Python scripts build it from soft shapes melted together
      (signed distance fields turned into one smooth, skinned mesh), then dress it in its scarf and pouch.<br><br>
      For the app, every material is rendered once by Cycles as a lit ball, a <i>matcap</i>. At run time SceneKit shades
      each surface by looking up its facing direction in that ball, so the live character keeps the studio lighting in
      every pose, at a fraction of the cost.<br><br>
      Everything else is code: activities blend into each other, gestures and springy reactions are laid on top, and
      the tuft, ears and scarf trail behind every move.
    </td>
  </tr>
</table>

```mermaid
flowchart LR
    A["Concept art"] --> B["Blender + Python<br/>soft shapes, skeleton,<br/>face, outfit, props"]
    B --> C["export_assets.py<br/>meshes, bones,<br/>baked shadows,<br/>Cycles matcaps"]
    C --> D["SceneKit<br/>matcap shading<br/>in any pose"]
    D --> E["Procedural animation<br/>at your display's<br/>refresh rate"]
```

### Architecture

Plain Swift and AppKit, built with `swiftc`, organised as Model, View, Presenter and Coordinator:

```mermaid
flowchart TD
    C["AppCoordinator<br/><i>wires everything</i>"] --> P["BuddyPresenter<br/><i>runs every frame</i>"]
    P --> M["BuddyModel<br/><i>focus timer, the day</i>"]
    P --> B["BuddyBrain<br/><i>mind and physics</i>"]
    P --> V["BuddyStageView + BuddyPoser<br/><i>3D figure, poses, gestures</i>"]
    S["Services<br/><i>screens, windows, input,<br/>weather, settings</i>"] --> P
```

| Folder | What lives there |
| --- | --- |
| [`Sources/Model`](Sources/Model) | The focus timer and the buddy's mind and physics: surfaces, decisions, walking, jumping, flying, falling, mood. No UI types. |
| [`Sources/View`](Sources/View) | The 3D figure, the poser, activity poses, gestures, idle life, effects, the floating window and drag and drop. |
| [`Sources/Presenter`](Sources/Presenter) | Feeds the brain with the world and your input every frame and hands the body to the view. |
| [`Sources/Services`](Sources/Services) | Screens and window tops, pointer and idle time, weather, settings, login item, sound. |
| [`Sources/App`](Sources/App) | The coordinator and the off-screen probe that renders the animations above. |
| [`Blender`](Blender) | The character, built in Python, and the exporter. |
| [`tests`](tests) | Scenario tests for the brain: physics, behaviour, and a hunt for anything that would make it jump in place. |

## Privacy

- No accounts, no analytics, no tracking.
- To find its way around it reads the **positions** of windows on screen (not their titles or contents), where your
  pointer is, and **how long ago** you last typed or moved the mouse (never what you typed).
- The only network request: the weather from [Open-Meteo](https://open-meteo.com) every 30 minutes, for the main city
  of your Mac's time zone. No location permission, nothing else leaves your Mac.

## Development

```bash
./build.sh --dev          # quick build for this Mac only
tests/run.sh              # behaviour and physics scenarios
DB_SCENE_OUT=/tmp/scene DB_SCENE=variety "build/Desk Buddy.app/Contents/MacOS/DeskBuddy"   # render poses off screen
```

The off-screen probe, the live trace, all debug switches and how the README animations are made:
**[Development](docs/DEVELOPMENT.md)**. Want to help? Read **[Contributing](CONTRIBUTING.md)**.

## License

The code is released under the [MIT License](LICENSE).
The Desk Buddy character (its name, look and artwork, and its 3D model and materials) is not: it stays © its author,
all rights reserved. See [ART-LICENSE.md](ART-LICENSE.md).

<p align="center"><img src="docs/media/icon.png" width="72" alt="Desk Buddy icon"><br><sub>Made with care for the little things on your desk.</sub></p>
