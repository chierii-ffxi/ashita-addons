# mytv

Watch your own videos in a corner of the screen while you sit in town. A small in-game window browses your video folder, and the video plays in an [mpv](https://mpv.io) window on top of the game. No game files are changed.

![The mytv window and a video over the game](screenshot.png)

*File names are placeholders and the video is softened.*

**Play the game in borderless window mode.** The video cannot sit on top of exclusive full screen.

## You need mpv

Install it one of these ways:

- Download it from [mpv.io](https://mpv.io/installation/) and unpack it to `C:\mpv`
- With Chocolatey: `choco install mpv`
- With Scoop: `scoop install mpv`

The addon looks for `mpv.exe` in those places and on your `PATH`. If it is somewhere else:

```
/mytv mpv D:\tools\mpv\mpv.exe
```

## Use

```
/addon load mytv
/mytv folder D:\Videos
```

Your Windows `Videos` folder is used until you set another one. `/mytv` shows or hides the window, which you can resize by dragging its corner. Click through your folders, then click a video. The videos after it in the same folder are queued. The last video you played is shown in yellow, and so are the folders leading to it.

| In the window | |
|---|---|
| Continue | Your last video, from where you stopped |
| Pause, -10s, +30s, Skip OP, Prev, Next, Stop | Playback. Skip OP jumps 85 seconds |
| Subtitles, Audio | Switch subtitle or audio track |
| Small, Medium, Large, Huge and four corners | Size and place of the video |
| Click through video | Mouse clicks reach the game underneath |

Commands: `/mytv continue`, `pause`, `next`, `prev`, `stop`, `folder [path]`, `mpv [path]`.

## Chat over the video

With the video in front of you, shouts can be missed. `/mytv shouts` turns on an
overlay at the bottom left of the video: each line stays 20 seconds, four at most.

| Command | What it does |
|---|---|
| `/mytv shouts [on\|off]` | Turn the overlay on or off (off at first) |
| `/mytv shouts test` | Show a test line |
| `/mytv shouts modes 10 11 12` | Which chat to show: 10 shout, 11 yell, 12 tell (the default), 9 say, 13 party, 14 linkshell |

## Good to know

- The game music is muted while a video is open, and restored when you stop or close it. It comes back briefly after zoning before it is muted again. This was tested with an English client.
- If you use [mybgm](../mybgm/), your music pauses while a video runs and comes back while the video is paused. Starting or resuming the music pauses the video.
- Copy-protected streaming services do not play in mpv. This addon is for your own files.
- Some non-English file names may show as `?` in the list.
