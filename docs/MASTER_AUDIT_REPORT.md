# Laine — Master Product, Engineering & Architecture Audit Report

**Audit Date:** 20 December 2026  
**Audited Revision:** `main` @ `ed8248d` (`v0.7.1`, Build `2063`, GitHub Release `latest`)  
**Repository:** `https://github.com/Kakashimoto14/Laine`  
**Stack:** Flutter 3.50.0 / Dart 3.14.0 · Riverpod 3 · Drift 2.32 + SQLite3MultipleCiphers (`sqlite3mc`) · Native Android Kotlin bridges (iOS runner unimplemented) · Optional Supabase E2EE Partner Relay

---

## 1. Executive Summary & Audit Methodology

### 1.1 Overall Verdict
Laine is an unusually principled, thoughtfully conceived menstrual and reproductive health application with a genuine privacy-first foundation, a warm and distinctive visual identity ("Silk Rosewood & Champagne"), transparent Bayesian cycle modeling, and rare Philippine/Taglish localization. For a solo/small-team `v0.7.1` build, its architectural discipline (minimal dependencies, CI privacy guards, offline-first design, honest clinical disclaimers in docs) is far stronger than typical early-stage health apps.

**However, Laine `v0.7.1` is NOT production-ready.** Deep source-level inspection uncovered **critical security flaws, silent data-loss risks, dangerous clinical/medical safety bugs, broken decoy-vault isolation, severe accessibility/200%-font-scaling defects, and an unimplemented iOS native layer** that must be remediated before public release.

### 1.2 Verification Basis & Evidence Standards
Every finding in this audit separates **verified technical evidence** from **recommendations requiring external specialists or unavailable test hardware**:

| Evidence Category | Verification Performed in This Audit | Status / Limitations |
|---|---|---|
| **Full source inspection** | Line-by-line review of all 69 Dart files in `lib/` (20,955 LOC), all 5 Android Kotlin files, Android manifest/Gradle/XML configs, iOS Runner files, `supabase/partner_relay.sql`, `assets/ask/library.json` (all 47 articles), CI workflow (`.github/workflows/build-android-apk.yml`), `tool/` scripts, and `docs/`. | Complete |
| **Static analysis & unit/widget tests** | Executed locally on `ed8248d` with Flutter 3.50.0 / Dart 3.14.0: `flutter pub get`, `dart run build_runner build`, `flutter analyze` (**0 issues**), `flutter test` (**255/255 passed** in 1m 39s), `flutter pub outdated`. | Verified locally |
| **GitHub history & CI inspection** | Inspected git commit history (17 commits on `main`), PRs `#1` and `#2`, GitHub Release `latest` (`Laine v0.7.1 (build 2063)`, arm64 APK `23,149,063` bytes / `22.08 MiB`), and CI run `50278912999`. | Verified via `gh` CLI |
| **External market & clinical fact-check** | Verified Dec 2026 competitor landscape (Flo, Clue, Stardust, Natural Cycles, Euki, drip., Samsung Health, Apple Health, Bearable), May 2026 international PCOS→PMOS renaming consensus, NCMH 1553/mobile hotlines, and NPC Circular 22-04 enforcement via current web sources. | Verified Dec 2026 |
| **Unavailable test environments** | **Not available in this audit VM:** physical Redmi Note 14 Pro 5G (HyperOS 3), secondary Android devices (API 29–35), TalkBack physical device session, live Android KVM emulator, macOS/Xcode iOS runner, and live Supabase relay secrets. | Explicitly documented; must be executed before v1.0.0 |
| **External professional sign-offs** | **Not performed (cannot be substituted by AI/engineering review):** Licensed OB-GYN / POGS clinical audit, native-Filipino clinician translation review, Philippine Data Privacy Act (RA 10173) legal counsel review, and independent third-party security/cryptography penetration test. | Blocking gates for v1.0.0 |

---

## 2. Repository, Architecture & CI/CD Audit

### 2.1 Architectural Overview
Laine cleanly separates its codebase into five layers:
- **`lib/engine/` (19 files):** Pure Dart domain logic (Bayesian predictor, clinical rules, symptom catalog, Ask Laine NLP, stories, partner projection, doctor report, reminders). High testability and zero UI coupling.
- **`lib/data/` (6 files) + `lib/backup/` + `lib/partner/` + `lib/update/`:** Encrypted Drift SQLite database (`schemaVersion = 6`, 15 tables), `VaultService`, `AppPrefs`, PBKDF2/AES-256-GCM backup codec, E2EE partner crypto & relay client, Flo GDPR/text importer, and GitHub update manifest parser.
- **`lib/state/` (5 files):** Riverpod 3 notifiers (`SessionNotifier`, `OnboardingNotifier`, `PartnerOwnerNotifier`, `PartnerViewerNotifier`, `UpdateNotifier`) plus `todayModelProvider`.
- **`lib/ui/` (31 files) + `lib/theme/`:** Dawn/Dusk `LaineTheme`, 5-slot `HomeShell`, 9-state animated robot companion (`lib/ui/bot/`), WebP `AnatomicalScrubber`, custom painters, and 18 screens/sheets.
- **`android/app/src/main/kotlin/com/laine/app/` (5 files):** `MainActivity.kt` (SAF file picker, FileProvider PDF share, sensitive clipboard, launcher disguise, recents hiding), `Biometrics.kt`, `Reminders.kt`, `AppUpdater.kt`, `PartnerRelay.kt`.

