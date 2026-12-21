# Laine — Next Milestone Implementation Plan (`v0.7.2`)

**Recommended Next Milestone:** **`v0.7.2` — Security, Data-Safety & Clinical-Safety Remediation**  
**Baseline:** `main` @ `ed8248d` (`v0.7.1`, Build `2063`)  
**Estimated Effort:** ~18–20 engineering days (3–4 focused weeks for one engineer, or ~1.5–2 weeks with parallelized tracks)  
**Rationale:** Laine must **NOT** proceed directly to `v0.8.0` feature expansion while `v0.7.1` contains silent Keystore data-wipe defaults (`resetOnError: true`), unencrypted-by-PIN DB keys, <1 µs crackable Partner pairing + global relay DoS, decoy-mode destruction of the real vault, one-tap `"Load sample history"` data loss, and unflagged pregnancy bleeding / teratogenic liver / NSAID advice. `v0.7.2` closes every P0 security, data-safety, and immediate clinical-safety risk cleanly before `v0.8.0` begins.

> **Execution Guardrail:** Do **NOT** begin implementation until the Master Roadmap is reviewed and approved. When implementation begins, work on a dedicated feature branch (e.g., `feature/v0.7.2-security-safety`) and verify every phase with automated tests + physical Redmi Note 14 Pro 5G upgrade testing before merging to `main`.

---

## 1. Task Execution Order & Dependency Graph

Execute in **4 ordered phases** to avoid merge conflicts and protect existing user vaults during migration:

```text
Phase 1: Storage, Auth & Key Hierarchy (Days 1–5)
  [T1.1 SecureStorage Options] → [T1.2 PIN-Wrapped DEK & v0.7.1 Migration]
                               → [T1.3 Biometrics.kt True DEK Unwrap]
                               → [T1.4 Monotonic PIN Lockout & 6-Digit/Change PIN]

Phase 2: Decoy Isolation, Wipe & Data-Loss Guards (Days 6–9)
  [T2.1 Airtight Decoy Isolation & Decoy-Only Wipe] (depends on T1.2)
  [T2.2 Complete Real "Delete Everything" Wipe] (depends on T2.1)
  [T2.3 Remove Sample History, Add FLAG_SECURE & Fix pauseAutoLock / Import / Backup / Updater]

Phase 3: Partner Mode Cryptography & Relay Hardening (Days 10–14)
  [T3.1 128-Bit/QR Pairing Protocol & AAD Binding]
  [T3.2 Supabase partner_relay.sql DoS Removal, TTL & PartnerRelay.kt Hardening]
  [T3.3 Key Rotation, Anti-Rollback seq, Sync Queue & Partner-Only PIN Lock] (depends on T1.4, T3.1)

Phase 4: P0 Clinical Safety, Crisis Routing, Companion Fix & CI Gate (Days 15–19)
  [T4.1 Pregnancy Bleeding Alert, Block Liver/NSAIDs, Wire pmb & Fix contractionStats]
  [T4.2 Crisis Detection Expansion, Taglish Emergency Routing & Library Safety Patches]
  [T4.3 Remove Implied Verified Badge, Fix Crisis Robot Cheer Bug & Enable CI Main Gate]
```

---

## 2. Detailed Implementation Instructions (Agent- & Engineer-Ready)

### Phase 1 — Storage, Authentication & Key Hierarchy

#### T1.1 — Fix `FlutterSecureStorage` Dangerous Defaults (`lib/data/vault_service.dart`)
- **Files:** `lib/data/vault_service.dart:18-30`.
- **Implementation:**
  1. Replace `const FlutterSecureStorage()` with:
     ```dart
     const FlutterSecureStorage(
       aOptions: AndroidOptions(resetOnError: false),
       iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
     )
     ```
  2. Add typed `VaultKeyStoreError` thrown on unexpected Keystore read failures so `LockScreen` displays a calm retry/restore-from-backup prompt instead of crashing or wiping keys.
- **Tests:** Unit test asserting `AndroidOptions.resetOnError == false` and `IOSOptions.accessibility == KeychainAccessibility.unlocked_this_device`; simulated read exception leaves keys intact.

