# Laine — Master Improvement Roadmap & Versioned Development Strategy

**Audit Date:** 20 December 2026  
**Baseline Revision:** `main` @ `ed8248d` (`v0.7.1`, Build `2063`)  
**Rule:** Every task below includes Problem, Evidence, Recommended Solution, Expected User Benefit, Technical Dependencies, Risk, Estimated Complexity, Acceptance Criteria, and Recommended Milestone so any engineer or coding agent can implement and verify it unambiguously.

---

## 1. Versioned Development Strategy (Evidence-Based Assessment)

The proposed 4-milestone cadence (`v0.7.2 → v0.8.0 → v0.9.0 → v1.0.0`) is **strongly supported by audit evidence**, with one critical scope adjustment: **`v0.7.2` must combine Security Remediation with Critical Data-Loss and Clinical-Safety Hotfixes** rather than waiting until `v0.8.0` for active user-safety hazards (pregnancy bleeding/NSAID/liver bugs, crisis detection bypasses, one-tap `"Load sample history"` overwrite, and `FlutterSecureStorage(resetOnError: true)`).

| Milestone | Objective | Release Condition |
|---|---|---|
| **`v0.7.2` — Security, Data-Safety & Clinical-Safety Remediation** | Eliminate every P0 security vulnerability, silent data-loss bug, decoy-vault leak, and immediate clinical/pregnancy/crisis safety hazard. | All P0 engineering tasks complete; 100% unit/integration/security regression tests pass; CI runs emulator + rendered screens on `main`; verified on physical Redmi Note 14 Pro 5G (upgrade from v0.7.1). |
| **`v0.8.0` — Core Engine, Reproductive Health, Medical Content & Accessibility Completion** | Fix cycle/phase/BBT/LH engine accuracy; add real contraception & life-stage workflows; complete 60+ article bilingual library ready for OB-GYN review; close all WCAG 2.1 AA contrast, 200%-text, TalkBack & companion bugs; upgrade OB-GYN report & DB performance. | All P1 engineering tasks complete; zero WCAG AA contrast or 200%-scale overflow failures across all 19 surfaces; 5-year large-dataset benchmark passes; OB-GYN & Filipino clinician review packets submitted. |
| **`v0.9.0` — Integrations, On-Device Intelligence & Distribution Readiness** | Ship opt-in read-only Android Health Connect temperature/sleep import (pending Redmi Mi Fitness validation), upgraded BM25/semantic offline Ask Laine, pregnancy 3D visuals, iOS native parity decision/implementation, and Google Play internal-testing track readiness. | All selected P2/P3 integrations pass privacy & APK <40 MB guards; multi-device physical QA (Android 11–15, Redmi + Samsung/Pixel) clean. |
| **`v1.0.0` — Public Production Launch** | Incorporate all external clinical, legal, and third-party security audit sign-offs; finalize controller/DPO/NPC registration & breach playbook; publish hardened production release. | **Zero open P0/P1 items**; signed OB-GYN + native Filipino clinician sign-off; signed PH DPA legal counsel sign-off; independent security audit clean/remediated; multi-device TalkBack & upgrade QA complete. |

---

## 2. P0 Critical Tasks (Security, Data Loss, Broken Core Safety)

### P0-01: Harden `FlutterSecureStorage` Options & Wrap DB Key With PIN-Derived KEK + True Biometric Isolation
- **Problem identified:** `FlutterSecureStorage()` uses default `AndroidOptions(resetOnError: true)` (silently wiping all keys on transient Keystore errors) and backup-eligible iOS Keychain. Raw 256-bit `laine.real.dbkey` is stored unencrypted by the PIN, bypassing PIN protection and defeating `Biometrics.kt` key wrapping. No real PIN change flow exists.
- **Evidence:** `lib/data/vault_service.dart:19, 171-248`; `android/app/src/main/kotlin/com/laine/app/Biometrics.kt:80-120`; `flutter_secure_storage-11.2.0` defaults.
- **Recommended solution:** Configure `AndroidOptions(resetOnError: false)` and `IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device)`. Derive a 256-bit KEK from `(PIN, 16B salt)` via PBKDF2-HMAC-SHA256 (310k–600k iterations, benchmarked <450 ms on ARM64) and AES-256-GCM wrap the 256-bit DEK (`laine.<kind>.wrapped_dek`, AAD = `"laine-dek-v2:<kind>"`). Delete raw `laine.<kind>.dbkey` on fresh setup and on seamless first unlock migration from v0.7.1. Update `Biometrics.kt` to unwrap DEK directly from its `BIOMETRIC_STRONG` AES-GCM wrapped blob (`setUserAuthenticationParameters(0, AUTH_BIOMETRIC_STRONG)` on API 30+, StrongBox with TEE fallback, clear only after successful re-enroll). Add `"Change PIN"` flow in `You → Privacy` and default new setups to 6-digit PINs (4 or 6 selectable). Zero sensitive byte buffers after use.
- **Expected user benefit:** Prevents catastrophic silent vault wipes on Android Keystore hiccups and ensures neither rooted key dumps nor biometric bypasses can decrypt health data without the user's credential.
- **Technical dependencies:** `vault_service.dart`, `pin_hash.dart`, `Biometrics.kt`, `lock_screen.dart`, `you_tab.dart`, `session.dart`.
- **Risk:** High — faulty migration could lock out existing v0.7.1 users. Must test v0.7.1→v0.7.2 in-place key migration rigorously before deleting legacy `dbkey`.
- **Estimated complexity:** High (4–5 days).
- **Acceptance criteria:** Zero raw `dbkey` in `FlutterSecureStorage` after setup or migration; wrong PIN fails GCM unwrap before SQLite opens; v0.7.1 vault upgrades seamlessly preserving all data & biometrics; simulated Keystore error never invokes `deleteAll()`; Change PIN works end-to-end.
- **Recommended milestone:** `v0.7.2`.

