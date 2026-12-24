# Development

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

## Partner Mode relay (optional)

1. Create a Supabase project and run `supabase/partner_relay.sql` once in its SQL Editor.
2. Add the project URL and anon key as the repository secrets `LAINE_RELAY_URL` and `LAINE_RELAY_ANON_KEY`.
3. The next build turns live Partner sync on. Without them, Partner Mode shows a local preview only.

## README pictures

`LAINE_2X=1 flutter test qa/screens_test.dart --update-goldens` renders every screen with Flutter's own engine and sample entries, and writes double-size copies to `build/screens_2x/`. The pictures in `docs/images/` come from there.
