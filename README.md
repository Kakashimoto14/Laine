<p align="center">
  <img src="docs/images/banner.png" alt="Laine. Know your cycle. Keep it private. The Today and Calendar screens on two phones." width="100%">
</p>

<p align="center">
  <a href="https://github.com/Kakashimoto14/Laine/releases/latest/download/Laine-arm64-v8a.apk"><b>Download for Android</b></a>
  &nbsp;·&nbsp; <a href="RELEASE_NOTES.md">What's new</a>
  &nbsp;·&nbsp; <a href="docs/ARCHITECTURE.md">How it works</a>
</p>

Laine is a period and cycle tracker that keeps health data on the phone. There is no account, no ads and no tracking, and it works offline. It is designed for the Philippines and Southeast Asia first, and Ask Laine understands English, Filipino and Taglish.

**Want to look first?** Install it and tap **Look around with sample data**. The whole app opens on made-up entries. You don't need a PIN, and nothing is saved.

## What it does

| Today | Insights | Ask Laine |
| :---: | :---: | :---: |
| <img src="docs/images/today.png" alt="Today: a dial of the whole cycle with a ball of yarn on the current day" width="250"> | <img src="docs/images/insights.png" alt="Insights: How close Laine was, with each past prediction next to the day the period came" width="250"> | <img src="docs/images/ask.png" alt="Ask Laine answering a question about cramps in Filipino" width="250"> |
| The whole cycle on one dial. Drag the ball of yarn to look at any day. | How close past predictions were, the symptoms that keep coming back, and a one-page PDF for a doctor. | Answers from a bundled library with sources, matched on the phone. No AI service involved. |

| Calendar | Partner Mode | First run |
| :---: | :---: | :---: |
| <img src="docs/images/calendar.png" alt="Calendar in the dark theme, with logged and expected period days" width="250"> | <img src="docs/images/partner.png" alt="Partner view: what the partner sees and ways to help" width="250"> | <img src="docs/images/welcome.png" alt="Welcome screen with an example dial" width="250"> |
| Logged days, likely fertile days and the next three expected periods. | She picks what to share. It is end-to-end encrypted before it leaves her phone. | Try the dial, look around, or import past periods from Flo. |

The pictures use sample entries. Laine also covers pregnancy, after birth, trying to conceive, perimenopause and first periods.

## How it is built

- **Encrypted at rest.** The database uses SQLite3MultipleCiphers. Its random 256-bit key is wrapped with a key made from the PIN and kept in the Android Keystore.
- **A decoy PIN.** It opens a separate encrypted database, so the real one is never touched.
- **Network code in two files only.** One downloads updates from GitHub, and the other carries encrypted Partner Mode data. The build fails if network code appears anywhere else.
- **Predictions that admit doubt.** The engine is plain Dart with no Flutter code, and always gives an 80% range with a confidence label. [`accuracy_test.dart`](test/accuracy_test.dart) checks on every build, with simulated cycles based on published data, that those ranges hold the real date about 80% of the time.
- **Accessibility checked on every build.** Tests open every main screen in both themes and check labels, target sizes, colours and 200% text.
- **Signed releases.** GitHub Actions tests, builds and signs the APK and starts it on an emulator before publishing it. The in-app updater verifies each download.

Built with Flutter, Riverpod and Drift, with Kotlin for the Android parts and Supabase for the optional partner relay.

## Status

Laine is at v0.14.0 and is not production-ready yet. The health library still needs review by an OB-GYN, and there has been no independent security audit. The Android build is tested and published; the iOS project is included but not built in CI. The open items are in the [release checklist](docs/RELEASE_READINESS_CHECKLIST.md).

Laine is a general-wellness tracker. It is not a method of birth control and does not diagnose.

## Run it yourself

You need Flutter 3.50 or newer, Java 17 and the Android SDK.

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter test
flutter run
```

## Read more

| | |
| --- | --- |
| [Architecture and privacy](docs/ARCHITECTURE.md) | What is stored, how it is encrypted, and the code layout |
| [Development](docs/DEVELOPMENT.md) | Build, CI, signing and the partner relay |
| [Design system](docs/DESIGN_SYSTEM.md) | Colour, type, layout and the rules the build enforces |
| [Security review](docs/SECURITY_REVIEW.md) | Threat model and known limits |
| [Milestone history](docs/HISTORY.md) | What each version added |
| [Blueprint](docs/Laine_blueprint_v2.md) | The full product and clinical specification |