### P0-02: Replace Crackable 6-Digit Partner Pairing & Fix Global Relay DoS / Anti-Rollback / Partner PIN Lock
- **Problem identified:** `pairingLookup(code)` uses unsalted SHA-256 of 6 digits (crackable by relay operator in <1 µs + 100 ms → permanent decryption of all future room blobs); 5 bogus `claim_pairing` calls globally wipe all pending pairings on the server; `partner_rooms` has no TTL/quota (storage exhaustion); `PartnerViewerNotifier` has no anti-rollback; generating a new code never rotates `roomKey`; Partner-only mode has no PIN lock; `shareText` triggers auto-lock.
- **Evidence:** `lib/partner/partner_crypto.dart:45, 84-112`; `supabase/partner_relay.sql:47-88`; `lib/state/partner_state.dart:205, 234, 484-494`; `lib/app.dart:73`; `lib/ui/partner_screens.dart:89`.
- **Recommended solution:** Upgrade pairing secret to 128-bit entropy (Crockford Base32 24-char code + QR code rendered in Dart) with `HMAC-SHA256` lookup and `HKDF-SHA256` handshake key; bind full handshake header in AAD; remove global `attempts` mutation in `claim_pairing`; reject `ON CONFLICT` overwrites; add 30-day rolling TTL + hex validation + clean HTTP error codes in `partner_relay.sql` & `PartnerRelay.kt`; rotate `roomId`/`roomKey`/`writeToken` on re-pair; add monotonic `seq` anti-rollback check in `PartnerViewerNotifier`; serialize concurrent `sync()` calls; gate Partner-only mode behind PIN lock; call `pauseAutoLock()` before `shareText()`.
- **Expected user benefit:** Makes Partner Mode genuinely zero-knowledge against relay operators, immune to anonymous global DoS, and protected on the partner's phone.
- **Technical dependencies:** `partner_crypto.dart`, `partner_relay.sql` (requires applying SQL migration to Supabase project), `PartnerRelay.kt`, `partner_state.dart`, `partner_screens.dart`, `app.dart`.
- **Risk:** Medium — breaks pairing backward compatibility with v0.7.1 partner invites (acceptable during beta; show clear version-mismatch message).
- **Estimated complexity:** High (4–5 days).
- **Acceptance criteria:** Relay SQL tests confirm bogus claims never affect other rows and expired rooms purge; crypto tests confirm header tampering and rollback `seq` rejection fail cleanly; Partner-only mode locks on background; sharing invite does not lock vault.
- **Recommended milestone:** `v0.7.2`.

### P0-03: Fix Decoy Vault Isolation & Complete "Delete Everything" Wipe
- **Problem identified:** Triggering "Delete everything" in decoy mode destroys the **real** vault and revokes the real Partner room while displaying `"including any decoy space"`; decoy unlock runs `retryPendingRevoke()` against the real Partner room; real non-neutral reminders fire during decoy; You tab has obvious decoy UI giveaways. Meanwhile, real `deleteEverything()` fails to reset `onboardingProvider` (re-importing deleted Flo history on re-setup!), leaves Partner reminder id 4 (`PARTNER_KEY`), leaves `cacheDir/updates/` APK, and leaves notifications/clipboard/in-memory partner state.
- **Evidence:** `lib/state/session.dart:337-359`; `lib/ui/sheets.dart:366`; `lib/ui/shell.dart:34`; `lib/ui/you_tab.dart:120-143, 282-330, 381-406`; `Reminders.kt:28-50`; `MainActivity.kt:74-77`.
- **Recommended solution:** When `state.kind == VaultKind.decoy`, `deleteEverything()` wipes **only** `laine_decoy.db` (re-initializing a clean empty decoy) and never touches real keys/DB/reminders/Partner room. Remove `"including any decoy space"` from `sheets.dart:366`. Gate `retryPendingRevoke()` and `autoCheck()` on `VaultKind.real`. Eliminate decoy UI giveaways in `YouTab` (matching subtitles & decoy-local screens) and force neutral notifications whenever a decoy PIN exists. In real `deleteEverything()`, invalidate `onboardingProvider`, `partnerOwnerProvider`, `partnerViewerProvider`, `selectedDayProvider`, `tabProvider`; clear `PARTNER_KEY` reminders, `cacheDir/updates/`, active notifications, and clipboard; deduplicate Partner revoke with a single 5s timeout.
- **Expected user benefit:** Restores real safety for users under domestic coercion and guarantees "Delete everything" truly erases all traces.
- **Technical dependencies:** `session.dart`, `vault_service.dart`, `onboarding_state.dart`, `partner_state.dart`, `shell.dart`, `you_tab.dart`, `sheets.dart`, `MainActivity.kt`, `Reminders.kt`.
- **Risk:** Medium — ensure decoy wipe cannot accidentally break real vault auth metadata.
- **Estimated complexity:** Medium (3 days).
- **Acceptance criteria:** Automated tests prove decoy wipe preserves real DB/keys/Partner room 100%, decoy unlock makes zero network calls, zero strings contain `"decoy"` during decoy session, and real wipe resets `onboardingProvider` so fresh setup starts at Welcome with empty history.
- **Recommended milestone:** `v0.7.2`.

