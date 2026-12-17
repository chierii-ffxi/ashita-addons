# fpsguard

Keeps crowded fights playable. When the frame rate drops, it lowers a few of the game's own settings, and puts them back when things calm down. It also records the frame rate to a log file.

A small tag (`FPS guard: max 25 characters`) is shown only while something is lowered.

**Note:** this was written for the original game renderer and the older DirectX wrappers. With a newer renderer such as XIris you may not need it at all. That is still being tested, so treat it as unconfirmed.

## What it does

| Frame rate | What changes |
|---|---|
| Under 45 for 5 seconds | Fewer characters displayed (25) |
| Still under 35 for 5 seconds | Second step, if you turn it on: shadows off, PC Armor Display changed |
| 55 or better for 30 seconds | One step is undone |
| You zone or unload the addon | Everything goes back |

If the rate drops again soon after recovering, it waits longer before restoring.

## Set up

It uses the `config` addon that comes with Ashita. Load it for the first setup; after that, `fpsguard` loads it itself.

    /addon load config
    /addon load fpsguard
    /config get 60                   your normal number of characters
    /fpsguard auto <that number> 25

The game accepts 25 to 51 characters (50 is its default), so 25 is the lowest you can use.

Optional second step. Give it your **normal** values:

    /config get 58                   shadows: 2 high, 1 off, 0 circles
    /fpsguard shadows <that number>
    /config get 165                  PC Armor Display: 0 or 1
    /fpsguard armor <that number>

Your choices are saved for each character. To load it every time, add `/addon load fpsguard` to `scripts/default.txt`.

| Command | What it does |
|---|---|
| `/fpsguard` | Short summary of the recording |
| `/fpsguard auto off` | Stop changing settings |
| `/fpsguard shadows off`, `/fpsguard armor off` | Leave that setting alone |
| `/fpsguard marker` | Preview the tag so you can drag it; type again to hide |
| `/fpsguard marker size 2` | Tag size, 1 to 5 |
| `/fpsguard mark <text>` | Add a note to the log |

The log is in `config\addons\fpsguard\`, one CSV file per day.

**If the game closes while something is lowered,** the game may keep the low value. `fpsguard` puts your saved values back the next time it loads.

## What we tested

On one PC (Windows 11, RTX 3060, game capped at 60 fps). These are rough observations, not benchmarks.

| Test | Result |
|---|---|
| Facing a town crowd, then facing a wall | About 46 and 58 fps: drawing characters is the main cost |
| Character limit 25 | Helped. Town: about 48 to 52 fps. Besieged: about 47-50 to 53-54 |
| Shadows off | Small effect at most |
| PC Armor Display | Seemed to help in a brief try |
| Effects filter | No clear difference in Besieged (other players' effects were mostly filtered already) |
| Draw distance (`drawdistance` addon) | No difference in a small town, where nobody was far enough to be dropped |
| Ignoring strangers' action packets | No clear difference in Besieged, so it was removed |
| Hiding players by changing their render flags | **Crashed the game.** Removed |

**Tip:** the game's `/hidetrust on` hides other players' Trusts. It costs you little to leave on.