### 2.2 Key Architectural Weaknesses
1. **Data-layer reload amplification (`lib/data/repository.dart:121-249`, `lib/state/session.dart:404-405`):** Every single mutation calls `load()` (which reads **all rows of all 11 active tables** into memory with zero date windowing) *inside* the transaction, and `SessionNotifier._mutate()` immediately calls `r.load()` **a second time** (22 full-table decrypted reads per tap), followed by computing `TodayModel.from()` twice (`_syncReminders` + `todayModelProvider`).
2. **Unserialized state mutations & closed-DB races (`lib/state/session.dart:327-334, 401-409`, `lib/state/partner_state.dart:201-234`):** Rapid UI taps race across `_mutate()`. Auto-locking while a DB write or Partner pairing isolate is in flight closes SQLite underneath the awaiting future. Concurrent Partner `sync()` calls silently drop updates when `_pushing == true`.
3. **Database indexing & hygiene gaps (`lib/data/database.dart:19-294`):** Zero secondary indexes on `symptom_entries(day)`, `symptom_entries(symptom_code)`, `measurements(day, type)`, `sex_entries(day)`, or `contractions(start_ms)`. Missing `PRAGMA foreign_keys = ON`, `PRAGMA secure_delete = ON`, and explicit `PRAGMA cipher` / `PRAGMA kdf_iter` pinning. Three dead tables (`medications`, `predictions`, `sync_ops`) and seven dead columns clutter the schema.
4. **Silent `importHistory()` data-loss bug (`lib/data/repository.dart:475-494`):** When a day already has a symptom/measurement row but no `day_logs` row, `importHistory()` executes `UPDATE day_logs ... WHERE day = d.day` (updating 0 rows) and silently discards imported flow, discharge, and notes.
5. **Unimplemented iOS native layer (`ios/Runner/AppDelegate.swift`, `SceneDelegate.swift`):** Zero MethodChannels exist on iOS. Crisis dialer, PDF share/save, encrypted backup/restore, Flo file import, biometrics, disguise, Partner relay, reminders (returns false-positive `true` on `MissingPluginException` in `lib/ui/native.dart:128-129`), and sensitive clipboard all fail or degrade unsafely. Furthermore, iOS backs up `laine_vault.db` to **iCloud** by default (`getApplicationSupportDirectory()` lacks `NSURLIsExcludedFromBackupKey`), captures plaintext app-switcher snapshots, and keeps Keychain keys after uninstall.
6. **CI/CD blind spots (`.github/workflows/build-android-apk.yml`):**
   - `screens` (visual QA renders) and `emulator` (Android 14 smoke test) have `if: github.ref != 'refs/heads/main'` (lines `264`, `310`), so **`main` publishes a live GitHub Release without running rendered-screen QA or emulator smoke tests on the final merge commit** (verified in CI run `50278912999`).
   - `android/app/build.gradle.kts:81-85` silently falls back to debug signing when signing secrets are missing and does not explicitly enable R8 shrinking/obfuscation.
   - `LaineBot` (`lib/ui/bot/laine_bot.dart:55`) uses a raw `Ticker` (`createTicker`) rather than `.repeat(`, structurally bypassing the CI infinite-animation grep guard (`build-android-apk.yml:102`).
7. **Documentation drift vs. actual implementation:**
   - `README.md:5,42,78,87` reports Milestone 6 / Blueprint v2.8 / Blueprint v2.5 / "M1 (this milestone)" / "72-symptom logger" (actual: `v0.7.1`, Blueprint v3.0, **74** symptoms: 68 + 6 discharge).
   - `docs/SECURITY_REVIEW.md:10` claims `"The key comes from the PIN plus a hardware-backed secret"`, directly contradicted by `docs/SECURITY_REVIEW.md:56` and `lib/data/vault_service.dart:224-248` (the PIN does NOT derive or wrap the DB key).
   - `RELEASE_NOTES.md:14` refers to `"PMOS"` without `"(PCOS)"`, while `you_tab.dart:44`, `insights_tab.dart:178`, `pattern_check.dart:35`, and `chat.dart:91` still say `"PCOS"` without `"PMOS"`.
   - `lib/engine/ask.dart:64` claims `body` is `"used for search"`, but neither `ask()` nor `searchLibrary()` searches `body`.
   - `lib/data/repository.dart:395` keeps `snapshotSchema = 4` despite DB `schemaVersion = 6`.