### P0-04: Fix Critical Pregnancy, Contraception & Crisis Clinical Safety Hazards
- **Problem identified:** (1) Vaginal bleeding/spotting while pregnant triggers zero red flags in `rules.dart` / `log_feedback.dart`. (2) Pregnant users logging bleeding or cramps receive teratogenic **liver** (`log_feedback.dart:244`, `anemia` article) and contraindicated **NSAIDs** (`stories.dart:61`). (3) `"nagdudugo ako habang buntis"` mis-routes to *Bleeding after sex* / *Bleeding after birth* (`ask.dart:348`). (4) Crisis routing misses `"suicidal"`, `"ayoko na mabuhay"`, `"gusto ko na mamatay"`, `"saktan sarili"`, `"overdose"`, `"cutting myself"` (`ask.dart:161-164`). (5) `pmb` (postmenopausal bleeding) is dead code (`rules.dart:148`). (6) `contractionStats` ignores `now`, leaving old 5-1-1 alerts active forever (`pregnancy_tools.dart:34`). (7) `pill` omits POP 3-hour window & COC Week-3 rule; `ppreturn` omits WHO MEC Cat-4 estrogen VTE warning <21d postpartum; `ppmood` omits postpartum psychosis; `pelvic`/`spotting`/`pregwarn` omit ectopic pregnancy & key CDC warning signs; `pcos.tl` dropped bullet #3. (8) Tapping Laine robot during crisis/concerned triggers `BotReaction.cheer` (`ask_sheet.dart:343`). (9) `library_screen.dart:283` displays `Icons.verified_outlined` checkmark seal on unreviewed articles.
- **Evidence:** `lib/engine/{rules,log_feedback,stories,ask,pregnancy_tools}.dart`; `assets/ask/library.json`; `lib/ui/{ask_sheet,library_screen}.dart`.
- **Recommended solution:** Add immediate urgent red flag for any bleeding/spotting in `LifeMode.pregnant`; suppress liver & NSAID copy whenever `mode == LifeMode.pregnant`; wire `monthsSinceLastPeriod` to activate `pmb`; filter `contractionStats` by `now` (last 60 min from `now`, plus consecutive-interval 5-1-1 check); expand crisis regex/stems (EN + FIL + Taglish + typo-tolerant) and translate `CrisisCard` into Filipino; add pregnancy-mode priority boost in `ask()`/`replyTo()` and fix Taglish stopwords (`hindi`) + `buntis → pregnancy` mapping; patch critical safety copy in `pill`, `ppreturn`, `anemia`, `ppmood`, `pmdd`, `pelvic`, `spotting`, `pregwarn`, `products`, `ovulation`, `pcos.tl`, plus add emergency `miscarriage` & `ectopic` articles; remove `ask_sheet.dart:343` `cheer` override and `library_screen.dart:283` `Icons.verified_outlined` on unreviewed articles.
- **Expected user benefit:** Eliminates active medical misinformation and life-safety blind spots for pregnant, postpartum, pill-using, and in-crisis users.
- **Technical dependencies:** `rules.dart`, `log_feedback.dart`, `stories.dart`, `ask.dart`, `chat.dart`, `pregnancy_tools.dart`, `session.dart`, `assets/ask/library.json`, `ask_sheet.dart`, `library_screen.dart`.
- **Risk:** Low–Medium — requires careful regression tests on Ask Laine ranking and clinical rule interactions.
- **Estimated complexity:** Medium–High (4 days).
- **Acceptance criteria:** Unit tests verify pregnant bleeding triggers urgent alert and never shows liver/NSAIDs; `"nagdudugo ako habang buntis"` returns `pregwarn`; all 10+ expanded EN/FIL crisis phrases trigger `crisis: true`; `pmb` fires after 12m amenorrhea + bleed; stale contractions >2h old return `meets511: false`; `pcos.tl` matches all 3 English points; no unreviewed article renders `Icons.verified_outlined`.
- **Recommended milestone:** `v0.7.2`.

### P0-05: Eliminate One-Tap Data Destruction, Wall-Clock Lockout Bypass, Screen-Capture Leaks & Backup/Import Data Loss
- **Problem identified:** (1) `⋯` More menu `"Load sample history"` (`sheets.dart:330-343`) overwrites real user data on a single tap with zero confirmation. (2) PIN lockout (`vault_service.dart:154-162`) uses wall-clock `DateTime.now()`, trivially bypassed by advancing the clock. (3) Android <13 has zero recents protection and `_PhraseView` allows screenshots of the 12-word recovery phrase (`MainActivity.kt:46`, `you_tab.dart:639`). (4) `flo_wizard.dart:70` lacks `pauseAutoLock()` (locks mid-import) and `importHistory()` (`repository.dart:475-494`) silently drops flow/notes on symptom-only days. (5) Backup `snapshotSchema = 4` lags DB v6 (`repository.dart:395`), `iterations` is uncapped (CPU DoS), malformed files hang `_RestoreViewState` forever, and `AppUpdater.kt:112` reads unbounded manifest into RAM.
- **Evidence:** `sheets.dart:330-343`; `vault_service.dart:154-162`; `MainActivity.kt:46`; `flo_wizard.dart:70`; `repository.dart:395, 475-494`; `backup_codec.dart:156-179`; `AppUpdater.kt:112`.
- **Recommended solution:** Gate `"Load sample history"` behind `kDebugMode` (remove from release UI completely); move PIN lockout to native `SystemClock.elapsedRealtime()` + boot counter; enable `FLAG_SECURE` unconditionally on Android <13, `LockScreen`, and `_PhraseView` + add opt-in `"Block all screenshots"` toggle in You → Privacy; add `pauseAutoLock()` to `flo_wizard.dart:70` and fix `importHistory()` with `insertOnConflictUpdate`; bump `snapshotSchema = 6`, cap `iterations <= 1000000`, bound gzip inflation ≤25 MB, catch all restore parse errors cleanly in `try/finally`, pause Partner sync on restore, and stream-cap `AppUpdater.kt` manifest reads at 64 KB.
- **Expected user benefit:** Protects users from accidental total data wipe, clock-bypass PIN brute-forcing, backup-phrase screenshots, and broken imports/restores.
- **Technical dependencies:** `sheets.dart`, `vault_service.dart`, `MainActivity.kt`, `AppUpdater.kt`, `flo_wizard.dart`, `repository.dart`, `backup_codec.dart`, `you_tab.dart`.
- **Risk:** Low.
- **Estimated complexity:** Medium (3 days).
- **Acceptance criteria:** Release build contains no `"Load sample history"` button; advancing wall clock does not clear lockout; `FLAG_SECURE` active on `_PhraseView` and API <33; `importHistory()` preserves flow/notes on days with prior symptoms; fuzz-corrupted `.laine` files show clean error and re-enable button.
- **Recommended milestone:** `v0.7.2`.

