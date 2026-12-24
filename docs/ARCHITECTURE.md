# Architecture and privacy

How Laine keeps health data on the phone, and where things live in the code. See also [`SECURITY_REVIEW.md`](SECURITY_REVIEW.md).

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
assets/ask/  Bundled Ask Laine library: 57 articles (JSON, v8 draft pending OB-GYN review)
assets/backup/ BIP-39 English word list for backup phrases
test/        Engine, rules, vault, end-to-end flow and widget tests
android/     Android app (com.laine.app): reminders, biometrics, launcher disguise, isolated updater
ios/         iOS Runner project (com.laine.app), generated from the Flutter 3.50 template
docs/        Blueprint v2.5 and v2.4 design screens
```
