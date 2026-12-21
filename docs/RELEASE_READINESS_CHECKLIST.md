# Laine — Production Launch Release Readiness Checklist (`v1.0.0` Go / No-Go Gate)

**Audit Date:** 20 December 2026  
**Current Release Status:** **NO-GO for Public Production Launch** (`v0.7.1` is an engineering/validation beta).  
**Rule:** Every blocking item (`[BLOCKER]`) below must be verified with recorded evidence before declaring `v1.0.0` production-ready. Passing CI alone is **never** sufficient proof of production readiness.

---

## Gate 1: Security & Cryptography (Engineering + External Auditor)
- [ ] **[BLOCKER]** `FlutterSecureStorage` explicitly configured with `AndroidOptions(resetOnError: false)` and `IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device)`.
- [ ] **[BLOCKER]** Database encryption key (`DEK`) is wrapped by a PIN-derived `KEK` (PBKDF2-HMAC-SHA256, benchmarked iterations) and never stored raw in `FlutterSecureStorage`; `Biometrics.kt` unwraps a separate `BIOMETRIC_STRONG` wrapped copy of `DEK`.
- [ ] **[BLOCKER]** Real PIN change flow and 6-digit default PIN setup implemented and verified; monotonic uptime (`elapsedRealtime`) PIN lockout resists wall-clock forwarding and reboot.
- [ ] **[BLOCKER]** Partner Mode 6-digit unsalted SHA-256 pairing replaced with 128-bit/QR or PAKE handshake; relay SQL global `attempts` DoS removed; `partner_rooms` TTL/expiration & rate limiting active; anti-rollback `seq` verification and key rotation on re-pair verified; Partner-only mode gated by PIN lock.
- [ ] **[BLOCKER]** Decoy vault isolation airtight: decoy "Delete everything" wipes only `laine_decoy.db` (never real vault); zero `"decoy"` disclosure wording; zero network calls on decoy unlock; zero real non-neutral reminder leaks; no You-tab UI giveaways.
- [ ] **[BLOCKER]** Real "Delete everything" wipes `onboardingProvider` (no Flo history resurrection), `PARTNER_KEY` reminders, `cacheDir/updates/`, active notifications, clipboard, both DBs + WAL/SHM, and all keys.
- [ ] **[BLOCKER]** `FLAG_SECURE` enforced on Android <13, `LockScreen`, and 12-word recovery phrase screen (plus user toggle app-wide); `pauseAutoLock()` wired on Flo picker & Partner share.
- [ ] **[BLOCKER]** `.laine` backup `snapshotSchema == db.schemaVersion`, `iterations` capped, gzip bounded, malformed files fail safely without UI freeze, and restore pauses Partner sync.
- [ ] **[BLOCKER]** `AppUpdater.kt` manifest read stream-bounded, `MainActivity` `android:exported="false"`, R8 enabled with tested release build, silent debug-signing fallback removed.
- [ ] **[BLOCKER — EXTERNAL]** **Independent third-party security & cryptography audit** completed (covering local vault, backup codec, Partner E2EE & Supabase SQL RPCs, native Kotlin layer, and runtime network proxy verification), with all Critical/High findings remediated.

## Gate 2: Privacy & Philippine Data Privacy Act (RA 10173) Compliance (Engineering + Legal Counsel)
- [ ] **[BLOCKER — EXTERNAL]** **Philippine data-privacy lawyer review** completed on `docs/PRIVACY_NOTICE.md`, `docs/PH_DATA_PRIVACY_REVIEW.md`, and Partner Relay data flow.
- [ ] **[BLOCKER — LEGAL]** Privacy Notice updated in-app and online with: legal Personal Information Controller name, physical address, private dedicated privacy/DPO email (never a public GitHub issue tracker), Supabase relay hosting region, and exact relay retention period in days.
- [ ] **[BLOCKER — LEGAL]** Data Protection Officer (DPO) designated and NPC Circular 22-04 Data Processing System registration (or Sworn Declaration of Non-Coverage, per counsel) completed.
- [ ] **[BLOCKER — LEGAL]** Written Data Processing Agreement (DPA) in place with Supabase (if operating a shared production Partner relay), plus documented **72-hour NPC Data Breach Response Plan** (NPC Circular 16-03) and completed **Privacy Impact Assessment (PIA)** (NPC Advisory 2025-02).
- [ ] **[BLOCKER]** Explicit just-in-time consent screen (recording notice version & date locally) shown before enabling Partner Mode (and Health Connect, if included).
- [ ] **[BLOCKER]** Age-appropriate, plain-language Teen Privacy Summary added in English & Filipino for `LifeMode.teen` (NPC Dec 2024 Child-Oriented Transparency guidance).

