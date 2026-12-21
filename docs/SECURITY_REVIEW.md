# Laine security and privacy review (v0.6.0–v0.7.2, December 2026)

Scope: the code in this repository through v0.7.2. This review was done by reading the code and
checking it with automated tests and CI guards. It is not an independent penetration test or a formal Data Privacy Act audit.

## What is protected and how (verified in code)

| Area | Implementation | Verified by |
| --- | --- | --- |
| Encrypted vault | SQLite3MultipleCiphers through Drift with `PRAGMA secure_delete = ON` and `PRAGMA foreign_keys = ON`. In v0.7.2+, the random 256-bit database key (DEK) is wrapped with PBKDF2-HMAC-SHA256 (310,000 iterations) + AES-256-GCM from the user's PIN (6-digit default) and stored in `flutter_secure_storage` (`resetOnError: false`, `unlocked_this_device`). No raw DB key is stored at rest. | `vault_test.dart`, `v072_test.dart` |
| PIN and decoy vault | Separate vault files and PIN-wrapped keys. Monotonic uptime + boot-count PIN lockout resists wall-clock rollback. Decoy "Delete everything" wipes only `laine_decoy.db` and never touches the real vault or Partner room. | `vault_test.dart`, `v072_test.dart` |
| Biometrics | Android BiometricPrompt (`AUTH_BIOMETRIC_STRONG`, StrongBox attempted with TEE fallback) unwraps the real-vault DEK via non-destructive alias staging; honors PIN lockout. | Kotlin `Biometrics.kt`, `v072_test.dart` |
| Backups | `.laine` files: AES-256-GCM with a key from a 12-word recovery phrase (PBKDF2-HMAC-SHA256, 210,000 iterations; bounded to ≤1,000,000 iterations and ≤25 MB chunked gunzip). Header bound as AAD; active Partner sync disconnects before restore. | `m3_test.dart`, `v072_test.dart` |
| Partner Mode | AES-256-GCM end to end with monotonic rollback sequence numbers (`seq`). Pairing uses a 128-bit Crockford Base32 invite secret, HMAC-SHA256 lookup, and HKDF-SHA256 + AES-256-GCM handshake with full header AAD. Room keys rotate on every new invite; Supabase relay enforces 30-day room TTL, non-overwriting lookup, and no global DoS wipe. Partner-only mode is gated behind PIN setup/lock. | `m4_test.dart`, `m4_widget_test.dart`, `v072_test.dart`, `supabase/partner_relay.sql` |
| Network | Only `AppUpdater.kt` (GitHub Releases, bounded manifest, pre-install SHA-256 re-check) and `PartnerRelay.kt` (configured Supabase host) open connections. Enforced by CI. | CI guard, `m51_test.dart` |
| Permissions | Allowlist enforced by CI. INTERNET is used only by the updater and the relay. `MainActivity` is `android:exported="false"`. | CI guard |
| Backups by Android | `allowBackup="false"`, `fullBackupContent="false"`, data-extraction rules. | Manifest |
| Screen security | `FLAG_SECURE` always enforced on PIN entry, Change PIN, Decoy PIN, and 12-word recovery phrase screens, unconditionally on Android < 13, and app-wide when "Block all screenshots" is enabled. | `MainActivity.kt`, `lock_screen.dart`, `you_tab.dart` |
| Logs | No `print`, `debugPrint` or `Log.*` calls in `lib/` or Kotlin. Errors shown to her never include raw health data or raw Postgres error bodies. | grep audit |
| Third parties | No ad, analytics or HTTP packages in `pubspec.yaml`. | CI guard |

## Changes in v0.6.0

- **Recent-apps preview hidden.** On Android 13+, `setRecentsScreenshotEnabled(false)` keeps
  health data out of the task-switcher thumbnail. Ordinary screenshots still work.
- **New library state** (bookmarks, reading progress) is stored in the encrypted vault (schema
  v5), included in encrypted backups, and never leaves the phone.
- **The companion** sends nothing anywhere. Its mouth follows the on-screen text reveal; there
  is no microphone, audio or cloud AI.
- **Library source links** are copied to the clipboard rather than opened by the app, so Laine
  makes no new network calls.

## Changes in v0.7.0

- **New data:** per-symptom severity, time of day and a note. They live in the encrypted vault
  (`symptom_entries`, schema v6) and nowhere else. Nothing new is sent anywhere; the network
  guard in CI still allows network code only in the updater and the partner relay.
- **Migration integrity:** v5 → v6 only adds nullable columns. A test runs the migration on a
  real SQLite3MultipleCiphers file and checks that every symptom row and severity survives and
  that the file reports `user_version` 6.
- **Notes are trimmed and capped** (140 characters in the UI). They are not shown on Today,
  in notifications or in the disguised icon's surface.
- **Partner Mode:** symptom details are not part of any partner scope; partners still see
  only what their scopes allow.
- **No controls were weakened.** Recents hiding, PIN lock, decoy vault, the cipher check, the
  wrong-key test and the permission allowlist are unchanged.

## v0.7.1 deeper assessment

Each row says how it was checked. **Verified** means a test or CI guard runs on every build.
**Code review** means it was read in the source but has no automated check. Nothing here
replaces an independent security audit, which has not happened.