#### T1.2 — PIN-Derived KEK Wrapping of SQLite `DEK` + Seamless v0.7.1 Upgrade (`lib/data/vault_service.dart`, `lib/data/pin_hash.dart`, `lib/data/database.dart`)
- **Files:** `lib/data/vault_service.dart:55-248`, `lib/data/pin_hash.dart`, `lib/data/database.dart:286-292`.
- **Implementation:**
  1. Add `wrapDek(Uint8List dek, String pin, String aad, {int iterations})` and `unwrapDek(String blobJson, String pin, String aad)` in `lib/data/pin_hash.dart` using `Isolate.run`: PBKDF2-HMAC-SHA256 (fresh 16B salt, `kdfIterations = 310000` — benchmark on Redmi Note 14 Pro 5G and raise toward `600000` if <350 ms) → 32B KEK → AES-256-GCM (fresh 12B nonce, 16B tag, AAD = `"laine-dek-v2:<kind>"`). Zero KEK/DEK `Uint8List`s in `finally` blocks (`fillRange(0, n, 0)`).
  2. In `VaultService._createSlot(kind, pin)`: generate random 32B `dek`, store **only** `laine.<kind>.wrapped_dek` in `KeyStore`; do **NOT** write `laine.<kind>.dbkey`, `laine.<kind>.salt`, or `laine.<kind>.hash`.
  3. **Seamless v0.7.1 → v0.7.2 migration in `unlock(pin)`:**
     - If `laine.real.wrapped_dek` is absent but legacy `laine.real.hash` + `laine.real.dbkey` exist: verify `pin` against legacy hash (and decoy if present); upon match, read legacy `dbkey`, write `laine.<kind>.wrapped_dek`, verify `unwrapDek` round-trips cleanly, and **only then** delete legacy `laine.<kind>.dbkey`, `laine.<kind>.hash`, `laine.<kind>.salt`.
     - Preserve timing neutrality when decoy slot does not exist by executing one dummy PBKDF2 + GCM operation on a random dummy blob.
  4. Add `PRAGMA secure_delete = ON;` and `PRAGMA foreign_keys = ON;` in `lib/data/database.dart:286-292`.
- **Tests:** New `test/v072_key_hierarchy_test.dart`: (a) fresh setup leaves zero `*.dbkey` entries in `KeyStore`; (b) wrong PIN fails GCM tag check before opening SQLite; (c) seeded v0.7.1 legacy `KeyStore` + real encrypted SQLite file unlocks with PIN, migrates in-place, deletes legacy `dbkey`, and unlocks again cleanly with all rows intact.

#### T1.3 — True Hardware Biometric Wrapping (`android/app/src/main/kotlin/com/laine/app/Biometrics.kt`, `lib/data/vault_service.dart`, `lib/ui/native.dart`, `lib/state/session.dart`)
- **Files:** `Biometrics.kt:35-120`, `vault_service.dart:194-200`, `native.dart:165-185`, `session.dart:198-232`.
- **Implementation:**
  1. In `Biometrics.kt:42`: on `Build.VERSION.SDK_INT >= 30`, use `setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)`; attempt `setIsStrongBoxBacked(true)` with fallback to standard TEE on `StrongBoxUnavailableException`.
  2. In `Biometrics.kt:81`: do NOT call `clear()` before the biometric prompt succeeds; stage the new cipher/key and swap only inside `onAuthenticationSucceeded`.
  3. In `Biometrics.kt:70-73`: return distinct error codes (`"cancelled"`, `"lockout"`, `"permanent_lockout"`, `"unavailable"`) instead of collapsing all errors to `null`.
  4. In `VaultService.unlockWithRealKey(dekHex)` (`vault_service.dart:194`): check `lockoutRemaining()` first, then open `laine_vault.db` directly with `dekHex` (removing the old comparison against raw `laine.real.dbkey`!).
  5. When enabling biometrics in `You → Privacy` or Onboarding, pass the in-memory `DEK` from the active unlocked real session to `Biometrics.enroll(dekHex)`.
- **Tests:** Unit tests for biometric unlock without `laine.real.dbkey`, biometric lockout error surfacing, and lockout enforcement during active PIN cooldown.

