# Laine — Security, Privacy & Data Protection Remediation Plan

**Audit Date:** 20 December 2026  
**Audited Revision:** `main` @ `ed8248d` (`v0.7.1`, Build `2063`)  
**Scope:** Threat model, local encryption & key lifecycle, authentication & PIN throttling, biometrics, decoy vault isolation, backup/restore cryptography, Partner Mode E2EE & Supabase relay, data deletion, screen/clipboard/logging privacy, Android/iOS platform security, and Philippine Data Privacy Act (RA 10173) technical-vs-legal gap analysis.

> **Important Distinction:** Every finding below is verified directly against repository source code and resolved package definitions. This document is an engineering security audit and remediation plan; it does **not** replace an independent third-party penetration test / cryptographic audit or formal legal advice from Philippine data-privacy counsel.

---

## 1. Threat Model for Sensitive Reproductive Health Data

Menstrual, sexual-activity, contraception, pregnancy, pregnancy-loss, and mental-health logs constitute **Sensitive Personal Information** under Republic Act No. 10173 (Philippine Data Privacy Act of 2012, Sec. 3(l)) and carry high real-world personal safety risks (domestic coercion, unauthorized device inspection, employer/school stigma, data-broker exploitation, and forensic extraction).

| Threat Actor / Scenario | Current Defense in v0.7.1 | Confirmed Gaps in v0.7.1 |
|---|---|---|
| **T1. Casual snooper / shoulder surfer** (unlocked or locked phone) | 4-digit PIN, biometric unlock, auto-lock on `onHide`, Android 13+ recents hidden, disguised "Notes" icon | Only 4-digit PIN (10k values); wall-clock lockout trivially bypassed; Android <13 & iOS leak recents snapshots; Partner-only mode has **no PIN lock**; screenshots allowed even on 12-word backup phrase. |
| **T2. Coerced unlock (intimate partner / family abuser)** | Separate `laine_decoy.db` opened by decoy PIN | **Severely broken:** You tab hides rows while keeping giveaway subtitles; real non-neutral reminders fire in decoy; unlocking decoy sends real Partner revoke network request; "Delete everything" in decoy **wipes the real vault** and prints `"including any decoy space"`. |
| **T3. Lost/stolen device with root/ADB/forensic extraction** | SQLite3MultipleCiphers DB; random 256-bit key in `FlutterSecureStorage` | **PIN does NOT protect the DB key** (`laine.real.dbkey` readable directly from Keystore without PIN); biometric wrapping bypassed because unwrapped key remains in `FlutterSecureStorage`; iOS backs up DB to iCloud and keys to Finder backups; no `PRAGMA secure_delete = ON`. |
| **T4. Transient Keystore failure (availability / data loss)** | None | **`FlutterSecureStorage()` uses Android default `resetOnError: true`**, which silently calls `deleteAll()` on error and permanently crypto-shreds the user's vault! |
| **T5. Curious or compromised Partner Relay operator / DB backup leak** | AES-256-GCM room blobs; 6-digit pairing code with 150k PBKDF2 + 10m TTL | **Unsalted `SHA-256(6-digit)` lookup** allows precomputed $O(1)$ (<1 µs) code recovery + 1 PBKDF2 evaluation (~100 ms) → permanent decryption of all future room blobs; no forward secrecy; no anti-rollback; DB backups retain pairings indefinitely. |
| **T6. Anonymous internet attacker (with APK-extracted `anon` key)** | Supabase RLS + 5 `SECURITY DEFINER` RPCs | **Global DoS:** 5 bogus `claim_pairing` calls delete EVERY pending pairing globally; 501 `create_pairing` calls block all pairings for 10m; unbounded `push_partner_blob` exhausts DB storage (no TTL/quota). |
| **T7. Malicious backup file or update payload** | AES-256-GCM + AAD on backups; GitHub host allowlist + SHA-256 + Android APK signature check | Backup `iterations` uncapped (CPU DoS); `gzip.decode` uncapped (memory bomb); `AppUpdater.kt` reads entire manifest into RAM before checking 64 KB cap; no detached manifest signature. |
| **T8. Post-wipe / residual data recovery** | "Delete everything" deletes DBs + WAL/SHM + `deleteAll()` + reports | **`onboardingProvider` retains imported Flo history in RAM** (re-imports on re-setup!); Partner reminder id 4 & `PARTNER_KEY` prefs survive; cached update APK survives; posted notifications & clipboard survive. |