| Area | What Laine does | How checked | Residual risk / needs independent audit |
| --- | --- | --- | --- |
| Local encryption | SQLite3MultipleCiphers database, random 256-bit key per vault | Verified: cipher check at open, wrong-key test, migration test on a real encrypted file | Cipher configuration and page-level crypto not audited by a third party |
| Key management | DB keys and PIN hashes in flutter_secure_storage (Android Keystore-wrapped). The PIN gates the app; **it does not derive the database key** | Code review | Someone with root or forensic access to an unlocked phone and its keystore could decrypt without the PIN. Wrapping the key with a PIN-derived key would not add much with 4–6 digit PINs. Audit item |
| PIN guessing | **New:** 5 wrong PINs → 30 s, 10 → 5 min, 15 → 15 min; persisted in the keystore; clock changes capped; decoy and real count together | Verified (m71 test) | An attacker who copies the keystore can still guess offline (10,000 values for 4 digits). Recommend 6-digit PINs |
| Biometrics | Android BiometricPrompt unwraps the real-vault key; never opens the decoy; success resets the PIN counter | Code review + existing tests | Device-level biometric strength is the phone's |
| Backups | .laine file: PBKDF2-HMAC-SHA256 (210,000 iterations) from a 12-word phrase, AES-256-GCM, header bound as AAD | Verified: known vectors, tamper and wrong-phrase tests; symptom details round-trip (m7) | Phrase strength is good (128-bit); file location is her choice |
| Restore | Decrypts, validates, replaces the vault in one transaction | Verified (existing tests) | — |
| Partner Mode | AES-256-GCM room blobs with room id as AAD; write token stored only as SHA-256; pairing handshake sealed with a PBKDF2 key from a 6-digit code; pairings expire in 10 min; 5 failed claims delete all pending pairings | Code review + crypto unit tests | **Main known weakness:** whoever operates the relay database (or holds its backups) can brute-force a 6-digit code against a pending handshake and get the room key. Database backups may keep a pairing longer than 10 minutes. Fix proposed: QR pairing with a 128-bit secret, or an asymmetric key exchange after claim. The failed-claim rule also lets anyone cancel everyone's pending pairings (denial of service). Audit item |
| Data deletion | **Changed:** Delete everything now also erases the relay room (best effort, 8 s timeout) and the cached report PDF, then deletes both databases (with WAL/SHM) and every key | Code review; wipe covered by existing tests | Flash storage may keep old blocks, but they are encrypted and the key is gone (crypto-shredding). Offline, the relay copy stays until "stop sharing" can reach it; the partner still holds the room key for the last shared state |
| Shared files | **New:** report PDFs left in the share cache are deleted after 10 minutes (on next launch) and on Delete everything | Code review | A receiving app keeps its own copy |
| Clipboard | **New:** copied report text is marked sensitive (EXTRA_IS_SENSITIVE) | Code review (native) | Older keyboards may ignore the flag |
| Keyboard learning | **New:** every text field sets `enableIMEPersonalizedLearning: false` | Verified by search in review; no test yet | Keyboards that ignore the flag can still learn |
| Permissions | INTERNET, REQUEST_INSTALL_PACKAGES, POST_NOTIFICATIONS, RECEIVE_BOOT_COMPLETED (+ biometric) | Verified: CI permission allowlist on the release APK | — |
| Network | Only AppUpdater.kt (GitHub) and PartnerRelay.kt (Supabase) may open connections | Verified: CI source guard, non-GitHub URL guard | Guard is source-level; an audit should confirm at runtime (for example with a proxy) |
| Update integrity | SHA-256 of the APK checked against the manifest; Android rejects an APK not signed with Laine's key | Code review + CI signing check | Manifest and APK share one origin (GitHub); the signing key is the real protection. Keep it offline |
| Sensitive exposure | Recents thumbnail hidden (Android 13+); neutral reminder text; disguise icon; no logging of health data (no print/debugPrint in lib/) | Verified: search in review; reminder text test | Screenshots remain possible by design |
| Cloud backup | allowBackup=false, data extraction rules exclude every domain | Verified: manifest in repo | — |

### Needs an independent security audit before a wide launch

1. Partner Mode pairing (relay-operator brute force; backup retention; denial of service).
2. Keystore usage and behaviour on rooted or compromised phones.
3. Runtime network behaviour of the release APK.
4. The SQL relay functions (SECURITY DEFINER, input limits, rate limits).
5. The native Kotlin layer (FileProvider paths, intents, update installer).

## Threat model (sensitive workflows)

| Threat | Mitigation | Remaining risk |
| --- | --- | --- |
| Lost or stolen phone | Encrypted vault, PIN or biometric, decoy vault, locks the moment the app leaves the screen | A shoulder-surfed PIN; weak 4-digit PINs |
| Coerced unlock | Decoy PIN opens a believable empty vault; disguised "Notes" icon | A determined forensic examiner |
| Cloud subpoena or breach | No account and no cloud copy of health data. The partner relay holds only ciphertext and expiring codes | Relay metadata (timing, pair IDs) |
| Partner over-sharing | Scoped sharing (phase, mood, comfort, fertile off by default). Nothing is shared during pregnancy-loss recovery | She can still choose to share |
| Malicious update | Signed release APK; SHA-256 checked against the release manifest before install | A compromised GitHub account |
| Screenshots, recents | Recents thumbnail hidden on Android 13+ | Manual screenshots; older Android |
| Backup file leak | Encrypted with a key derived from the recovery phrase | A weak or reused phrase handling |
| Notification lock-screen leak | Neutral reminder text option ("A gentle reminder") | Default text if she turns neutral mode off |

## Philippine Data Privacy Act (RA 10173): notes for the product owner

- Laine processes sensitive personal information (health) on the device only. No personal
  information controller holds it centrally, except the partner relay's ciphertext. A short
  privacy notice and the relay's data flow should be documented for the NPC.
- **Still required (not code):** a published privacy notice, a named Data Protection Officer if
  Laine is distributed as an organization, and a breach-response process for the relay.
  These need the product owner's legal input.

## Open items

- Consider a 6-digit PIN by default, and rate limiting with an escalating delay.
- An optional "block all screenshots" setting (FLAG_SECURE) for people who want it.
- An external security review of the partner relay and the backup format before a wide launch.