#### T1.4 — Monotonic PIN Lockout, 6-Digit Default PIN & Change PIN Flow (`MainActivity.kt`, `vault_service.dart`, `lock_screen.dart`, `you_tab.dart`)
- **Files:** `MainActivity.kt`, `lib/ui/native.dart`, `lib/data/vault_service.dart:55-70, 148-186`, `lib/ui/lock_screen.dart`, `lib/ui/you_tab.dart`.
- **Implementation:**
  1. Add `elapsedRealtimeMs` + `bootCount` (`Settings.Global.BOOT_COUNT` with fallback) to `com.laine.app/native` in `MainActivity.kt` & `native.dart`.
  2. In `VaultService`: store `pin.lockedUntilUptimeMs`, `pin.bootCount`, and `pin.waitMs`. In `lockoutRemaining()`, compute remaining wait from monotonic uptime; if `bootCount` changed or `uptime < lockedUntilUptimeMs - waitMs`, restart the stored `waitMs` from current uptime so neither advancing wall clock nor rebooting bypasses lockout.
  3. Update `LockScreen`: default new PIN setup to **6 digits** (allow user toggle between 4 and 6 digits; auto-detect existing vault's PIN length `laine.pin.len` on unlock so existing 4-digit users aren't broken; fix `lock_screen.dart:229` to check `biometricAvailable()` before showing biometric switch; add live 1-second countdown during lockout; fix `SizedBox(height: 40)` error clipping).
  4. Add `"Change PIN"` flow in `You → Privacy` (verify current real PIN → unwrap `DEK` → enter & confirm new 6-digit PIN → re-wrap `DEK` → re-wrap biometrics if enabled) and `"Remove decoy PIN"` option in `_DecoyPinView`.
- **Tests:** Test clock-forward +24h does NOT clear lockout; test reboot does NOT clear lockout; test 4-digit legacy unlock, 6-digit new setup, Change PIN, and Remove Decoy PIN.

---

### Phase 2 — Decoy Vault Isolation, Complete Wipe & Data-Loss Guards

#### T2.1 — Airtight Decoy Isolation (`lib/state/session.dart`, `lib/ui/you_tab.dart`, `lib/ui/sheets.dart`, `lib/ui/shell.dart`, `Reminders.kt`)
- **Files:** `session.dart:256-270, 337-359`, `shell.dart:33-34`, `you_tab.dart:120-143, 282-330, 381-406`, `sheets.dart:366`, `Reminders.kt`.
- **Implementation:**
  1. In `SessionNotifier.deleteEverything()`: if `state.kind == VaultKind.decoy`, wipe **ONLY** `laine_decoy.db` (+ WAL/SHM), recreate a clean empty decoy DB with the same decoy PIN/wrapped DEK, and lock — **never** call `partnerOwnerProvider.disconnect()`, never touch `laine_vault.db`, real keys, biometrics, or real reminders.
  2. In `sheets.dart:366`: change confirmation text to remove `"including any decoy space"`.
  3. In `shell.dart:33-34`: gate `updateProvider.notifier.autoCheck()` and `partnerOwnerProvider.notifier.retryPendingRevoke()` behind `if (session.kind == VaultKind.real)`.
  4. In `you_tab.dart`: make decoy You-tab group titles/subtitles and sub-screens match real mode cleanly (zero mention of `"decoy"` when in decoy; decoy-local Partner preview / Switch / Backup / Theme without touching real prefs); add a clear warning when setting a decoy PIN if biometrics are enabled.
  5. Force neutral notification copy whenever a decoy PIN is configured (`reminders.dart` / `session.dart:256`).
- **Tests:** End-to-end test: set up real vault + data + Partner room + decoy PIN → unlock decoy → assert 0 network calls, 0 occurrences of `"decoy"` text → run Delete everything in decoy → unlock real vault → verify 100% of real data, keys, and Partner room remain intact.

#### T2.2 — Complete Real "Delete Everything" Wipe (`lib/state/session.dart`, `lib/ui/you_tab.dart`, `MainActivity.kt`, `Reminders.kt`)
- **Files:** `session.dart:337-359`, `you_tab.dart:303-308`, `MainActivity.kt:74-77`, `Reminders.kt:34-50`.
- **Implementation:**
  1. Remove duplicate `partnerOwnerProvider.notifier.disconnect()` in `you_tab.dart:306`; handle single best-effort revoke (5s timeout) inside `session.dart:deleteEverything()`.
  2. Inside real `deleteEverything()`: reset `onboardingProvider`, `partnerOwnerProvider`, `partnerViewerProvider`, `selectedDayProvider`, `tabProvider`, and `updateProvider`; call `native.scheduleReminders('[]')` AND `native.schedulePartnerReminder('[]')`; add native `clearAllLocalArtifacts()` in `MainActivity.kt` that cancels all `NotificationManager` alerts, clears `laine_reminders` SharedPreferences completely, deletes `cacheDir/reports/` AND `cacheDir/updates/`, and clears clipboard.