---

## 2. Prioritized Security Findings & Remediation Plan

### SEC-01 — CRITICAL: `FlutterSecureStorage` Defaults Risk Silent Total Vault Destruction (`resetOnError: true`) & iOS Backup Leakage
- **Evidence:** `lib/data/vault_service.dart:19` constructs `const FlutterSecureStorage()` with zero `AndroidOptions` or `IOSOptions`. Verified in resolved `flutter_secure_storage-11.2.0` (`options/android_options.dart:51, 110-115`; `options/apple_options.dart:72`):
  - Android defaults to `resetOnError: true`, causing any transient Android Keystore/TEE error to silently run `deleteAll()` — permanently destroying `laine.real.dbkey` and making the vault unrecoverable.
  - iOS defaults to `KeychainAccessibility.unlocked` (migrates into Finder/iTunes backups) instead of `unlocked_this_device`, and `vault_service.dart:92` stores DBs in `getApplicationSupportDirectory()` without `NSURLIsExcludedFromBackupKey` (backs up to iCloud).
- **Remediation:**
  1. Explicitly configure `FlutterSecureStorage`:
     ```dart
     const FlutterSecureStorage(
       aOptions: AndroidOptions(resetOnError: false),
       iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
     )
     ```
  2. Surface explicit, non-destructive recovery UX on Keystore read failure (prompt user to retry / restore from `.laine` backup rather than auto-wiping keys).
  3. On iOS (when supported), mark the vault directory `NSURLIsExcludedFromBackupKey = true` and clear orphaned Keychain keys on fresh install (detect via `UserDefaults` first-run sentinel).
- **Acceptance Criteria:** Unit test verifies `AndroidOptions.resetOnError == false` and `IOSOptions.accessibility == KeychainAccessibility.unlocked_this_device`; simulated keystore read error never calls `deleteAll()`.

---

### SEC-02 — CRITICAL: PIN Does Not Cryptographically Protect the Database Encryption Key (and Defeats Biometric Wrapping)
- **Evidence:** `lib/data/vault_service.dart:171-248`. `_createSlot()` generates a random 256-bit `dbkey` and stores it directly as `laine.real.dbkey` (and `laine.decoy.dbkey`) in `FlutterSecureStorage`. The PIN is checked only by a boolean `_matches()` comparison (`lines 174-175`). Furthermore, `Biometrics.kt:80-120` wraps a copy of `laine.real.dbkey` in a `BIOMETRIC_STRONG` Android Keystore key, while the unwrapped copy remains directly readable in `FlutterSecureStorage` (`vault_service.dart:194-200`).
- **Severity Analysis:** **CRITICAL (Architectural Confidentiality Failure).** On a rooted/compromised phone, backup extraction, or forensic dump with Keystore access, an attacker reads `laine.real.dbkey` directly without knowing the PIN or passing biometrics. Note: `docs/SECURITY_REVIEW.md:10` also falsely claims the key comes from the PIN + hardware secret.
- **Remediation (Defense-in-Depth Key Hierarchy):**
  1. **Support 6-digit PINs by default** (and optional 6–8 digit PIN or passphrase in setup/settings; keep backward compatibility for existing 4-digit users with a one-time upgrade nudge in You → Privacy).
  2. **Wrap the 256-bit random `DEK` (`dbkey`) with a PIN-derived `KEK`:**
     - Derive a 256-bit `KEK` from `(PIN, 16-byte random salt)` using **PBKDF2-HMAC-SHA256 with 600,000 iterations** (or Argon2id if native/FFI is added later; note PBKDF2-SHA256 600k runs in ~200–350 ms in Dart isolate — benchmark on mid-range ARM64 and tune between 310k–600k so unlock stays <450 ms).
     - Encrypt the random 256-bit `DEK` with AES-256-GCM using `KEK` (AAD = `"laine-dek-v2:<kind>"`) and store **only** `wrapped_dek` + `salt` + `nonce` in `FlutterSecureStorage` (NEVER store raw `laine.real.dbkey`!).
     - Remove separate `laine.<kind>.hash`: successful AES-GCM unwrap of `wrapped_dek` authenticates the PIN in one step (perform dummy PBKDF2 + GCM work for the decoy slot when absent to preserve timing neutrality).
  3. **Fix Biometrics (`Biometrics.kt`):** Enroll biometrics by storing a **second** wrapped copy of `DEK` encrypted strictly under Android Keystore `BIOMETRIC_STRONG` AES-GCM (`setUserAuthenticationParameters(0, AUTH_BIOMETRIC_STRONG)` on API 30+, `setInvalidatedByBiometricEnrollment(true)`, StrongBox with TEE fallback). When biometric unlock succeeds, `Biometrics.kt` returns the unwrapped `DEK` directly to `_openDb()` — **without ever needing a raw `laine.real.dbkey` in `FlutterSecureStorage`**. Also do not call `clear()` before the user completes the biometric prompt (`Biometrics.kt:81`).
  4. **Implement real PIN change flow:** Unwrap `DEK` with old PIN, re-wrap `DEK` with new PIN + fresh salt (no DB re-encryption needed, zero data loss risk), and offer optional `PRAGMA rekey` rotation.
  5. **In-place migration for existing v0.7.1 installs:** On first successful PIN unlock under v0.7.2, wrap the existing `laine.real.dbkey` with the verified PIN's `KEK`, store `laine.real.wrapped_dek`, re-enroll or preserve biometric wrapped copy, and delete plaintext `laine.real.dbkey`.
  6. **Zero sensitive byte buffers** (`fillRange(0, len, 0)`) for derived `KEK`, `DEK` bytes, backup keys, and PIN arrays immediately after use.