---

## 3. Complete Functional Audit & Feature Inventory

Classification key:
- **Fully implemented and verified** — Complete in code, tested, and behaves accurately.
- **Implemented but needs improvement** — Works end-to-end, with confirmed usability, accuracy, edge-case, or polish flaws.
- **Partially implemented** — Core UI or engine stub exists, but key persistence, logic, or workflows are missing.
- **Broken** — Confirmed defect causing incorrect results, security failure, clinical hazard, or data loss.
- **Missing** — Expected capability absent from the codebase.
- **Needs further testing** — Code exists and passes unit/widget tests, but requires real Android/HyperOS/TalkBack/multi-device verification.
- **Requires external validation** — Blocked on licensed clinician, legal counsel, or third-party security auditor.

### 3.1 Menstrual Tracking & Cycle Prediction

| Feature / Workflow | Classification | Evidence & Notes |
|---|---|---|
| Period flow logging (Light/Medium/Heavy/Flooding/Spotting) | **Implemented but needs improvement** | `logger_sheet.dart`, `repository.dart:253-329`. Works well; however `setFlow(FlowLevel.none)` leaves empty `day_logs` rows (`repository.dart:256`) and unsaved logger edits are silently discarded on dismiss. |
| Cycle start derivation (`fixStarts`) | **Broken** | `lib/engine/rules.dart:385-396`. Backfilling bleeding 2 days before a start creates an impossible 2-day cycle gap; logging a period 7 days after a 1-day start drops the new start completely; unlogging day 1 with a gap on day 2 orphans day 3. |
| Bayesian cycle prediction (NIG log-normal 80% window) | **Implemented but needs improvement** | `lib/engine/predictor.dart:154-231`. Sound closed-form math for stationary regular/irregular cycles, but lacks recency weighting, lacks lower-bound cycle-gap filter (`gapsFrom`), misclassifies real 47–60d PCOS/peri cycles as skips when `<3` cycles exist (`splitSkips`), and replaces late predictions with synthetic `today+1` instead of conditional survival. |
| Period duration estimation | **Missing** | Hardcoded to 5 days in 5 files (`predictor.dart:344`, `copy.dart:43`, `log_feedback.dart:164`, `partner.dart:285`, `visuals.dart:32`); only `report.dart:65` averages past bleed length. |
| Fertility & ovulation estimation (calendar + BBT/LH/mucus) | **Broken** | `predictor.dart:173-180, 263-294, 340-348`. `thermalShift()` checks array indices without checking consecutive calendar days; `phaseOf()` lacks a `'luteal'` return value (days 17–21 misclassified as `'follicular'`); `lh` takes earliest surge (breaks in PCOS); `mucus` shifts ovulation without shifting `next` period; short cycles underflow before period start. |
| Calendar tab & "Edit period dates" | **Implemented but needs improvement** | `lib/ui/calendar_tab.dart`. Clean visual hierarchy, but no swipe-to-change-month, no "Jump to Today", future dates remain tappable in edit mode (`calendar_tab.dart:175-182`), and day width drops to 44.5 dp on 360 dp phones. |
| Prediction explanations ("How Laine calculated this") | **Implemented but needs improvement** | `lib/ui/sheets.dart:23-273`. Industry-leading transparency, though `_RangeBar` crowds at 200% text scale and only the first skipped gap appears in `reasons`. |
| Long-gap & skipped-log handling | **Implemented but needs improvement** | `copy.dart:31-37`, `predictor.dart:136-151`. Good UX for confirmed skips; broken for `<3` cycle PCOS/peri users and omits `longGap` in `ask_sheet.dart:212`. |
| Historical cycle comparisons | **Implemented but needs improvement** | `insights_tab.dart:119, 305-355`. Compares last cycle/period vs usual; `_CycleBars` fixed label widths clip at 200% font scale. |

### 3.2 Symptoms & Condition Diaries