- **Tests:** Automated test: onboard with Flo history → `deleteEverything()` → verify `onboardingProvider.step == OnboardingStep.welcome` and `onboardingProvider.history == null`, `PARTNER_KEY` cleared, `cacheDir/updates/` empty.

#### T2.3 — Remove Prototype Sample Overwrite, Harden Screen Security, Imports, Backups & Updater
- **Files:** `lib/ui/sheets.dart:330-343`, `MainActivity.kt:44-77`, `lib/ui/you_tab.dart:639-705`, `lib/ui/flo_wizard.dart:70`, `lib/data/repository.dart:395, 475-494`, `lib/backup/backup_codec.dart:156-179`, `AppUpdater.kt:36, 112-115, 193`, `AndroidManifest.xml:19`.
- **Implementation:**
  1. Gate `"Load sample history"` in `sheets.dart:330-343` with `if (kDebugMode)` so it never appears in release APKs.
  2. Add `setScreenSecure(bool on)` in `MainActivity.kt` toggling `FLAG_SECURE`; enable unconditionally on `Build.VERSION.SDK_INT < 33`, on `LockScreen`, and on `_PhraseView` (12-word recovery phrase); add `"Block all screenshots"` toggle in `You → Privacy`.
  3. Call `ref.read(sessionProvider.notifier).pauseAutoLock()` before `native.openFile()` in `flo_wizard.dart:70` and before `native.shareText()` in `partner_screens.dart:89`.
  4. Fix `repository.dart:475-494` (`importHistory()`) to use `into(dayLogs).insertOnConflictUpdate(...)` so symptom-only days never drop imported flow/discharge/notes.
  5. Bump `LaineRepository.snapshotSchema = 6` (`repository.dart:395`); in `backup_codec.dart:156-179` reject `version != 1`, cap `iterations <= 1000000`, validate hex/salt/nonce lengths inside `try/catch` throwing `BackupException`, cap gzip inflation at 25 MB; wrap `_RestoreViewState._go()` in `try/finally` resetting `_busy = false`; disconnect/pause active Partner link during restore with warning.
  6. In `AppUpdater.kt`: replace `input.readBytes()` (`line 112`) with a bounded 64 KB stream reader; tighten `isAllowed()` (`line 36`) to reject userInfo/non-443/wrong repo path; re-verify SHA-256 before `install()`; guard `UpdateNotifier.download()` against concurrent taps.
  7. Set `android:exported="false"` on `MainActivity` in `AndroidManifest.xml:19`.
- **Tests:** Tests for `importHistory()` on symptom-only day, backup fuzz suite (`iterations`, odd hex, gzip bomb, UI `_busy` reset), `snapshotSchema == schemaVersion`, `AppUpdater` manifest cap, and release `MoreSheet` containing no sample-history button.

---

### Phase 3 — Partner Mode Cryptography & Relay Hardening

#### T3.1 — 128-Bit Invite Secret & QR Pairing (`lib/partner/partner_crypto.dart`, `lib/ui/partner_screens.dart`)
- **Files:** `lib/partner/partner_crypto.dart`, `lib/ui/partner_screens.dart`.
- **Implementation:**
  1. Generate a 128-bit random pairing secret (`16` bytes via `Random.secure()`), encoded as a human-friendly 26-char Crockford Base32 string (`XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XX`) and rendered as an on-screen QR code (pure Dart using existing `qr` package — no camera permission required for display; copy/share/paste works immediately, optional QR scan can follow in v0.9.0 if camera permission is approved).
  2. Derive `lookup = HMAC-SHA256(secret, "laine-pair-lookup-v2")` (hex 64 chars) and `wrapKey = HKDF-SHA256(secret, salt, "laine-pair-key-v2")`.
  3. Bind the entire JSON header (`v`, `kdf`, `salt`, `nonce`) as AES-256-GCM AAD (`sealHandshake` / `openHandshake`), validating all header lengths and bounds strictly.
  4. Increment `v` to `2` in handshake JSON so old v0.7.1 builds fail cleanly with an "Update both phones to pair" message.