- **Acceptance Criteria:**
  - `FlutterSecureStorage` contains ZERO raw `dbkey` entries after setup or v0.7.1→v0.7.2 migration.
  - Dumping all `FlutterSecureStorage` values without the PIN cannot decrypt `laine_vault.db`.
  - Wrong PIN fails AES-GCM tag verification before touching SQLite.
  - Biometric unlock opens real vault without any raw `dbkey` stored in `FlutterSecureStorage`, and fails cleanly if new biometrics are enrolled.
  - User can change real PIN and decoy PIN safely.

---

### SEC-03 — CRITICAL: Partner Mode 6-Digit Pairing Code Cracking, Zero Forward Secrecy & Relay Global DoS
- **Evidence:**
  - `lib/partner/partner_crypto.dart:45`: `pairingLookup(code)` is unsalted `SHA-256("laine-pair-lookup-v1:" || code)` over $10^6$ values → precomputable in <0.2s (~64 MB) → **$O(1)$ (<1 µs) exact code recovery** by relay operator + 1 PBKDF2 run (~100 ms) → permanent plaintext access to all future room updates.
  - `supabase/partner_relay.sql:65-68`: Any wrong `claim_pairing` executes `update partner_pairings set attempts = attempts + 1; delete from partner_pairings where attempts >= 5;` across **ALL rows in the table** (global unauthenticated DoS using APK-extracted `LAINE_RELAY_ANON_KEY`).
  - `supabase/partner_relay.sql:47-52`: Global 500-row cap + `ON CONFLICT DO UPDATE` allows filling the table or overwriting active pairings.
  - `supabase/partner_relay.sql:27-33, 72-88`: `partner_rooms` has **no TTL/expiration, no row limit, and no rate limit** (unbounded Postgres storage exhaustion; contradicts `session.dart:339`).
  - `lib/state/partner_state.dart:205, 484-494`: Generating a new code reuses the same `roomId` and `roomKeyHex` (no key rotation; revoked/old partners keep reading); `PartnerViewerNotifier.refresh()` performs zero anti-rollback/monotonic sequence verification.
  - `lib/partner/partner_crypto.dart:89, 104-112`: Handshake header fields (`iter`, `salt`, `nonce`) are NOT bound in AAD (allows tampering `iter` up to 5,000,000 to burn client CPU).
  - `lib/app.dart:73`: Partner-only mode (`onboarding.partnerOnly`) has **no PIN/biometric lock**.
