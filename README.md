# Giddyup

A cowboy who lives on your Mac's desktop and whips the Claude Code mascot into working faster.

Clawd scuttles along the bottom of your screen, minding its own business. The cowboy stands
watch with a bullwhip. Click him and he cracks it: Clawd yelps into the air and bolts, a
comic-book **CRACK!** pops up, and the cowboy hollers something encouraging like
"MORE TOKENS!" or "GIT ALONG, LITTLE CLAWDIE!".

![The cowboy cracks his whip at Clawd](docs/crack.gif)

You can also pick the cowboy up. He goes limp, dangles from the pointer, and drops to the
floor when you let go, then dusts himself off and gets back to work.

![Dragging and dropping the cowboy](docs/drag.gif)

## Status

This is the first milestone: the characters, the animation, and the app that puts them on
your desktop.

Working now:

- Two hand-drawn 2D characters, the cowboy and Clawd
- Clawd wanders the floor, blinks, and keeps a nervous eye on the cowboy
- Click the cowboy to crack the whip, from any distance: the lash stretches as far as it needs to
- "CRACK!" sign, impact flash, speech bubble with a random taunt, dust and sweat
- Drag the cowboy for ragdoll physics; throw him and he flies
- Transparent, click-through overlay that sits above your windows and stands on the Dock
- Menu bar item with "Crack the Whip" and "Quit"

Not built yet:

- Sound: the whip crack, and an 8-bit yelp for Clawd
- Choosing your own sound file for Clawd's yelp
- Voice activation ("faster, faster, faster!")

## Build and run

Requires macOS 14 or later and a Swift 6 toolchain. Xcode is not needed; the Command Line
Tools are enough.

```sh
Scripts/bundle                 # builds build/Giddyup.app
open build/Giddyup.app
```

A cowboy hat appears in the menu bar. Quit from there.

- **Click** the cowboy to crack the whip.
- **Drag** the cowboy to pick him up. Let go to drop him.

Everything else on screen stays clickable: the overlay only takes the mouse while the pointer
is on the cowboy.

## How it is put together

```
Sources/
  GiddyupKit/     everything that draws, animates and simulates
    Art/            SVG character sheets -> sprites, comic lettering
    Cowboy/         skeleton, poses, the puppet and its state machine
    Clawd/          the mascot
    Whip/           the lash: crack curves and rendering
    Physics/        a small Verlet world (ragdoll and rope)
    Effects/        CRACK! sign, speech bubbles, dust, sweat
    StageScene      ties it together; the only thing a host talks to
  Giddyup/        the menu bar app: overlay window, mouse pass-through
  Storyboard/     renders scripted scenarios offscreen, for review
Tests/
```

A few things worth knowing:

**The art is the rig.** Each character is a single SVG in
`Sources/GiddyupKit/Resources/Art`, drawn assembled in its rest pose. Every top-level group
is one puppet piece, and a hidden `rig` group marks the joints. The app cuts the pieces out
and measures the bones from the same file, so you can open it in any vector editor, redraw a
piece or move a joint, and the character re-rigs itself.

**Animation and ragdoll share a skeleton.** Standing and whip-cracking are posed with forward
kinematics; being dragged is a Verlet particle simulation. Both produce the same list of
joint positions and the sprites are laid along those, which is what lets the cowboy go limp
mid-pose and later be picked up off the floor from wherever he landed.

**The crack is steered, not simulated.** A free-swinging rope cannot be relied on to hit a
moving target on cue, so during a crack the lash follows closed-form curves (trailing back on
the windup, then a loop that unrolls onto the target) and is handed back to the rope
simulation the instant it lands.

**The stage is headless.** `StageScene` knows nothing about windows. The app, the storyboard
tool and the tests all drive it the same way: pointer input in, time stepped forward, events
out. Sound will hook into those events (`windup`, `crack`, `yelp`, `thud`).

## Reviewing animation without launching the app

```sh
swift run Storyboard all out       # everything, into ./out
swift run Storyboard crack out     # one scenario: crack, long-crack, drag, walk
swift run Storyboard art out       # character sheets, rebuilt from their parts
```

Each scenario is a short script (click here, drag there) run at a fixed 60 frames per second
with a fixed random seed, so the same pictures come out every time. It writes a contact sheet,
a GIF, and full-resolution stills. Use `--from <seconds>` and `--stride <frames>` to look
closer at part of a scenario.

## Tests

```sh
Scripts/test
```

The suite drives the stage end to end: clicks crack the whip exactly once, the whip lands on
Clawd however far away it is, and a dropped or thrown cowboy always falls, stays down, and
gets back up. A second set of tests opens the real overlay window and sends it real mouse
events, to check that a click on the cowboy's spot on the screen reaches him and that
everything else stays click-through.

With full Xcode installed plain `swift test` works too; the script exists because the
Command Line Tools need to be told where Swift Testing lives.

## Credits

- Lettering is set in [Bangers](https://github.com/googlefonts/bangers) by Vernon Adams,
  under the SIL Open Font License (see `Sources/GiddyupKit/Resources/Fonts/Bangers-OFL.txt`).
- Clawd is the Claude Code mascot and belongs to Anthropic. This is a fan project made for
  fun, and is not affiliated with or endorsed by Anthropic.
