# Laine

Laine is a private, offline-first menstrual and reproductive health tracker for Android and iOS, built with Flutter. The Android build is CI-tested, signed and published as a GitHub Release; the iOS project is included but not yet built in CI. It is designed for the Philippines and Southeast Asia first.

**Status:** v0.12.0 (the yarn dial and an always-there Laine; not yet production-ready, see [`docs/RELEASE_READINESS_CHECKLIST.md`](docs/RELEASE_READINESS_CHECKLIST.md)). Blueprint v2.8. The specification, audit, and reference docs live in [`docs/`](docs/):

- [`docs/Laine_blueprint_v2.md`](docs/Laine_blueprint_v2.md): technical, clinical and QA blueprint (prediction engine, clinical rules, privacy, design system, QA gate).
- [`docs/Laine_prototype_screens_v2.4.pdf`](docs/Laine_prototype_screens_v2.4.pdf): all 38 locked prototype screens (Dawn and Dusk).
- [`docs/SECURITY_REVIEW.md`](docs/SECURITY_REVIEW.md): threat model and security review (updated for v0.7.2; no independent third-party audit yet).

## Privacy and offline-first architecture

- **Health data leaves the phone only as ciphertext, and only for Partner Mode.** Networking lives in two native files. `AppUpdater.kt` reaches only `github.com`, `objects.githubusercontent.com` and `release-assets.githubusercontent.com` over HTTPS to download updates. `PartnerRelay.kt` reaches only the relay host set at build time, and only after she links a partner; everything it sends is AES-256-GCM ciphertext made on the phone using a 128-bit Crockford Base32 invite code, HKDF-derived keys with authenticated header AAD, room rotation on re-invite, and monotonic sequence numbers to resist rollback. CI fails the build if network APIs appear anywhere else, or if non-GitHub URLs are hardcoded.
- **No ad, analytics, telemetry or HTTP packages.** Dart dependencies are limited to the Flutter SDK, `material_ui`, `flutter_riverpod`, `drift`, `sqlite3`, `path_provider`, `path`, `flutter_secure_storage`, `crypto`, `intl`, `pdf` and `pointycastle`.
- **Encrypted backups you control.** Backups are `.laine` files saved wherever you choose through Android's file picker, encrypted with a 12-word phrase (PBKDF2-HMAC-SHA256 with 210,000 iterations, AES-256-GCM). Laine never uploads them.
- **Encrypted at rest.** Data is stored in SQLite through `drift`, using SQLite3MultipleCiphers bundled by the `sqlite3` package's build hooks (`hooks: user_defines: sqlite3: source: sqlite3mc`). Every database is opened with `NativeDatabase.createInBackground` with `secure_delete=ON`, `temp_store=MEMORY`, and `journal_mode=DELETE`. The app checks `PRAGMA cipher;` before applying `PRAGMA key`, and refuses to open an unencrypted database.
- **PIN-wrapped database keys & monotonic lockout.** Each vault has a random 256-bit database encryption key (DEK) wrapped with a key derived from the user's PIN (PBKDF2-HMAC-SHA256, 310,000 iterations, AES-256-GCM) and stored in Android Keystore / iOS Keychain (`resetOnError: false`, `unlocked_this_device`). New setups default to a 6-digit PIN (legacy 4-digit vaults upgrade transparently on next unlock), raw database keys are never stored at rest, and brute-force lockouts track monotonic device uptime and boot count rather than mutable wall-clock time. Screenshot blocking (`FLAG_SECURE`) is enabled by default and always enforced on lock, PIN, and recovery-phrase screens.
- **Physically isolated decoy vault.**
  - The real PIN opens `laine_vault.db`.
  - The optional decoy PIN opens a separate encrypted file, `laine_decoy.db`, with its own wrapped key. Real data is never decrypted or loaded during a decoy session, and decoy UI conceals decoy terminology.
  - Wiping data while in a decoy session clears only `laine_decoy.db` and never touches the real vault. "Delete everything" from the real vault removes both databases and every stored key.
  - The app locks itself when it goes to the background.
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
assets/ask/  Bundled Ask Laine library: 49 articles (JSON, v7 draft pending OB-GYN review)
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
- **M4:**
  - Live Partner Mode, end-to-end encrypted, with privacy scopes, Care Signals and a partner dashboard.
  - Laine Check-In after each log.
  - Faster, shorter Ask Laine with a typing reveal and smart starters.
  - "See your cycle" and "How baby looks now" visual guides.
  - Switch from Flo (quick-tap or file import), a warm first run, and a simpler You tab.
- **M5:**
  - Hero overlap and date-sync fixes, Back to Today, long-gap handling.
  - 3D WebP cycle scrubber with tappable pins.
  - Daily Insight Stories and a Guided Symptom Pattern Check that feeds the OB-GYN report.
  - Contraction timer, pregnancy weight log and compassionate pregnancy-loss support.
  - Custom symptom tags in the logger and Insights.
  - v0.5.1: quick-tap fix with live preview, pinned action bars, new logo and icon, and the Laine companion.
