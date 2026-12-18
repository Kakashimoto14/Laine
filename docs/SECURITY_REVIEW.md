# Laine security and privacy review (v0.6.0, updated for v0.7.0, December 2026)

Scope: the code in this repository at v0.6.0. This review was done by reading the code and
checking it with CI guards. It is not a penetration test or a formal Data Privacy Act audit.

## What is protected and how (verified in code)

| Area | Implementation | Verified by |
| --- | --- | --- |
| Encrypted vault | SQLite3MultipleCiphers through Drift. The key comes from the PIN plus a hardware-backed secret (flutter_secure_storage / Android Keystore) | `vault_test.dart` |
| PIN and decoy vault | Separate vault files and keys. The decoy PIN opens an isolated, empty-looking vault | `vault_test.dart` |
| Biometrics | Android BiometricPrompt unlocks the stored key. The PIN is still required after a restart | Kotlin `Biometrics.kt` |
| Backups | `.laine` files: AES-256-GCM with a key from a 12-word recovery phrase (PBKDF2-HMAC-SHA256, 210,000 iterations). The header is bound as associated data. Imports reject newer schemas | `m3_test.dart`, repository import |
| Partner Mode | AES-256-GCM end to end. The pairing handshake is sealed with a key derived from the 6-digit code (PBKDF2-HMAC-SHA256) and deleted on claim, after 10 minutes or after 5 failed tries. The relay (Supabase) stores only ciphertext and hashes, behind RLS and security-definer RPCs | `m4_test.dart`, `m4_widget_test.dart`, `supabase/partner_relay.sql` |
| Network | Only `AppUpdater.kt` (GitHub Releases) and `PartnerRelay.kt` (relay) open connections. Enforced by CI | CI guard, `m51_test.dart` |
| Permissions | Allowlist enforced by CI. INTERNET is used only by the updater and the relay | CI guard |
| Backups by Android | `allowBackup="false"`, `fullBackupContent="false"`, data-extraction rules | Manifest |
| Logs | No `print`, `debugPrint` or `Log.*` calls in `lib/` or Kotlin. Errors shown to her never include raw health data | grep audit (v0.6.0) |
| Third parties | No ad, analytics or HTTP packages in `pubspec.yaml` | CI guard |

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
