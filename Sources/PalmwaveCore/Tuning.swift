import Foundation

/// Every threshold lives here. Values marked "measured" fit Riley's recordings of 2026-12-23.
/// The others are still starting guesses.
/// "Hand sizes" means the distance from the wrist to the middle knuckle.
public enum Tuning {
    // MARK: Camera and modes
    /// Joints below this confidence are ignored.
    public static let minConfidence: Float = 0.3
    /// Active goes back to Sleeping after this long with no hand.
    public static let noHandTimeout: TimeInterval = 10
    /// Hand checks per second while Sleeping and while Active.
    public static let sleepingFPS: Double = 10
    public static let activeFPS: Double = 30

    // MARK: Finger shapes
    /// (fingertip to wrist) / (middle finger joint to wrist). Above: straight. Below: curled. Between: neither.
    public static let extendedRatio = 1.15
    public static let curledRatio = 1.05

    /// The same ratio for the little finger, which stays half open in a three-finger pose.
    /// Above: open palm. Below: three fingers. Measured: palms 1.30+, three fingers up to 1.23.
    public static let littleOpenRatio = 1.25

    // MARK: Raised hand
    /// Gestures start only when the middle knuckle is above this height (0 is the top of the picture).
    /// Measured: real gestures 0.34 to 0.61, false ones at the desk 0.69 to 0.88.
    public static let raisedLimit = 0.65

    // MARK: Held gestures
    /// Average joint confidence for the wake palm. Measured: real 0.87+, false up to 0.76.
    public static let wakeConfidence: Float = 0.8
    /// Largest tilt of the wake palm from upright, in degrees. Measured: real up to 21, one false 47.
    public static let wakeTilt = 40.0
    public static let wakeHold: TimeInterval = 1.0
    /// The wake palm must stay within this many hand sizes.
    public static let wakeStillness = 0.35
    public static let fistHold: TimeInterval = 0.3
    /// Average joint confidence to fire three fingers or to start a pinch. Measured: real three fingers 0.76+,
    /// false ones at the desk about 0.65. Fists are not checked, because real ones go as low as 0.62.
    public static let clearConfidence: Float = 0.7
    public static let threeFingersHold: TimeInterval = 0.4
    /// A tracking dropout shorter than this does not cancel a hold.
    public static let dropout: TimeInterval = 0.15
    /// The same, while Sleeping, where frames are further apart.
    public static let sleepingDropout: TimeInterval = 0.3
    /// After a held gesture fires, the pose must be gone this long before it can fire again.
    public static let release: TimeInterval = 0.4

    // MARK: Sticky buttons. Starting guesses, not measured.
    /// 0 to 1: how much of the pointer speed is taken away over a small button.
    public static let sticky = 0.65
    /// Pointer speed in points per second. Below the first value it is fully sticky, above the second not at all.
    /// Measured: about 2400 on the way somewhere. At 250 and 800, Riley did not notice any stickiness.
    public static let stickySlowSpeed = 700.0
    public static let stickyFastSpeed = 2000.0
    public static let stickySpeedTime: TimeInterval = 0.08
    /// Larger things are easy to hit, so they are not sticky. In points. Wide but low rows, as in a sidebar, are not easy.
    public static let stickyMaxHeight = 100.0
    public static let stickyMaxWidth = 1000.0
    /// How often to ask what is under the pointer, and how long to wait for one answer.
    public static let stickyAskEvery: TimeInterval = 0.02
    public static let stickyPatience: TimeInterval = 0.1

    // MARK: Thumbs down (pause). Starting guesses, not measured. All in hand sizes.
    /// Thumb tip below its base, and below every other joint.
    public static let thumbsDownLength = 0.4
    public static let thumbsDownBelow = 0.2
    /// Fingertips at most this far from their knuckles, so the hand is closed.
    public static let thumbsDownCurled = 0.8
    public static let thumbsDownHold: TimeInterval = 1.0
    public static let thumbsDownStillness = 0.35

    // MARK: Mode switch (thumb, index and middle finger out)
    /// How far the thumb tip points outward from the index knuckle, along the line of the knuckles, in knuckle widths.
    /// Measured: 0.69 to 0.92. Pointing with two fingers: usually 0.54.
    public static let switchThumbOut = 0.62
    /// Thumb tip to its middle joint, so the thumb is straight. Measured: 0.77 to 0.86. Pointing: usually 0.54.
    public static let switchThumbLength = 0.7
    /// Index tip above its knuckle, so the fingers point up and not at the screen. Measured: 0.84 and more. Pointing: usually 0.5.
    public static let switchUpright = 0.75
    /// Index and middle tips above the ring and little tips, each from its own knuckle, in knuckle widths.
    public static let switchFingers = 0.5
    /// Measured: pointing with two fingers looked the same for up to 0.9 s.
    public static let switchHold: TimeInterval = 1.0
    /// The hand must stay within this many hand sizes.
    public static let switchStillness = 0.35
    /// The knuckles must be above this height.
    public static let switchLowLimit = 0.76

