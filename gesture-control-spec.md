Palmwave: Webcam Gesture Control for Mac

Working name. Change it if you want.

How to use this file (for Riley)
Install Xcode from the App Store and open it once.
Make an empty folder and put this file in it.
Open Claude Code in that folder and paste this prompt:

Read gesture-control-spec.md. Build V1 only. Start with Phase 0 and stop at each CHECKPOINT so I can test with my hand. Do not start V2 until I tell you that the V1 gate passed. If you find an error in the spec, tell me before you change the design.

Instructions for Claude Code
You cannot see the camera or feel delay. Stop at each CHECKPOINT, give Riley short test steps, and wait for the result.
Never say that a gesture works because the code compiles.
All thresholds here are starting values, not measured facts. Keep them in one Tuning.swift file.
Riley directs the work but does not hand-write code. Explain choices in plain language.
Before you start, check the macOS version, chip, Xcode version, and available cameras.
1. Shared design
Goal

A menu bar app that lets Riley control a Mac with one hand through the webcam.

V1: wake gesture plus four simple commands.
V2: a separate pointer mode with move, left click, drag, and right click.
Assumptions (correct these if they are wrong)
Personal use on one Mac. No App Store release.
One user, one hand, approximately 0.5 to 2 m from the camera.
Built for fun and for use when the hands are not on the trackpad. It does not replace the trackpad.
Not in scope

Two-hand gestures, custom gesture training, voice, eye tracking, accounts, analytics, cloud processing, and automatic updates.

This project fails if
It does things that Riley did not intend.
A mouse button stays pressed after tracking stops.
Riley cannot stop it immediately.
Approaches considered
Approach	Advantage	Disadvantage
Swift + Apple Vision (selected)	Native, no external model, one app to install	Gesture rules must be written and adjusted
Python + MediaPipe	Fast to prototype	Harder to package and to manage permissions
Fork an open source app such as Pawvis	Pointer control already exists	Riley must learn and maintain another person's design
Technology
Part	Choice
Minimum system	macOS 14
Interface	SwiftUI MenuBarExtra, no Dock icon (LSUIElement)
Camera	AVCaptureSession, 640x480, late frames discarded
Hand tracking	VNDetectHumanHandPoseRequest, maximumHandCount = 1
Pointer and keys	CGEvent
Media and volume keys	System-defined NSEvent media key events
Global hotkeys	Carbon RegisterEventHotKey
Dependencies	None from third parties
Data flow
Camera -> HandTracker -> HandFrame -> GestureEngine -> Action -> ActionPerformer
                                           |
                                     HUD + debug view
HandFrame holds a timestamp, joint positions, and confidence values.
GestureEngine is a pure state machine. It has no camera code and sends no system events, so recorded data can test it.
ActionPerformer is the only part that sends system events. It must have a dry-run mode that only writes to the log.
Known traps
Permission resets. macOS connects the Accessibility permission to the code signature. Ad hoc signing can break the permission after each build. Use a stable development certificate. A free Apple ID in Xcode is sufficient.
Silent failure. Without the Accessibility permission, tracking works but events do nothing. Check AXIsProcessTrusted() at launch and show a clear message.
Sandbox. Turn App Sandbox off for this personal build.
Coordinates. Vision uses a lower-left origin with values from 0 to 1. CGEvent uses a top-left origin in screen points. Mirror X so that movement feels natural. Put the conversion in one tested function.
Apple video reactions. macOS can add effects for thumbs up, thumbs down, and victory signs. Do not use these as gestures.
Distance. Never use raw distances. Divide by hand size (wrist to middle knuckle).
Desktop switching. Simulated Control + Arrow can fail, or the shortcut can be off in System Settings. Prove it in Phase 0.
Privacy
Process all frames on the Mac. Do not save video or images.
Make no network requests.
Test recordings contain joint positions only, and only when Riley starts a recording.
Stop the camera session fully when the app is paused.
2. V1: wake gesture and four commands
States
PAUSED  <-- hotkey -->  SLEEPING  -- palm 1 s -->  ACTIVE
                            ^                         |
                            +---- no hand for 10 s ---+
Paused: the camera is off.
Sleeping: the camera runs at approximately 10 fps. Only the wake gesture works.
Active: the camera runs at approximately 30 fps. Commands work.
Gestures
Gesture	Action	Starting rule
Open palm, still	Wake	Hold 1.0 s
Closed fist	Play or pause	Hold 0.3 s
Index, middle, and ring fingers up	Next track	Hold 0.4 s
Pinch (thumb + index), move up or down	Volume up or down	One step for each 0.25 hand size
Open palm swipe left or right	Change desktop	1.5 hand sizes in less than 0.4 s
Rules
A held gesture fires once. It fires again only after the pose changes.
Volume is the only gesture that repeats.
After each command, wait 0.8 s before the next one. Volume steps are the exception.
Ignore the return movement after a swipe.
After wake, the wake palm must not trigger a command. Require 0.3 s before commands start.
Ignore joints with confidence below 0.3. If the necessary joints are missing, do nothing.
If two gestures match, do nothing.
Safety
Pause hotkey: Control + Option + Command + G. It works in all states.
Automatic pause: pause when another app uses the microphone, because this usually means a call. Resume to Sleeping when the microphone is free. Never resume if Riley paused manually. Add a setting to turn this off.
Pause when the Mac sleeps or the screen locks.
Interface
Menu bar icon: a different icon for Paused, Sleeping, and Active.
Menu: Pause or Resume, camera selection, launch at login, automatic pause, debug view, Quit.
HUD: a small icon near the top of the screen for 0.6 s when a gesture fires. It must not take focus or block clicks.
First launch: one window that explains and requests the Camera and Accessibility permissions.
Debug view: live joints, current state, detected gesture, confidence, frame rate, and dry-run switch.
Build phases
Phase 0: prove the risks