| Feature / Workflow | Classification | Evidence & Notes |
|---|---|---|
| Symptom catalog (74 items: 40 body, 20 mood, 8 life, 6 discharge) | **Implemented but needs improvement** | `lib/engine/catalog.dart`. Rich catalog, but duplicate `"Poor sleep"` tile label (`catalog.dart:103, 188`) and outdated "72" count in docs/comments. |
| Per-symptom severity (1–3), time of day, private note (140 chars) | **Implemented but needs improvement** | `logger_sheet.dart:768-893`, `database.dart` v6. Persists cleanly; `_SymptomDetailForm` has double horizontal/keyboard padding (`837`), lacks `StickyActions`, and unticking a symptom silently wipes its details. |
| Symptom frequency (within-day) & duration (hours) | **Missing** | Only binary per-day presence and multi-day consecutive `episodesOf` exist. |
| Custom tags (`tag:<name>`) | **Broken** | `logger_sheet.dart:163` excludes custom tags from logger search (`"No symptoms match"`); `log_feedback.dart:196` renders raw `"tag:coffee"` in user copy; deleting a tag permanently erases historical entries. |
| Condition diaries (PCOS/PMOS, Endo, Fibroids, PMDD, Perimenopause) | **Partially implemented** | `lib/engine/symptoms.dart:147-176`. Preset symptom bundles only. Fibroids/Endo have zero engine/report integration; `periRatings` is volatile RAM-only (`session.dart:38`); PMDD engine is broken by `phaseOf()`. |
| Symptom history & episodes | **Implemented but needs improvement** | `lib/ui/symptom_history.dart`, `symptoms.dart`. `episodesOf` doesn't exclude future days; `comparison()` compares incomplete current cycle directly to full cycles; no search Clear button; recomputes on every build. |
| Fast logging & Check-In feedback | **Implemented but needs improvement** | `logger_sheet.dart`, `check_in_sheet.dart`, `log_feedback.dart`. Fast 4-tile Quick Tap; `"Ask Laine about this"` drops context (`check_in_sheet.dart:88`); `_pattern` denominator divides by calendar days instead of logged days; grammar bug on `"stress show up"`. |

### 3.3 Reproductive Health Life Stages & Clinical Rules

| Feature / Workflow | Classification | Evidence & Notes |
|---|---|---|
| Hormonal contraception (`LifeMode.pill`) | **Broken** | `predictor.dart:201-219`, `database.dart:22`, `visuals.dart:61`. Forces all hormonal methods (IUD, implant, DMPA, POP, continuous pill) into a 28-day combined pill pack; `contraceptionMethod` DB column is dead; `visuals.dart` contradicts `predictor.dart` on break-week days. |
| Pregnancy mode (week tracker, weight log, contraction timer, kick counter) | **Broken** | **Critical safety flaws:** zero red flag on vaginal bleeding/spotting while pregnant (`rules.dart`, `log_feedback.dart:114-122`); liver recommended for bleeding (`log_feedback.dart:244`); NSAIDs recommended in Cramps story (`stories.dart:61`); `contractionStats` ignores `now` so old 5-1-1 alerts persist forever (`pregnancy_tools.dart:34`); kick counter is ephemeral RAM state (`today_screen.dart:831`) and contradicts the `kicks` library article. |
| Pregnancy loss support | **Broken** | `stories.dart:102` links `"Ask Laine more"` (`'pregnancy loss'`) to **Pregnancy Test & Pregnancy Warning Signs** (0 miscarriage articles exist); `LossSupportCard` uses banned heart icon (`pregnancy_tools.dart:252`). |
| Postpartum & breastfeeding / LAM | **Partially implemented** | Static warning card + 1 story deck only. No breastfeeding/pumping log, no LAM criteria tracking, no lochia progression, no EPDS screening, unsafe `<21d` contraception copy in `ppreturn`. |
| Perimenopause & menopause | **Broken** | No `LifeMode.menopause`; **`pmb` (postmenopausal bleeding — endometrial cancer red flag) is dead code** (`rules.dart:148-159`, `monthsSinceLastPeriod` never passed); `range` rule falsely flags irregular peri cycles; `periRatings` lost on app lock. |
| Trying to conceive (TTC) | **Partially implemented** | Suppresses EC alert and accepts manual BBT/LH/mucus, but BBT/LH/mucus engine has bugs (§3.1) and lacks DPO counter, timed-intercourse guidance, and BBT chart in Doctor Report. |
| Adolescent / Teen (`LifeMode.teen`) | **Implemented but needs improvement** | Good wide prior and hidden intimacy by default, but `stories.dart:126` leaks adult TTC fertile-window story to teens, and `log_feedback.dart:303` suppresses EC alert for teens who enabled intimacy. |
| Clinical red-flag engine (`rules.dart`) | **Broken** | Crisis card works well (first-priority), but `pmb` is dead code, `longestBleed` has no recency window (fires years-old bleeds forever), `pain` misses non-workday 9–10/10 pain, `ec` ignores unsorted order & non-pill contraception methods, and `range` misses unconfirmed PCOS skips. |
| Guided Symptom Pattern Check | **Implemented but needs improvement** | `pattern_check.dart`, `pattern_check_sheet.dart`. Good non-diagnostic framing; no Back button to picker, all unanswered questions default to "No", PMDD prefill triple-counts, heavy-bleeding prefill double-counts Fatigue+Dizziness, no Fibroids check. |

