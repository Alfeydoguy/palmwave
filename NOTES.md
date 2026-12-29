# Palmwave: working notes

Control a Mac with one hand through the webcam. Design: `gesture-control-spec.md`.

**Status:** V2 Phase 4 (pointer movement, no clicks yet). Waiting for Checkpoint 4. The V1 full-day gate is still open.

## Run

    ./build.sh && open build/Palmwave.app

Needs Apple Command Line Tools and an Apple Development certificate. Xcode is not needed.
Always start it with `open`, so macOS gives the permissions to this app and not to the terminal.

- Tests: `swift test`
- Check the pause hotkey and volume keys for real: quit Palmwave, then `open build/Palmwave.app --args --self-check` and read the log
- Pause or resume anywhere: Control + Option + Command + G
- Pause by hand: hold a thumbs down for 1 s, in either mode or while Sleeping. The camera is then off, so resume with the hotkey or the menu
- Switch between commands and pointer: Control + Option + Command + P, or hold thumb, index and middle finger out (a German "three") for 1 s. While Sleeping, it also wakes Palmwave
- Log (text only, no images): `~/Library/Logs/Palmwave.log`
- Recordings (joint positions only): `~/Library/Application Support/Palmwave/Recordings`. Copy them to `Tests/PalmwaveCoreTests/Recordings` to use them as tests.
- `phase0/` is the throwaway test app from Checkpoint 0.

## Differences from the spec

- Pointer mode: a pointing index finger moves the pointer, not an open hand (Riley's choice). The fingertip steers by default; Pointer Settings can switch to the whole hand (knuckles). An open palm or a fist holds it still.
- Click pinch: the limit is measured in knuckle widths (0.25), because the spec's 0.25 of a hand size overlaps with real fists while pointing. The index tip must also stand clear of the other fingertips, which it does not in a fist. A quick tap that looks like a fist still clicks if the hand points again within 0.6 s without moving away.
- Sticky buttons: the pointer slows down over buttons, links, list rows and whatever else an app says can be pressed, when it is already slow. Palmwave asks macOS only for the kind, size and place of what is under the pointer and whether it can be pressed. Pointer Settings can turn it off.
- Drag: pinch, then move the whole hand. The knuckles steer during a drag. A pinch with bunched fingers looks like a fist, so it can click but not drag. If only the thumb is hidden, the drag goes on for up to 2 s.
- Right click: point with index and middle finger, then pinch and open. It clicks when the fingers open. Held for 0.6 s or moved, the same pinch holds the right button down and drags. The spec's thumb + middle pinch does not work while pointing: in the recordings the thumb already rests on the middle fingertip much of the time. Not yet tested by hand.
