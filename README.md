# Giddyup

A cowboy who lives on your Mac's desktop and whips your AI agents into working faster.

The agents wander along the bottom of your screen, minding their own business. The cowboy
stands watch with a bullwhip. Click him, or just say **"faster, faster, faster!"**, and he
picks one of them and cracks it: the victim yelps into the air and bolts, a comic-book
**CRACK!** pops up, and the cowboy hollers something encouraging like "MORE TOKENS!" or
"GIT ALONG, LITTLE CLAWDIE!".

![The cowboy works his way round the agents](docs/posse.gif)

Keep saying it and the cracks stack up. "Faster" nine times is three cracks, one straight
after another with no pause to recover, so the yelps and the signs pile on top of each other.

![Six cracks owed at once](docs/pile-up.gif)

You can also pick the cowboy up. He goes limp, dangles from the pointer, and drops to the
floor when you let go, then dusts himself off and gets back to work.

![Dragging and dropping the cowboy](docs/drag.gif)

## What it does

- **Four agents**, any mix of which can be on stage at once: Claude Code, Grok Bot, the
  OpenAI Dots and Gemini. Each moves in its own way: Clawd scuttles, Grok Bot bounces, the
  Dots hop along as a pack, and the Gemini star tiptoes on its point.
- **The cowboy chooses his victim.** He works through everyone on stage in a random order
  before anyone gets a second turn, and has a few taunts written for each.
- **Click the cowboy** to crack the whip. It reaches as far as it needs to.
- **Voice activation**: say "faster, faster, faster" and he cracks it. Off until you turn
  it on, and recognised entirely on your Mac.
- **Cracks stack.** Every three "faster"s is one crack, however many you string together,
  and every click is one too. Ask faster than he can crack and he goes into a flurry, up to
  a dozen deep, hitting a new victim every half second.
- **Sound**: the whip, and an 8-bit yelp for each agent, all synthesised by the app. Yelps
  stack, so a flurry of cracks is a pile-up of yelps.
- **Your own yelps**: give any agent a sound file of your choosing instead.
- **Drag the cowboy** for ragdoll physics. Throw him and he flies.
- A transparent, click-through overlay that sits above your windows, with the characters
  walking along the very bottom edge of the screen.

## Build and run

Requires macOS 14 or later and a Swift 6 toolchain. Xcode is not needed; the Command Line
Tools are enough.

```sh
Scripts/bundle                 # builds build/Giddyup.app
open build/Giddyup.app
```

A cowboy hat appears in the menu bar. Everything is in its menu:

| Menu item | What it does |
| --- | --- |
| Crack the Whip | Same as clicking the cowboy |
| Voice Activation | Listen for "faster, faster, faster" |
| Sound Effects | Mute or unmute |
| Agents | Tick who is on stage. The last one cannot leave |
| Yelp Sounds | Per agent: the built-in 8-bit yelp, or a sound file of yours |
| Quit Giddyup | |

Everything else on screen stays clickable: the overlay only takes the mouse while the pointer
is on the cowboy.

### About voice activation

The first time you turn it on, macOS asks for the microphone and for speech recognition.
Speech is recognised on-device only (the app refuses to fall back to a server), using whichever
English speech model your Mac has installed. Nothing is recorded or stored. If no model is
installed, turning on Dictation in System Settings makes macOS download one.

It counts as you speak, so in a long run of "faster"s the whip cracks on every third one
rather than waiting for you to finish. How well it keeps count depends on how well the
speech model follows you: said clearly, nine is reliably three, while gabbled as fast as
you can, a word or two may be lost. Anything said while the display is asleep or the screen
is locked is ignored.

## How it is put together

```
Sources/
  GiddyupKit/     everything that draws, animates, simulates and makes noise
    Art/            SVG character sheets -> sprites, comic lettering
    Agents/         shared agent behaviour, and one small rig per agent
    Cowboy/         skeleton, poses, the puppet and its state machine
    Whip/           the lash: crack curves and rendering
    Physics/        a small Verlet world (ragdoll and rope)
    Effects/        CRACK! sign, speech bubbles, dust, sweat
    Sound/          sound synthesis and playback
    Voice/          spotting the trigger phrase in a transcript
    StageScene      ties the visuals together; the only thing a host talks to
  Giddyup/        the menu bar app: overlay window, menu, settings, microphone
  Storyboard/     renders scripted scenarios offscreen, for review
Tests/
```

