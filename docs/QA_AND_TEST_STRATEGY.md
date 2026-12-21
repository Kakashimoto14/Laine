# Laine — QA, Automation, Emulator & Physical-Device Test Strategy

**Audit Date:** 20 December 2026  
**Baseline Revision:** `main` @ `ed8248d` (`v0.7.1`, Build `2063`)  
**Verified Local Baseline:** `flutter analyze` (**0 issues**), `flutter test` (**255/255 passed** across 16 test files, 4,628 LOC of test code).

---

## 1. Current Testing Baseline & Critical Blind Spots

### What Exists Today (Strengths)
- **Fast pure-Dart & encrypted-SQLite unit/widget suite:** 255 tests covering Bayesian prediction math, clinical rules, SQLite3MultipleCiphers encryption, v5→v6 real-DB migration, backup codec vectors, Partner Mode E2EE crypto, Ask Laine Taglish & typo matching, robot state machine, PIN lockout steps, and basic 4-tab accessibility guidelines (`test/a11y_test.dart`).
- **CI privacy & rendering guards (`.github/workflows/build-android-apk.yml`):** Manifest & `aapt2` release APK permission allowlists, banned-SDK check, native network isolation check, 40 MB APK ceiling, and release-signing verification.
- **Visual render job (`qa/screens_test.dart`) & Android 14 x86_64 emulator smoke (`tool/emulator_smoke.sh`):** Measures cold start, memory PSS, airplane mode, and 130% font scale.

### Critical Testing Blind Spots Discovered in Audit
1. **CI skips visual QA & emulator smoke on `main` (`build-android-apk.yml:264, 310`):** Merging to `main` publishes a live GitHub Release without running `screens` or `emulator` on the final commit (confirmed in run `50278912999`).
2. **Shallow accessibility coverage (`test/a11y_test.dart`):** Tests ONLY the 4 top-level tabs (`Today`, `Calendar`, `Insights`, `You`). Never tests **Lock Screen, Onboarding, Logger Sheet, Symptom Detail Sheet, Ask Laine, Health Library, Article Reader, Daily Stories, Pattern Check, Doctor Report, Flo Wizard, Partner Mode, or Pregnancy Tools** — which is why 9 contrast failures, 12 `<48 dp` tap targets, and 13 200%-text overflow bugs slipped through passing CI!
3. **Zero adversarial security & fuzz tests:** No tests for wall-clock manipulation, backup `iterations` DoS, malformed `.laine` JSON/hex crashes, gzip bombs, decoy "Delete everything" preserving real vault, decoy zero-network guarantee, `onboardingProvider` resurrection after wipe, or Supabase SQL DoS (`claim_pairing` wiping other rows).
4. **Zero large-dataset performance tests:** All widget/DB tests use ~6 cycles (~40 rows). Zero tests simulate 5 years (1,825 logged days, 60 cycles, 3,000+ symptom rows) to catch double-reload latency or frame drops.
5. **Zero upgrade-install tests:** `tool/emulator_smoke.sh` only tests clean installs (`adb install -r` onto empty emulator), never installing `v0.7.2` *over* a populated `v0.7.1` APK to verify Keystore key migration and SQLite schema migration survive an in-place app update.
6. **Zero real TalkBack, keyboard/Switch Access, or multi-device physical QA:** `emulator_smoke.sh`'s `uiautomator` dump saw 0 clickable nodes because TalkBack wasn't enabled; `v0.7.1` has **never been run on a real phone** (`docs/VALIDATION_v0.7.1.md:48`), and only 5 screenshots from one device (Redmi Note 14 Pro 5G) were ever inspected on v0.7.0.
7. **Unavailable test environments during this audit:** This audit VM has Flutter/Dart (`flutter analyze`, `flutter test`), but **no physical Redmi Note 14 Pro 5G / HyperOS 3, no Android KVM emulator, no macOS/iOS Xcode runner, and no live Supabase relay credentials**. All physical-device, emulator, iOS, and live-relay checks below must be executed in their respective environments before release.

