# Laine

Laine is a private, offline-first menstrual and reproductive health tracker for Android and iOS, built with Flutter. Milestone 1 ships and CI-tests the Android build; the iOS project is included but not yet built in CI. It is designed for the Philippines and Southeast Asia first.

**Design status:** v2.4 design lock. The specification and reference screens live in [`docs/`](docs/):

- [`docs/Laine_blueprint_v2.md`](docs/Laine_blueprint_v2.md): technical, clinical and QA blueprint (prediction engine, clinical rules, privacy, design system, QA gate).
- [`docs/Laine_prototype_screens_v2.4.pdf`](docs/Laine_prototype_screens_v2.4.pdf): all 38 locked prototype screens (Dawn and Dusk).

## Privacy and offline-first architecture

- **No network at the OS level.** The release `AndroidManifest.xml` does not request `android.permission.INTERNET`. Only the debug and profile manifests request it, for Flutter tooling (hot reload, debugger). CI fails the build if the permission appears in the main manifest or the release APK.
- **No ad, analytics, telemetry or HTTP packages.** Dependencies are limited to the Flutter SDK, `material_ui`, `flutter_riverpod`, `drift`, `sqlite3`, `path_provider`, `path`, `flutter_secure_storage`, `crypto` and `intl`.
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
  engine/    Pure Dart prediction engine and clinical rules (no Flutter imports)
  data/      Drift schema, encrypted vault, PIN hashing, repository
  theme/     LaineTheme tokens (Dawn and Dusk)
  ui/        Lock screen, Today screen, sheets and painters
test/        Engine and rules, PIN hashing, and encrypted-vault tests
android/     Android app (com.laine.app), no INTERNET permission in release
ios/         iOS Runner project (com.laine.app), generated from the Flutter 3.50 template
docs/        Locked v2.4 design documents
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

1. Checks the offline and rendering rules first: no INTERNET permission in the main manifest, no ad, analytics or networking packages, no `BackdropFilter` or blur, no repeating animations.
2. Runs pub get, code generation, `flutter analyze` and `flutter test`.
3. Builds split-per-ABI release APKs and confirms with `aapt2` that no release APK requests INTERNET.
4. Prints the arm64 APK size and fails if it exceeds 40 MB.
5. Uploads the release APKs as a build artifact.

## Milestone status

- **M1 (this milestone):**
  - Encrypted Drift vault with an isolated decoy.
  - Pure Dart engine and clinical rules with unit tests.
  - Dawn and Dusk design tokens.
  - Lock screen to Today screen vertical slice.
  - APK CI.
- **Next:** full logger, calendar, insights, doctor report screen, Ask Laine screen, E2EE sync, and iOS builds in CI (on a macOS runner).

Release builds are currently signed with the debug key so CI can produce an installable test APK. Production signing comes later, with the keystore kept out of the repository.