---

## 3. P1 High-Priority Tasks (Core Engine, Reproductive Health, UX & Reliability)

### P1-01: Fix Core Prediction Engine, Cycle-Phase Classifier, BBT/LH/Mucus & `fixStarts`
- **Problem identified:** `phaseOf()` lacks a `'luteal'` state (corrupting PMDD & pattern lift); `thermalShift()` checks array indices instead of consecutive calendar days; `fixStarts()` creates 2-day gaps or drops periods; `splitSkips` misclassifies `<3` cycle PCOS/peri cycles as skips; `longestBleed` has no recency window (fires years-old bleeds forever); `ec` ignores unsorted entries & non-pill methods; late periods show synthetic `today+1` instead of conditional survival; period duration is hardcoded to 5 days; no recency weighting or lower-bound gap filter.
- **Evidence:** `lib/engine/{predictor,rules,copy,partner,visuals,log_feedback}.dart`.
- **Recommended solution:** Build one canonical `CyclePhase` classifier (`period`, `follicular`, `ovulation`, `luteal`, `premenstrual`, `longGap`) used across `predictor.dart`, `rules.dart`, `copy.dart`, and `partner.dart`; rewrite `fixStarts()` cleanly from sorted contiguous bleeding runs (merging gaps ≤2 days within one bleed, enforcing ≥14d minimum cycle gap in `gapsFrom()`); fix `thermalShift()` to verify consecutive calendar days & Sensiplan coverline rules; use latest LH surge + sync `mucus` with `next` period; compute personal median period duration; apply conditional survival $P(L \mid L > d)$ when late; add recency-weighted NIG updates; add 90-day recency window to `longestBleed` and `range`, disable `range` in `LifeMode.peri`, fix `pmddSummary` minimum days/phase baseline, and fix `log_feedback._pattern` to use logged-day denominator + `symptomLabel()`.
- **Expected user benefit:** Dramatically higher prediction accuracy, honest late-cycle behavior, accurate PMDD & symptom patterns, and elimination of phantom red-flag alerts.
- **Technical dependencies:** `lib/engine/*`, `test/engine_test.dart`, `test/m5_test.dart`.
- **Risk:** Medium — changes prediction outputs on edge cases; requires updating/adding golden statistical calibration tests.
- **Estimated complexity:** High (5–6 days).
- **Acceptance criteria:** 40+ new engine edge-case tests pass (including non-consecutive BBT, PCOS 50d cycles, 2-day backfill, 3-year-old 8-day bleed, 28d cycle Days 17–21 classified `'luteal'`, logged-day lift calculation).
- **Recommended milestone:** `v0.8.0`.

### P1-02: True Contraception-Aware & Full Reproductive Life-Stage Support
- **Problem identified:** `LifeMode.pill` forces every hormonal contraceptive user into a 28-day combined oral pill pack; `Profiles.contraceptionMethod` is dead; no `LifeMode.menopause`; `periRatings` & kick counter are volatile RAM-only; postpartum lacks breastfeeding/LAM tracking; `stories.dart` leaks adult fertile copy to teens and `log_feedback.dart:303` suppresses teen EC alerts.
- **Evidence:** `predictor.dart:201-219`, `database.dart:22`, `visuals.dart:61`, `session.dart:38`, `today_screen.dart:831`, `stories.dart:126`, `log_feedback.dart:303`.
- **Recommended solution:** Wire `Profiles.contraceptionMethod` (`none`, `coc_28`, `coc_continuous`, `pop`, `hormonal_iud`, `copper_iud`, `implant`, `dmpa_injectable`) so `predictor.dart` accurately turns off ovulation for anovulatory methods, tracks pack/injection schedules only where applicable, and matches `visuals.dart` break-week days; add `LifeMode.menopause` (paired with `pmb` alert); persist `periRatings`, kick/movement sessions, and prenatal checklist in Drift v7; add optional breastfeeding / LAM indicator in Postpartum; fix teen story filtering and teen EC check-in consistency.
- **Expected user benefit:** Makes Laine clinically safe and genuinely useful for women on IUDs, implants, DMPA, POPs, menopause, postpartum, and teen modes — major DOH Philippines methods.
- **Technical dependencies:** Drift v7 migration (`database.dart`, `repository.dart`), `predictor.dart`, `rules.dart`, `copy.dart`, `you_tab.dart`, `today_screen.dart`, `insights_tab.dart`.
- **Risk:** Medium — schema migration v6→v7 must preserve all existing v6 rows cleanly.
- **Estimated complexity:** High (5–6 days).
- **Acceptance criteria:** Each contraception method produces clinically accurate forecasting/copy; `periRatings` & movement logs survive app lock/restart and encrypted backup round-trip; `v6→v7` real-SQLite migration test passes.
- **Recommended milestone:** `v0.8.0`.

