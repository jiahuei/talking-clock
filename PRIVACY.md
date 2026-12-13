# Privacy

Talking Clock is designed to work locally. It has no accounts, advertisements, analytics, or app-operated network service.

In the iOS app, alarm settings and generated spoken audio remain on the device, subject to the device's backup settings. AlarmKit authorization allows the system to schedule and present alarms. Speech synthesis does not require microphone or speech-recognition access.

The web app stores alarms and labels in the browser’s local storage. Clear the site’s data to remove them. Fonts and scripts load from the same site. Speech uses an installed English voice when available. The browser may use an online speech service for spoken text, including alarm labels, depending on its available voices. Avoid sensitive labels. GitHub Pages serves the published site under [GitHub’s privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

The implementation and final release metadata must be reviewed together before App Store submission. Report privacy questions through [GitHub Issues](https://github.com/jiahuei/ios-talking-clock/issues) without including sensitive information.
