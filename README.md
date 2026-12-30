<div align="center">

<img src="docs/images/icon.png" width="112" alt="Fovea icon">

# Fovea

**A fast, native aim trainer for the Mac.**

A ranked benchmark, a daily training method, routines for your game, and a look you can make your own.

![macOS 12 or later](https://img.shields.io/badge/macOS-12_or_later-3a4150?style=flat-square)
![Apple silicon and Intel](https://img.shields.io/badge/Mac-Apple_silicon_%2B_Intel-3a4150?style=flat-square)
![Swift and Metal](https://img.shields.io/badge/Swift-Metal-ff5a36?style=flat-square)
![No dependencies](https://img.shields.io/badge/dependencies-none-6fc3a7?style=flat-square)

[Download](../../releases/latest) · [First session](#your-first-session) · [Benchmark](#the-benchmark) · [Training](#training) · [Scenarios](#scenarios) · [Customise](#make-it-yours) · [Speed](#speed-and-delay) · [For developers](#for-developers)

<img src="docs/images/hero.webp" width="880" alt="Gameplay in five themes: clicking targets, clearing a group, tracking bots, chasing fast targets and taking headshots">

<sub>Real in-game graphics. A simulated player is doing the aiming.</sub>

</div>

## Why Fovea

The fovea is the small spot in your eye that sees sharpest. The app is built around two ideas:

- **It should feel instant.** Fovea is written in Swift and Metal for the Mac. On an M4 MacBook Air with a 200 Hz monitor it runs at about 500 fps, and a frame is on screen about 2.4 ms after the mouse is read. [How that was measured](#speed-and-delay).
- **It should tell you what to train.** A benchmark finds your rank in nine skills, and every playlist follows from it. After each run you see where your shots landed, whether you overshoot or trail, and what to work on next.

It works offline. There are no accounts, ads or tracking, and the app contains no network code.

<table>
<tr>
<td width="50%" align="center"><img src="docs/images/clicking.webp" width="100%" alt="Clicking large red targets on a grid"><br><b>Clicking</b>: flicks and tiny targets</td>
<td width="50%" align="center"><img src="docs/images/dynamic.webp" width="100%" alt="Clicking yellow targets that drift around a blueprint room"><br><b>Dynamic clicking</b>: moving targets</td>
</tr>
<tr>
<td width="50%" align="center"><img src="docs/images/tracking.webp" width="100%" alt="Tracking a strafing bot in a concrete room"><br><b>Tracking</b>: smooth and reactive</td>
<td width="50%" align="center"><img src="docs/images/switching.webp" width="100%" alt="Switching between moving targets in space"><br><b>Switching</b>: one target to the next</td>
</tr>
</table>

## Install

Fovea runs on every Mac that can run **macOS 12 Monterey or later**, with Apple silicon or Intel. One download covers both. A mouse is best. A trackpad works too.

<details>
<summary><b>Which Macs is that?</b></summary>
<br>

| Mac | Year |
|---|---|
| Every Mac with Apple silicon (M1 and later) | 2020 or later |
| MacBook Air, MacBook Pro | Early 2015 or later |
| MacBook | Early 2016 or later |
| iMac | Late 2015 or later |
| iMac Pro | 2017 |
| Mac mini | Late 2014 or later |
| Mac Pro | Late 2013 or later |

To see your macOS version, open the Apple menu and choose **About This Mac**.
</details>

### Download the app

1. Get `Fovea.zip` from the [latest release](../../releases/latest) and open it.
2. Move **Fovea** to your Applications folder and open it.
3. macOS will say it can't check the app, because it isn't signed with a paid Apple developer account. Click **Done**.
4. Let it through once:
   - **macOS 15 or later:** open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to the message about Fovea.
   - **macOS 12 to 14:** hold Control, click Fovea, choose **Open**, then **Open** again.

If you would rather not do that, build it yourself. It takes about a minute.

### Build it yourself

You need Apple's Command Line Tools, version 16 or later, not the full Xcode. If you don't have them, run `xcode-select --install`.

```bash
git clone https://github.com/mehullakra/fovea.git
```

```bash
cd fovea && ./build.sh install
```

This puts Fovea in the Applications folder inside your home folder.

## Your first session

1. **Match your sensitivity.** Pick your game, then enter your in-game number and mouse DPI. Fovea turns the view exactly as far as that game does. It supports Valorant, CS2 and other Source games, Apex Legends, Overwatch 2, Call of Duty, Rainbow Six, Fortnite and Marvel Rivals. You can also enter cm per 360° directly.
2. **Click Find my rank on the Home page.** You play one scenario for each of the nine skills, which takes about 10 minutes.
3. **Start today's session.** Fovea picks the level that fits your rank, and each day trains something different.

<img src="docs/images/home.webp" width="880" alt="The Home page, with an overall rank, today's session, nine skills and the closest rank-ups">

### Controls

| Key | What it does |
|---|---|
| Mouse | Aim |
| Left click | Shoot. Hold it in tracking and switching scenarios |
| W A S D or arrow keys | Move, in strafe scenarios |
| R | Restart |
| Esc | Pause |
| Return | Play, or continue a playlist |
| H | Hold the results instead of continuing by itself |
| Control Command F | Turn full screen on or off |

In Settings you can add a keyboard key for shooting. You can also turn on automatic fire for tracking and switching, which helps on a trackpad.

## The benchmark

Twenty-one scenarios measure nine skills: three each for clicking, tracking and switching. Play them on Novice, Intermediate or Advanced. Each difficulty holds four of the twelve ranks:

| Difficulty | Ranks |
|---|---|
| **Novice** | Iron, Bronze, Silver, Gold |
| **Intermediate** | Platinum, Emerald, Diamond, Master |
| **Advanced** | Grandmaster, Zenith, Lumen, Fovea |

<img src="docs/images/benchmark.webp" width="880" alt="The Benchmark page, with every scenario, your best score, the score each rank needs, and energy per skill">

- **Energy** turns scores into one number. Every 100 energy is a rank.
- **Your best scenario counts** in each skill, so you don't have to be good at all of them.
- **All nine skills are combined** with a harmonic mean, so one weak skill holds your overall rank down.
- **Complete** means every scenario has reached that rank, not only your best ones.

Rank scores come from simulated players of different skill, not from real people. Use them to follow your own progress. They don't match ranks in other trainers.

<details>
<summary><b>See the 21 benchmark scenarios</b></summary>
<br>

| Skill | Scenario | What happens |
|---|---|---|
| Dynamic clicking | Flutter | Small targets that twitch in random directions. |
| Dynamic clicking | Popper | Balls leap up from the floor and drop back down. |
| Dynamic clicking | Dart | Still one moment, sprinting the next. |
| Static clicking | Quartet | A handful of small targets on one wall. |
| Static clicking | Broadside | Five targets across a very wide wall. |
| Linear clicking | Freight | Targets gliding in straight lines, wall to wall. |
| Linear clicking | Lanterns | Small heads drifting sideways at their own height. |
| Precise tracking | Threadline | A thin figure on long, smooth strafes. |
| Precise tracking | Ribbon | One small target winding across the whole room. |
| Reactive tracking | Aloft | A flyer that cuts to a new heading without warning. |
| Reactive tracking | Cloudburst | High above you, moving in short bursts. |
| Reactive tracking | Groundswell | A bot on the ground, strafing hard and jumping now and then. |
| Control tracking | Throttle | One target that never holds a speed. |
| Control tracking | Marble | A rolling ball that curves into each new direction. |
| Speed switching | Pips | Small dots that break almost at once. |
| Speed switching | Switchboard | Six drifting targets on a very wide wall. |
| Speed switching | Relay | Three moving targets, spaced far apart. |
| Evasive switching | Scatter | Four targets that dodge in every direction. |
| Evasive switching | Starlings | Five fast flyers on sweeping curves. |
| Stability switching | Anchor | Three moving targets that take over a second each. |
| Stability switching | Five Ball | Five bouncing balls with real weight and real health. |

</details>

## Training

Open **Training** for playlists. Each one comes in six levels, from Entry to Elite, and starts on the level that fits your scores. Fovea remembers how far you got today, so you can split a long session into parts.

<img src="docs/images/training.webp" width="880" alt="A daily session, with its level, progress, tips and scenarios">

| | What it's for | Length |
|---|---|---|
| **Daily** | Six themed days, Monday to Saturday. Each scenario builds up through easier and sharper versions to the benchmark scenario itself, so you test yourself while you train | Full (65 to 80 min), Half (35 to 40) or Quick (15 to 20) |
| **Benchmark focus** | One playlist for each of the nine skills, for when you want the next rank | 40 to 50 min |
| **Games** | Warm-ups and routines for Valorant, CS2, Overwatch 2, Marvel Rivals, Apex Legends, Call of Duty, Warzone, Rainbow Six Siege, Fortnite, Destiny 2, The Finals, Splitgate and Quake | 10 to 40 min |
| **Weak spots** | Overflicking, shaky tracking, slow switching, vertical aim, click timing and more | 5 to 30 min |
| **My playlists** | Build your own, copy and change any other playlist, or swap them with a friend as a code | Up to you |

<img src="docs/images/games.webp" width="880" alt="The Valorant routine">

During a run, **VS BEST** shows how far ahead or behind your best run you are. Between runs, a playlist moves on by itself after five seconds. You can change that in Settings.

## Scenarios

Besides the benchmark there is a library of 71 scenarios. Each comes in Easy, Medium, Hard, Expert and Master, and earns up to five stars.

| Kind of aim | What it trains | Scenarios |
|---|---|---|
| **Static clicking** | Fast, accurate flicks to targets that hold still. | 8 |
| **Micro precision** | Tiny corrections and stopping power on small targets. | 7 |
| **Dynamic clicking** | Reading erratic movement and clicking at the right moment. | 10 |
| **Linear clicking** | Clicking targets on straight, predictable paths. | 3 |
| **Precise tracking** | Matching steady movement on thin targets without jitter. | 6 |
| **Reactive tracking** | Recovering quickly when a target changes direction. | 8 |
| **Control tracking** | Holding a target that keeps speeding up and slowing down. | 4 |
| **Speed switching** | Moving between targets with no wasted time. | 6 |
| **Evasive switching** | Switching to targets that dodge while you shoot. | 5 |
| **Stability switching** | Landing on a target, then staying glued to it. | 3 |
| **Reaction and timing** | Seeing it, deciding, and clicking on time. | 4 |
| **Strafe aim** | Aiming while your own body moves. Uses W A S D. | 7 |

<img src="docs/images/scenarios.webp" width="880" alt="The Scenarios page, with a grid of scenarios, their difficulty, and your best score and stars">

<details>
<summary><b>See all 71 library scenarios</b></summary>
<br>

**Static clicking**

| Scenario | What happens |
|---|---|
| Sixfold | Six targets on a wall. Clear one and another appears. |
| Trine | Three small targets spread across a wide wall. |
| Gridlock | Big targets on a tight grid, three at a time. Pure pace. |
| Longarm | One target at a time, far left then far right. |
| Skyline | Targets stacked high and low to train vertical flicks. |
| Homeward | Out to a target, back to the centre, out again. |
| Two Step | Two targets far apart, side to side. |
| Pressure | Targets vanish if you are slow. |

**Micro precision**

| Scenario | What happens |
|---|---|
| Pinprick | One tiny target, always a few degrees from the last. |
| Meltdown | Targets shrink until they vanish. Get there early. |
| Longshot | Distant pinpoints. Every miss costs you. |
| Headline | Bots at mixed ranges. Only headshots count. |
| Micro Shift | A tiny target that drifts, always close by. |
| One Tap | One bot at a time, near your crosshair. Headshots only. |
| Two Tap | Strafing bots that need two headshots. |

**Dynamic clicking**

| Scenario | What happens |
|---|---|
| Driftwood | Slow drifters that bounce around the room. |
| Geyser | Targets launch upward and fall back. Click them mid-air. |
| Skeet | Clays fly across from either side in a fast arc. |
| Rubber Room | Balls bounce off the floor with real gravity. |
| Gnats | A cloud of small targets that never fly straight. |
| Downpour | Everything falls. Clear targets before they land. |
| Crosswalk | Runners strafing at ground level. One click each. |
| Corner Peek | A bot swings out for a moment. Hit the head before it hides. |
| Swing Shot | Fast bots right in front of you. One click each. |
| Air Shot | Jumping targets that strafe. Click them in the air or as they land. |

**Linear clicking**

| Scenario | What happens |
|---|---|
| Conveyor | Rows of targets sliding sideways at a steady speed. |
| Headcount | Bots walking in long lines. Headshots only. |
| Crossroads | Straight lines in every direction, crossing at speed. |

**Precise tracking**

| Scenario | What happens |
|---|---|
| Glide | One target on a long, flowing path. |
| Carousel | It circles you completely, speeding up and slowing down. |
| Pendulum | A steady swing from side to side. |
| Infinity | A figure of eight that blends both axes. |
| Kite | A flyer above you, drifting nearer and farther. |
| Thin Line | A narrow target on long, even strafes. |

**Reactive tracking**

| Scenario | What happens |
|---|---|
| Juke | A strafing bot that changes direction without warning. |
| Ricochet | A flying target that snaps to new directions. |
| Stutter Step | Stop, sprint, stop. The rhythm is never the same. |
| Point Blank | A bot right in your face, crossing fast. |
| Hopscotch | It strafes and jumps. Follow the arc. |
| Blink Step | It drifts, then teleports a short hop away. |
| Long Strides | A bot on long strafes with sudden turns. |
| Quick Feet | Short, nervous strafes on the spot. |

**Control tracking**

| Scenario | What happens |
|---|---|
| Undertow | It surges, then nearly stops, again and again. |
| Compass | A rolling target that curves into every new direction. |
| Heartbeat | It eases into a sprint, then eases to a stop. |
| Chimney | A tall, narrow space. Most movement is up and down. |

**Speed switching**

| Scenario | What happens |
|---|---|
| Roundup | Six slow targets. Melt one and move on. |
| Crossfire | Three targets at the edges of your view. |
| Dominoes | A row of quick kills. Sweep from end to end. |
| Floodgate | Ten drifting targets. There is always a next one close by. |
| About Face | Targets on every side, including behind you. |
| Spray Transfer | Three bots in a row. Spray one down and carry on to the next. |

**Evasive switching**

| Scenario | What happens |
|---|---|
| Hydra | Four dodging targets with real health. |
| Hornets | Six fast flyers on sweeping curves. |
| Bodyguard | Three strafing bots on the ground. |
| Leapfrog | Four jumpers that refuse to stay on the floor. |
| Brawl | Three bots jumping around you at close range. |

**Stability switching**

| Scenario | What happens |
|---|---|
| Steady Hand | Three slow targets that take a while to break. |
| Slipstream | Two flyers on long curves. Each one needs patience. |
| Escort | Two walking bots with a lot of health. |

**Reaction and timing**

| Scenario | What happens |
|---|---|
| Green Light | Wait. Click the moment it appears. No aiming needed. |
| Peekaboo | A target flashes up near your aim, then it is gone. |
| Crossing | Your view is locked. Click as the target passes through. |
| Signals | Shoot your colour and leave the other one alone. |

**Strafe aim**

| Scenario | What happens |
|---|---|
| Counterpoint | The target holds still. You must not. |
| Stop and Pop | Run to call up a target, stop dead, then click it. |
| Run and Gun | Click still targets while you keep moving. |
| Duel | You strafe, it strafes. Stay on it. |
| Air Raid | You strafe, it flies overhead. |
| Strafe Switch | Break targets one after another without standing still. |
| Wide Swing | Strafing targets, strafing you. One click each. |

</details>

### Scenario lab

Pick a kind of aim and a difficulty, then click **Generate** for a new scenario. You can change the number of targets, their size, speed, movement, time to kill, play area and length. Save the ones you like.

<img src="docs/images/lab.webp" width="880" alt="The Scenario lab, with a generated scenario and sliders to tune it">

## Make it yours

Open **Look** to change everything with a live preview. Start from one of 10 themes, then change any part of it.

<img src="docs/images/themes.webp" width="880" alt="Ten built-in themes and two custom looks">

- **Targets:** 6 shapes, 7 materials and 5 patterns. You also control colours, outline, glow, opacity, health bars, and the spawn and kill effects.
- **Backgrounds:** 9 room styles and 5 skies, with control over colours, brightness, pattern size, line width, fog and corner shading.
- **Your own picture:** use any image on the walls, or a 2:1 panorama as the sky.
- **Crosshair:** 6 styles, with size, gap, thickness, outline, colour, opacity and hit marker.
- **Sound:** 6 hit and kill sounds, with optional rising pitch, tracking ticks and left-right panning.

<img src="docs/images/targets.webp" width="880" alt="Target materials and patterns">

Changing the shape doesn't make the game easier. Every shape covers the same area as the sphere, and the area you can hit is exactly the shape you see.

<img src="docs/images/look-target.webp" width="880" alt="The Look page with the Outrun theme">

## Results and scores

<table>
<tr>
<td><img src="docs/images/results-click.webp" alt="Results for a clicking scenario, with shots inside the target"></td>
<td><img src="docs/images/results-track.webp" alt="Results for a tracking scenario, showing the crosshair trailing the target"></td>
</tr>
</table>

The shot map turns every flick so that it points right. Dots to the right mean you overshoot, and dots to the left mean you stop short. In tracking, left means you trail the target.

| Scenario | How it's scored |
|---|---|
| Clicking | 100 points per kill, multiplied by your accuracy |
| Tracking | 100 points for each second on target |
| Switching | 100 points for each second of damage, plus 25 per kill |
| Sweep | 100 points per kill |
| Reaction | Up to 1,000 points per target for speed, averaged and multiplied by your accuracy. Crossing and Signals are scored like clicking |

Benchmark scenarios earn [ranks](#the-benchmark), and everything else earns stars. Both are estimates from simulated players.

<img src="docs/images/progress.webp" width="880" alt="The Progress page, with rank history, aim balance and recent runs">

<sub>The scores in these pictures are sample data.</sub>

## Speed and delay

Measured full screen on an M4 MacBook Air, with 4x edge smoothing:

| Display | Mode | Average fps | Slowest 1% of frames | Typical delay |
|---|---|---|---|---|
| 1440p at 200 Hz | **Auto** (default) | about 500 | about 300 fps | 2.4 ms |
| 1440p at 200 Hz | Uncapped | 509 to 600 | 153 to 177 fps | 2.7 to 2.8 ms |
| Built-in, 60 Hz | **Auto** | 150 | 129 fps | 4.1 ms |

Delay here runs from the moment Fovea reads the mouse to the moment macOS reports the frame on screen. It leaves out the time your mouse and monitor add. Other Macs will give different numbers, and you can [run the same test](#tests-and-tools) on yours.

**For the lowest delay:**

- Stay in full screen. In a window, macOS adds about 10 ms.
- Leave the frame rate on Auto. It runs at 2.5 times your refresh rate. Going faster raises the average, but frames start to queue for the display.
- Leave mouse input on Raw. It ignores macOS pointer acceleration and needs no permission. It read a 1,000 Hz mouse at its full rate in testing.
- Use your fastest monitor. Fovea picks it for you.

## Questions

<details>
<summary><b>macOS says it can't open Fovea</b></summary>
<br>

See step 4 of [Download the app](#download-the-app). If you built it yourself, you won't see this message.
</details>

<details>
<summary><b>It feels faster or slower than my game</b></summary>
<br>

Check that the DPI in Settings matches your mouse, and that your field of view matches your game's. Field of view in Fovea is horizontal, measured at 16:9. Also check that mouse input is set to Raw.
</details>

<details>
<summary><b>The frame rate is low</b></summary>
<br>

Make sure you're in full screen, then open Settings and check which display Fovea is using. On an older Mac, lower Edge smoothing first and Render resolution second. On Intel Macs Fovea starts with lighter settings, and after a run it tells you if your Mac couldn't keep up with your display. Low Power Mode also reduces speed.
</details>

<details>
<summary><b>What is Direct HID?</b></summary>
<br>

An experimental mouse mode that reads the mouse driver directly. macOS asks for the Input Monitoring permission before it works. It hasn't been tested on real hardware yet, so Raw is the better choice.
</details>

<details>
<summary><b>Where is my data, and how do I remove everything?</b></summary>
<br>

Settings, scores and saved scenarios are in `~/Library/Application Support/Fovea`. They stay on your Mac. To remove Fovea, move the app to the Trash and delete that folder.
</details>

<details>
<summary><b>Does it run on Windows or Linux?</b></summary>
<br>

No. It's built on Metal and other parts of macOS.
</details>

---

## For developers

Fovea is a Swift package with no outside dependencies: about 6,500 lines of Swift, C and Metal. It builds without Xcode. The shaders are a Swift string that compiles when the app starts, so you don't need the `metal` compiler either.

```bash
./build.sh
```

This creates `dist/Fovea.app`. Use `./build.sh install` to copy it to `~/Applications` as well, which replaces the copy already there. These build for the Mac you're on. `./build.sh universal` builds for Apple silicon and Intel together, and `./build.sh zip` does the same and makes `dist/Fovea.zip` for a release.

### Where things are

```
Sources/
  CCore/              Input queue, clock, thread priority and audio mixer, in C
  Fovea/
    main.swift        Entry point and command-line flags
    Core/             App, settings, history, mouse input, audio
      Engine.swift    The render loop. Start here
      Ranks.swift     Ranks, stars and energy
      Training.swift  Every playlist, progress, and share codes
      Presets.swift   Themes
      Pars.swift      Rank and star scores, generated by --calibrate
    Sim/              The game itself. No graphics code
      Spec.swift      The scenario library
      Benchmark.swift The 21 benchmark scenarios and their training versions
      Sim.swift       Movement, hit detection, scoring
      Bot.swift       The simulated player
      Generator.swift The Scenario lab's generator
    Render/           Metal renderer, shaders, meshes, on-screen text
    UI/               Menus, in SwiftUI
    Tools/            Tests, benchmark and picture tools
scripts/              App icon and README pictures
```

### How a frame works

```mermaid
flowchart LR
    W["Wait for the GPU,<br>the pace and the display"] --> R["Read the<br>mouse"] --> S["Simulate"] --> D["Draw"] --> P["Present"]
    Q[("Time-stamped<br>mouse events")] --> R
```

The mouse runs on its own thread. Everything else happens in order on one render thread, once per frame.

- **Input is read last.** All the waiting happens before the mouse is read, so each frame uses the newest movement.
- **One frame in flight.** The CPU never queues work behind the GPU. In testing, two frames in flight or fewer drawables were no better.
- **Clicks are exact.** The simulation moves to the time of each event before handling it. A shot is judged where the target was when you clicked, not at the next frame.
- **Nothing sits on top.** The SwiftUI view is hidden during a run, so in full screen macOS can send Metal's output straight to the display.
- **Angles, not pixels.** Target size and speed are in degrees as the player sees them, so a scenario plays the same at any distance or resolution.
- **Skies are drawn once.** They're rendered to a cube map when you choose them, because drawing them every frame would be too slow.

### Add a scenario

Add an entry to `Catalog.all` in `Sources/Fovea/Sim/Spec.swift`. `p(t, …)` picks a value for each of the five difficulties.

```swift
S("pinball", "Pinball", .dynamic, "Quick drifters in a small space.",
  "Let them come to you.") { s, t in
    s.count = 4; s.size = p(t, 3.4, 2.7, 2.1, 1.65, 1.3)
    s.motion = .bounce; s.speed = p(t, 18, 24, 30, 36, 42)
    s.vertical = 1; s.yaw = 20 },
```

Then build it, work out its rank scores, and build again with them:

```bash
./build.sh && dist/Fovea.app/Contents/MacOS/Fovea --calibrate > /tmp/Pars.swift && mv /tmp/Pars.swift Sources/Fovea/Core/Pars.swift && ./build.sh
```

Finish with `--selftest`. It checks that your scenario is playable, stays inside the room and gets harder.

Benchmark scenarios work the same way with three difficulties, in `Benchmark.swift`. Playlists are lists of scenario ids in `Training.swift`.

To add a theme, add a `Preset` in `Presets.swift`. To add a background, add a case to `ArenaStyle` and draw it in `bg_f` in `Shaders.swift`. The shader refers to styles by their position in that list, so update the numbers there if you change the order.

### Tests and tools

Run these with `dist/Fovea.app/Contents/MacOS/Fovea`:

| Flag | What it does |
|---|---|
| `--selftest` | Plays every scenario at every difficulty with the simulated player. Also checks hit detection, sensitivity conversion, the generator, energy, every playlist and share codes. No window |
| `--windowed --e2e` | Tests the real app: input, pause, runs and playlists, ranking up, typed settings, saving and switching looks |
| `--e2e-window` | Checks that Fovea opens on the right display, and that full screen and window mode only change when you change them. Takes over the screen for about 40 seconds |
| `--bench 10 --settle 4` | Measures fps and delay on your display for 10 seconds. Add `--mode uncapped` or `--scenario juke` to compare |
| `--calibrate` | Prints new rank and star scores |
| `--playlists` | Lists every built-in playlist and how long it takes |
| `--shots <folder>` | Renders every theme, background and target |
| `--demo <folder>` | Renders the gameplay clips on this page |

Set `FOVEA_DATA` to a spare folder so tests stay out of your own scores. `--e2e` and `--e2e-window` won't run without it.

```bash
FOVEA_DATA=$(mktemp -d) dist/Fovea.app/Contents/MacOS/Fovea --windowed --e2e
```

`scripts/media.sh` rebuilds all the pictures on this page. It needs `brew install webp`.

### Data files

| File in `~/Library/Application Support/Fovea` | What's in it |
|---|---|
| `settings.json` | All settings and saved scenarios. Missing keys use the defaults |
| `training.json` | Today's progress, finished sessions, chosen levels and your playlists |
| `history.jsonl` | One run per line: score, accuracy, timeline, shot map, fps and delay |
| `background-*` | Copies of pictures you chose as backgrounds |

### Good to know

- The menus use a small `@Local` wrapper instead of `@State`. The Command Line Tools don't include the SwiftUI macro plugin that `@State` needs in this SDK.
- Apple GPUs keep edge smoothing and depth in on-chip memory. Intel and AMD GPUs can't, so `Renderer.tiled` picks the right kind of memory. Set `FOVEA_GPU=generic` to try the Intel path on Apple silicon.
- `Pars.swift` is generated. Run `--calibrate` again after changing a scenario, `Sim.swift` or `Bot.swift`.
- The app is signed for local use only, not notarised by Apple. That's why downloads show a warning.

## Status

This is version 1.2. The automated tests pass on an M4 MacBook Air with macOS 27.3 and Swift 6.4. The Intel version passes the same tests there through Rosetta, with the graphics code that Intel and AMD GPUs use. It hasn't run on a real Intel Mac or an older macOS yet, so reports from those are especially welcome. Also still to try: ProMotion displays, Direct HID, and training sessions long enough to heat up the Mac.

Found a problem? [Open an issue](../../issues) with your Mac model, macOS version and display. If it's about speed, include the output of `--bench`.

## Credits

The benchmark, the daily method and the focus playlists are modelled on the work of [Voltaic](https://voltaic.gg), whose benchmarks and Voltaic Daily Improvement Method (by Lowgravity56 and 4rk) shaped how people train aim. The energy formula follows Voltaic's open source [energy-calculation](https://github.com/VoltaicHQ/energy-calculation). Fovea's scenarios, names, texts and rank scores are its own, and it isn't connected to or endorsed by Voltaic. Game names belong to their owners, who aren't connected to Fovea either.

## Licence

Fovea is released under the [MIT licence](LICENSE). You can use, change and share it, as long as you keep the copyright notice.
