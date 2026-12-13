# Talking Clock

This repository contains the iOS app and a [static web app](#web-app).

## iOS app

A native SwiftUI talking clock for iPhone and iPad on **iOS 26+**, with **Clock**, **Alarm**, and **Timer** tools and the Halo Ramp sky-and-ring design.

- **Clock** speaks the time on demand or every 1, 5, 15, or 30 minutes while the app is open.
- Alarm: one-time or weekly repeats, spoken time and label, previews, confirmed deletion, and 2–15 minute snoozes shown under their parent.
- Timer: presets or a custom 1-second to 23:59:59 duration, pause/resume/reset, foreground remaining-time speech, and an AlarmKit final alert with a countdown Live Activity.
- Local persistence and recoverable alarm scheduling; no account, analytics, purchases, or runtime network dependency.

In a Debug build, choose an interval on Clock and tap **Test background speech** to [try a short test on an iPhone](QUICKSTART.md#test-background-speech-on-an-iphone). Release builds still require the foreground for interval speech. Locked-screen delivery and selectable ringing cadence need physical-device verification. See [delivery status and remaining gates](docs/delivery-investigation.md) for details and the native Mac work tracked under #7.

Open `ios/TalkingClock.xcodeproj` in **Xcode 26+**, select the shared `TalkingClock` scheme, and run. See [QUICKSTART.md](QUICKSTART.md) for signing, tests, and device checks.

To ship the app, follow the [App Store publishing guide](docs/app-store-publishing.md), from installing Xcode on your MacBook through signing, TestFlight, review, and public release.

The alarm voice is a recording of its configured time and label; it does not change while ringing. Delayed delivery or a DST adjustment can differ from the recorded time. Custom sound behavior must be validated on physical iOS hardware before release; see [APP_STORE_CHECKLIST.md](APP_STORE_CHECKLIST.md).

## Web app

The browser version speaks the local time, saves one-time and weekly alarms with snoozes, and announces timer progress and completion. It uses the browser’s English speech synthesis and generates the chime with Web Audio. Alarms are stored locally, independently of the iOS app.

**Keep one tab active and your device awake.** A browser can suspend audio and timers in a background tab. Closing the page stops the timer and announcements. Use a system alarm for important reminders.

To run locally, use `python3 -m http.server 8000 --bind 127.0.0.1 --directory web` and open [localhost](http://127.0.0.1:8000/). See [web development and GitHub Pages](QUICKSTART.md#web-app-and-github-pages) for tests, deployment settings and pull request previews.

## Repository

- `web/` holds the static site. `scripts/pages.mjs` packages it for GitHub Pages and `tests/` covers browser logic and PR previews.
- `ios/`: current app, Xcode project, Swift package, configuration, and tests.
- `ios/Sources/TalkingClock/`: SwiftUI screens, AlarmKit adapter, and AVFoundation audio.
- `ios/Sources/AlarmCore/`: records, calendar calculations, persistence, and recoverable store.
- `ios/Tests/AlarmCoreTests/`: domain and failure-path tests; run `swift test --package-path ios` from the repository root.
- `v0/`: original prototype, preserved unchanged.
- [Specification](docs/SPEC.md), [conventions](docs/CONVENTIONS.md), and [implementation plan / v0 review](docs/implementation-plan.md).
