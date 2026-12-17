# Development

For first-time Mac setup and the complete release process, see the [App Store publishing guide](docs/app-store-publishing.md).

## Web app and GitHub Pages

Run these commands from the repository root. The site has no build step or package installation. Tests use Node.js 24 and Git.

```sh
node --test tests/*.test.mjs
python3 -m http.server 8000 --bind 127.0.0.1 --directory web
```

1. Open [Talking Clock locally](http://127.0.0.1:8000/). Use localhost or HTTPS for browser APIs. Tap the clock to test speech and select an interval to see the next announcement.
2. Save a test alarm a minute ahead. Preview its sound and try snoozing, cancelling the snooze and deleting the alarm. After a reload, enable sound when prompted. Missed one-time alarms are retired when the page reopens.
3. Try a custom timer of 35 seconds with announcements every 30 seconds. Check pause, resume, the remaining-time announcement and the final alert. Keep one tab active throughout. The browser cannot deliver a system alarm when the page closes.

The site bundles the Latin variable fonts from [Newsreader](https://fontsource.org/fonts/newsreader) and [Geist](https://fontsource.org/fonts/geist) via Fontsource 5.3.1. Their SIL Open Font Licenses are in `web/fonts/`. The iOS app bundles the same files, converted to TrueType for `UIAppFonts`, with the licenses in `ios/Sources/TalkingClock/Fonts/`.

### Publishing

In **Settings → Pages**, select **GitHub Actions** as the source. In **Settings → Environments → github-pages**, allow deployments from `main` and trusted same-repository pull request refs. The workflow needs permission to deploy Pages and write PR comments. See [GitHub’s custom Pages workflow guide](https://docs.github.com/en/pages/getting-started-with-github-pages/using-custom-workflows-with-github-pages).

[The Pages workflow](.github/workflows/pages.yml) runs on pushes to `main`, PR open, reopen, update and close events, and manual dispatch. Each run publishes `web/` from the latest `main` at the site root and each open same-repository PR’s head at `pr-preview/<number>/`. Fork PRs and branches without the site are skipped. Only put public files in `web/` and use relative asset paths. Before the first web PR merges, the root shows a short placeholder.

After a successful deployment the bot posts or updates one preview link per PR with its source commit. Closing a PR removes its directory on the next deployment and retires the link. To verify a deployment, open the Pages environment URL and the PR link, then compare the comment’s commit with the PR head. Use synthetic alarms for previews. All previews share the Pages origin even though the app uses separate storage keys for each path.

## Run on iPhone or simulator

1. Install Xcode 26+ on a compatible Mac.
2. Open `ios/TalkingClock.xcodeproj` and select the shared `TalkingClock` scheme.
3. Select an iOS 26+ simulator, or connect an iPhone and select your development team under Signing & Capabilities. Change the bundle identifier if necessary.
4. Run, add an alarm, and allow alarm access when asked. Permissions are requested when enabling an alarm, not at launch.
5. Preview the spoken sound in the editor. To test system delivery, set an alarm a few minutes ahead, save, then lock the device.

The app uses an English voice. With speech off, it uses the system alarm sound. To snooze, tap Open on the system alert and use the app's Snooze button; system Stop dismisses the alarm. Timer completion uses an AlarmKit countdown with a Live Activity. Timer interval speech still requires the foreground. Clock uses its own Live Activity for background announcements.

## Test background speech on an iPhone

1. Install a Debug or Release build on an iPhone with Live Activities enabled. Launch from the Home Screen without the debugger.
2. In **Clock**, select **1 min**. Wait for the next scheduled time to appear, then lock the phone. Check that the Live Activity shows the same time. Listen for at least four announcements to check that the queue refills.
3. Choose **Off** or tap **Stop announcements** on the Live Activity. Confirm the activity disappears and the next minute is silent. Choose another interval to restart.
4. With Live Activities disabled, confirm that Clock explains the foreground limitation. Leave the app, return later and check that it skips missed minutes.

Use the same controls for the [hour-long iPhone check](docs/delivery-investigation.md#verify-clock-speech-before-publication) before publishing. No launch arguments or special test mode are needed.

## Test alarm sound playback on an iPhone

Apple doesn't document how long a custom AlarmKit sound can be or whether it repeats. Debug builds include a test that answers this on a device.

1. Install a Debug build on an iPhone and allow alarms. Set the alarm volume.
2. Open **Clock**, tap the info button and choose **Alarm sound test**. It doesn't appear in Release builds.
3. Choose a test, lock the iPhone and start a stopwatch when it rings. Each clip plays the chime, then says how far into the clip it is. Test D uses the system sound for comparison.
4. Don't press **Stop** until the sound ends or 5 minutes pass. Note the last mark heard, whether "Start" played again, how long the sound lasted and whether the alarm stayed on screen.
5. **Test E** schedules three alarms a minute apart. Their **Stop** runs app code that should silence the other links, and the screen shows when that code last ran. Run it twice. First, leave link one on screen until link two rings, then tap **Stop** once. Second, force-quit Talking Clock after scheduling, then tap **Stop** on link one. Each time, wait for link three.
6. Run each test and record the results with the iPhone model, iOS version and build in the PR. **Cancel test alarms** removes any that haven't rung.

## Automated checks

From the repository root:

```sh
swift format lint --strict --recursive ios/Package.swift ios/Sources ios/Tests
swift test --package-path ios
xcodebuild -project ios/TalkingClock.xcodeproj -scheme TalkingClock -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
npx --yes prettier@3.8.3 --check '**/*.md' '.github/**/*.yml' .prettierrc
git diff --check
```

Formatting CI runs on every branch push. Swift checks use the official `swift format` tool bundled with Swift 6+, pinned to Swift 6.2.4 in CI. The `ios/.swift-format` configuration keeps four-space indentation and a 120-column line length. To apply formatting, run `swift format format --in-place --recursive ios/Package.swift ios/Sources ios/Tests` with the same toolchain. The archived `v0/` is excluded.

On pull requests, pushes to `main`, and tags matching `v*`, [iOS CI](.github/workflows/ios.yml) runs package tests, an unsigned simulator build, a launch smoke test and an unsigned Release build for iPhone on GitHub's `xcode-27` runner with Xcode 27.2 and an iPhone 17 simulator on iOS 27.2. CI checks that the packaged Release app declares background audio and Live Activities. Download `simulator-launch` for the normal launch and `simulator-screenshots` for named PNGs of Clock, About, Privacy Policy, alarms, both editor modes, ringing, snoozing, confirmations, Timer, and its custom picker. The workflow also exports captures completed before a UI test failure.

To repeat the screen checks locally, select an iPhone or iPad simulator running iOS 26 or later in the shared `TalkingClock` scheme and choose **Product > Test**. Open the test report to inspect the attachments, including the Clock and Timer controls at the largest accessibility text size.

[ScreenshotTests](ios/Tests/TalkingClockUITests/ScreenshotTests.swift) uses synthetic alarms, a separate timer store and simulated Clock playback and Live Activities. The alarm preview test uses the simulator's English speech synthesizer and may briefly play the chime and voice. The suite also checks the selected tab's orange tint. Physical-device delivery still needs the iPhone checks above.

## Storage and recovery

The app stores versioned JSON in Application Support/TalkingClock and generated PCM voice clips in Library/Sounds. Clips are keyed by their complete spoken phrase, including alarm labels; do not print their content in diagnostics. The archive's `clockSettings` key is not migrated because it contains interval-clock preferences, not alarms.

A change journal is saved before touching system alarms. Replacement alarms are scheduled before old registrations are cancelled. Enabled-parent edits preserve existing snoozes; disabling/deleting the parent cancels them. Version-1 snooze values migrate to the 2–15 minute range in records and recovery journals before validation. If a change fails, use **Retry sync** to finish it or **Discard change** to restore the previous configuration. A pending change blocks further edits; old schedules can remain active until retry succeeds. Relaunching does not automatically replay a pending change or re-arm a missing alarm. An unreadable file is preserved and writes are blocked.

One-time alarms and snoozes use fixed dates. Weekly alarms follow local wall-clock time through AlarmKit. The next-alarm display uses Calendar's next-valid-time/first-repeated-time policy; verify OS delivery behavior around DST on real devices.

## Device acceptance

Run the checklist in [the implementation plan](docs/implementation-plan.md) and [release checklist](APP_STORE_CHECKLIST.md). Test foreground, locked, terminated, restart/unlock, silent mode, Focus, authorization denial/revocation, repeat alarms, simultaneous alarms, and snooze. Check that the custom recording is audible and that old registrations stop firing after edits.

## Archived prototype

`v0/TalkingClock/TalkingClock.xcodeproj` is the original interval clock. It is preserved for reference and is excluded from the new app, tests, and formatting checks.