### 3.4 Ask Laine & Health Library

| Feature / Workflow | Classification | Evidence & Notes |
|---|---|---|
| Crisis routing (English & Filipino) | **Broken** | `lib/engine/ask.dart:161-164`. Literal 10-phrase match misses `"suicidal"`, `"ayoko na mabuhay"`, `"gusto ko na mamatay"`, `"saktan sarili"`, `"overdose"`, `"cutting myself"`. Crisis card UI is English-only. |
| Ask Laine English/Filipino/Taglish retrieval | **Broken** | `ask.dart:228-386`. `"nagdudugo ako habang buntis"` (bleeding while pregnant) mis-routes to *Bleeding after sex* / *Bleeding after birth*; `"hindi ako makatulog"` routes to *Late period* (`hindi` missing from stopwords); `body` is never searched; 2-letter terms (`lh`, `ec`, `bv`) dropped; `"yuzpe"`/`"plan b"`/`"nakunan"` return 0 results; typo matcher maps `"painting"` → `"fainting"`. |
| Ask Laine chat UX & multi-turn context | **Broken** | `chat.dart`, `ask_sheet.dart`. Stateless `replyTo()` breaks typed `"yes"`/`"no"` in decision trees; ignores `LifeMode.pregnant`; `widget.query` race condition searches empty library on first frame (`ask_sheet.dart:336`); unknown node falls back to `ec` (`chat.dart:310`); tapping robot during `concerned`/crisis triggers cheerful `BotReaction.cheer` (`ask_sheet.dart:343`). |
| Health Library (47 articles, sources, Filipino drafts) | **Requires external validation** | **0/47 articles clinically reviewed; 0/47 Filipino drafts reviewed.** Confirmed clinical flaws in `pill`, `ppreturn`, `anemia`, `ec`, `products`, `ovulation`, `thyroid`, `pmdd`, `ppmood`; missing ectopic/miscarriage/TSS/BV/PID; `pcos.tl` dropped bullet #3; `Icons.verified_outlined` falsely implies verification (`library_screen.dart:283-301`); reading progress auto-completes on open (`library_screen.dart:422-439`); Filipino UI disclaimers stay in English. |
| Daily Insight Stories | **Broken** | `stories.dart`, `stories_view.dart`. 5/14 `askQuery` links fail or mis-route (including `'pregnancy loss'` → pregnancy test); Cramps deck recommends NSAIDs in pregnancy; non-scrollable text overflows at 200% scale; broken TalkBack navigation. |

### 3.5 Insights, Reports, Visuals & Companion

| Feature / Workflow | Classification | Evidence & Notes |
|---|---|---|
| Insights cycle summary, bars & phase-lift patterns | **Implemented but needs improvement** | `insights_tab.dart`, `rules.dart:356`. Transparent `"based on N cycles"` and correlation disclaimer, but `phaseOf()` bug corrupts phase lift, 3-col metrics and fixed widths crowd at 200% text scale, and patterns recompute in `build()`. |
| One-page OB-GYN Doctor Report & offline PDF | **Implemented but needs improvement** | `report.dart`, `pdf_report.dart`, `report_sheet.dart`. `maxPages: 2` throws `TooManyPagesException` with rich pattern checks/unbounded `sexIssues`; `pdfSafe()` turns `₱` into `?`; dates omit years; misses active conditions, pain/flow summary, peri score, and pregnancy EDD/week. |
| 3D WebP Cycle Scrubber & Baby Visualizer | **Implemented but needs improvement** | `anatomical_scrubber.dart`, `visualizers.dart`. 6 crisp 640×640 cycle WebPs (~127 KB total). Pregnancy WebPs missing (uses fallback painter); Dusk pin contrast fails (2.44:1); 44×44 dp pins; Play rebuilds whole sheet 60–120 fps; pill-mode callout contradicts caption. |
| Laine Robot Companion (`lib/ui/bot/`) | **Implemented but needs improvement** | Strong 9-state architecture and 8s idle cutoff, but speech-sync suffers severe Nyquist aliasing (800 ms cap → 5+ chars/frame), Today tap-stealing blocks Ask Laine, Ask tap fires `cheer` during crisis, `LaineCompanion` `KeyedSubtree` breaks state transitions, `IndexedStack` leaks offscreen ticks, and runtime Reduce Motion isn't observed. |

