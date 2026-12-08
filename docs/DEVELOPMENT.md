# Development

← Back to the [README](../README.md).

## Build

- `./build.sh` compiles with `swiftc` (no Xcode project), installs to `~/Applications/Desk Buddy.app` and starts it.
  `--no-install` builds only (`build/Desk Buddy.app`, universal); `--dev` builds for this Mac's processor only.
- Re-export the character after changing it in Blender (about 2 minutes; `--skip-matcaps` skips the material balls, `--matcaps food,foodGloss` renders
  only those):

  ```bash
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python Blender/export_assets.py -- --out Resources/Buddy
  ```

## Tests

`tests/run.sh` compiles the model with the scenario tests and runs them. They cover throwing and bouncing, riding and
falling off windows, roaming, petting and clicks, moving between screens, sleep and focus modes, holding files, the time
of day, falls and getting up, meal times and menus, its wants (finding things and packing them in its backpack, coming to
the pointer to knock, sulking and being won back, seeing projects through), and a half-hour simulation of a misbehaving desktop (windows moved, resized and hidden,
the Dock showing and hiding) that fails on any frame in which the buddy would jump from place to place.

## Off-screen probe

Plays a scripted scene through the real poser and saves frames, so motion can be checked without a window:

```bash
./build.sh --dev
DB_SCENE_OUT=/tmp/scene DB_SCENE=tour "build/Desk Buddy.app/Contents/MacOS/DeskBuddy"
```

| `DB_SCENE` | Shows |
| --- | --- |
| `tour` | every activity |
| `gestures` | the classic gestures |
| `variety` | every style of standing, sitting, walking, jumping, carrying, flying and napping, and the newer gestures |
| `look` | looking around |
| `fly` | flying |
| `hold` | holding files (the files in `DB_HOLD`) |
| `mood` | tiredness and weather |
| `fall` | falls and getting up |
| `fairy` | the forest fairy: its gestures, flying on its wings, a jump, dangling, celebrating and sleeping |
| `bellplume` | Bellplume: its gestures, walking, flying on its twin tails, a jump, dangling, sitting, working, celebrating and sleeping |
| `dragon` | The Dragon Prince: its gestures, thinking, walking, flying on its wings, a jump, sitting, working, celebrating and sleeping |
| `meals` | every dish of every outfit, held and being eaten |
| `meal-long` | a long meal of each kind (45 s): rounds of bites with rests between |
| `life` | knocking, huffing, sulking, picking up a find, carrying it, packing it in the backpack, looking through the backpack (in each outfit), sighing, hungry, and painting, a tower and reading from start to finish |
| `paintings` | every subject in every style on one sheet (`all.png`: a row per subject, a column per style), a showcase of the twenty subjects (`showcase.png`, the picture in the features), and a few full-size paintings |
| `show-…` | the README animations: `show-hello`, `show-walk`, `show-jump`, `show-fall`, `show-hold`, `show-focus`, `show-sleep`, `show-pet`, `show-party` (25 frames a second) |

`DB_SCENE_SIZE=720` sets the picture size in pixels (480 by default). `DB_PROBE_POINTS=1` also prints, for every shot,
where the hands and the head are and how near each is to the camera, to check what is drawn in front of what (a hand
reaching for the easel or the backpack, the head over the book). `DB_SKIN=forestFairy` (or `bellplume`, `dragonPrince`) shows any scene in another outfit.

A still of the character from Blender (`--outfit fairy` for the forest fairy, `--outfit bellplume` for Bellplume, `--outfit dragon` for the Dragon Prince,
`--turn 180` from behind):

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python Blender/render_still.py -- --out /tmp/still.png --outfit fairy --pose rest
```

## Live trace and switches

| Variable | Effect |
| --- | --- |
| `DB_TRACE=/folder` | Writes the frame rate and state every 2 s with a picture, and a `JUMP` line for any frame in which the buddy moved suspiciously far. |
| `DB_TIMER=1` | Ticks on a timer instead of the display link (display links stop while the displays sleep). |
| `DB_AWAKE=1` | Keeps the buddy from falling asleep. |
| `DB_HOLD=/a:/b` | Drops those files on it 2 s after start, as if dragged there. |
| `DB_WEATHER=rain:12` | Replaces the real weather (`clear`, `cloudy`, `fog`, `rain`, `snow`, `storm`, then °C). |
| `DB_SECONDS_PER_MINUTE=1` | Makes a "25 minute" focus session last 25 seconds. |
| `DB_LIFE_PACE=6` | Lives faster, for a demo: its wants build up six times as fast and its projects take a sixth of the time. |

## Staying light

The buddy runs all day, so it keeps its cost down:

- **Frame rate follows what it is doing**: every refresh while it is carried (it keeps up with the pointer), 60 a second
  while it moves or gestures, 30 at rest, 20 asleep (`BuddyStageView.pace`).
- **Only the worn outfit is built**: `BuddyFigure.wear` builds the parts of the outfit being worn (its body, clothes and
  dishes) and lets the others go; changing outfit builds the new one.
- **The window server is asked as little as it can be**: the window it stands on is followed every frame only while it
  moves, a dozen times a second otherwise; all windows are looked at four times a second on the move, less often at rest.
- **Nothing is set when nothing changed**: the blush, the dishes and the project props are left alone when idle.

## README media

The animations and the banner are made from the probe:

```bash
DB_SCENE_OUT=/tmp/show/hello DB_SCENE=show-hello DB_SCENE_SIZE=720 "build/Desk Buddy.app/Contents/MacOS/DeskBuddy"
swift tools/make_gif.swift /tmp/show/hello docs/media/hello.gif 360 0.92 25     # size, crop, frames per second
swift tools/make_banner.swift /tmp/show/hello/052-wave.png /tmp/banner.png      # 1280 x 640 at 2x
```

## Repository settings

`main` is protected by [`.github/rulesets/protect-main.json`](../.github/rulesets/protect-main.json): only the
owner pushes to it directly; everyone else opens a pull request that passes CI. Apply or update it with:

```bash
gh api -X POST repos/Geksogod/desk-buddy/rulesets --input .github/rulesets/protect-main.json
```
