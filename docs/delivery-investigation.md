# Halo Ramp delivery investigation

## Status

Clock background speech is enabled in Debug and Release. Physical-device validation remains a requirement before publication. No locked iPhone result has been recorded. Issue [#7](https://github.com/jiahuei/talking-clock/issues/7) tracks the remaining product work, including the native macOS scope from [#4](https://github.com/jiahuei/talking-clock/issues/4).

## API evidence

- Apple's [AlarmKit overview](https://developer.apple.com/documentation/alarmkit) lists iOS/iPadOS 26 and Mac Catalyst; it does not list native macOS. A Catalyst build is not evidence of a native Mac delivery contract.
- The [AlarmKit sample](https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit) requires a widget extension for countdown presentations and warns that alarms may otherwise be dismissed without alerting. The timer includes an embedded countdown widget.
- [Custom alert sound names](<https://developer.apple.com/documentation/activitykit/alertconfiguration/alertsound/named(_:)>) resolve in the bundle or Library/Sounds. That page does **not** specify a maximum duration or promise continuous replay. Apple's [notification sound documentation](https://developer.apple.com/documentation/usernotifications/unnotificationsound) imposes a below-30-second limit on notification sounds; this is not proof that AlarmKit supports a 120-second speech cadence.
- [Voice prompt mode](https://developer.apple.com/documentation/avfaudio/avaudiosession/mode-swift.struct/voiceprompt) supports navigation-style speech routing. Ducking and interrupting spoken audio are documented options. A playback session and background mode permit ongoing playback; neither documents a right to resume arbitrary speech after a silent 15-minute suspension.

## Implemented

- Shared English clock, alarm-label and remaining-duration phrases; calendar-aligned clock boundaries and remaining-time timer multiples.
- Clock, Alarm and Timer screens, About sheet, natural time displays, and the reference's OKLCH sky and contrast tokens. Uses the bundled Newsreader and Geist variable fonts at the reference's weights and optical sizes.
- Clock starts off. Choosing 1, 5, 15 or 30 minutes creates a session. A Live Activity displays the next local time and a Stop button. If the activity cannot start, Clock shows a foreground-only message and clears queued speech when the app becomes inactive. Timer interval speech remains foreground-only.
- AlarmKit timer completion with a prepared "Time's up" sound, countdown widget and Stop control. Pause, resume and reset operate on the system timer before updating the local presentation. A stable dedicated timer identifier makes Reset possible after UI-state loss.
- Snooze migration from document version 1 to 2, including pending journal snapshots. Values valid under the old 1–30 contract clamp to 2–15; corrupt values are rejected and preserved. Editing an enabled parent leaves its already scheduled snooze intact.
- Named delete confirmations and separate cancel-snooze confirmations. Cancelling a child preserves its parent.
- Local in-app privacy text; the public policy URL still requires publication and review before submission.

## Clock audio and Stop

The app requests a Live Activity while the user is in Clock. It prepares up to three future speech clips at a time on an [AVAudioPlayerNode](https://developer.apple.com/documentation/avfaudio/avaudioplayernode) and replenishes the queue after playback. The player schedules audio at offsets from the first boundary. The app requests ducking during each clip and mixing between clips. It skips expired boundaries, replaces queued audio on interval or system clock changes, and never plays a silent loop.

**Off** and the Live Activity's **Stop announcements** control cancel queued audio and end the activity. Dismissing the activity or reaching [ActivityKit's eight-hour limit](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities) also ends the session. If an interruption or a hardware format change stops playback, choose an interval again. Force-quitting stops Clock. Relaunching starts with Clock off.

## Verify Clock speech before publication

Use the [normal Clock controls](../QUICKSTART.md#test-background-speech-on-an-iphone) on the release candidate. Select **5 min** and lock the iPhone for at least an hour without the debugger. Verify the spoken times against local boundaries, including after the initial three clips. Repeat with music, a podcast, the silent switch and Bluetooth. Test a 30-minute gap, a route change, an interruption and returning to the foreground. Confirm other audio recovers after each phrase. Check both ways to stop, activity dismissal, disabled Live Activities and force-quit.

Record the device, OS, build, expected and actual times, missed or repeated speech, audio restoration and Stop results in the PR. If locked delivery fails, resolve the failure before publication. A simulator build cannot establish that iOS will continue playback and refill the queue across long gaps.

## Outstanding acceptance gates

- Complete the locked iPhone checks above. Timer background announcements remain outstanding. A notification fallback requires a separate product decision.
- Verify actual AlarmKit sound duration and replay behavior for 30/60/120-second cadence on supported OS versions with the [alarm sound test](../QUICKSTART.md#test-alarm-sound-playback-on-an-iphone). AlarmKit has no ringing-interval setting and runs app code only when a button is tapped, so the cadence must live in the sound file. Developers report that custom sounds play once without repeating and recommend files under 30 seconds. The same test checks an alternative: a chain of short alarms at the ringing interval, whose Stop intent ends the rest of the chain. It depends on how overlapping alerts behave, whether the intent runs after a force-quit, and AlarmKit's undocumented alarm limit. Until a device result exists, the app retains a bounded tune-plus-phrase clip and does not expose a cadence setting it cannot honor.
- Compare native screenshots at 07:00, 12:00, 18:50 and 23:00 in both appearances. Validate accessibility sizes, VoiceOver focus, Reduce Motion, iPad, landscape and 12/24-hour settings.
- Validate the final timer alert and its sound after suspension, force-quit, restart/unlock, and system cancellation. Validate external pause/resume reconciliation from AlarmKit Live Activity timing, including devices where Live Activities are disabled or their timing is temporarily unavailable.
- Publish the privacy-policy URL and link it from About before App Review.

## Native macOS workstream from #4

Minimum OS and scheduling APIs remain undecided pending a Mac experiment. Preserve AlarmCore and provide a separate native scheduling/audio adapter. Do not substitute an in-process timer or notification for an iOS AlarmKit alarm or advertise unverified quit/sleep delivery on Mac.

Evaluate native UserNotifications for visible system delivery and AVFoundation for speech while running; document any silent-mode/Focus, custom-sound, repeat, and audio-route limits. Evaluate a menu-bar entry point and optional ServiceManagement login item only after choosing the lifecycle contract. Closing a window must be distinguished from quitting the process.

Before shipping the desktop workstream:

- Specify whether a missed alarm is surfaced, skipped, or rescheduled after sleep/relaunch, with no accidental re-arming.
- Implement the shared three-tool behavior with native keyboard access, VoiceOver, local recoverable persistence, and Halo Ramp light/dark layout.
- Add a native macOS target, build/launch CI and signing instructions.
- Test window closure, minimization, lock, quit, sleep/wake, restart, permission changes, muted audio, Focus, headphones/Bluetooth and output changes on a real Mac.
- Retain calendar/DST/time-zone and scheduling/persistence failure tests; verify edits remove obsolete schedules and snoozes preserve repeats.

The macOS checklist is intentionally not marked implemented by this iOS PR.