### 3.6 Privacy, Security, Partner Mode, Backup, Import & Settings

| Feature / Workflow | Classification | Evidence & Notes |
|---|---|---|
| Encrypted SQLite vault (`sqlite3mc`) & Keystore storage | **Broken** | `vault_service.dart:19, 224-248`. PIN does NOT cryptographically protect DB key; `FlutterSecureStorage()` uses default `AndroidOptions(resetOnError: true)` (silent total data wipe on transient Keystore glitch!) and backup-eligible iOS Keychain; no `PRAGMA secure_delete = ON`. |
| PIN lock, throttling & biometrics | **Broken** | `vault_service.dart:148-200`, `lock_screen.dart`, `Biometrics.kt`. Hardcoded 4-digit PIN only; no real PIN change flow; wall-clock lockout trivially bypassed by setting phone clock forward; biometric key wraps a copy while unwrapped key remains in `FlutterSecureStorage`; biometric errors swallowed silently. |
| Decoy vault isolation | **Broken** | `session.dart:337-359`, `you_tab.dart`, `shell.dart:34`, `Reminders.kt`. "Delete everything" in decoy wipes the **real** vault and mentions `"decoy space"`; `retryPendingRevoke()` sends real Partner network call from decoy; real non-neutral reminders fire in decoy; obvious You-tab UI giveaways. |
| Partner Mode (E2EE sync & pairing) | **Broken** | `partner_crypto.dart`, `partner_relay.sql`, `partner_state.dart`, `partner_screens.dart`. Unsalted SHA-256 of 6-digit code crackable in <1 µs + 100 ms by relay operator; zero forward secrecy/key rotation/anti-rollback; 5 bogus `claim_pairing` calls globally DoS all pairings; unbounded `partner_rooms` storage; Partner-only mode has NO PIN lock; share sheet triggers auto-lock. |
| Encrypted 12-word `.laine` backup & restore | **Implemented but needs improvement** | `backup_codec.dart`, `repository.dart:395-466`. Solid BIP-39 + PBKDF2-210k + AES-256-GCM + AAD design, but `snapshotSchema = 4` lags DB v6, unbounded `iterations` CPU DoS, uncaught parse errors freeze restore UI, unbounded gzip decode, and restoring into a linked vault immediately pushes data to partner. |
| "Delete everything" wipe | **Broken** | `session.dart:337-359`. Fails to reset `onboardingProvider` (re-imports deleted Flo history on re-setup!), leaves Partner reminder id 4 & `PARTNER_KEY` prefs, leaves `cacheDir/updates/` APK, leaves posted notifications & clipboard, and runs from decoy against real vault. |
| Switch from Flo (Quick-Tap & file import) | **Broken** | `flo_importer.dart`, `flo_wizard.dart`, `repository.dart:475-494`. Missing `pauseAutoLock()` on `openFile()` (locks vault mid-import!); `importHistory()` silently drops flow/notes on symptom-only days; UTC date parsing shifts PH dates ±1 day; `pregnant` flag dropped; no CSV/ZIP support; MiniMonth contrast & 200%-text clipping bugs. |
| Local reminders & neutral notifications | **Needs further testing** | `Reminders.kt`, `reminders.dart`. Solid Android AlarmManager + boot receiver design, but period alarms are one-shot, pill mode gets wrong wording, time picker locked to 15-min steps, plaintext prefs, and iOS returns false-positive `true`. Needs real HyperOS 3 battery-saver verification. |
| Launcher "Notes" disguise | **Needs further testing** | `MainActivity.kt`, `AndroidManifest.xml`. Works via activity-aliases on Android, but `MainActivity` has `android:exported="true"` and HyperOS launcher cache behavior is unverified on v0.7.1. |
| In-app GitHub Releases updater | **Implemented but needs improvement** | `AppUpdater.kt`, `update_state.dart`, `update_card.dart`. Strict host allowlist & SHA-256 verify, but `readBytes()` buffers unbounded manifest in RAM before size check, `download()` allows concurrent taps, no detached manifest signature, and `UpdateCard` has 4.15:1 contrast & 44 dp dismiss button. |
| `⋯` More menu ("Load sample history") | **Broken** | `lib/ui/sheets.dart:330-343`. **One-tap destructive overwrite** of real user data with zero confirmation dialog. Must be removed from production builds. |
| Privacy Notice & Live Privacy Monitor | **Requires external validation** | `privacy_notice.dart`, `docs/PRIVACY_NOTICE.md`, `docs/PH_DATA_PRIVACY_REVIEW.md`. Honest and transparent, but missing legal controller name/address/private email, DPO, relay retention period, breach plan, and NPC registration assessment. |

---

## 4. Performance, Reliability & Android / HyperOS Assessment