- **M6:**
  - New minimalist cycle-ring logo, and an animated robot companion whose mouth follows Ask Laine's words.
  - Ask Laine understands Filipino and Taglish.
  - Health library with sources, honest review status, saved articles and reading progress.
  - Prediction transparency, cycle-to-cycle insights, and security, content-review and competitor docs.
- **v0.7.2 (Security, Data-Safety & Clinical-Safety Remediation):**
  - PIN-wrapped DEK hierarchy (6-digit default PIN, transparent legacy upgrade, Change PIN & Remove Decoy PIN), monotonic uptime lockout, `FLAG_SECURE` screenshot protection, hardened `Biometrics.kt` & `Reminders.kt`, and decoy-safe wipe/UI isolation.
  - Partner Mode v2: 128-bit Crockford Base32 invite codes, HKDF + header AAD handshake, room rotation on re-invite, monotonic sequence anti-rollback, hardened Supabase relay SQL and `PartnerRelay.kt`.
  - Clinical safety & library v7 (49 articles): pregnancy-bleeding urgent escalation (`preg_bleed`), PMB and 90-day bleed recency fixes, 5-1-1 contraction validation, expanded English/Filipino crisis routing, Taglish emergency routing, PMOS (PCOS) terminology, new `miscarriage` and `ectopic` articles, and verified-badge honesty.
- **v0.7.3:** UI/UX polish, WCAG AA contrast, saved preferences and accessibility fixes.
- **v0.7.4 (stability hotfix):**
  - "Today" refreshes at midnight, on resume and on unlock.
  - The real and decoy PINs always share one length (the lock screen accepts only one).
  - No double borders on boxed text fields.
  - The live Partner relay now runs the hardened SQL: 30-day room expiry, strict input checks, no shared attempt counter, RPCs callable by `anon` only.
- **v0.8.0 (reliability):**
  - Writes go through one queue: in order, and lock, wipe and restore wait for them.
  - Writes read only cycle starts and bleeding days instead of the whole vault.
  - Schema v7 adds indexes (no data changes).
  - One shared late-cycle phase rule for Today, Partner Mode and Insights, with a luteal phase in the statistics.
  - The PDF prints ₱ as "PHP".
  - Renders now cover lock, PIN setup, onboarding, partner view, pregnancy, report, backup and Flo switch.
- **v0.9.0 (design and accessibility):**
  - All 35 custom buttons expose their tap action to assistive tech. Before, they were announced but had no action.
  - A build gate opens every main screen and sheet in both themes and checks button actions, labels, target size, text colours and 200% text.
  - One type scale with a 13 minimum, and colour tokens tested for contrast on every surface. Rules in [`docs/DESIGN_SYSTEM.md`](docs/DESIGN_SYSTEM.md).
  - Clearer welcome, logger, calendar, article and report layouts.
- **v0.12.0 (yarn dial, Laine always there):**
  - Today opens on a dial of the whole cycle. A ball of yarn marks the day and can be dragged (or stepped with buttons, or moved as a slider by a screen reader). It replaces the week strip and the ribbon on Today.
  - Ask Laine floats at the bottom right on every tab and You page. Laine is a small robot with a yarn-ball head who waves now and then, and is still in between.
  - "Usual for you around now" counts what was logged at the same point of the last six cycles; one tap saves it. The logger offers "Same as yesterday". A short get-ready list appears in the two weeks before a period.
  - Calendar: joined period bars and the next three expected periods with their ranges. Insights: each cycle as a thread.
  - White and raspberry colours with lilac for likely fertile days, and Gabarito (OFL) for headings and buttons.
- **v0.11.0 (redesign, updater):**
  - Every page re-laid out: large left-aligned titles, borderless panels, grouped lists, one bundled typeface (Figtree, OFL).
  - The cycle ribbon replaces the arc on Today and in Partner Mode. Each kind of day has its own shape as well as its own colour.
  - Updater: continues interrupted downloads, retries by itself, checks free space, keeps the verified file, and checks the app id, version and signing key before Android's installer opens. "Not now" lasts three days. "What's new" works offline.
- **v0.10.0 (Ask Laine 2, less clutter):**
  - Personal answers from the log on the phone, follow-up questions, "Or:" alternatives, and more crisis and urgent phrases. No AI model and no download.
  - Two question sets in `test/fixtures`, one of them held out, with minimum scores enforced on every build.
  - One home for each feature. The More sheet, Today's shortcut tiles and the locked kick-counter card are gone.
- **Next:** see [`docs/NEXT_MILESTONE_PLAN.md`](docs/NEXT_MILESTONE_PLAN.md): timing unlock and a TalkBack pass on the Redmi, usability sessions, then a release candidate. OB-GYN sign-off on the library and physical-device QA are still required.

### Partner Mode relay (optional)

1. Create a Supabase project and run `supabase/partner_relay.sql` once in its SQL Editor.
2. Add the project URL and anon key as the repository secrets `LAINE_RELAY_URL` and `LAINE_RELAY_ANON_KEY`.
3. The next build turns live Partner sync on. Without them, Partner Mode shows a local preview only.