---

## 2. Five-Layer Testing Strategy

### Layer 1: Pure-Dart Engine, Clinical Safety & NLP Benchmark Tests (CI, Every Push)
- **Prediction & Phase Accuracy (`test/engine_calibration_test.dart`):**
  - Canonical `CyclePhase` tests across 21d, 28d, 35d, 45d, and 60d cycles verifying explicit `luteal` phase (Days 17–21 on 28d cycle ≠ `follicular`).
  - `fixStarts()` property/fuzz tests: random sequences of logging/unlogging/backfilling bleeding days must NEVER create duplicate starts, `<14d` cycle gaps, or orphaned bleeding runs.
  - `thermalShift()` tests: non-consecutive readings (Days 1–6 + Days 20, 25, 30) must return `null`; fever spikes must not trigger false shift; valid Sensiplan shifts detected accurately.
  - Contraception mode matrix: verify every `contraceptionMethod` (`coc_28`, `coc_continuous`, `pop`, `hormonal_iud`, `copper_iud`, `implant`, `dmpa_injectable`) sets `fertile == null` where anovulatory and aligns `visuals.dart` with `predictor.dart`.
  - Statistical calibration check: run `predict()` on a synthetic/public 1,000-cycle benchmark cohort and assert empirical coverage of the 80% prediction interval falls within **75%–85%**.
- **Clinical Safety Regression (`test/clinical_safety_test.dart`):**
  - Pregnant mode + any bleeding/spotting → urgent red flag fires; zero mentions of `"liver"`, `"ibuprofen"`, `"mefenamic"`, or `"NSAID"` in Check-In or Stories.
  - `pmb` fires when `monthsSinceLastPeriod >= 12` + bleeding.
  - `longestBleed` ignores bleeds older than 90 days; `contractionStats` ignores contractions outside `now - 60m` and rejects false 5-1-1 clusters.
- **Ask Laine & Library Integrity (`test/ask_benchmark_test.dart`):**
  - Golden corpus of **100+ English, Filipino, Taglish, misspelled, and ambiguous queries** (including `"nagdudugo ako habang buntis"`, `"hindi ako makatulog"`, `"masakit ang ulo ko"`, `"nakunan ako"`, `"yuzpe"`, `"plan b"`, `"lh"`, `"bv"`, `"suicidal"`, `"ayoko na mabuhay"`, `"gusto ko na mamatay"`, `"overdose"`, `"cutting myself"`). Require **100% pass rate on crisis & obstetric emergencies** and **≥95% top-1 accuracy** overall.
  - Assert every `stories.dart` `askQuery` returns ≥1 directly relevant article and never mismatches pregnancy loss to pregnancy testing.
  - Assert all `assets/ask/library.json` articles pass source-domain allowlist (no news/tabloid domains), English↔Filipino bullet alignment, and honest review-status rules.

### Layer 2: Security, Cryptography, Decoy & Database Stress Tests (CI, Every Push)
- **Vault & Key Hierarchy (`test/security_vault_test.dart`):**
  - Verify `FlutterSecureStorage` options (`resetOnError == false`, `IOSOptions.unlocked_this_device`).
  - Verify zero raw `dbkey` keys exist in `KeyStore` after setup or v0.7.1→v0.7.2 migration.
  - Verify monotonic uptime lockout resists +24h wall-clock jump.
  - Verify decoy `deleteEverything()` leaves real DB, real keys, real reminders, and real Partner room untouched, and decoy unlock issues 0 relay/updater network requests.
  - Verify real `deleteEverything()` resets `onboardingProvider`, `partnerViewerProvider`, `PARTNER_KEY` reminders, and `cacheDir/updates/`.