### 4.1 Verified Baseline Measurements
- **Binary size:** `Laine-arm64-v8a.apk` = **22.08 MiB** (`23,149,063` bytes), well within the 40 MB CI guard.
- **Emulator cold start (`docs/VALIDATION_v0.7.1.md`, Android 14 x86_64):** 2,476 / 1,984 / 1,164 ms; airplane mode 643 ms; total PSS ~74 MB. *(Emulator only — not physical Redmi Note 14 Pro 5G / HyperOS 3 evidence.)*
- **WebP scrubber budget:** 6× 640×640 WebP files = ~127 KB on disk; 4 precached RGBA textures ≈ 6.4 MB GPU RAM.

### 4.2 Confirmed Performance & Scalability Bottlenecks
1. **Large-dataset scaling (3–5 years / 1,500+ day logs):**
   - Double full-table SQLite reload per write (`repository.dart:121`, `session.dart:404`) + zero secondary indexes (`database.dart`).
   - `TodayTab._WeekStrip` (`today_screen.dart:242-243`) and `CalendarTab` (`calendar_tab.dart:173-174`) scan the entire vault's `logs` and `intimacy` maps inside `build()` on every day tap.
   - `InsightsTab.build()` (`insights_tab.dart:61-67`) runs `patterns()` synchronously inside `build()`; `ReportView` recomputes `DoctorReport` on every local `setState`.
   - `FloWizard` renders all 12 months (~365 day widgets) eagerly in a `SingleChildScrollView` (`flo_wizard.dart:129-139`).
2. **Startup work on unlock:** Because `YouTab` sits in `IndexedStack` and watches `askLibraryProvider` (`you_tab.dart:103`), the full `assets/ask/library.json` is parsed immediately upon unlocking the vault rather than lazily when opening Ask/Library.
3. **Frame-rate & battery hotspots:**
   - `AskChat` (`ask_sheet.dart:155`) and `CycleVisualizer`/`BabyVisualizer` (`visualizers.dart:43`) call full-sheet `setState()` every frame during typing/playback.
   - `LaineBot` ticks at 60–120 fps for 8 seconds on every screen open (allocating 12–15 `Paint`/`Path`/shader objects/frame) and keeps ticking offscreen inside `IndexedStack` (`shell.dart:61`).
   - Only `LaineBot` uses `RepaintBoundary`; `HeroArcPainter`, `HeroGlowPainter`, `CycleVisualPainter`, `BabyVisualPainter`, and `AnatomicalScrubber` lack `RepaintBoundary`.
4. **Android & HyperOS 3 reliability risks (unverified on physical v0.7.1):**
   - HyperOS aggressive background battery restrictions (`MIUI/HyperOS Battery Saver`, `Autostart`) commonly kill `RECEIVE_BOOT_COMPLETED` and inexact `AlarmManager` reminders unless verified and documented for users.
   - HyperOS clipboard preview (`EXTRA_IS_SENSITIVE`) and biometric hardware Keystore behavior have not been verified on the Redmi Note 14 Pro 5G for v0.7.1.
   - Activity recreation under memory pressure drops `MainActivity` / `AppUpdater` pending `MethodChannel.Result` callbacks (`MainActivity.kt:33-35`).
   - `todayProvider` (`session.dart:108`) never refreshes across midnight while the process remains alive.

---

## 5. Cross-Reference to Specialized Audit Deliverables

To avoid duplication while keeping every detail actionable, specialized findings are documented in dedicated companion reports:
- **Security, Cryptography, Decoy Vault & PH DPA (RA 10173):** [`docs/SECURITY_REMEDIATION_PLAN.md`](SECURITY_REMEDIATION_PLAN.md)
- **Screen-by-Screen UI/UX, Robot Companion & WCAG 2.1 AA Accessibility:** [`docs/UI_UX_AUDIT.md`](UI_UX_AUDIT.md)
- **47-Article Medical Content, Citations & Filipino Translation Audit:** [`docs/MEDICAL_CONTENT_AUDIT.md`](MEDICAL_CONTENT_AUDIT.md)
- **Competitive Landscape (Dec 2026) & Differentiation Strategy:** [`docs/COMPETITOR_ANALYSIS.md`](COMPETITOR_ANALYSIS.md)
- **Architectural & Codebase Technical Debt Register:** [`docs/TECHNICAL_DEBT_REGISTER.md`](TECHNICAL_DEBT_REGISTER.md)
- **Prioritized P0–P3 Roadmap & Versioned Strategy:** [`docs/MASTER_IMPROVEMENT_ROADMAP.md`](MASTER_IMPROVEMENT_ROADMAP.md)
- **QA, Automated, Emulator & Physical-Device Test Strategy:** [`docs/QA_AND_TEST_STRATEGY.md`](QA_AND_TEST_STRATEGY.md)
- **Production Launch Gate Checklist:** [`docs/RELEASE_READINESS_CHECKLIST.md`](RELEASE_READINESS_CHECKLIST.md)
- **Actionable Next Milestone Plan (`v0.7.2`):** [`docs/NEXT_MILESTONE_PLAN.md`](NEXT_MILESTONE_PLAN.md)