### P1-03: Overhaul Ask Laine Search, Stateful Chat & Expanded 60+ Bilingual Health Library
- **Problem identified:** Ask Laine ignores article `body` & `tl` fields, drops 2-letter terms (`lh`, `ec`, `bv`), breaks on typed `"yes"`/`"no"` in decision trees, has a first-frame empty-library race (`ask_sheet.dart:336`), falls back to `ec` on unknown nodes, and has 5/14 broken story `askQuery` links. Library has 47 ultra-short (~49w) unreviewed articles missing 15 core topics, weak secondary sources (`GMA News`, `Cleveland Clinic`, `Yale Medicine`), English-only disclaimers in Filipino mode, instant-read progress bug (`library_screen.dart:422`), and stale branch header on related-article navigation.
- **Evidence:** `lib/engine/{ask,chat,stories}.dart`; `assets/ask/library.json`; `lib/ui/{ask_sheet,library_screen}.dart`.
- **Recommended solution:** Implement pure-Dart BM25 retrieval indexing `title`, `tags`, `body`, `answer`, `points`, and `tl.*` with proper EN+FIL stopwords, allowlisted 2-letter medical terms (`lh`, `ec`, `bv`), safer typo correction, and stateful `activeNode` tracking in `AskChat`; await `askLibraryProvider` before running `widget.query`; fix all 14 `stories.dart` `askQuery` targets; expand library to 60+ articles (80–180 words for safety topics), replace weak sources with WHO/CDC/ACOG/FIGO/DOH/POGS, fix all 12 Filipino mistranslations, localize all reader/chat disclaimers, persist EN/FIL preference, fix ≥4s dwell progress, show source domains, and regenerate `docs/OBGYN_REVIEW_PACKET.md`.
- **Expected user benefit:** Transforms Ask Laine & Health Library into a trustworthy, genuinely bilingual offline health reference.
- **Technical dependencies:** `ask.dart`, `chat.dart`, `stories.dart`, `assets/ask/library.json`, `library_screen.dart`, `ask_sheet.dart`, `tool/review_packet.py`.
- **Risk:** Medium — clinical content still requires external OB-GYN + Filipino clinician sign-off before v1.0.0.
- **Estimated complexity:** High (6–7 days engineering + external clinical review cycle).
- **Acceptance criteria:** Regression benchmark of 100+ EN/FIL/Taglish queries (including emergencies, typos, 2-letter terms, multi-turn `yes`/`no`) achieves ≥95% top-1 accuracy and 100% emergency/crisis routing; 0 broken story queries; 0 `GMA News`/`Cleveland Clinic` citations.
- **Recommended milestone:** `v0.8.0`.

### P1-04: Fix All WCAG 2.1 AA Contrast, 200% Font-Scaling, Touch-Target & TalkBack/Keyboard Accessibility Defects
- **Problem identified:** 9 computed contrast failures (Dusk `SilkSwitch` 2.15:1, Dawn `_UserBubble` & `FloWizard` 4.28:1, Dusk scrubber pins 2.44:1, `UpdateCard` 4.15:1, `StoryViewer` progress 1.02:1, `c.peach` graphics 2.47–2.92:1, input borders 1.22:1, sleeping "z" ~2.1:1), 12 touch targets <48 dp, 13 confirmed 200%-font-scale overflow/clipping defects (including `_BottomBar`, horizontal chip bars, `StoryViewer`, `LibraryView`, `FloWizard`, `LockScreen`), zero `SemanticsService.announce`, broken `StoryViewer` TalkBack, and raw `GestureDetector` blocking keyboard/Switch Access app-wide.
- **Evidence:** `docs/UI_UX_AUDIT.md` Sections 2 & 4 (`laine_theme.dart`, `shell.dart`, `lock_screen.dart`, `logger_sheet.dart`, `ask_sheet.dart`, `stories_view.dart`, `library_screen.dart`, `flo_wizard.dart`, `anatomical_scrubber.dart`, etc.).
- **Recommended solution:** Fix all 9 contrast tokens/usages to exceed 4.5:1 (text) and 3.0:1 (non-text); raise all 12 interactive touch targets to ≥48×48 dp; replace fixed heights/widths with responsive `minHeight`, `Wrap`, `SingleChildScrollView`, and 2–3 col grid breakpoints at ≥1.5× text scale; add `Semantics(liveRegion: true)` / `SemanticsService.announce` for chat replies, errors, callouts, and 5-1-1 alerts; migrate core interactive primitives (`PillButton`, `LaineChip`, `_NavItem`, `PinKeypad`, tiles) to focusable controls with visible focus rings; remove all 3 heart icons (`library_screen.dart:37`, `pregnancy_tools.dart:252`, `icons.dart:12`).
- **Expected user benefit:** Makes Laine usable, comfortable, and dignified for users with low vision, large system fonts, TalkBack, or motor/switch accessibility needs.
- **Technical dependencies:** `laine_theme.dart`, `widgets.dart`, all `lib/ui/*.dart`, `test/a11y_test.dart`.
- **Risk:** Low–Medium — layout adjustments require visual QA re-verification in Dawn & Dusk at 100%, 130%, and 200%.
- **Estimated complexity:** High (5–6 days).
- **Acceptance criteria:** Expanded `test/a11y_test.dart` covers all 4 tabs + Lock + Logger + Ask + Library + Stories + FloWizard + Report + Partner at 100%, 130%, and 200% text scale in Dawn & Dusk with 0 contrast, tap-target, label, or overflow failures.
- **Recommended milestone:** `v0.8.0`.