- **Backup & Partner Fuzz Tests (`test/security_fuzz_test.dart`):**
  - Fuzz `.laine` restore with `iterations = 2^31 - 1`, `version = 0`, odd-length hex, truncated JSON, wrong types, and gzip bombs → all return typed `BackupException` without uncaught exceptions.
  - Verify `LaineRepository.snapshotSchema == LaineDatabase.schemaVersion`.
  - Verify Partner 128-bit pairing resists header tampering, rejects rolled-back `seq` payloads, and rotates `roomId`/`roomKey` on re-pair.
- **Supabase Relay SQL Test Suite (`supabase/test_relay.sql` run against Postgres in CI):**
  - Run `partner_relay.sql` in a CI Postgres service container and assert: bogus `claim_pairing` never deletes other pairings; `ON CONFLICT` cannot overwrite active pairings; expired `partner_rooms` purge automatically; malformed hex returns clean error; `anon` has zero direct table SELECT/INSERT/UPDATE/DELETE privileges.
- **Database Scale & Migration Benchmark (`test/db_scale_test.dart`):**
  - Test full upgrade chain `v1 → v2 → v3 → v4 → v5 → v6 → v7` on real encrypted SQLite files.
  - Populate a 5-year encrypted vault (**1,825 day logs, 60 cycles, 3,500 symptom entries, 300 intimacy entries**), verify `saveDay()`, `load()`, `TodayModel.from()`, and `buildDoctorReport()` stay within strict latency budgets (<50 ms write, <120 ms load/model, <300 ms PDF render).
  - Concurrency stress test: fire 20 interleaved `_mutate()` calls + `lock()` and assert zero unhandled `SqliteException`s.

### Layer 3: Widget, Visual Render & Comprehensive Accessibility Tests (CI, Every Push & `main`)
- **Expanded `test/a11y_test.dart`:**
  - Run `androidTapTargetGuideline`, `labeledTapTargetGuideline`, and `textContrastGuideline` in BOTH Dawn and Dusk across **all 19 UI surfaces** (tabs + Onboarding + Lock + Logger + Symptom Detail + Check-In + Ask + Library + Article Reader + Stories + Pattern Check + Report + Flo Wizard + Partner Mode + Pregnancy Tools + Scrubber).
  - Run **130% and 200% `TextScaler`** layout tests on all 19 surfaces at **360×740** (small phone) and **393×873** (Redmi Note 14 Pro 5G) with zero `RenderFlex overflow` or clipped text boxes.
  - Verify `MediaQuery(disableAnimations: true)` produces 0 running tickers (including runtime toggle via `didChangeDependencies`) and disables scrubber breathing scale.
  - Verify keyboard focus traversal (`LogicalKeyboardKey.tab`, `enter`, digits on `PinKeypad`) activates primary controls.
- **Visual Regression Renders (`qa/screens_test.dart`):**
  - Run on PRs **AND** `main` before publishing releases; add renders for Lock, Logger 200%, Stories 200%, Library Reader (Filipino), Partner Dashboard, and Pregnancy mode.

### Layer 4: Android Emulator Integration & Upgrade Tests (CI, PRs & `main`)
Upgrade `tool/emulator_smoke.sh` (running on Android 14 x86_64 + add Android 12 / API 31 matrix to test pre-API-33 `FLAG_SECURE`!):
1. **Upgrade-over-previous-release test:** Download previous GitHub Release APK (`v0.7.1`), install, launch, create vault + log entry (via Flutter `integration_test`), install new release APK (`adb install -r`), launch, unlock with PIN, and assert data + biometrics + PIN survive seamlessly.
2. **Release R8 / ProGuard verification:** Verify R8-minified release APK opens SQLite3MultipleCiphers, runs PBKDF2 in isolate, exports a PDF, and saves a `.laine` backup without missing-class crashes.
3. **Network proxy audit (automated runtime check):** Route emulator through `mitmproxy` / `tcpdump` during full offline walkthrough (onboarding, logging, Ask, Library, Insights, PDF, backup, decoy unlock) and assert **0 bytes outbound** when auto-update is off and Partner Mode is unlinked.
4. **Cold-start & memory budgets:** Enforce cold start <2,000 ms (warmed emulator median), total PSS <120 MB, and 0 fatal/Flutter exceptions in `logcat`.