    // MARK: Waiting times
    public static let afterWake: TimeInterval = 0.3
    public static let afterCommand: TimeInterval = 0.8

    // MARK: Pinch (volume)
    public static let pinchStart = 0.25
    public static let pinchEnd = 0.40
    public static let pinchFrames = 2
    public static let volumeStep = 0.25

    // MARK: Swipe (desktop). Measured against all recordings, including normal desk movement.
    public static let swipeDistance = 1.2
    public static let swipeTime: TimeInterval = 0.5
    /// Up or down movement may be at most this share of the sideways movement.
    public static let swipeSlope = 0.7
    /// Share of the frames that must show open fingers. Fast movement blurs the rest.
    public static let swipeOpenShare = 0.5
    /// Tracking often drops out in the middle of a swipe. If one jump is more than this share of the swipe,
    /// the hand must be seen in two frames after it, so that one bad frame cannot count.
    public static let swipeMaxJump = 0.85
    /// The hand may not change size by more than this factor. Measured: the palm turns in a right swipe,
    /// so a real hand can look half as large at the end.
    public static let swipeSizeChange = 2.4
    /// Fastest believable movement, in hand sizes per second. Measured: real swipes reach about 30.
    /// A jump from one hand to the other was over 100.
    public static let swipeMaxSpeed = 45.0
    /// A swipe the other way is ignored this long, because it is usually the hand coming back.
    public static let swipeReturn: TimeInterval = 1.5