### P1-05: Fix Database Performance, Concurrency Races, Midnight Refresh & Structured OB-GYN Report PDF
- **Problem identified:** Double full-table DB reload per mutation (22 table scans/tap), zero secondary indexes, unserialized `_mutate()` & closed-DB lock race, `todayProvider` frozen across midnight, eager `library.json` parse on unlock, `FloImporter` UTC ±1-day shift / missing CSV+ZIP / dropped `pregnant` flag, and `pdf_report.dart` `maxPages: 2` crash (`TooManyPagesException`) + broken `₱` glyph + missing clinical context (conditions, pain/flow summary, cycle table, years on dates).
- **Evidence:** `repository.dart:121-249`, `database.dart`, `session.dart:108, 327, 401-409`, `flo_importer.dart:109-123, 294`, `report.dart`, `pdf_report.dart:13-53`.
- **Recommended solution:** Add Drift v7 secondary indexes (`symptom_entries(day)`, `symptom_entries(symptom_code)`, `measurements(day, type)`, `sex_entries(day)`, `contractions(start_ms)`), `PRAGMA secure_delete = ON`, `PRAGMA foreign_keys = ON`, and batched writes; eliminate redundant second `load()` in `_mutate()` and add a serial async mutation queue that drains cleanly before `lock()`; refresh `todayProvider` on resume/midnight; lazy-load `library.json`; fix `flo_importer.dart` local-timezone parsing, `pregnant` flag, and flow-only `starts` extraction; upgrade `pdf_report.dart` with bundled Noto Sans / Roboto TTF (supporting `₱` and Filipino diacritics cleanly), dynamic pagination (`maxPages: 6`, adaptive title), years on dates, active conditions, 6-cycle table, and pain/flow/pregnancy summaries.
- **Expected user benefit:** Instant, lag-free logging even with 5+ years of data, zero crashes on background lock, accurate PH timezone Flo imports, and truly clinic-ready OB-GYN PDFs.
- **Technical dependencies:** `database.dart`, `repository.dart`, `session.dart`, `flo_importer.dart`, `report.dart`, `pdf_report.dart`, `pubspec.yaml` (bundled compact TTF subset for PDF).
- **Risk:** Medium — keep APK well under 40 MB when adding a subset PDF font (~150–300 KB).
- **Estimated complexity:** Medium–High (5 days).
- **Acceptance criteria:** 5-year synthetic vault benchmark (1,825 logged days) completes `saveDay()` in <50 ms; rapid concurrent mutation + `lock()` stress test throws 0 exceptions; PDF with 4 full Pattern Checks + `₱5 coin` text renders cleanly without `TooManyPagesException` or `?` replacement.
- **Recommended milestone:** `v0.8.0`.

---

## 4. P2 Medium-Priority Tasks (Design Polish, Companion, UX Flows & CI)

### P2-01: Upgrade Laine Robot Companion (Syllable-Paced Speech Sync, Tap Fixes, Battery & Polish)
- **Problem identified:** 800 ms typing cap causes severe speech-sync Nyquist aliasing (5+ chars/frame flicker); Today card tap-stealing blocks Ask Laine; `LaineCompanion` `KeyedSubtree` destroys state interpolation; `showThink` relies on incidental parent rebuild; `speaking` paints happy arcs during urgent messages; `IndexedStack` leaks offscreen ticks; runtime Reduce Motion ignored; `LaineBotPainter` allocates `Paint`/`Path`/shaders every frame.
- **Evidence:** `lib/ui/bot/{laine_bot,bot_painter,bot_state,speech}.dart`, `lib/ui/companion.dart`, `today_screen.dart:1104`, `shell.dart:61`.
- **Recommended solution:** Drive mouth with a smooth syllable-paced envelope (~5–7 Hz smoothed curve) and add a serious tone mode for urgent/concerned replies; remove `KeyedSubtree` in `LaineCompanion`; make `LaineBot` non-intercepting inside clickable cards (`interactive: false`); trigger `showThink` directly from `_pose` or `setState` on state change; wrap inactive `IndexedStack` tabs in `TickerMode(enabled: false)`; shorten Today idle budget to 4s; observe `didChangeDependencies()` for runtime Reduce Motion; hoist reusable `Paint` instances; fix Dusk sleeping `"z"` contrast and seamless visor lids.
- **Expected user benefit:** Companion feels genuinely alive, emotionally attuned, smoother, and kinder to battery life.
- **Technical dependencies:** `lib/ui/bot/*`, `companion.dart`, `ask_sheet.dart`, `today_screen.dart`, `shell.dart`.
- **Risk:** Low.
- **Estimated complexity:** Medium (3 days).
- **Acceptance criteria:** Tapping robot on Today opens Ask Laine; tapping robot after crisis performs `nod` only; switching away from Today stops robot ticker within 1 frame; runtime `disableAnimations` stops ticker immediately.
- **Recommended milestone:** `v0.8.0`.

