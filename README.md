# MusicWidgitMac

A floating music widget for macOS 13 or later that looks like a vinyl player. It shows what is playing in
Apple Music or Spotify: the artwork is the record's label, the record spins while music plays, and the
tonearm moves inward as the track progresses. It has previous, play/pause, next and a seek bar.

## Install

Needs Apple's command line tools (`xcode-select --install`).

```bash
./build.sh --install
```

This builds the app, copies it to `~/Applications` and opens it. The first time it reads a music app,
macOS asks for permission to control that app: choose Allow.

## Use

- Drag the widget anywhere; it remembers its size and position. By default it has no background, only the record and controls.
- Point at the widget and drag the grip on its left or right edge. Once it is wide enough, the controls move
  beside the record; make it narrow again to put them back underneath. **Controls on the Side** in the menu does the same.
- Drag a corner to make the whole widget larger or smaller. There is no maximum size.
- **Font** in the menu lists the system styles and every installed font that has Latin letters.
- **Text Colour…** in the menu opens the macOS colour picker for the text, buttons and progress bar.
- **Show Background** adds a rounded panel behind the widget. **Background Colour…** opens the same picker for it,
  with an opacity slider.
- Right-click the widget for the same menu as the music note in the menu bar.
- The music note in the menu bar also has **Keep on Top** (off by default, so the widget sits on the
  desktop behind your windows), **Open at Login**, **Reset Size and Position** and **Quit**.
- If both apps are open, it shows the one that is playing.

After a rebuild, macOS may ask for permission again.