- **Remediation:**
  1. **Eliminate 6-digit offline crackability — Upgrade pairing protocol (two-stage plan):**
     - **Immediate (v0.7.2 — zero new camera permissions required):** Replace the 6-digit numeric code with a **128-bit cryptographic pairing secret** encoded as a copyable/shareable **8-word or 24-character Crockford Base32 invite code** (`XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`, 120–128 bits of entropy) **OR** a **QR code** (generated purely in Dart using existing transitive `qr` package for display + optional scan or paste). Derive `lookup = HMAC-SHA256(secret, "lookup-v2")` and `wrapKey = HKDF-SHA256(secret, "handshake-v2")` — **128-bit entropy makes both online guessing and relay-operator offline brute force computationally infeasible ($2^{128}$)**, even if the database is leaked or backed up!
     - *(Alternative if short human-typed 6-digit codes are strictly desired in v0.8.0+: implement a **2-round PAKE** such as CPace/SPAKE2 over X25519 with per-pairing random lookup token + short authentication string verification, so neither party ever sends a 6-digit-derivable blob to the server. Until PAKE is implemented, 128-bit invite token / QR is simpler, faster, and cryptographically bulletproof.)*
  2. **Fix `supabase/partner_relay.sql` DoS & abuse vectors:**
     - **Remove global `update partner_pairings set attempts = attempts + 1` immediately.** With 128-bit `lookup` keys, online guessing probability is $2^{-128}$; never mutate unrelated rows!
     - Reject `ON CONFLICT (lookup)` in `create_pairing` instead of overwriting (`DO NOTHING` / raise conflict).
     - Add **room TTL & cleanup**: add `expires_at timestamptz default now() + interval '30 days'` (refreshed on each authenticated `push_partner_blob`), purge expired rows inside RPCs / scheduled `pg_cron`, and cap total rows + enforce Supabase Edge Function / PostgREST IP rate limiting.
     - Validate hex length (`length(p_token) = 64 AND p_token ~ '^[0-9a-f]+$'`) before `decode()`, and return clean error codes mapped properly in `PartnerRelay.kt` (fix HTTP 400 vs 401/403 mismatch at `PartnerRelay.kt:105` and stop echoing raw Postgres error strings to Dart).
  3. **Add anti-rollback & key rotation:**
     - Include a strictly monotonic `seq` integer in the encrypted room payload (bound with `roomId` and `seq` in AAD). `PartnerViewerNotifier` rejects any payload with `seq <= lastSeenSeq` (except after deliberate re-pair).
     - When generating a new pairing link (`startPairing()`), rotate to a **fresh `roomId` + `roomKeyHex` + `writeTokenHex`** (and revoke the old room once paired or on explicit disconnect), so old partners cannot silently continue reading.
  4. **Bind full handshake header in AAD** (exact same pattern as `backup_codec.dart:127-133`) and validate `kdf`, `iter <= 600000`, `salt.length == 16`, `nonce.length == 12`.
  5. **Add PIN / Biometric lock to Partner-only mode** (`lib/app.dart:73`): Prompt partner-only users to set a PIN during onboarding (or gate `PartnerHome` behind `LockScreen`) so her shared health data is not exposed on an unlocked partner phone.
- **Acceptance Criteria:**
  - Relay SQL unit tests verify bogus `claim_pairing` does NOT increment or delete other users' pending pairings; expired `partner_rooms` are purged; malformed hex does not throw unhandled SQL errors.
  - Crypto tests verify 128-bit invite secret resists dictionary precomputation, header tampering fails GCM verification, and replayed older `seq` payloads are rejected by `PartnerViewerNotifier`.
  - Partner-only mode locks on backgrounding just like primary mode.

---