### P2-02: Logger, Calendar, Pattern Check, Check-In & Design-System Consolidation
- **Problem identified:** Logger custom-tag search bug (`logger_sheet.dart:163`), silent BBT °F failure (`502`), unsaved-edit loss on close, duplicate `"Poor sleep"` tile (`catalog.dart:103,188`), double `_SymptomDetailForm` padding (`837`); Check-In `"Ask Laine about this"` drops query (`check_in_sheet.dart:88`); Pattern Check lacks Back button & tri-state unanswered UI; Calendar lacks swipe & "Jump to Today" and allows future-date taps in edit mode; `_TimeView` locked to 15-min steps; `confirmEndPregnancy` uses `AlertDialog` instead of `showLaineSheet`; fragmented buttons/inputs/no-splash feedback.
- **Evidence:** `docs/UI_UX_AUDIT.md` Sections 1–2; `docs/TECHNICAL_DEBT_REGISTER.md` TD-14.
- **Recommended solution:** Fix logger tag search, BBT °C/°F guidance, unsaved-change confirmation, duplicate `"Poor sleep"`, and `_SymptomDetailForm` layout + `StickyActions`; pass top logged symptom/alert into Check-In → Ask Laine; add Back button & neutral unanswered state to Pattern Check; add month swipe & "Jump to Today" to Calendar + disable future taps in edit mode; add 1-minute time picker; unify `PillButton`, `LaineTextField`, `LaineSectionHeader`, `PressScale`, and sheet confirmations across all screens.
- **Expected user benefit:** Every core daily workflow feels cohesive, forgiving, and effortless.
- **Technical dependencies:** `lib/ui/*`, `lib/engine/catalog.dart`.
- **Risk:** Low.
- **Estimated complexity:** Medium (4 days).
- **Acceptance criteria:** Searching a custom tag finds it; entering `98.6` shows clear °C/°F hint; Check-In → Ask Laine opens directly on relevant topic; 0 duplicate `"Poor sleep"` tiles; 0 `AlertDialog` instances.
- **Recommended milestone:** `v0.8.0`.

### P2-03: Harden CI/CD Pipeline, Android Release Signing, R8 & Native Modernization
- **Problem identified:** `screens` and `emulator` CI jobs skip `main` (publishing releases without running emulator/visual QA on merge commit); `build.gradle.kts` silently falls back to debug signing & lacks R8; `MainActivity` `exported="true"`; deprecated `startActivityForResult`; `AppPrefs` swallows errors; `UpdateNotifier.download()` allows concurrent downloads; README & security docs drifted from code.
- **Evidence:** `.github/workflows/build-android-apk.yml:264,310`; `android/app/build.gradle.kts:81-85`; `AndroidManifest.xml:19`; `MainActivity.kt:33,186`.
- **Recommended solution:** Run `screens` and `emulator` smoke (including upgrade-over-previous-release test) on both PRs and `main` before `release`; require explicit signing keys for release builds + enable R8 with verified keep rules; set `MainActivity` `android:exported="false"`; migrate SAF/permission callbacks to `ActivityResultContracts`; guard concurrent downloads; sync `README.md`, `SECURITY_REVIEW.md`, and `RELEASE_NOTES.md`.
- **Expected user benefit:** Prevents untested regressions, debug-signed accidents, and Activity-recreation crashes from reaching real phones.
- **Technical dependencies:** `.github/workflows/build-android-apk.yml`, `android/app/build.gradle.kts`, `MainActivity.kt`, `update_state.dart`, `README.md`.
- **Risk:** Low–Medium — R8 keep rules for Drift/sqlite3mc/Biometrics must be tested in a real release APK on emulator + physical phone.
- **Estimated complexity:** Medium (3 days).
- **Acceptance criteria:** Release job depends on `build`, `screens`, and `emulator`; R8 release APK boots cleanly on Android 14 emulator and Redmi Note 14 Pro 5G; `MainActivity` `exported="false"`.
- **Recommended milestone:** `v0.8.0` (CI gate fix can land in `v0.7.2`).

---

## 5. P3 Future & Differentiating Tasks (`v0.9.0` & `v1.0.0`)

### P3-01: Opt-In Read-Only Android Health Connect Integration (BBT, Skin Temp & Optional Sleep)
- **Problem identified:** Wearable overnight temperature sync is now standard across Clue, Natural Cycles, Samsung Health, Apple Health, and Flo (2026); Laine only accepts manual BBT.
- **Evidence:** `docs/WEARABLE_INTEGRATION_PROPOSAL.md`, `docs/COMPETITOR_ANALYSIS.md`.
- **Recommended solution:** First validate on physical Redmi Note 14 Pro 5G (HyperOS 3) which Health Connect types Mi Fitness writes. If temperature is written (or for broader Wear OS/Galaxy Watch/Fitbit/Oura users via Health Connect), implement `HealthConnectBridge.kt` (`androidx.health.connect:connect-client`), read-only foreground import, off by default, manual entries always win, strict separation of `SkinTemperatureRecord` deltas from `BasalBodyTemperatureRecord`, source attribution, `ACTION_SHOW_PERMISSIONS_RATIONALE` screen, updated Privacy Notice, and explicit CI allowlist update.
- **Expected user benefit:** Brings passive wearable temperature tracking to Laine with zero cloud accounts and zero data leaving the phone.
- **Technical dependencies:** Physical Redmi Mi Fitness verification; `HealthConnectBridge.kt`; Drift schema column (`source`, `external_id`); Privacy Notice update.
- **Risk:** Medium — Play Store Health Connect declaration required if publishing on Play; skin-temp deltas vary across hardware and must never be presented as contraceptive certainty.
- **Estimated complexity:** High (5–7 days).
- **Acceptance criteria:** Zero network permissions added; APK stays <40 MB; hand-logged BBT never overwritten; "Remove imported data" and "Delete everything" wipe imported rows cleanly.
- **Recommended milestone:** `v0.9.0`.