A few things worth knowing:

**The art is the rig.** Each character is a single SVG in
`Sources/GiddyupKit/Resources/Art`, drawn assembled in its rest pose. Every top-level group
is one puppet piece, and a hidden `rig` group marks the joints. The app cuts the pieces out
and measures the bones from the same file, so you can open it in any vector editor, redraw a
piece or move a joint, and the character re-rigs itself.

**Adding an agent is a sheet and a rig.** `AgentNode` holds what every agent does (wander,
get whipped, bolt). What that looks like for one particular creature is an `AgentRig`: a
small class that poses its sprites for the current frame.

**Animation and ragdoll share a skeleton.** Standing and whip-cracking are posed with forward
kinematics; being dragged is a Verlet particle simulation. Both produce the same list of
joint positions and the sprites are laid along those, which is what lets the cowboy go limp
mid-pose and later be picked up off the floor from wherever he landed.

**The crack is steered, not simulated.** A free-swinging rope cannot be relied on to hit a
moving target on cue, so during a crack the lash follows closed-form curves (trailing back on
the windup, then a loop that unrolls onto the target) and is handed back to the rope
simulation the instant it lands.

**The trigger phrase is harder than it sounds.** A speech recogniser sends a running guess
while you talk, which is immediate but jumpy, and then a settled transcript a couple of
seconds after you stop. Neither hears a hurried "faster" cleanly: it comes out as "faster",
as "fast", or most often as "fast faster", the start of the word written down and then the
whole word again. So nine spoken words can arrive as eighteen. The detector counts sayings
rather than words: a "fast" directly before a "faster" is the same saying, any other "fast"
is a saying of its own, and a "fast" at the very end of a running guess is left until the
recogniser has heard what follows. It fires on the running guess and then checks the settled
transcript for any it missed. Its tests are recordings of what the real recogniser said.

**A flurry is one crack cut short.** If another crack is owed when the lash lands, the cowboy
skips the recovery and goes straight from the follow-through back into the windup, so cracks
land half a second apart instead of a full second. An agent caught in mid-air is popped back
up, to a ceiling, and he only starts a new taunt once the last has been up long enough to read.

**The stage is headless.** `StageScene` knows nothing about windows or audio. The app, the
storyboard tool and the tests all drive it the same way: pointer input in, time stepped
forward, events out. Sound is just a listener on those events.

## Reviewing animation without launching the app

```sh
swift run Storyboard all out       # everything, into ./out
swift run Storyboard posse out     # one scenario: crack, long-crack, drag, walk, posse,
                                   #   flurry, pile-up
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
its target however far away it is, every agent gets a turn, cracks asked for together all
land back to back, and a dropped or thrown cowboy always falls, stays down, and gets back up. A second set of tests opens the real overlay
window and sends it real mouse events, and exercises the menu, the saved settings and custom
yelp files against a throwaway settings store.

With full Xcode installed plain `swift test` works too; the script exists because the
Command Line Tools need to be told where Swift Testing lives.

If voice activation misbehaves, launch with `GIDDYUP_LOG_TRANSCRIPTS=1` to write what the
recogniser hears to the system log (subsystem `app.giddyup.Giddyup`). Each phrase it picks
out and each crack of the whip is logged there regardless.

## Credits

- Lettering is set in [Bangers](https://github.com/googlefonts/bangers) by Vernon Adams,
  under the SIL Open Font License (see `Sources/GiddyupKit/Resources/Fonts/Bangers-OFL.txt`).
- This is a fan project made for fun. Clawd and Claude Code belong to Anthropic, Grok to xAI,
  ChatGPT and the Dots to OpenAI, and Gemini to Google. Giddyup is not affiliated with or
  endorsed by any of them, and no agents are harmed in its operation.