#### T3.2 — Fix `supabase/partner_relay.sql` & `PartnerRelay.kt` (`supabase/partner_relay.sql`, `PartnerRelay.kt`)
- **Files:** `supabase/partner_relay.sql`, `android/app/src/main/kotlin/com/laine/app/PartnerRelay.kt`.
- **Implementation:**
  1. Remove `update partner_pairings set attempts = attempts + 1; delete from partner_pairings where attempts >= 5;` completely from `claim_pairing` (eliminates global DoS; 128-bit lookup is unguessable).
  2. Change `create_pairing` `ON CONFLICT (lookup) DO UPDATE` to `ON CONFLICT (lookup) DO NOTHING` (returning `false` on collision).
  3. Add `expires_at timestamptz not null default now() + interval '30 days'` to `partner_rooms` (refreshed on each authenticated `push_partner_blob`), purge expired rows inside RPCs, validate `length(p_token) = 64 and p_token ~ '^[0-9a-f]+$'` before `decode()`, and raise clean error codes (`forbidden`, `busy`, `invalid_input`).
  4. In `PartnerRelay.kt`: map PostgREST HTTP 400 with `"forbidden"` to `forbidden`, stop echoing raw Postgres details to Dart, enforce `Charsets.UTF_8`, and shut down executor on Activity destroy.

#### T3.3 — Key Rotation, Anti-Rollback, Sync Serialization & Partner-Only PIN Lock (`lib/state/partner_state.dart`, `lib/app.dart`, `lib/ui/partner_screens.dart`)
- **Files:** `lib/state/partner_state.dart`, `lib/app.dart:73`, `lib/ui/partner_screens.dart`.
- **Implementation:**
  1. Rotate to a fresh `(roomId, roomKeyHex, writeTokenHex)` every time `startPairing()` generates a new invite (revoking the prior room best-effort once replaced).
  2. Add strictly monotonic `seq` counter to encrypted room payload and AAD (`"laine-room-v2:<roomId>:<seq>"`); persist `lastSeenSeq` in `PartnerViewerNotifier` and reject any blob with `seq <= lastSeenSeq`.
  3. Fix `PartnerOwnerNotifier.sync()` (`partner_state.dart:234`) with a `_pendingResync` flag so concurrent edits are never dropped while `_pushing == true`, and guard `startPairing()` against mid-flight vault lock.
  4. Require Partner-only onboarding (`onboarding.partnerOnly`) to set a PIN and gate `PartnerHome` behind `LockScreen` (`app.dart:73`). Add confirmation dialog before Partner-side disconnect (`partner_screens.dart:523`).
- **Tests:** Crypto round-trip, header tamper, replay `seq` rejection, concurrent `sync()` resync, Partner-only lock on background, and Postgres SQL tests for `partner_relay.sql`.

---

### Phase 4 — P0 Clinical Safety, Crisis Routing, Companion Fix & CI Main Gate

#### T4.1 — Pregnancy Safety Rules, `pmb` Wiring & `contractionStats` Fix
- **Files:** `lib/engine/rules.dart`, `lib/engine/log_feedback.dart`, `lib/engine/stories.dart`, `lib/engine/pregnancy_tools.dart`, `lib/state/session.dart`.
- **Implementation:**
  1. In `rules.dart` & `log_feedback.dart`: when `mode == LifeMode.pregnant` and any `flow != FlowLevel.none` (including `FlowLevel.spotting`) is logged in the last 7 days, emit a top-priority (below Crisis) urgent red flag (`"Bleeding during pregnancy"` — call OB-GYN/midwife or ER immediately, especially with pain/dizziness).
  2. In `log_feedback.dart:244` and `stories.dart:61, 127-133`: suppress liver recommendations and NSAID (`ibuprofen`/`mefenamic acid`) recommendations whenever `mode == LifeMode.pregnant`.
  3. In `session.dart:510-519` and `check_in_sheet.dart:20-29`: compute and pass `monthsSinceLastPeriod` from `starts` to `RulesInput`, activating the dead `pmb` (postmenopausal bleeding) red flag.
  4. In `rules.dart:94-104`: restrict `longestBleed` to the last 90 days so years-old bleeds don't fire forever.
  5. In `pregnancy_tools.dart:34-55`: filter contractions against `now ?? DateTime.now()` (window = `[now - 60m, now]`), reject `end < start`, and require consecutive intervals ≤5 min (not just average over a 55-min gap) for `meets511`.