### SEC-04 — CRITICAL: Decoy Vault Isolation Failures & Real Vault Destruction from Decoy Mode
- **Evidence:**
  - `lib/ui/you_tab.dart:295-311`, `lib/state/session.dart:337-359`: "Delete everything" is shown in decoy mode and **destroys the real vault**, deletes all real keys/biometrics/reminders, and revokes the real Partner Mode room!
  - `lib/ui/sheets.dart:366`: Delete confirmation explicitly reads `"including any decoy space"` — confirming to a coercer that a decoy exists.
  - `lib/ui/shell.dart:34`, `lib/state/partner_state.dart:310-321`: `HomeShell.initState` calls `retryPendingRevoke()` unconditionally — unlocking decoy makes an HTTPS request to Supabase using the **real** vault's `laine.partner.room`.
  - `lib/ui/you_tab.dart:120-143, 282-291, 313-330, 381-406`: Hiding rows inside decoy while keeping section titles/subtitles (`"Partner Mode & Reminders"`, `"PIN, decoy, fingerprint, privacy monitor"`, `"Switch from Flo, Backup & Updates"`) and showing biometric icon on `LockScreen` while hiding the biometric toggle inside decoy immediately exposes decoy mode.
  - `Reminders.kt:28-37, 127-140`, `session.dart:256-270`: Real vault alarms fire while unlocked in decoy (including non-neutral `"Period may start"` text if `neutralNotifications == false`), and real reminder schedules sit in plaintext `laine_reminders` SharedPreferences.
- **Remediation:**
  1. **Decoy "Delete everything" must ONLY wipe `laine_decoy.db`** (resetting the decoy vault to a fresh empty decoy state and locking) — **NEVER touch `laine_vault.db`, real keys, biometrics, or the real Partner room!** Remove the phrase `"including any decoy space"` from `sheets.dart:366` (state simply `"This erases all data stored on this phone."`).
  2. **Gate all real-only side effects on `state.kind == VaultKind.real`:**
     - `HomeShell.initState` (`shell.dart:33-34`): Never call `retryPendingRevoke()` or `autoCheck()` when `kind == VaultKind.decoy`.
     - Global settings (`disguised`, `autoUpdate`, `neutralNotifications`) should either be read-only / decoy-scoped in decoy mode so decoy actions never mutate real preferences.
  3. **Eliminate UI giveaways in decoy mode:**
     - Either make You tab render consistent, plausible decoy-local surfaces (e.g., show Partner Mode as "Not linked", Reminders as decoy-local off, Switch from Flo / Backup as working on decoy DB, Biometrics as "Off" in decoy without touching real biometric enrollment), **AND** rewrite group subtitles dynamically so no hidden feature is ever named.
     - On `LockScreen`, if a user enables Decoy PIN, warn them explicitly if biometrics are also enabled ("Fingerprint always opens your real vault — turn off fingerprint if you may be asked to unlock under pressure").
  4. **Force neutral notification text globally whenever a decoy PIN is configured** (or encrypt/avoid writing predicted period dates in plaintext SharedPreferences).
- **Acceptance Criteria:**
  - Integration test: Create real data + real Partner room + real reminders + decoy PIN; unlock decoy; trigger "Delete everything" → verify real vault (`laine_vault.db`), real keys, and real Partner room are **100% intact**; verify zero network calls occur on decoy unlock; verify no decoy screen contains the word `"decoy"` when unlocked in decoy mode.

---

### SEC-05 — CRITICAL: Incomplete "Delete Everything" Resurrects Deleted Flo History & Leaves Residual Data
- **Evidence:**
  - `lib/state/session.dart:337-359`: `deleteEverything()` never resets `onboardingProvider` (`onboarding_state.dart`). If the user imported Flo history during onboarding and later runs "Delete everything" in the same process, `app.dart:74` jumps straight to `LockScreen(setup: true)` and `lock_screen.dart:141` **re-imports the supposedly deleted Flo history from RAM** into the fresh vault!
  - `session.dart:355` calls `scheduleReminders('[]')` (`Reminders.KEY`), **never** clearing `schedulePartnerReminder('[]')` (`Reminders.PARTNER_KEY` — alarm id 4, rescheduled on reboot!).
  - `MainActivity.kt:74-77`: `clearExports()` deletes `cacheDir/reports/` only, leaving `cacheDir/updates/laine-update.apk`.
  - Posted notifications (`NotificationManagerCompat.cancelAll()`), clipboard (`clearPrimaryClip`), `partnerViewerProvider` in RAM, and `you_tab.dart:306`'s un-timed double `disconnect()` call are all missed.
- **Remediation:**
  1. In `deleteEverything()` (real vault):
     - Invalidate/reset `onboardingProvider`, `partnerOwnerProvider`, `partnerViewerProvider`, `selectedDayProvider`, `tabProvider`, and `updateProvider`.
     - Call `native.scheduleReminders('[]')`, `native.schedulePartnerReminder('[]')`, and add a native `clearAllLocalArtifacts()` method that cancels all `NotificationManager` notifications, wipes `laine_reminders` SharedPreferences completely, clears `cacheDir/reports/` AND `cacheDir/updates/`, and clears clipboard if it holds a Laine report.
     - Consolidate Partner room revocation into one single best-effort call with a strict 5-second timeout (never call `disconnect()` twice).
