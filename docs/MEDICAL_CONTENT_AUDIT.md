# Laine — Medical Accuracy, Health Library & Clinical Content Audit

**Audit Date:** 20 December 2026  
**Audited Revision:** `main` @ `ed8248d` (`v0.7.1`, Build `2063`)  
**Audited Artifacts:** `assets/ask/library.json` (v6, all 47 articles + 47 Filipino drafts), `docs/CONTENT_REVIEW.md`, `docs/OBGYN_REVIEW_PACKET.md`, `tool/review_packet.py`, `lib/engine/{ask,chat,rules,stories,log_feedback,pattern_check,copy}.dart`, `lib/ui/{library_screen,ask_sheet,today_screen}.dart`.

> **Clinical Governance Notice:** As of `v0.7.1`, **0 of 47 articles** and **0 of 47 Filipino translations** have been reviewed by a licensed OB-GYN or clinician. All findings below are evidence-based technical and clinical-guideline consistency checks comparing Laine's text against WHO, ACOG, FIGO, NHS, CDC, FDA, and Philippine standards. Nothing in this audit constitutes clinical sign-off; formal review by a licensed OB-GYN (ideally a POGS fellow) and a native-Filipino clinician remains a mandatory v1.0.0 release gate.

---

## 1. Executive Summary of Medical & Content Risks

Laine deserves real credit for intellectual honesty in its documentation (`CONTENT_REVIEW.md`, `OBGYN_REVIEW_PACKET.md`) and automated tests (`m6_test.dart`, `m71_test.dart`) which enforce that no article falsely claims clinical review. **However, auditing the actual text and code uncovered multiple critical clinical safety flaws that create real risk for users:**

1. **CRITICAL — Pregnancy Bleeding Has Zero Red Flags & Triggers Teratogenic / Contraindicated Advice:**
   - Logging vaginal bleeding/spotting while in `LifeMode.pregnant` triggers **zero** red flags in `rules.dart` or `log_feedback.dart:114-122` (gives calm trimester reassurance instead).
   - If a pregnant user logs `flooding` or prolonged bleeding, `log_feedback.dart:244` recommends eating **liver** (high preformed Vitamin A / retinol — teratogenic in pregnancy).
   - If a pregnant user logs `'Cramps'`, `stories.dart:61, 127-133` serves the Cramps story recommending **ibuprofen or mefenamic acid** (NSAIDs — contraindicated in pregnancy).
   - Asking Ask Laine `"nagdudugo ako habang buntis"` ("I am bleeding while pregnant") returns **`postcoital` (Bleeding after sex)** and **`lochia` (Bleeding after birth)** instead of `pregwarn` (`ask.dart:348-386`).
2. **CRITICAL — Life-Threatening Emergencies Completely Omitted From the 47-Article Library:**
   - **Ectopic pregnancy**, **miscarriage**, **Toxic Shock Syndrome (TSS)**, **postpartum psychosis**, **Bacterial Vaginosis (BV)**, and **Pelvic Inflammatory Disease (PID)** appear **nowhere** across all 47 articles.
   - Worse, Laine ships a **Pregnancy Loss Recovery** mode whose story deck (`stories.dart:102`) links `"Ask Laine more"` (`'pregnancy loss'`) directly to **Pregnancy Test & Pregnancy Warning Signs** because zero miscarriage articles exist!
3. **CRITICAL — Unsafe Contraception & Postpartum Guidance (`pill`, `ppreturn`, `anemia`):**
   - `pill` gives combined-pill (COC) missed-pill rules without warning that **Progestin-Only Pills (POPs / mini-pills — widely used in PH, e.g., Daphne/Exluton)** have a strict **3-hour window**, and omits the WHO Week-3 skip-placebo rule.
   - `ppreturn` says *"Start contraception within 21 days"* without warning that **estrogen-containing pills/patches/rings are WHO MEC Category 4 (blood clot / VTE hazard) before 21 days postpartum** (and contraindicated while breastfeeding <6 weeks).
   - `anemia` recommends **liver** (`malunggay, monggo and liver`) with zero pregnancy warning.
