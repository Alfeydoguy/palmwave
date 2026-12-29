# Palmwave

A Mac app that lets you control the computer with one hand, through the webcam.

I decide what to build, how it should work, and when it is right. AI coding agents write most of the code under my direction.

**Status:** built in December 2026, still being tuned.

## What your hand does

| Hand | Action |
|---|---|
| Open palm, held for 1 second | Wakes it up |
| Fist | Plays or pauses music |
| Three fingers up | Skips to the next track |
| Pinch and move up or down | Changes the volume |
| Open palm swipe | Switches desktop |
| Thumbs down, held for 1 second | Turns the camera off |

Control + Option + Command + P switches to pointer mode. There, pointing moves the pointer, a pinch of thumb and index finger
clicks, and a pinch that moves drags.

Control + Option + Command + G pauses it at any time.

## How it works

Apple's hand tracking finds 21 joints in each camera picture. The app's own rules turn those joints into clicks, drags and
commands. Pictures stay on the Mac and are never saved.

## What I learned

The rules on paper did not fit a real hand, so I recorded mine and tuned against that. Those recordings are now the tests.
They hold joint positions only, no pictures. One is five minutes of normal desk work, where nothing should click.

## Run it

You need macOS 14, Apple's Command Line Tools and an Apple Development certificate (a free Apple ID works).

```bash
./build.sh && open build/Palmwave.app
```

macOS asks for the camera and for Accessibility, which lets the app move the pointer. Run the tests with `swift test`.

## Where things are

| Folder | What it holds |
|---|---|
| `Sources/PalmwaveCore/` | The gesture rules, with no camera code, so recordings can test them |
| `Sources/Palmwave/` | The app: camera, menu bar, clicks and keys |
| `Tests/` | The tests and hand recordings |
| `phase0/` | The first throwaway test app |
| `gesture-control-spec.md` | The plan I gave the AI agent |
| `NOTES.md` | Working notes |