    // MARK: Pointer mode (V2). Starting guesses, not measured.
    /// Pointer movement, in screen points per hand size, for a slow hand.
    public static let pointerGain = 700.0
    /// A fingertip travels about this many times as far as the knuckles. Movement is divided by it when the finger steers.
    public static let fingerReach = 1.4
    /// Closing the hand drags the fingertip down. On letting go, the pointer returns to where it was this long before.
    public static let pointerRewind: TimeInterval = 0.2
    /// The pointer glides for as long as the last camera frame took, within these limits, in small steps.
    public static let glideMin: TimeInterval = 0.02
    public static let glideMax: TimeInterval = 0.06
    public static let glideStep: TimeInterval = 1.0 / 120
    /// Click pinch: thumb tip to index tip, in knuckle widths. Measured: pinches mostly under 0.2, fists 0.28 and up,
    /// pointing 0.6 and up. The spec's 0.25 of a hand size would be 0.45 here, which is inside the fists.
    public static let clickStart = 0.25
    public static let clickEnd = 0.35
    /// Further apart than this, one frame ends the click. In between it takes two, so one bad frame does not split a click.
    public static let clickOpen = 0.6
    /// Tips this close touch for sure, so one frame is enough. Quick taps last only a few frames.
    public static let clickTouch = 0.15
    /// In some fists the thumb is as close as in a pinch, but then all fingertips are bunched together.
    /// This far from the nearest other fingertip, the index tip is pinching. Measured: fists nearly always under 0.31, pinches 0.25 to 0.6.
    public static let clickClear = 0.4
    /// The button is pressed this soon after the tips touch, or not at all.
    public static let clickDecide: TimeInterval = 0.25
    /// Riley's quick taps can look exactly like a fist. If the hand points again within this time, it was a tap.
    /// Measured: taps 0.25 to 0.55 s, fists 0.9 s and longer.
    public static let clickTap: TimeInterval = 0.6
    /// And the knuckles moved less than this, in knuckle widths. A fist that repositions the hand moves more.
    public static let clickTapMove = 0.6
    /// Consecutive pinched frames needed to press.
    public static let clickFrames = 2
    /// A pinch only clicks if the hand was pointing this recently.
    public static let clickAfterPointing: TimeInterval = 0.6
    /// The fingers are closing while their distance shrinks by more than this per frame.
    public static let clickClosing = 0.05
    /// The pointer goes back to where it was when the fingers began to close, at most this long ago.
    public static let clickRewind: TimeInterval = 0.4
    /// The pointer stays still this long after a release, while the finger opens. Also keeps double clicks in one place.
    public static let clickSettle: TimeInterval = 0.2
    /// A held button is released when the hand is lost for this long.
    public static let clickLost: TimeInterval = 0.15
    /// And when no camera frame arrives for this long, for example because the camera failed.
    public static let clickNoFrames: TimeInterval = 0.3
    /// Right click: pointing with index and middle finger. The middle tip is this far above the ring and little tips,
    /// each measured from its own knuckle, in knuckle widths. Measured: one finger at most 0.16, a raised middle finger about 1.5.
    public static let twoFingers = 0.4
    /// Only this long before the pinch counts, because the second finger is often raised just before it.
    public static let twoFingersTime = 0.15
    /// Two fingers must show in this share of the frames just before the pinch. If it is unclear, nothing is clicked.
    public static let twoFingersShare = 0.7
    /// A two-finger pinch held this long, or moved, holds the right button down. Measured: quick ones last up to 0.52 s.
    public static let rightHold: TimeInterval = 0.6
    /// Moving counts only after this time.
    public static let rightMoveAfter: TimeInterval = 0.2
    /// To hold the right button, the index tip must stand clear of the other tips (as in clickClear) or above them
    /// (as in pointStart) in most frames. Measured: 9 of 10 pinches. Fists: at most 0.37 and 0.26.
    public static let rightClear = 0.4
    public static let rightLead = 0.35
    public static let rightShare = 0.6
    /// The thumb often hides behind the fingers while pinched. The button stays down until the index tip rises by this
    /// many knuckle widths, or for this long at most.
    public static let hiddenRise = 0.35
    public static let hiddenTime: TimeInterval = 2
    /// While pinched, the hand must move this many hand sizes before a drag starts, so a click does not become a drag.
    public static let dragStart = 0.15
    /// Mouse acceleration, 0 to 1. A quick hand moves the pointer (1 + 6 x this) times as far
    /// as a slow one, and a very fast hand (1 + 12 x this) times.
    /// Slow movement stays the same whatever this is, so aiming stays precise.
    public static let pointerAcceleration = 0.3
    /// Acceleration starts at the first speed, reaches the first level at the second and the top at the third,
    /// in hand sizes per second. Measured: half of Riley's pointing is faster than 1.3, and 3% faster than 3.
    /// Low, so that small finger movements already accelerate: moving across 30% of the picture
    /// in half a second crosses the whole screen, and the hand stays in view.
    public static let pointerSlowSpeed = 0.2
    public static let pointerFastSpeed = 1.5
    public static let pointerTopSpeed = 3.5
    /// Seconds over which hand speed is averaged, so single noisy frames do not change the acceleration.
    public static let pointerSpeedTime: TimeInterval = 0.05
    /// Movements smaller than this many hand sizes are ignored.
    public static let pointerDeadZone = 0.03
    /// One Euro filter: smoothing for a still hand (Hz, lower is smoother), and how fast it lets go with speed.
    public static let pointerCutoff = 0.7
    public static let pointerCutoffPerSpeed = 1.2
    /// A hand cannot be faster than this many hand sizes per second. A larger jump is a tracking error.
    public static let pointerMaxSpeed = 20.0
    /// After a gap longer than this, movement starts again from where the hand is now.
    public static let pointerGap: TimeInterval = 0.08
    /// Pointing starts above this height and keeps going down to the lower limit (0 is the top of the picture).
    /// Lower than raisedLimit, because Riley points at 0.51 to 0.78 and pointing is hard to do by accident.
    public static let pointerStartLimit = 0.76
    public static let pointerLowLimit = 0.9
    /// How far the index fingertip is above the other fingertips, each measured from its own knuckle,
    /// in knuckle widths. Works when the finger aims at the screen, where the wrist and hand size do not.
    /// Measured on Riley's pointing: 98% above 0.62. Fists: 90% below 0.23. Open palms: below 0.
    public static let pointStart = 0.6
    public static let pointEnd = 0.35
    /// A hand narrower than this (knuckle width divided by hand size) is turned sideways and never points.
    /// Measured: pointing 0.68 and up, Riley's sideways fists 0.33 and down.
    public static let pointMinWidth = 0.5
    /// Knuckle width of an upright hand in hand sizes. Measured: 0.53 to 0.59.
    public static let knuckleWidth = 0.56
    /// Pointing frames needed before the pointer moves.
    public static let pointStartFrames = 3
    /// Frames of another shape before the pointer lets go. It does not move during those frames.
    public static let pointEndFrames = 2
}