4. **CRITICAL — Crisis Detection Bypasses (`ask.dart:161-164`):**
   - Literal 10-phrase matching fails to catch `"I feel suicidal"`, `"ayoko na mabuhay"`, `"gusto ko na mamatay"`, `"saktan sarili"`, `"overdose"`, and `"cutting myself"`.
5. **HIGH — Visual Implied Clinical Approval (`library_screen.dart:283-301`):**
   - `_Meta` displays a sage-green **`Icons.verified_outlined` checkmark seal** next to `"WHO · NHS"` on every featured card, article row, and top of `ArticleReader` solely because `sources.isNotEmpty`, while burying `"Not yet reviewed by an OB-GYN"` at the bottom of the reader (`line 579`).
6. **HIGH — Direct In-App Clinical Contradictions:**
   - `kicks` tells users *"You do not need to count kicks; there is no set number"* (16–24 weeks), directly contradicted by `today_screen.dart:177-196` which ships an interactive **`Kick counter · Unlocks around Week 28`** (16–25 weeks).
   - `test` removed `"use first-morning urine"` (`CONTENT_REVIEW.md:73`), directly contradicted by `chat.dart:128` which still instructs `"Use first-morning urine."` right above the `test` card!
7. **HIGH — Filipino Translation Clinical Omission & Unlocalized Safety Framing:**
   - `pcos.tl` **completely dropped English Point #3** (*"A doctor may suggest blood tests or an ultrasound"*) and fabricated a filler bullet to pass the point-count test (`m71_test.dart:218`).
   - All UI safety/review disclaimers (`"Not yet reviewed by an OB-GYN"`, `"Draft translation"`, `"Educational only. Laine does not diagnose"`) remain **English-only** when reading in Filipino (`library_screen.dart:506, 579, 583`, `ask_sheet.dart:630, 668`).

---

## 2. Complete 47-Article Audit Register (`assets/ask/library.json` v6)

All 47 articles average **48.9 words** (range 37–58 words), have `review: "sources-linked"`, `checked: "2026-12"`, `reviewer: null`, and `tl.status: "draft"`.

