# mybgm

Shuffles **your own music** in place of the game's background music. It mutes the game music with the game's own `/mutebgm`, and does so again after each zone. No game files are changed.

![The mybgm window over the game](screenshot.png)

*The track and folder names are placeholders. Show the window with `/mybgm gui`.*

## You need mpv

The addon plays your files with [mpv](https://mpv.io), a free media player, so FLAC, MP3, M4A, WAV and most other formats work. Install it one of these ways:

- Download it from [mpv.io](https://mpv.io/installation/) and unpack it to `C:\mpv`
- With Chocolatey: `choco install mpv`
- With Scoop: `scoop install mpv`

The addon looks for `mpv.exe` in those places and on your `PATH`. If it is somewhere else, tell it once:

```
/mybgm mpv D:\tools\mpv\mpv.exe
```

## Use

```
/addon load mybgm
/mybgm folder D:\Music
/mybgm play all
```

Your Windows `Music` folder is used until you set another one. Settings are saved.

| Command | Action |
|---|---|
| `/mybgm play [folder]` | Shuffle a folder inside your music folder. `all` plays everything. Without a folder, repeats your last choice |
| `/mybgm play rach` | The start of a folder name is enough (capitals, spaces and dashes do not matter). If several match, it lists them |
| `/mybgm gui` | Show or hide a small window: the current track, Pause / Prev / Next / Stop, volume, and a list of your folders. Off until you ask for it |
| `/mybgm next`, `prev`, `pause` | Control playback |
| `/mybgm stop` | Stop, and bring the game music back |
| `/mybgm vol [0-100]` (or `volume`) | Show or set the volume |
| `/mybgm folder [path]` | Show or set your music folder |
| `/mybgm mpv [path]` | Show or set where mpv is |
| `/mybgm mute` | Flip the game music, if it gets out of step |

## Good to know

- With [mytv](../mytv/): starting or resuming your music pauses the video. Use `/mybgm pause` rather than `stop` during a video, because `stop` brings the game music back.
- The game music comes back briefly after zoning, before the addon mutes it again.
- If the game crashes, your music may keep playing. Load the addon and type `/mybgm stop`.
- The game's messages are read to know whether its music is muted. This was tested with an English client.