- **Acceptance Criteria:** Automated test verifies: onboard with Flo history → save logs + partner reminder → `deleteEverything()` → start new setup → confirm onboarding starts at Step 1 (`OnboardingStep.welcome`), `onboardingProvider.history` is empty, `PARTNER_KEY` prefs & alarms are empty, and `cacheDir/updates/` is empty.

---

### SEC-06 — HIGH: Wall-Clock PIN Lockout Bypass & Hardcoded 4-Digit PIN
- **Evidence:** `lib/data/vault_service.dart:154-162` computes lockout using `DateTime.now()` (`_clock()`). Advancing Android system time forward by 15 minutes immediately clears lockout. `lib/ui/lock_screen.dart:30` and `you_tab.dart:941` hardcode `_len = 4` (only 10,000 PINs) despite `VaultService.validPin` supporting 4–6 digits.
- **Remediation:**
  1. Add a native `elapsedRealtimeMs()` call (`SystemClock.elapsedRealtime()` on Android; `ProcessInfo.processInfo.systemUptime` on iOS) and persist `(lockedUntilUptimeMs, bootCount, lockedUntilWallMs)`. On reboot (`bootCount` changed or `elapsedRealtime < stored`), apply the remaining lockout duration freshly from current uptime (so neither advancing the clock nor rebooting bypasses lockout).
  2. Default new PIN setup to **6 digits** (1,000,000 combinations), with an option for 4 or 6 digits (or alphanumeric passphrase) and a clean migration path for existing 4-digit users.
  3. Check `lockoutRemaining()` in `unlockWithRealKey()` too (or disable biometric unlock during active lockout) and display a live countdown timer on `LockScreen` during lockout.
- **Acceptance Criteria:** Test simulates advancing wall clock +1 hour while monotonic uptime advances +5s → lockout remains active. 6-digit PIN setup & unlock tested end-to-end.

---

### SEC-07 — HIGH: Missing `FLAG_SECURE`, Android <13 & iOS Snapshot Leaks, and Missing `pauseAutoLock()`
- **Evidence:**
  - `MainActivity.kt:46`: `setRecentsScreenshotEnabled(false)` only runs on Android 13+ (API 33+). Android 10–12 capture plaintext recents screenshots of health logs, PIN entry, and the 12-word backup phrase.
  - Even on Android 13+, `_PhraseView` (`you_tab.dart:639-650`) and `LockScreen` do not set `FLAG_SECURE`, allowing screenshots/screen-recording of the 12-word recovery phrase.
  - `ios/Runner/SceneDelegate.swift`: Empty — iOS saves plaintext app-switcher snapshots to disk.
  - `lib/ui/flo_wizard.dart:70` (`native.openFile()`) and `lib/ui/partner_screens.dart:89` (`native.shareText(...)`) do NOT call `pauseAutoLock()`, so launching the picker or share sheet immediately triggers `onHide` → `lock()`.
- **Remediation:**
  1. Add a native `setScreenSecure(bool on)` bridge toggling `WindowManager.LayoutParams.FLAG_SECURE`.
     - Enable `FLAG_SECURE` **unconditionally** on Android < 13 (API < 33), and unconditionally while `LockScreen` or `_PhraseView` (12-word backup phrase) is displayed on all Android versions.
     - Add a user toggle in `You → Privacy, Vault & Disguise`: **"Block all screenshots"** (`FLAG_SECURE` app-wide, default **On** or user-selectable on Android 13+ where recents hiding is already on).
  2. Call `pauseAutoLock()` before `openFile()` in `flo_wizard.dart:70` and `shareText()` in `partner_screens.dart:89`, and shorten the grace-lock window (`session.dart:316`) from 60s to 20s (and immediately lock when returning if the user switched away without completing the picker).
  3. Add an optional inactivity auto-lock timer (e.g., 2–5 minutes of idle screen-on time).
  4. On iOS, obscure the window in `sceneWillResignActive` / remove cover in `sceneDidBecomeActive`.