### P3-02: Bundle 3D Pregnancy WebP Keyframes & Expand Flo/Clue/CSV Migration Importer
- **Problem identified:** `assets/visuals/pregnancy/` has zero WebP files (always falls back to `BabyVisualPainter`); `FloImporter` lacks CSV and `.zip` support, forcing manual extraction.
- **Evidence:** `assets/visuals/pregnancy/README.txt`, `lib/data/flo_importer.dart`.
- **Recommended solution:** Produce/bundle lightweight WebP pregnancy keyframes (matching the ~20 KB/frame budget of cycle visuals) and add CSV + ZIP extraction (pure Dart `archive` or minimal unzip with zip-bomb cap) + Clue JSON import to `FloWizard` ("Switch from Flo or Clue").
- **Expected user benefit:** Smoother switching from paid competitors (especially post-Flo Pass It On) and richer offline pregnancy visuals.
- **Technical dependencies:** Original pregnancy WebP art assets; `flo_importer.dart`.
- **Risk:** Low (watch 40 MB APK ceiling).
- **Estimated complexity:** Medium (4 days).
- **Acceptance criteria:** Unzipped & zipped Flo exports and Clue exports import with 0 timezone shift; APK remains <32 MB.
- **Recommended milestone:** `v0.9.0`.

### P3-03: Platform Strategy Decision & Execution — Google Play Distribution + iOS Native Parity
- **Problem identified:** Sideloaded GitHub APKs limit adoption to technical Android users; iOS project has zero native MethodChannels and leaks DB to iCloud / Keychain / snapshots.
- **Evidence:** `ios/Runner/AppDelegate.swift`, `SceneDelegate.swift`, `lib/ui/native.dart`.
- **Recommended solution:** (1) Prepare Google Play Store release (Play App Signing, Data Safety form, Health Apps declaration, public privacy policy URL, remove `REQUEST_INSTALL_PACKAGES` from the Play flavor while keeping GitHub updater flavor optional). (2) Make an explicit product decision on iOS: either remove/hide iOS claims until v1.1, **or** implement complete Swift native bridges (`UIDocumentPicker`, `UIActivityViewController`, `LocalAuthentication`/Face ID Keychain, `UNUserNotificationCenter`, `UIPasteboard` `localOnly`, `URLSession` Partner relay, `SceneDelegate` privacy cover, `NSURLIsExcludedFromBackupKey`) + macOS CI job in `v0.9.0`.
- **Expected user benefit:** Makes Laine installable by everyday Filipino/SEA users with trusted store verification and safe cross-platform support.
- **Technical dependencies:** Google Play Developer account; legal privacy notice URL; macOS runner & Apple Developer account (if shipping iOS).
- **Risk:** High (Apple App Store & Google Play health/reproductive app review scrutiny).
- **Estimated complexity:** High (1–2 weeks for Play flavor; 2–3 weeks for full iOS parity).
- **Acceptance criteria:** Play flavor passes `aapt2` check without `REQUEST_INSTALL_PACKAGES`; if iOS ships, 100% of native channels & iCloud/snapshot exclusions pass XCTest & device QA.
- **Recommended milestone:** `v0.9.0` (Play prep / iOS decision) → `v1.0.0` (Public launch).

### P3-04: External Clinical, Legal & Security Sign-Offs (Mandatory v1.0.0 Launch Gate)
- **Problem identified:** Zero external OB-GYN review, zero native-Filipino clinical review, zero PH DPA legal counsel review (no controller/DPO/contact/breach plan), and zero independent security penetration test.
- **Evidence:** `docs/VALIDATION_v0.7.1.md`, `docs/OBGYN_REVIEW_PACKET.md`, `docs/PH_DATA_PRIVACY_REVIEW.md`, `docs/SECURITY_REVIEW.md`.
- **Recommended solution:** Execute all 4 external reviews using Laine's prepared packets (`OBGYN_REVIEW_PACKET.md`, `PH_DATA_PRIVACY_REVIEW.md`, `SECURITY_REMEDIATION_PLAN.md`), integrate clinician edits (updating `review: "clinically-reviewed"`, named `reviewer`, and `tl.status: "reviewed"`), publish legal Privacy Notice with controller/DPO/contact/retention/region + NPC filing/declaration, and resolve all findings from an independent security audit.
- **Expected user benefit:** Converts Laine from an impressive developer beta into a clinically credible, legally compliant, independently verified health product.
- **Technical dependencies:** Budget/engagement of POGS OB-GYN, PH privacy lawyer, and independent security auditor.
- **Risk:** External schedule & cost dependency.
- **Estimated complexity:** External coordination + 1–2 weeks engineering remediation.
- **Acceptance criteria:** Every gate in `docs/RELEASE_READINESS_CHECKLIST.md` checked off with documented sign-off dates.
- **Recommended milestone:** `v1.0.0`.

---

## 6. What to Stop or Remove Immediately

1. **Remove `"Load sample history"` from production `⋯` More menu (`lib/ui/sheets.dart:330-343`)** — one-tap overwrite of real encrypted user data; keep only behind `kDebugMode` or test builds.
2. **Remove `Icons.verified_outlined` seal on unreviewed articles (`lib/ui/library_screen.dart:283-301`)** — visually implies medical certification before clinical review exists.
3. **Remove all heart icons (`library_screen.dart:37`, `pregnancy_tools.dart:252`, `icons.dart:12`)** — violates Laine's own brand rule.
4. **Remove `LaineCompanion`'s `KeyedSubtree` (`lib/ui/companion.dart:30-33`)** and `ask_sheet.dart:343`'s forced `cheer` tap override — actively breaks transitions and crisis sensitivity.
5. **Remove dead tables/columns & dead code** (`Medications`, `Predictions`, `SyncOps`, unused `Profiles`/`Cycles` columns after wiring `contraceptionMethod`, `liningAt`/`follicleAt`/`eggReleasedAt`, duplicate reduplication check, dead native methods).
6. **Do NOT pursue** cloud LLMs, community forums, astrology, FDA SaMD contraception claims, or vendor cloud wearable APIs.
