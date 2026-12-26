# MusicWidgitMac

A small floating music widget for macOS 13 or later. It shows the current track, artwork and progress
from Apple Music or Spotify, with previous, play/pause, next and a seek bar.

## Install

Needs Apple's command line tools (`xcode-select --install`).

```bash
./build.sh --install
```

This builds the app, copies it to `~/Applications` and opens it. The first time it reads a music app,
macOS asks for permission to control that app: choose Allow.

## Use

- Drag the widget anywhere; it remembers its position.
- The music note in the menu bar has **Keep on Top** (turn it off to sit on the desktop behind your
  windows), **Open at Login**, **Reset Position** and **Quit**.
- If both apps are open, it shows the one that is playing.

After a rebuild, macOS may ask for permission again.