---

## 6. Strategic Opportunity Evaluation Matrix

Each high-potential opportunity is evaluated strictly on user problem solved — not feature parity for its own sake:

| Opportunity | User Value | Technical Feasibility | Privacy Impact | Dev Effort | Maintenance | Reliability | Competitive Advantage | Verdict |
|---|---|---|---|---|---|---|---|---|
| **1. OB-GYN + POGS Reviewed Bilingual (EN/FIL) Library (80+ articles)** | Very High | High (content + JSON schema) | Neutral (100% offline) | Medium (+ clinician cost) | Medium (annual review) | Very High | **Massive** — zero competitors offer clinically reviewed Taglish/Filipino reproductive health | **Build (v0.8.0–v1.0.0)** |
| **2. True Contraception-Aware & Life-Stage-Accurate Engine** (IUD/Implant/DMPA/POP/Menopause/Postpartum/LAM) | Very High | High (pure Dart) | Neutral (on-device) | Medium | Low | High | **High** — fixes major failure mode in Flo/Clue for non-pill users | **Build (v0.8.0)** |
| **3. Structured Doctor Appointment Prep & Multi-Page Clinical Summary** (conditions, 6-cycle table, pain/bleeding, BBT/LH, questions) | Very High | High (`package:pdf`) | Neutral (user-exported) | Low–Medium | Low | High | **High** — Clue charges for/limits reports; high real utility in PH clinics | **Build (v0.8.0)** |
| **4. Read-Only On-Device Health Connect Integration** (BBT + overnight skin temp + sleep, opt-in) | High (wearable users) | Medium (Kotlin `connect-client`, pending Mi Fitness check) | Low risk if read-only, opt-in, source-tagged | Medium | Medium (Play health policy) | Medium–High | **High** — closes #1 gap vs Clue/Flo/Natural Cycles without cloud accounts | **Build (v0.9.0, after Redmi check)** |
| **5. True On-Device Semantic/BM25 Ask Laine** (body indexing + Taglish lemmatizer + stateful trees + safety classifier) | Very High | High (pure Dart BM25 + small vocab index) | Zero cloud leakage | Medium | Low–Medium | High | **High** — reliable offline Taglish assistant without cloud LLM hallucination | **Build (v0.8.0–v0.9.0)** |
| **6. QR-Code / PAKE Partner Pairing + Ephemeral Key Rotation** | High (security + UX) | Medium (SPAKE2 or 128-bit QR invite; camera or deep-link/copy) | **Major privacy upgrade** | Medium | Low | High | **High** — genuine zero-knowledge partner sharing no major app matches | **Build (v0.7.2 / v0.8.0)** |
| **7. Long-Term Symptom Correlation & Trend Explorer** (logged-day denominator, cycle-over-cycle trends, condition logs) | High | High (SQLite + pure Dart) | Neutral (on-device) | Medium | Low | High | Medium–High (competes with Bearable/Clue Plus for free) | **Build (v0.8.0–v0.9.0)** |
| **8. Conditional Survival & Recency-Weighted Prediction Engine** (calibrated on opt-in/public cycle datasets) | High | Medium (pure Dart stats) | Neutral (offline) | Medium | Low | High | **High** — mathematically honest predictions | **Build (v0.8.0)** |
| **9. Cloud LLM / Generative AI Chatbot** | Medium (high hallucination risk) | Medium | **Severe** (sends health text to third-party servers) | High | High (API cost + clinical safety liability) | Low (hallucinations) | Low (commoditized; erodes core brand trust) | **Do NOT build** |
| **10. Social Community Forums ("Secret Chats")** | Low–Medium | High | **Severe** (accounts, moderation, CSAM/harassment/misinfo liability) | Very High | Very High | Low | Negative (violates no-account/privacy-first identity) | **Do NOT build** |
| **11. Astrology / Moon Phase Predictions** | Low | Trivial | Neutral | Low | Low | N/A | Negative (undermines clinical credibility) | **Do NOT build** |
| **12. FDA-Cleared Contraceptive Mode (Natural Cycles-style)** | Medium | Very Low (multi-year clinical trials + FDA/PH-FDA SaMD) | Neutral | Extreme | Extreme | Legal/clinical liability | Unviable for team size | **Do NOT build** |