## Gate 3: Clinical Safety & Medical Content Sign-Off (Engineering + Licensed Clinicians)
- [ ] **[BLOCKER]** All P0 clinical safety code bugs fixed and verified: pregnancy vaginal bleeding urgent alert; liver & NSAID copy blocked in pregnancy; `pmb` postmenopausal bleeding rule wired; `contractionStats` respects `now` & true 5-1-1; `longestBleed` 90-day window; expanded EN/FIL crisis detection; `"nagdudugo ako habang buntis"` routes to `pregwarn`; broken story links (`'pregnancy loss'`) fixed.
- [ ] **[BLOCKER]** `Icons.verified_outlined` checkmark removed for any unreviewed article; all in-app contradictions reconciled (`kicks` vs Kick Counter, `test` vs `chat.dart`, `visuals.dart` vs `predictor.dart` pill days).
- [ ] **[BLOCKER]** Critical library safety gaps patched (`pill` POP vs COC, `ppreturn` VTE warning, `anemia` liver warning, `ppmood` psychosis, `pmdd` crisis, `products` TSS, `pelvic`/`spotting`/`pregwarn` ectopic & CDC signs, `pcos.tl` bullet #3) and weak secondary citations (`GMA News`, `Cleveland Clinic`, `Yale Medicine`) replaced with primary authorities + DOH/POGS sources.
- [ ] **[BLOCKER — EXTERNAL]** **Licensed OB-GYN (ideally POGS fellow)** completes full clinical review of all Health Library articles, clinical rules thresholds, Pattern Check questions, and pregnancy/contraception copy; `review: "clinically-reviewed"` and named `reviewer` recorded.
- [ ] **[BLOCKER — EXTERNAL]** **Native-Filipino clinician** completes review of all Filipino (`tl`) translations and localized safety/crisis disclaimers (`tl.status: "reviewed"`).
- [ ] **[BLOCKER — REGULATORY]** Confirm General Wellness / non-SaMD positioning (non-contraceptive, non-diagnostic) against Philippine FDA and Jan 2026 US FDA guidance with regulatory counsel (especially for symptothermal BBT/LH and emergency contraception cards).

## Gate 4: Core Functionality, Engine Accuracy & Data Integrity
- [ ] **[BLOCKER]** `"Load sample history"` removed from production UI (`kDebugMode` only).
- [ ] **[BLOCKER]** Canonical `CyclePhase` (including `luteal`), `fixStarts()` rewrite, consecutive-day `thermalShift()`, contraception-method awareness, `LifeMode.menopause`, and `importHistory()` `insertOnConflictUpdate` fix verified.
- [ ] **[BLOCKER]** Volatile RAM states persisted in encrypted DB (`periRatings`, kick/movement log, prenatal checklist, active contraction timer) and round-tripped in `.laine` backups.
- [ ] **[BLOCKER]** OB-GYN PDF report handles multi-page overflow without `TooManyPagesException`, renders `₱` and Filipino diacritics cleanly, includes years on dates, and covers conditions/pain/flow/cycles.
- [ ] **[BLOCKER]** Serialized DB mutation queue prevents lock-time `SqliteException`s; `todayProvider` refreshes cleanly across midnight.

## Gate 5: UI/UX, Companion & WCAG 2.1 AA Accessibility
- [ ] **[BLOCKER]** Zero WCAG 2.1 AA contrast failures (<4.5:1 text, <3.0:1 UI/graphics) across all 19 surfaces in Dawn and Dusk.
- [ ] **[BLOCKER]** Zero interactive touch targets <48×48 dp across all 19 surfaces.
- [ ] **[BLOCKER]** Zero layout overflow or text clipping at 130% and 200% system font scale across all 19 surfaces (360×740 & 393×873).
- [ ] **[BLOCKER]** TalkBack live regions / announcements active for Ask Laine replies, errors, callouts, and 5-1-1 alerts; keyboard/Switch Access focus works on primary flows; Reduce Motion respected dynamically.
- [ ] **[BLOCKER]** Robot companion trauma-informed crisis bug (`ask_sheet.dart:343`), Today tap-stealing, syllable speech sync, and offscreen `IndexedStack` ticker leaks fixed; all 3 heart icon violations removed.

## Gate 6: Performance, Reliability & Physical-Device QA
- [ ] **[BLOCKER]** Database secondary indexes added & redundant double-`load()` eliminated; 5-year synthetic vault benchmark (1,825 logged days) passes latency budgets.
- [ ] **[BLOCKER — HARDWARE]** Full manual QA script (`docs/QA_AND_TEST_STRATEGY.md` Layer 5) passed on **Redmi Note 14 Pro 5G (HyperOS 3)** on the exact RC build (including upgrade over prior version, TalkBack, 200% font, HyperOS clipboard, overnight reminders, and 24h battery check).
- [ ] **[BLOCKER — HARDWARE]** Full manual QA script passed on at least **one secondary non-Xiaomi Android device** (Android 11/12, 3–4 GB RAM) and **two-phone live Partner Mode**.

## Gate 7: CI/CD, Supply Chain, Platform Scope & Operations
- [ ] **[BLOCKER]** CI runs `flutter analyze`, full tests, security/SQL tests, visual QA renders, and Android emulator smoke (including upgrade test) on **both PRs and `main`** before publishing.
- [ ] **[BLOCKER]** Upload signing keystore backed up securely offline with documented rotation/recovery procedure; release APK <40 MB and verified against `SHA256SUMS.txt`.
- [ ] **[BLOCKER]** Platform scope declared honestly: Android Play Store flavor (no `REQUEST_INSTALL_PACKAGES`, Data Safety & Health declarations approved) and/or GitHub APK; **iOS either fully implemented & verified on physical iPhones (all 3 MethodChannels, iCloud backup exclusion, Keychain `ThisDeviceOnly`, SceneDelegate privacy cover) OR explicitly removed/marked "Android only" in README and release materials.**
- [ ] **[BLOCKER — OPS]** Operational runbooks documented: quarterly NCMH/PH hotline verification calendar reminder, annual medical-citation refresh schedule, Supabase relay monitoring/backup purge schedule, and private user support / vulnerability disclosure email.