#### T4.2 — Crisis Routing, Taglish Emergency Retrieval & Critical Library Patches
- **Files:** `lib/engine/ask.dart`, `lib/engine/chat.dart`, `lib/engine/rules.dart`, `assets/ask/library.json`, `lib/ui/ask_sheet.dart`.
- **Implementation:**
  1. Expand `ask.dart:161-164` crisis detection to normalized/regex stems covering `"suicid"`, `"kill myself"`, `"kill my self"`, `"end my life"`, `"end it all"`, `"want to die"`, `"self harm"`, `"self-harm"`, `"cutting myself"`, `"overdose"`, `"hurt myself"`, `"ayoko na mabuhay"`, `"ayoko nang mabuhay"`, `"gusto ko na mamatay"`, `"gusto kong mamatay"`, `"magpakamatay"`, `"saktan ang sarili"`, `"saktan sarili"`, `"laslas"`. Localize `CrisisCard` text when user asks in Filipino.
  2. Fix `ask.dart`: add `'hindi'`, `'ako'`, `'habang'`, `'nang'`, `'lang'` to `askStopwords` and remove `'hindi'` from `late.tags`; map `buntis → pregnancy pregnant`, `nakunan → miscarriage loss`, `yuzpe → emergency contraception`, `plan b → emergency contraception`, `ulo → headache`; preserve 2-letter medical terms (`lh`, `ec`, `bv`); boost `pregwarn` when `mode == LifeMode.pregnant` or query contains `pregnant`/`buntis` + `bleeding`/`dugo`/`pain`/`sakit`.
  3. Fix `ask_sheet.dart:336` race condition (await `askLibraryProvider` before processing `widget.query`) and fix `chat.dart:310` unknown-node fallback (never fall back to `ec`!).
  4. Patch `assets/ask/library.json` (bump to v7) for all critical P0 articles (`pill`, `ppreturn`, `anemia`, `ppmood`, `pmdd`, `pelvic`, `spotting`, `pregwarn`, `products`, `ovulation`, `pcos.tl` bullet #3, `test`/`chat.dart:128` alignment), add emergency `miscarriage` and `ectopic` articles (fixing `stories.dart:102`'s `'pregnancy loss'` link!), and replace `GMA News` with DOH HIV hub guidance.

#### T4.3 — Remove Implied Verified Seal, Fix Crisis Robot Bug & Enable CI Main Gate
- **Files:** `lib/ui/library_screen.dart:283-301`, `lib/ui/ask_sheet.dart:343`, `.github/workflows/build-android-apk.yml:264, 310, 371`.
- **Implementation:**
  1. In `library_screen.dart:283-301`: render `Icons.verified_outlined` **ONLY** when `a.review == ReviewStatus.clinicallyReviewed`; use neutral `Icons.menu_book_outlined` otherwise.
  2. In `ask_sheet.dart:343`: remove `onTap: () => _bot.react(BotReaction.cheer)` so `LaineBot` uses its trauma-informed `nod` during `concerned`/`caring` states.
  3. In `.github/workflows/build-android-apk.yml`: remove `if: github.ref != 'refs/heads/main'` from `screens` and `emulator`, and make `release` depend on `[build, screens, emulator]`.

---

## 3. `v0.7.2` Milestone Acceptance Criteria & Exit Gate

`v0.7.2` is complete and shippable as a beta hardening release ONLY when ALL of the following are verified:
1. `flutter analyze` passes with **0 issues**; `flutter test` passes **100%** (existing 255 tests + ~80+ new v0.7.2 security, migration, clinical-safety, and crisis/Taglish regression tests).
2. Supabase `partner_relay.sql` passes Postgres automated DoS/TTL/RLS tests and is deployed to the relay project before cutting the release.
3. CI `build`, `screens`, and `emulator` jobs all run green on the `main` commit before `release` publishes.
4. Physical-device verification completed on **Redmi Note 14 Pro 5G (HyperOS 3)**:
   - In-place install over `v0.7.1` preserves all data, migrates `dbkey` → `wrapped_dek`, and unlocks via PIN and fingerprint.
   - Wrong-PIN lockout survives reboot and +1h clock advance.
   - Decoy "Delete everything" leaves real vault intact.
   - `"nagdudugo ako habang buntis"`, `"I feel suicidal"`, and pregnant bleeding alert behave safely on device.
   - Live two-phone Partner pairing succeeds with the new 128-bit/QR invite.
5. `pubspec.yaml` bumped to `0.7.2+1`, `RELEASE_NOTES.md`, `README.md`, and `docs/SECURITY_REVIEW.md` accurately reflect the verified state.
