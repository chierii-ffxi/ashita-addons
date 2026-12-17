# ashita-addons

Small addons for [Ashita v4](https://ashitaxi.com/) (Final Fantasy XI).

## Hints

Deliberately small. Each one only reads what the game already shows you (chat,
your own status effects and skills) and tells you something. They send nothing to the game
and never act for you. Other addons do more, but these are meant to be a light
touch for players who want a reminder and not an assistant.

| Addon | What it does |
|---|---|
| [chainhint](chainhint/) | Reminds you which of your weapon skills chain with the one you just used |
| [foodhint](foodhint/) | Tells you when your food wears off, and once more three minutes later |
| [dihint](dihint/) | Tells you where Domain Invasion is next, from the last Unity announcement |

## For the official macro books

For players who do not use GearSwap and keep their gear in the game's own macro
books and equipment sets. Both only read your macro and equipment files.

| Addon | What it does |
|---|---|
| [bookexport](bookexport/) | Exports and checks your macro books and equipment sets as readable Markdown |
| [gearhint](gearhint/) | On job change, lists gear your macros use that is not in your inventory or wardrobes |

## Music and video

Both need [mpv](https://mpv.io).

| Addon | What it does |
|---|---|
| [mybgm](mybgm/) | Shuffles your own music in place of the game music |
| [mytv](mytv/) | Browse and watch your videos on top of the game, with game chat shown over them if you like |

## Other tools

| Addon | What it does |
|---|---|
| [checklist](checklist/) | In-game daily, weekly and monthly to-do window, with a few lines for notes |
| [ahlist](ahlist/) | Writes your stock to a file, sorted by what to auction next |
| [fpsguard](fpsguard/) | Lowers a few game settings while the frame rate is low, then restores them |

## Install

1. Download this repository (**Code > Download ZIP**).
2. Copy the addon's folder (for example `checklist`) into Ashita's `addons` folder.
3. In game, type `/addon load checklist`.

To load it every time, add that line to Ashita's `scripts/default.txt`.

Third-party tools are against Square Enix's terms of service. Use at your own risk.

## License

[MIT](LICENSE)