Make throwaway code that (a) shows live hand joints, (b) sends play or pause, volume, and next track, and (c) changes the desktop.

CHECKPOINT 0: Riley confirms that all three work. If desktop switching fails, tell Riley and propose a replacement command.

Phase 1: app structure

Menu bar app, permissions, camera states, pause hotkey, and debug view.

CHECKPOINT 1: The camera light goes off when paused. Permissions stay after a rebuild.

Phase 2: gesture engine

Build the state machine in dry-run mode. Add a tool that records joint positions to JSON. Riley records each gesture 10 times, plus 5 minutes of normal desk movement. Use these files as test data.

CHECKPOINT 2: Riley sees the correct gesture names in the debug view.

Phase 3: real actions

Connect the actions, HUD, automatic pause, and settings.

CHECKPOINT 3: Riley does the V1 gate test.

Automated tests
Coordinate conversion, including mirroring.
Each gesture fires once from its recording.
Normal desk movement fires no commands.
Low confidence and missing joints fire nothing.
The 10 s timeout and all pause paths work.
V1 GATE

Use V1 for one full workday. All must pass:

[ ] No more than 2 false triggers
[ ] Each command works at least 9 times out of 10
[ ] The pause hotkey works every time
[ ] The app does not make the Mac noticeably slow or hot

If V1 fails, correct V1. Do not start V2.

3. V2: pointer mode
Mode rules
V2 adds a second mode. Command mode is V1 with no changes. Pointer mode is new.
Only one mode is active. V1 commands do not work in Pointer mode.
Change modes from the menu or with Control + Option + Command + P.
Wake opens the last mode used. The menu bar icon shows the mode.
There is no mode-change gesture in V2, because it would increase false triggers.
Gestures
Gesture	Action
Open, relaxed hand moves	Move pointer
Closed fist	Clutch: pointer stops while the hand moves back to a comfortable position
Quick pinch, thumb + index	Left click
Two quick pinches, thumb + index	Double click
Hold pinch, thumb + index, then move	Click and drag
Quick pinch, thumb + middle	Right click

An open hand moves the pointer, not a pointing finger. In a pointing pose, the middle finger curls toward the thumb, which can cause false right clicks.

Pointer movement
Track the index knuckle (MCP joint), not the fingertip. The fingertip moves during a pinch.
Use relative movement, like a trackpad. Slow movement gives low speed for accuracy. Fast movement gives high speed for distance.
Smooth with a One Euro filter. It smooths more at low speed and less at high speed.
Ignore very small movements.
When the hand returns or the fist opens, start from the current pointer position. The pointer must never jump.
Keep the pointer inside the connected displays.
Pinch detection
Pinch distance = thumb tip to fingertip, divided by hand size.
Start below 0.25. End above 0.40. The gap prevents flicker.
Require 2 consecutive frames.
If both pinches match, use the smaller distance. If they are almost equal, do nothing.
Click and drag logic
Pinch starts: freeze the pointer and send left mouse down.
Hand stays inside the dead zone (0.15 hand size): keep the pointer frozen.
Hand moves past the dead zone: unfreeze and send left mouse dragged events.
Pinch ends: send left mouse up.
For a double click, set the CGEvent click state to 2 when the second pinch starts inside the system double-click interval.

For a right click, send right mouse down and up when a thumb + middle pinch ends within 0.4 s. If the hold is longer, do nothing.

Stuck button protection (mandatory)
Track every mouse down that the app sends.
If tracking is lost during a drag, wait 150 ms, then send mouse up.
Send mouse up immediately on pause, mode change, sleep, screen lock, camera failure, and normal quit.
At launch, send mouse up if a flag on disk shows that the last session ended during a drag.
Settings

Pointer speed, smoothing, pinch sensitivity, and left or right hand. Add a reset button.

Build phases
Phase 4: movement only

CHECKPOINT 4: Riley moves to all four corners, uses the clutch, and holds the pointer still. No jumps.

Phase 5: left click and double click

CHECKPOINT 5: Click 20 normal-size buttons. No more than 2 misses. If this fails, do not continue to Phase 6.

Phase 6: drag and right click

CHECKPOINT 6: Riley does the V2 gate test.

Automated tests
One pinch gives exactly one mouse down and one mouse up.
Small movement during a pinch does not start a drag.
Tracking loss for less than 150 ms keeps the drag.
Every exit path releases the button.
Clutch release causes no pointer jump.
All V1 tests still pass.
V2 GATE
[ ] Left click: at least 18 of 20
[ ] Right click: at least 18 of 20
[ ] Drag a file to a folder: at least 8 of 10
[ ] Zero stuck mouse buttons, including when the hand leaves the frame during a drag
[ ] 10 minutes of normal hand movement in Sleeping state: zero clicks
[ ] Riley says that the delay is acceptable
Known limits to accept

Small targets and text selection will be difficult. Poor light decreases accuracy. Long use will tire the arm. More code will not fully correct these limits.