- **Acceptance Criteria:** Android <13 sets `FLAG_SECURE` at launch; `_PhraseView` enables `FLAG_SECURE` on open and restores user preference on dispose; Flo file picker and Partner share sheet do not lock the vault during system picker return.

---

### SEC-08 — HIGH: Backup Schema Drift, CPU DoS, Uncaught Restore Crashes & Partner Leakage on Restore
- **Evidence:**
  - `lib/data/repository.dart:395`: `snapshotSchema = 4` vs DB `schemaVersion = 6` → older v4 apps accept v6 backups and silently drop `article_states`, `timeOfDay`, and `note`.
  - `lib/backup/backup_codec.dart:165`: No upper bound on `header['iterations']` (CPU DoS via `2147483647`).
  - `backup_codec.dart:162-164`, `pin_hash.dart:49-55`, `you_tab.dart:698`, `session.dart:293`: Malformed backup headers or JSON shapes throw uncaught `TypeError`/`FormatException`, permanently freezing `_RestoreViewState` with `_busy = true`.
  - `backup_codec.dart:179`: Unbounded `gzip.decode(plain)` (decompression bomb OOM risk).
  - `repository.dart:444-449`: `importVault()` does not clear `partner_links`, so restoring a backup into a linked vault immediately pushes restored health data to the linked partner!
- **Remediation:**
  1. Bump `snapshotSchema = 6` (keeping backward compatibility for reading v1–v5 backups).
  2. Cap `iterations` at `1000000` (and reject `version < 1 || version > 1`), wrap all header/JSON/hex parsing in `try/catch` throwing typed `BackupException`, and enforce a 25 MB decompressed size limit during gzip inflation.
  3. In `_RestoreViewState._go()` (`you_tab.dart:686-705`), catch all errors in `try/finally` so `_busy` always resets.
  4. Disconnect or pause Partner sync (with user warning) before/during vault restore so restored history is never pushed silently to a partner.
- **Acceptance Criteria:** Fuzz tests with malformed headers, `iterations = 10^9`, odd-length hex, truncated JSON, and gzip bombs all return `BackupException` cleanly without hanging UI; restoring a backup does not auto-push to a partner link.

---

### SEC-09 — MEDIUM: Native Android, SQLite, Clipboard & Network Hardening
- **Evidence & Concrete Fixes:**
  1. **`AppUpdater.kt:112-115` OOM DoS:** Replace `input.readBytes()` with a bounded stream reader that aborts immediately past `65536` bytes. Tighten `isAllowed()` (`line 36`) to match Dart's port/userInfo/path checks (`update_manifest.dart:15-21`). Re-verify APK SHA-256 right before `install()` (`line 193`). Guard `UpdateNotifier.download()` against concurrent taps (`update_state.dart:152`).
  2. **SQLite hardening (`database.dart:286-292`):** Add `PRAGMA secure_delete = ON;`, `PRAGMA foreign_keys = ON;`, explicit `PRAGMA cipher = 'chacha20';` (or pinned current default verified against existing DBs before migrating), and evaluate raw-key `x'<hex>'` migration carefully (must NOT break existing passphrase-keyed v0.7.1 DBs — if changing key syntax, open with old passphrase and `PRAGMA rekey` once!).
  3. **`AndroidManifest.xml:19`:** Set `MainActivity` `android:exported="false"` (launcher intents belong only to `MainActivityDefault` / `MainActivityDisguised`), preventing third-party apps from directly launching `MainActivity` while disguised.
  4. **`android/app/build.gradle.kts:81-85`:** Remove silent fallback to debug signing in `release` builds (fail build explicitly unless `-PallowDebugRelease=true` is passed), and enable R8 shrinking/obfuscation (`isMinifyEnabled = true`, `isShrinkResources = true`) with proper Flutter/Drift/sqlite3mc/Biometrics ProGuard keep rules.
  5. **Clipboard auto-clear & iOS safety (`native.dart:217-221`):** On Android, schedule an optional 60-second clipboard clear after copying sensitive report text (if clipboard still holds that exact text). On iOS, implement native `UIPasteboard.general.setItems(..., options: [.localOnly: true, .expirationDate: ...])` so reports never broadcast over Universal Clipboard.
  6. **`PartnerRelay.kt:56,87,101`:** Explicitly pass `Charsets.UTF_8` and stop leaking raw Postgres error text to Dart. Shut down `SingleThreadExecutor`s cleanly on `onDestroy`.