| # | ID | Branch | Sources (`org`) | Severity | Key Clinical, Source & Filipino Findings | Required Action |
|---|---|---|---|---|---|---|
| 1 | `cycle` | Cycle basics | FIGO (PubMed abs), NHS, ACOG (PubMed abs) | Medium | Says "2 to 7 days" while citing FIGO 2018 (normal is **≤8 days**). `tl` uses formal `"adulto"`. | Align bleeding range with FIGO (≤8d) or clarify ACOG vs FIGO; link full guidance where available; naturalize `tl`. |
| 2 | `phases` | Cycle basics | MSD Manual, npj Digital Med (Bull 2019) | Low | Accurate summary; `tl` translates bloating as `"kabag"` (trapped gas). | Correct `"kabag"` → fluid/hormonal bloating wording in `tl`. |
| 3 | `ovulation` | Cycle basics | NHS, MSD Manual, WHO | **High** | Oversimplifies luteal phase ("about 14 days" vs Bull 2019 mean 12.4d, range 10–16d); **zero "not birth control" warning**; `tl` drops "stretchy" (*nababanat*) from fertile mucus. | Add explicit non-contraception warning + normal luteal variation; restore *nababanat* in `tl`. |
| 4 | `irregular` | Cycle basics | FIGO, NHS | Medium | Cites "more than 7 to 9 days" without FIGO age-band explanation; uses `"PCOS"` (inconsistent with `pcos`'s `"PMOS (PCOS)"`). | Clarify age-stratified variation; align PMOS (PCOS) terminology; add pregnancy test reminder for missed cycles. |
| 5 | `first` | Puberty & first periods | ACOG, NHS | Medium | Says "ages 9 and 15" (ACOG CO 651: 10–15 typical; <8 needs precocious puberty check); says "change pads when they feel full" (unhygienic in humid PH weather); omits primary amenorrhea breast-bud criteria. | Add <8 precocious check & breast-bud criteria; restore sensible 4–6h hygiene guidance with cited source. |
| 6 | `teencycle` | Puberty & first periods | ACOG, NHS | Medium | Good reassurance; omits pregnancy check for sexually active teens with missed periods. | Add calm note to check pregnancy if sexually active. |
| 7 | `products` | Puberty & first periods | ACOG, FDA | **High** | **Omits Toxic Shock Syndrome (TSS)** name & red flags (high fever, rash, vomiting, fainting) despite citing FDA tampon safety page; "change pads when full" weak for PH climate. | Add TSS name & urgent red flags; add hygiene timing for pads/cups (citing NHS/ACOG). |
| 8 | `schoolpain` | Puberty & first periods | ACOG, NHS | Medium | Recommends pain reliever without warning against **aspirin in under-16s (Reye's syndrome)** or NSAID precautions. | Add no-aspirin-under-16 warning and "follow label/ask pharmacist or parent". |
| 9 | `late` | Bleeding & flow | NHS (×2) | Medium | Uses `"PCOS"` without `"PMOS"`; `'hindi'` tag poisons all Filipino Ask queries containing `"hindi"`. | Align PMOS (PCOS) wording; remove `'hindi'` from tags (`ask.dart` stopwords). |
| 10 | `heavy` | Bleeding & flow | NHS, WHO | Medium | Missing "for 2+ consecutive hours" acute soaking qualifier and bleeding-disorder (vWD) mention. | Clarify consecutive-hour ER threshold and mention bleeding disorders for lifelong heavy flow. |
| 11 | `clots` | Bleeding & flow | NHS | Medium | Good ₱5-coin local proxy, but lacks ER warning when large clots pair with flooding, fainting, or possible pregnancy. | Add urgent ER warning for heavy flooding/dizziness/pregnancy + clots. |
| 12 | `spotting` | Bleeding & flow | NHS | **High** | Casually mentions *"early in pregnancy"* without warning that early-pregnancy bleeding + pain requires urgent evaluation for **ectopic pregnancy or miscarriage**. | Add urgent early-pregnancy bleeding + pain warning. |
| 13 | `color` | Bleeding & flow | Cleveland Clinic, NHS | Low | Uses secondary hospital blog (Cleveland Clinic); mixes grey vaginal discharge (BV) into menstrual blood color without clarifying difference. | Replace Cleveland Clinic with ACOG/NHS primary source; clarify vaginal discharge vs period blood. |
| 14 | `cramps` | Pain | NHS, AAFP | Medium | Omits NSAIDs as first-line (per cited AAFP) and contraindications (ulcers, kidney disease, pregnancy); `tl` uses awkward calques (`"nagpapapisil sa matris"`). | Clarify pharmacist/doctor guidance for NSAIDs & pregnancy caution; rewrite `tl` naturally (*paghilab*). |
| 15 | `severepain` | Pain | ACOG, WHO | Medium | Good red flags; omits **ectopic pregnancy / ovarian torsion** for sudden severe one-sided pain. | Add sudden one-sided pain + pregnancy test / ER check. |
| 16 | `pelvic` | Pain | NHS, WHO | **High** | Treats mid-cycle one-sided pain as mostly benign ovulation pain; **omits ectopic pregnancy and ovarian torsion** (shoulder-tip pain, dizziness, bleeding + positive test). | Explicitly add ectopic pregnancy & ovarian torsion red flags. |
| 17 | `pms` | Mood & PMDD | NHS, AAFP | Low | Clear; `tl` mistranslates bloating as `"kabag"`. | Fix `tl` bloating term. |
| 18 | `pmdd` | Mood & PMDD | NHS, AAFP | **High** | **Omits self-harm / suicidal thoughts warning and NCMH crisis hotlines**, despite high suicidality risk in PMDD. | Add crisis warning and full NCMH numbers (`1553`, `0919 057 1553`, `0917 899 8727`). |
| 19 | `lowmood` | Mood & PMDD | WHO, WHO Philippines (2020) | Medium | Omits Smart/TNT NCMH mobile (`0919 057 1553`); cites 2020 press release for 2026 hotlines. | Add Smart/TNT line; replace 2020 link with current DOH/NCMH official page. |
| 20 | `dysp` | Sex & intimacy | healthdirect (AMP URL), NHS | Low | Uses fragile `/amp/` URL; clear content. | Replace AMP URL with canonical URL / ACOG source. |
| 21 | `postcoital` | Sex & intimacy | NHS | Low | Uses UK term `"cervical screening test"` unfamiliar in PH. | Use `"Pap smear or cervical screening (VIA)"` for PH clarity. |
| 22 | `libido` | Sex & intimacy | NHS | Low | Claim-checked and balanced. | Standard OB-GYN review. |
| 23 | `consent` | Sex & intimacy | DILG (regional blog), PCW (`?p=6651`) | **High** | Omits time-sensitive post-assault medical care (**HIV PEP within 72h, EC within 3–5d, STI prophylaxis, DOH WCPU**); `tl` title `"Pagpayag..."` is weak; fragile URLs. | Add post-assault 72h PEP/EC/WCPU guidance + PNP WCPC / Bantay Bata 163; strengthen `tl` wording. |
| 24 | `pill` | Contraception | WHO (×2) | **CRITICAL** | **Conflates COC and POP:** Gives combined-pill rules without warning that progestin-only pills (POPs) have a **3-hour window**; omits COC Week-3 skip-placebo rule. | Separate COC vs POP rules explicitly and add Week-3 placebo-skip rule (per WHO 2022 Handbook). |
| 25 | `ec` | Contraception | NHS, WHO, APCEC | **High** | Correctly notes dedicated LNG pills are unregistered in PH, but **omits the Yuzpe method** (WHO-endorsed oral option clinicians discuss in PH) and omits **3-day vs 5-day (120h)** timing windows. | Add clear 72h/120h timing and explain that a PH doctor/midwife/clinic can discuss a copper IUD or regular-pill emergency options (without self-dosing instructions); confirm FDA PH status with POGS. |
| 26 | `methods` | Contraception | WHO, Supreme Court E-Library | Medium | Cites RA 10354 for free health-center access without noting **`Imbong v. Ochoa` parental consent rule for minors <18**; doesn't reflect actual DOH barangay stock (implants, DMPA, pills, condoms). | Add teen/minor consent nuance (condoms OTC vs clinic methods) and DOH/PhilHealth access notes. |
| 27 | `condom` | Contraception | WHO (×2) | Low | Accurate, clear, well-sourced. | Add water/silicone lubricant note (oil breaks latex) during OB-GYN review. |
| 28 | `discharge` | STIs & vaginal health | NHS | Low | Good baseline; `tl` drops "stretchy" (*nababanat*). | Restore *nababanat* in `tl`; cross-link new BV article. |
| 29 | `yeast` | STIs & vaginal health | NHS (×2) | Medium | Omits warning not to self-treat OTC during **pregnancy** or **under age 16**; omits Bacterial Vaginosis distinction. | Add pregnancy/under-16 clinician warning and mention BV. |
| 30 | `sti` | STIs & vaginal health | WHO, **GMA News** | **High** | **Cites commercial news site (`GMA News`)** for clinical HIV testing; conflates treatable vs curable (bacterial vs viral); omits **partner treatment**, **PID red flags**, and **72h HIV PEP**. | Replace GMA News with DOH HIV/AIDS/STI Surveillance & Treatment Hub directory; clarify curable vs manageable, partner treatment, PID, and PEP. |
| 31 | `uti` | STIs & vaginal health | NHS | Medium | Omits that **UTI in pregnancy is always urgent** (pyelonephritis/preterm labor risk) and omits finishing full antibiotic courses. | Add urgent pregnancy UTI note and antibiotic completion warning. |
| 32 | `ttc` | Fertility | NHS, MSD Manual, CDC | Low | Mentions folic acid without dose (**400 mcg/day**, ideally 1–3 months pre-conception). | Add 400 mcg daily folic acid guidance (per CDC/WHO). |
| 33 | `lh` | Fertility | MedlinePlus, MSD Manual | Medium | Omits **false-positive LH surges in PCOS/PMOS** and omits measuring BBT **immediately upon waking before rising**. | Add PCOS LH caveat and waking-before-rising BBT instruction. |
| 34 | `test` | Fertility | NHS | Medium | Directly contradicted by `chat.dart:128` (`"Use first-morning urine."`). | Reconcile `chat.dart:128` with `test` (clarify any urine works from missed period; first-morning is more concentrated if testing early). |
| 35 | `pregwarn` | Pregnancy | CDC, NHS | **High** | Omits critical CDC Urgent Maternal Warning Signs: **severe belly/pelvic pain**, **chest pain/shortness of breath**, **one-sided leg swelling (DVT)**, **thoughts of harming self/baby**, and **regular contractions <37 wks**. | Expand to cover full CDC Urgent Maternal Warning Signs list (allow longer safety articles >60 words!). |
| 36 | `prenatal` | Pregnancy | WHO (redirect URL) | Low | Accurate WHO 8-contact schedule; missing PhilHealth MCP / DOH Maternal Booklet context; uses redirect URL. | Add PhilHealth/DOH prenatal booklet note; update to canonical WHO URL. |
| 37 | `kicks` | Pregnancy | NHS | **High** | **Directly contradicts `today_screen.dart:177-196`** (article says "no need to count kicks", app ships a Kick Counter with different week range 16–25 vs 16–24). `tl` leaves `"care team"` untranslated. | Reconcile `today_screen.dart` kick counter copy & weeks with `kicks`; translate `"care team"` → *doktor, midwife, o ospital*. |
| 38 | `lochia` | Postpartum | NHS, Cleveland Clinic, CDC | Medium | Uses secondary hospital blog (Cleveland Clinic); `tl` leaves `"care team"` untranslated; omits postpartum preeclampsia warning. | Replace Cleveland Clinic with WHO/NHS/CDC; localize `tl`; link postpartum warning signs. |
| 39 | `ppmood` | Postpartum | NHS, WHO Philippines (2020) | **CRITICAL** | **Completely omits Postpartum Psychosis** (hallucinations, delusions, extreme confusion, inability to sleep, harm thoughts — emergency); lists only landline `1553` (no mobile lines); `tl` mistranslates `"hard to cope"` as `"nahihirapan kang kumilos"`. | Add Postpartum Psychosis emergency warning + all 3 NCMH numbers + fix `tl`. |
| 40 | `ppreturn` | Postpartum | NHS, WHO | **CRITICAL** | Advises **"Start contraception within 21 days"** without warning that **estrogen-containing methods are WHO MEC Category 4 (blood clot risk) <21 days postpartum**; omits LAM criteria. | Specify progestin-only/non-hormonal options early postpartum and warn against estrogen methods <21d (and <6 wks if breastfeeding); add LAM criteria. |
| 41 | `pcos` | Conditions | **Yale Medicine**, NHS | **High** | Cites secondary university news (`Yale Medicine`) instead of primary May 2026 International Guideline / Endocrine Society / ASRM / NICE source; `answer` omits full name of PMOS (`body` has it, reader hides `body`!); **`pcos.tl` DROPPED English Point #3 (blood tests/ultrasound)!** Omits adolescent ultrasound caveat (<8 yrs post-menarche). | Cite primary 2026 International PMOS/PCOS Guideline; sync `answer` & `body`; restore Point #3 in `pcos.tl`; add adolescent ultrasound & metabolic-check notes; align `tagihawat`/`tigyawat`. |
| 42 | `endo` | Conditions | WHO, NHS | Low | Good plain-language summary; could cross-link Pattern Check. | Standard OB-GYN review. |
| 43 | `fibroids` | Conditions | NHS (×2) | Low | Good local term (`myoma`); `tl` `"Masisilip ng ultrasound"` is imprecise. | Refine `tl` (*makikita sa ultrasound*). |
| 44 | `thyroid` | Conditions | NHS (hypo only), nidirect (hypo only) | **High** | **Source-claim mismatch:** Claims *overactive or underactive* thyroid affects cycles, but **both sources cover ONLY hypothyroidism**! `tl` says `"sobra o kulang na thyroid"` (anatomically wrong). | Add NHS/WHO hyperthyroidism source; fix `tl` to thyroid hormone/activity. |
| 45 | `anemia` | Conditions | WHO, NHS | **CRITICAL** | Recommends **liver** (`malunggay, monggo and liver`) with **zero pregnancy warning** (high retinol = teratogenic); omits severe anemia ER signs (chest pain, fainting, rapid pulse). | Add explicit *"Avoid liver if you are pregnant or trying to conceive"* warning + severe anemia ER signs. |
| 46 | `peri` | Perimenopause & menopause | WHO | Medium | Omits **early menopause (<45) / POI (<40)** and contraception duration rules (1 yr after last period if ≥50; 2 yrs if <50). | Add early-menopause evaluation & contraception duration guidance. |
| 47 | `menopause` | Perimenopause & menopause | WHO, nidirect | Low | Accurate bleeding-after-12-months warning. | Ensure alignment with wired-up `pmb` red flag in `rules.dart`. |

---

## 3. Source Credibility & Citation Upgrade Plan

- **Current citation breakdown (88 citations across 20 orgs):** `NHS` (37), `WHO` (18), `ACOG` (6 PubMed abstracts), `MSD Manual` (4), `CDC` (3), `AAFP` (3), `FIGO` (2), `WHO PH 2020` (2), `nidirect` (2), `FDA` (1), `MedlinePlus` (1), `npj Digit Med` (1), `healthdirect` (1), `APCEC` (1), `DILG` (1), `PCW` (1), `SC E-Library` (1), **`Cleveland Clinic` (2)**, **`Yale Medicine` (1)**, **`GMA News` (1)**.
- **Zero (0) citations from DOH Philippines, POGS, PH FDA, or PhilHealth.**
- **Concrete Source Actions:**
  1. Replace `GMA News` (`sti`), `Cleveland Clinic` (`color`, `lochia`), `Yale Medicine` (`pcos`), and the 2020 WHO PH press release (`lowmood`, `ppmood`) with primary authorities (WHO, CDC, ACOG, FIGO, Endocrine Society / May 2026 International PMOS Guideline, DOH Philippines, POGS).
  2. Replace fragile AMP/redirect/regional-blog URLs (`dysp`, `consent`, `prenatal`) with canonical URLs.
  3. Add **POGS Clinical Practice Guidelines** and **DOH / PhilHealth / PH FDA** citations during the OB-GYN review pass.
  4. Display the **source domain** (e.g., `who.int`, `nhs.uk`, `cdc.gov`) visibly under each source title in `ArticleReader` (`library_screen.dart:566-575`) so users can judge source credibility offline without needing to copy-paste URLs (preserving the CI `url_launcher` ban).
  5. **Remove `Icons.verified_outlined` checkmark seal** (`library_screen.dart:283-301`) for any article where `review != ReviewStatus.clinicallyReviewed`. Replace with a neutral book/link icon (`Icons.menu_book_outlined`) and promote `"Not yet reviewed by an OB-GYN"` to a clear, calm banner near the top of `ArticleReader` (translated into Filipino when `fil == true`!).

---

## 4. Filipino & Taglish Content Quality Plan

1. **Immediate defects to fix before clinical review:**
   - Restore missing English Point #3 in `pcos.tl`.
   - Fix clinical mistranslations: `thyroid.tl` (`sobra o kulang na thyroid`), `phases.tl`/`pms.tl` (`kabag`), `ovulation.tl`/`discharge.tl` (missing *nababanat*), `ppmood.tl` (`nahihirapan kang kumilos`), `cramps.tl` (`nagpapapisil sa matris`), `kicks.tl`/`lochia.tl` (`care team`), `sti.tl` (English title), `consent.tl` (`Pagpayag`), `products.tl` (`absorbency`), `fibroids.tl` (`masisilip`).
   - **Localize ALL safety/review UI strings in Filipino:** When `fil == true` in `library_screen.dart` and `ask_sheet.dart` (and on `CrisisCard` in `rules.dart`), translate the draft-translation notice, `"Not yet reviewed by an OB-GYN"`, `"Does not diagnose"`, crisis help card, and `"Sources"`/`"Related"` headers into clear Filipino.
   - Add a persisted language preference (`EN` / `FIL`) in `LibraryView` and pass it into `ArticleReader` and Related articles (`library_screen.dart:114, 164, 602`).
   - Add a **Filipino-aware search index** covering `title`, `tags`, `body`, `answer`, `points`, AND `tl.*`, and align `tagihawat`/`tigyawat`, `nakunan`, `yuzpe`, `plan b`, `ulo`, `lagnat`, `matris`, and remove `'hindi'` from `late.tags` / add Filipino stopwords.
2. **Native-Filipino clinician review:** Engage a bilingual Filipino OB-GYN / nurse-midwife to sign off all `tl` drafts before flipping `tl.status` from `draft` to `reviewed`.

---

## 5. Health Library Expansion Plan (High-Priority Missing Topics)

Micro-articles of 37–58 words are too short for safety-critical topics (forcing omissions like TSS, ectopic pregnancy, POP vs COC, and CDC maternal warnings). Allow **80–180 words** for safety/condition articles (keeping the 1–2 sentence "In short" bottom line concise while making "Good to know" clinically complete), and add **15 essential new articles** in `v0.8.0`:

| Priority | New Article Topic | Branch | Why Critical |
|---|---|---|---|
| **P0** | **Miscarriage & Pregnancy Loss Recovery** | Pregnancy / Postpartum | Laine already ships Loss Support Mode & a broken `'pregnancy loss'` story link! |
| **P0** | **Ectopic Pregnancy Warning Signs** | Pregnancy | Life-threatening emergency currently 0 mentions across entire app. |
| **P0** | **Postpartum Warning Signs & Postpartum Psychosis** | Postpartum | Covers postpartum preeclampsia, DVT/PE, hemorrhage, and psychosis emergency. |
| **P1** | **Progestin-Only Pills (Mini-Pills) vs Combined Pills** | Contraception | Eliminates dangerous 3h vs 24h missed-pill conflation in PH. |
| **P1** | **IUDs, Implants & Injectables (DMPA)** | Contraception | Core free DOH barangay methods; supports upgraded contraception modes. |
| **P1** | **Breastfeeding, Mastitis & LAM** | Postpartum | Essential for postpartum/breastfeeding users; defines LAM criteria honestly. |
| **P1** | **Bacterial Vaginosis (BV)** | STIs & vaginal health | #1 cause of abnormal discharge; currently missing. |
| **P1** | **Pelvic Inflammatory Disease (PID)** | STIs & vaginal health | Serious complication of untreated STIs; red flags needed. |
| **P1** | **Toxic Shock Syndrome (TSS)** | Puberty & bleeding | Required safety companion to tampon/cup guidance. |
| **P1** | **True Labor vs Braxton Hicks & Preterm Labor** | Pregnancy | Supports Laine's Contraction Timer. |
| **P2** | **Pap Smear, VIA & HPV Vaccination (PH)** | Preventive health | Cervical cancer is a top cancer among Filipino women. |
| **P2** | **Ovarian Cysts, Torsion & Adenomyosis** | Conditions | Major causes of pelvic pain and heavy bleeding. |
| **P2** | **Menopause Management, HRT & Bone/Heart Health** | Perimenopause & menopause | Supports menopause transition beyond basic definitions. |
| **P2** | **Illness, Stress, Vaccines, Weight & Medications on Cycles** | Cycle basics | Answers top user questions about why cycles shift. |
| **P2** | **Philippine Menstrual Myths & `Pamparegla` Safety** | Cycle basics / PH Care | High-impact local harm reduction (unregulated herbal/online abortifacients & *bawal maligo* myths). |

---

## 6. Uncertainty Communication & Anti-Diagnostic Standards

Audit of how Laine communicates uncertainty across the app:
- **Strong:** Cycle predictions show 80% range + confidence badge + `"Not a method of birth control"`; Insights show `"based on N cycles"` and `"what tends to happen together, not what causes it"`; Pattern Check says `"Patterns worth discussing with an OB-GYN"`, never `"you have X"`.
- **Must Fix:**
  1. Never jump to `Confidence.high` on `n = 0` cycles just because a single BBT shift fired (`predictor.dart:274, 306`).
  2. Never present synthetic `today + 1` rolling late predictions as an "80% window" (`predictor.dart:310-317`).
  3. Add explicit `"Not a method of birth control"` disclaimers inside `ovulation` and `lh` articles.
  4. Never let `LibraryView` show `Icons.verified_outlined` on unreviewed articles, and never show English-only disclaimers to Filipino readers.
  5. Fix `library_screen.dart:422-439` so short articles aren't falsely marked "Read" (`progress = 2`) 16 ms after opening (use a dwell timer of ≥4 seconds or explicit scroll/bottom visibility after dwell).
