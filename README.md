# Laine

Laine is a private, offline-first menstrual and reproductive health tracker for Android and iOS, built with Flutter. The Android build is CI-tested, signed and published as a GitHub Release; the iOS project is included but not yet built in CI. It is designed for the Philippines and Southeast Asia first.

**Status:** Milestone 3 (blueprint v2.5). The specification and reference screens live in [`docs/`](docs/):

- [`docs/Laine_blueprint_v2.md`](docs/Laine_blueprint_v2.md): technical, clinical and QA blueprint (prediction engine, clinical rules, privacy, design system, QA gate).
- [`docs/Laine_prototype_screens_v2.4.pdf`](docs/Laine_prototype_screens_v2.4.pdf): all 38 locked prototype screens (Dawn and Dusk).

## Privacy and offline-first architecture

- **Health data never goes online.** The only network code in the app is the isolated updater in `android/app/src/main/kotlin/com/laine/app/AppUpdater.kt`. It uses `HttpURLConnection`, may only reach `github.com`, `objects.githubusercontent.com` and `release-assets.githubusercontent.com` over HTTPS (every redirect hop is checked), downloads only the update manifest and APK, and never sends vault data. `INTERNET` and `REQUEST_INSTALL_PACKAGES` exist only for it. CI fails the build if network APIs or non-GitHub URLs appear in any other Kotlin, Java or Dart file.
- **No ad, analytics, telemetry or HTTP packages.** Dart dependencies are limited to the Flutter SDK, `material_ui`, `flutter_riverpod`, `drift`, `sqlite3`, `path_provider`, `path`, `flutter_secure_storage`, `crypto`, `intl`, `pdf` and `pointycastle`.
- **Encrypted backups you control.** Backups are `.laine` files saved wherever you choose through Android's file picker, encrypted with a 12-word phrase (PBKDF2-HMAC-SHA256 with 210,000 iterations, AES-256-GCM). Laine never uploads them.
- **Encrypted at rest.** Data is stored in SQLite through `drift`, using SQLite3MultipleCiphers bundled by the `sqlite3` package's build hooks (`hooks: user_defines: sqlite3: source: sqlite3mc`). Every database is opened with `NativeDatabase.createInBackground`. The app checks `PRAGMA cipher;` before applying `PRAGMA key`, and refuses to open an unencrypted database.
- **Hardware-backed keys.** Each vault has a random 256-bit database key stored in the Android Keystore or iOS Keychain via `flutter_secure_storage`. PINs are never stored, only salted PBKDF2-HMAC-SHA256 hashes (100,000 iterations).
- **Physically isolated decoy vault.**
  - The real PIN opens `laine_vault.db`.
  - The optional decoy PIN opens a separate encrypted file, `laine_decoy.db`, with its own key. Real data is never decrypted or loaded during a decoy session.
  - The app locks itself when it goes to the background.
  - "Delete everything" removes both databases and every stored key.
- **No cloud backup.** `android:allowBackup="false"` plus data-extraction rules exclude all app data from cloud backup and device transfer.
- **Not a medical device.** Laine is a general-wellness tracker. It is not a method of birth control and does not diagnose. Predictions are always shown as an 80% range with a confidence label.

## Project layout

```
lib/
  engine/    Pure Dart engine: predictions, clinical rules, logger catalogue, Ask Laine, doctor report
  data/      Drift schema, encrypted vault, PIN hashing, repository
  report/    Offline PDF of the doctor report (package:pdf)
  backup/    12-word encrypted .laine backup format
  update/    Update manifest parsing and checks (the network part is native)
  state/     Riverpod session and tab state
  theme/     LaineTheme tokens (Dawn and Dusk)
  ui/        Lock screen, 5-slot shell, Today, Calendar, Insights, You, logger and sheets
assets/ask/  Bundled Ask Laine library: 47 articles (JSON, draft pending OB-GYN review)
assets/backup/ BIP-39 English word list for backup phrases
test/        Engine, rules, vault, end-to-end flow and widget tests
android/     Android app (com.laine.app): reminders, biometrics, launcher disguise, isolated updater
ios/         iOS Runner project (com.laine.app), generated from the Flutter 3.50 template
docs/        Blueprint v2.5 and v2.4 design screens
```

## Build and test locally

Requirements: Flutter stable (3.50 or newer), Java 17 and the Android SDK.

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # generates lib/data/database.g.dart
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

The arm64 release APK is written to `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`.

## Continuous integration

`.github/workflows/build-android-apk.yml` runs on every push to `main` and on manual dispatch. It:

1. Checks the privacy and rendering rules first: an allowlist of manifest permissions, no ad, analytics or networking packages, no network APIs or non-GitHub URLs outside `AppUpdater.kt`, no `BackdropFilter` or blur, no repeating animations.
2. Runs pub get, code generation, `flutter analyze` and `flutter test`.
3. Builds split-per-ABI release APKs signed with the upload key (`--build-number` is the run number) and checks every requested permission with `aapt2` against the allowlist.
4. Prints the arm64 APK size and fails if it exceeds 40 MB.
5. Writes `Laine-arm64-v8a.apk`, `update-manifest.json` and `SHA256SUMS.txt`.
6. On `main`, replaces the assets of the `latest` GitHub Release and checks the live download against the manifest checksum. Debug-signed builds are never published.

Latest APK: https://github.com/Kakashimoto14/Laine/releases/latest/download/Laine-arm64-v8a.apk

### Signing

`android/app/build.gradle.kts` reads `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) or the environment variables `KEYSTORE_PATH`, `KEYSTORE_PASSWORD`, `KEY_ALIAS` and `KEY_PASSWORD`, and falls back to debug signing when neither is present. CI decodes the `KEYSTORE_BASE64` (or `KEYSTORE_B64`) secret into a temporary file. Never commit a keystore or `key.properties`.

## Milestone status

- **M1 (this milestone):**
  - Encrypted Drift vault with an isolated decoy.
  - Pure Dart engine and clinical rules with unit tests.
  - Dawn and Dusk design tokens.
  - Lock screen to Today screen vertical slice.
  - APK CI.
- **M2:**
  - Hardware smoke-test fixes: week strip spacing, fully opaque sheets with close buttons, seamless hero glow, softer keypad shadows.
  - 5-slot navigation with the "+" logger, and complete Today, Calendar (with Edit period dates), Insights and You tabs.
  - 72-symptom logger saved to the encrypted vault, with predictions recalculated on save.
  - Ask Laine offline from a bundled library, English and Filipino crisis routing.
  - One-page doctor report with copy, and an offline PDF saved or shared through Android's FileProvider and system save screen.
  - Live privacy monitor that reads the installed app's permissions from Android and the active cipher from the database.
- **M3:**
  - Ask Laine guided chat: 11 quick-start topics, six multi-step decision trees, English and Taglish free text, crisis routing first, 47 articles across 13 branches.
  - Local reminders (pill, period coming soon, daily check-in) with neutral lock-screen text by default.
  - Biometric unlock for the real vault, with the PIN keypad always available.
  - "Notes" launcher disguise.
  - 12-word encrypted backup and restore.
  - Native in-app updater from GitHub Releases with SHA-256 verification, and signed releases.
  - M2 device QA fixes: Discretion layout, flow and symptom icons, sun icon for Today, no hearts.
- **Next:** E2EE sync and iOS builds in CI (on a macOS runner).
