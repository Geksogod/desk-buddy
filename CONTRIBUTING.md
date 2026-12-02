# Contributing

Thanks for wanting to make Desk Buddy better! Bug reports, ideas and pull requests are all welcome.

## Before you start

- **Bugs**: open an issue with what you did, what you expected and what happened. A trace helps a lot: run the app with
  `DB_TRACE=/tmp/trace` (see [Development](docs/DEVELOPMENT.md)) and attach `trace.log`.
- **Bigger changes** (new behaviour, a new activity, changes to the character): open an issue first so we can agree on
  the idea before you spend time on it.

## Making a change

1. Build and run: `./build.sh --dev`, then start `build/Desk Buddy.app`.
2. Run the scenarios: `tests/run.sh`. Add one when you change how the buddy thinks or moves.
3. Check motion off screen with the probe (`DB_SCENE=variety`, `tour`, `fall`…) and look at the frames.
4. Open a pull request against `main` with a short description and, for anything visible, a GIF or frames.

## How the code is written

- **Model, View, Presenter, Coordinator.** The model (`BuddyBrain`, `BuddyModel`) is plain Swift with no UI types: it
  takes commands and the world, and gives back the body and events. The view only renders and reports input. The
  presenter connects them every frame. The coordinator builds and wires everything.
- **No statics for behaviour.** Logic lives in instances that are created and injected by the coordinator. Closed sets
  of values are string constants in a small struct (`BuddyActivity.walk`), not enums.
- **Small interfaces.** Consumers depend on protocols (`BuddyWorldSensing`, `FileOpening`…) with only what they call.
- **Names.** Private fields are `_camelCase`; everything else follows the Swift API guidelines.
- **Comments say why**, in plain words, and every type gets a one-line summary of what it is for.
- **Motion never jumps.** Anything that moves the buddy must do so continuously; the scenario tests check this.

## The character

The code is MIT, but the Desk Buddy character and its artwork are not (see [ART-LICENSE.md](ART-LICENSE.md)).
Changes to the character's look are welcome in this repository; please don't reuse it elsewhere.