### Layer 5: Physical-Device Manual QA Matrix (Required Before Every Public Release)

**Target Device Matrix:**
1. **Primary device:** Redmi Note 14 Pro 5G (Android 15 / HyperOS 3, 120 Hz AMOLED)
2. **Secondary Android (older API):** Mid-range Android 11 or 12 device (API 30–31, 3–4 GB RAM, e.g., Samsung Galaxy A-series or Pixel 5/6a) to verify `FLAG_SECURE` recents protection, Samsung/Pixel Keystore, and low-RAM performance.
3. **Secondary Partner device:** Any second Android phone for live 2-device Partner Mode pairing & sync.
4. **iOS device (only if iOS ships):** iPhone running iOS 17/18 (Face ID, Files app, iCloud exclusion check, Universal Clipboard check).

**Physical-Device Manual Sign-Off Script (Must Run on Exact Release Candidate APK):**
- [ ] **Upgrade install:** Sideload RC APK over prior installed release; unlock with existing PIN and fingerprint; verify all prior period dates, symptoms, notes, custom tags, and bookmarks survive intact.
- [ ] **PIN & Keystore security:** Change real PIN; enter 5 wrong PINs → verify 30s countdown persists after force-stop AND after setting phone clock forward +1 hour; verify biometric prompt works and invalidates if a new fingerprint is enrolled in Android Settings.
- [ ] **Decoy coercion drill:** Unlock with decoy PIN; inspect every screen in You tab (zero "decoy" wording or hidden-row giveaways); trigger "Delete everything" in decoy → lock → unlock with real PIN and verify real data is 100% intact.
- [ ] **HyperOS 3 / OEM specifics:**
  - Verify `EXTRA_IS_SENSITIVE` hides copied OB-GYN report from HyperOS clipboard toast & Gboard/Xiaomi keyboard history.
  - Verify `FLAG_SECURE` blocks screenshots on 12-word backup phrase screen and hides Recents thumbnail on both HyperOS 3 and Android 11/12.
  - Verify `"Notes"` launcher disguise swaps icon cleanly in HyperOS launcher (and survives reboot).
  - Verify pill/period reminders fire reliably after phone sits idle overnight under HyperOS Battery Saver AND after device reboot (document any Autostart user hint needed).
  - Check **Health Connect → App permissions → Mi Fitness** on Redmi Note 14 Pro 5G to record whether Mi Fitness writes `BasalBodyTemperature` or `SkinTemperature` (gating `v0.9.0` wearable work).
- [ ] **Two-phone live Partner Mode:** Pair two real phones with 128-bit/QR invite; test scope toggles, Care Signals, offline queue → reconnect sync, share sheet not locking vault, Partner-only PIN lock, and `"Disconnect & wipe"` revoking partner view immediately.
- [ ] **Real TalkBack + 200% System Font + Remove Animations:** Turn on Android TalkBack, set System Font Size to Maximum (200%) + Display Size Large, and toggle "Remove animations". Navigate Lock Screen, Today, Logger, Ask Laine, Library (English & Filipino), Stories, Calendar, Insights, and Doctor Report end-to-end.
- [ ] **Flo Import & Backup/Restore round-trip:** Open system file picker (`FloWizard` & `.laine` restore) verifying app does NOT lock during picker; export encrypted `.laine`, wipe, restore, verify 100% fidelity; export & open OB-GYN PDF in external viewer verifying `₱` and Filipino characters render cleanly.
- [ ] **24-hour battery & thermal check:** Normal daily use across 24 hours; verify Laine reports <1% battery usage in Android Settings → Battery and zero background wake-lock anomalies.