---

## 3. Philippine Data Privacy Act (RA 10173) Technical-vs-Legal Assessment

| Compliance Area | Legal Reference | Technical Status (Verified in Code) | Remaining Non-Code / Legal Gaps (Requires PH Counsel) |
|---|---|---|---|
| **Sensitive Personal Information classification** | RA 10173 Sec. 3(l), Sec. 13 | Health, sexual-life, and pregnancy data explicitly recognized in `privacy_notice.dart:14` and encrypted locally. | Confirm with counsel whether local-only processing without developer access falls outside PIC obligations, and confirm PIC/PIP classification for the Supabase Partner Relay. |
| **Transparent Privacy Notice** | RA 10173 IRR Sec. 34(a) | Full notice accessible offline in `You → Privacy monitor` (`lib/engine/privacy_notice.dart`) and `docs/PRIVACY_NOTICE.md`. | **Blocking before public launch:** Missing legal controller name, physical address, private contact email (currently points to release page which has none), relay retention duration in days, and Supabase hosting region disclosure. |
| **Specific, Informed, Recorded Consent** | RA 10173 Sec. 3(b), Sec. 13 | Partner Mode is opt-in and off by default. | Add an explicit just-in-time consent modal (recording notice version & timestamp locally) before enabling Partner Mode or future Health Connect imports. |
| **NPC DPO & DPS Registration** | NPC Circular 22-04 Sec. 5 (actively enforced: NPC issued show-cause orders to global platforms in Sept 2026) | Not registered. | Counsel must determine if Partner Relay triggers mandatory registration (≥1,000 individuals' sensitive PI, risk to rights/freedoms, or automated decision-making/profiling under Sec. 5(A)) or requires a Sworn Declaration of Non-Coverage. |
| **Data Subject Rights** | IRR Sec. 34–36; NPC Advisory 2021-01 | Access, correction, portability (`.laine` backup + PDF), and local erasure work offline. | Provide a documented mechanism for relay room deletion if a user loses their phone (coupled with automatic 30-day TTL expiration on `partner_rooms`), and fix incomplete `deleteEverything()` (SEC-05). |
| **Breach Notification (72h)** | RA 10173 Sec. 20(f); NPC Circular 16-03 | No breach plan exists. | Draft a formal Relay Data Breach Response Plan & 72-hour NPC notification playbook before operating a shared production relay. |
| **Children & Teen Transparency** | NPC Advisory on Child-Oriented Transparency (Dec 2024) | Teen mode collects zero PII (no name/DOB/email/phone). | Add a plain-language, teen-accessible privacy summary in English & Filipino for `LifeMode.teen`, and confirm age-of-consent rules with PH counsel. |
| **Privacy by Design & PIA** | NPC Advisory 2025-02 | Strong technical foundation (zero analytics/ads, minimal permissions, CI guards). | Produce a formal Privacy Impact Assessment (PIA) covering local vault, Partner Relay, GitHub updater, and future Health Connect bridge; execute Data Processing Agreement (DPA) with Supabase. |

---

## 4. Required Independent External Security Assessment (Pre-v1.0.0 Gate)

Before wide public distribution, engage an independent mobile security firm or qualified cryptographic auditor to verify:
1. **Cryptographic implementation review:** PIN-derived KEK wrapping of SQLite DEK, `sqlite3mc` page encryption & `PRAGMA` config, `.laine` backup codec, and upgraded Partner Mode pairing/anti-rollback protocol.
2. **Android & HyperOS dynamic penetration test:** Frida/root key extraction test, Keystore/StrongBox verification, `FileProvider` intent security, `AppUpdater.kt` MITM/downgrade/signature checks, and runtime proxy verification proving zero unexpected outbound network packets.
3. **Supabase relay audit:** `SECURITY DEFINER` SQL review, RLS verification, rate-limiting & DoS resilience testing, and backup retention hygiene.
4. **Decoy vault forensic & coercion walkthrough:** Verify zero UI, notification, network, or shared-preference leakage between real and decoy vaults.
