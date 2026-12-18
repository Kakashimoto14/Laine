# Laine: technical, clinical and QA blueprint (v2)

Version 2.9 · 18 Dec 2026 · **Native Flutter app, v0.7.0** (renamed from Sinag in v2.1; v2.2 performance and palette overhaul; v2.3 audit polish; v2.4 design lock; v2.5 Milestone 3; v2.6 Milestone 4: zero-knowledge Partner Mode, Care Signals, Laine Check-In, fast-typing Ask Laine, cycle and baby visualizers, Switch from Flo, decluttered You; v2.7 Milestone 5 (v0.5.0–v0.5.1): hero and date-sync fixes, 3D WebP cycle scrubber, Daily Insight Stories, Guided Symptom Pattern Check, pregnancy tools, loss support and custom tags; engine unchanged)

**Bottom line.** v2 matches every paid feature of Flo Premium, Clue Plus, Stardust's social layer and Natural Cycles' symptothermal tracking, and runs all of it offline on the phone. It keeps every v1 guardrail unchanged: no ad or analytics SDKs, Philippine Data Privacy Act (RA 10173) compliance, General Wellness positioning (not software as a medical device), and the "not a method of birth control" and "does not diagnose" rules. A working prototype ("Laine prototype", published as an artifact) shows the core experience. It makes zero network requests and passes the QA gate in Section 6.

> **v2.9 (v0.7.0)** completes the symptom system (severity, time, notes, history, condition diaries, schema v6), gives the companion its final nine-state identity, refines Today, Ask, the library and the calendar, and adds a rendered-screen QA job (Section 11).

> **v2.8 (Milestone 6)** gives Laine a new minimalist identity and an animated robot companion, makes Ask Laine bilingual-aware, gives the library sources, review states, bookmarks and progress, and adds prediction and insight transparency (Section 10).

> **v2.7 (Milestone 5)** fixes the hero overlap and date sync, adds a 3D WebP cycle scrubber, Daily Insight Stories, a Guided Symptom Pattern Check, a contraction timer and weight log, compassionate pregnancy-loss support and custom tags (Section 9). Nothing new leaves the phone.

> **v2.6 (Milestone 4)** adds live, end-to-end encrypted Partner Mode with Care Signals, the Laine Check-In after each log, a faster and shorter Ask Laine, two interactive visual guides, Switch from Flo, a warm first run and a simpler You tab (Section 8). Health data leaves the phone only as ciphertext, only when she links a partner.

> **v2.5 (Milestone 3)** adds the Flo-style guided Ask Laine chat over a 47-article offline library, local reminders, biometric unlock, the "Notes" disguise, 12-word encrypted backups and an isolated, SHA-256-verified in-app updater that talks only to GitHub Releases (Section 7). Health data still never leaves the phone.

> Brand name: **Laine**. v2.1 rebuilt the UI layer. v2.2 removes all blur and idle animation for smooth Android scrolling, adopts the warm "Silk Rosewood & Champagne" palette, declutters Today, and adds a transparent "How Laine calculated this" view. v2.3 fixes 10 audit findings: clinical relevance in pregnancy and teen modes, report sync, Ask relevance, header and contrast polish (Section 5.10). v2.4 is the final surgical pass that locks the design for Flutter (Section 5.12). The prediction engine is unchanged from v2.0.

---

## 0. Non-negotiables carried over from v1

| Constraint | v2 status |
| --- | --- |
| No ad, attribution, analytics or social SDKs | Kept. The prototype replaces `fetch`, `XMLHttpRequest`, `WebSocket`, `EventSource` and `sendBeacon` with a counter that refuses every call. The Privacy screen shows the count (0). |
| Local-first, zero-knowledge E2EE | Kept. SQLCipher on device; libsodium XChaCha20-Poly1305 for sync blobs; Argon2id derives the key from a 12-word recovery phrase. |
| RA 10173 (health data = sensitive personal information) | Kept. Data protection officer (DPO), privacy impact assessment (PIA), NPC registration when thresholds are met, breach plan. |
| General Wellness, not SaMD (FDA guidance revised Jan 2026) | Kept. No diagnostic labels and no contraceptive claims anywhere in the UI. Red flags say "worth checking with a doctor". |
| "Not a method of birth control" / "does not diagnose" | Shown next to every fertile window, in the doctor report, in Settings and in the assistant. |

---

## 1. Evidence-backed prediction engine

### 1.1 Evidence vs product hypotheses

**Clinical and research evidence (what we rely on)**

| Claim used by the engine | Source | Boundary of the evidence |
| --- | --- | --- |
| Few cycles are 28 days; average about 29.3 days, and cycles shorten with age | Bull et al. 2019, *npj Digital Medicine* 2:83, 600,000+ cycles from Natural Cycles users | App users in Sweden, the UK and the US, with ovulation estimated from temperature. Not representative of Filipino or teen users. |
| Ovulation day varies widely even at a fixed cycle length; the luteal phase ranged 7–19 days in 28-day cycles | Bull et al. 2019; Johnson et al. 2020, *Hum Reprod Open* hoaa011 (connected LH tests, 32,595 women) | Johnson's cohort were people trying to conceive who bought LH test kits, so the results skew toward that group. |
| Conception probability is highest in the 5 days before ovulation and on ovulation day | *Fertil Steril* 2019;112(3):450–457 (app cohort, consistent with classic data) | Applies to estimating fertility, not to preventing pregnancy. |
| Users skip logging, and a skip makes one cycle look like two | Li et al., *JAMIA* 2022 (arXiv 2021); Duttweiler et al. 2025, "SkipTrack" (arXiv 2508.05845) | Validated on Clue-style app data. Our 1.6× threshold is a product choice informed by these papers, not taken from them. |
| Adolescent cycles: 21–45 days, bleeding of 7 days or less; the menstrual cycle is a vital sign | ACOG Committee Opinion 651 (2015) | US guidance. POGS reviewers must confirm local adaptation. |
| 1 in 5 teens with heavy menstrual bleeding has a bleeding disorder | ACOG Committee Opinion 785 (2019), summarised in AAFP 2020 | Screening logic belongs to clinicians; the app only prompts a visit. |
| Adult normal cycle frequency is 24–38 days | FIGO abnormal uterine bleeding (AUB) System 1 (2018) | Taken from memory of the FIGO system. Verify the citation before release. |
| Perimenopause usually lasts 4–6 years; average age at menopause is about 51 | Australian Government Department of Health; Mayo Clinic | Population averages, not individual predictions. |

**Product hypotheses (to validate in beta, not presented as facts)**

- H1: Showing an 80% range with a confidence badge cuts "prediction was wrong" complaints compared with showing a single date.
- H2: Asking "Did you have a period around these dates?" brings back more true missing periods than silently re-fitting.
- H3: A calendar-only fertile window about 2 weeks wide (honest), plus a nudge to log temperature or LH tests, raises signal logging among people trying to conceive.
- H4: Turning off "late" alerts for teens and in perimenopause lowers anxiety scores without reducing visits for real red flags.

### 1.2 Model

Cycle length is log-normal. We use a conjugate Normal-Inverse-Gamma (NIG) model on `x = ln(cycle length)`, with a population prior and per-user updating. This works like a two-level hierarchical model: individual estimates are shrunk toward the population while personal data is sparse.

```latex
x_i \sim \mathcal{N}(\mu, \sigma^2), \quad \mu \mid \sigma^2 \sim \mathcal{N}(\mu_0, \sigma^2/\kappa_0), \quad \sigma^2 \sim \text{Inv-Gamma}(\alpha_0, \beta_0)
```

- Prior: μ₀ = ln 29.3, κ₀ = 1.5, α₀ = 3, β₀ = σ₀²(α₀ − 1).
- σ₀ (prior within-person spread on the log scale) depends on life stage: 0.10 for cycling or TTC, 0.18 for teens, 0.22 for perimenopause or PCOS tracking. These are tuning values to fit on beta data.
- The posterior predictive is Student-t with 2αₙ degrees of freedom. We show the **80% interval**, `exp(μₙ ± t₀.₉ · s)`, plus the median.
- Confidence badge: High if the range is 5 days or less, Medium if 9 or less, otherwise Low. It is forced to Low when fewer than 3 cycles are logged and no ovulation signal exists.
- Runtime: O(n) closed form. Under 1 ms on a low-end phone, no ML runtime needed. The Student-t quantile uses a Cornish-Fisher expansion and the normal quantile uses Acklam's approximation.

**Production upgrade path:** move to the full SkipTrack-style hierarchical model (latent skip count per gap, fitted with MCMC offline on opt-in research data). Ship only the fitted population hyperparameters in the app, so inference on the device stays closed-form.

### 1.3 Skipped-log handling

- Personal median = median of the gaps, or the population mean when fewer than 3 cycles exist.
- A gap more than 1.6× the median is **excluded from the fit** and shown as: "Did you have a period around ⟨dates⟩?"
  - "Yes, add it" inserts a start at gap start + median.
  - "No, it was a long cycle" marks the gap as confirmed, and it is counted from then on.
- Tested: a 65-day gap among 27–29-day cycles is excluded, and the typical cycle stays at 28 days. After confirmation it rises to 32 (Section 6).

### 1.4 Multi-signal refinement (symptothermal)

| Signal | Rule | Effect |
| --- | --- | --- |
| Waking temperature (BBT) | "3 over 6": three consecutive temperatures at least 0.2 °C above the highest of the previous six | Ovulation ≈ day before the rise. Fertile window closes 2 days after the rise. Next period = ovulation + 11 to 15 days. Range tightened from 5 to 4 days in testing. |
| LH test positive | Ovulation within about 1–2 days | Fertile window = LH day − 5 to LH day + 2. Narrowed from 15 to 7 days in testing. |
| Cervical mucus, clear and stretchy | Peak day ≈ ovulation ± 1 | Fertile window = peak − 5 to peak + 1 |
| Wearable temperature or resting heart rate (v2.1) | Imported from HealthKit or Health Connect into the same temperature series, tagged with its source | Same as BBT, with a lower weight until validated |

Every shift produces a plain-language reason, for example: "A positive LH test on Dec 12 usually means ovulation within about 1 to 2 days. The fertile window narrowed."

### 1.5 Edge cases

| Situation | Behaviour |
| --- | --- |
| Hormonal contraception | Ovulation and fertile-window forecasts are turned off. Bleeds are labelled "Withdrawal bleed" and predicted from the pack schedule (days 22–28). |
| Teens (first 2–3 years), perimenopause, PCOS tracking | Wider prior. No "late" banner. Teen copy says variation is normal. |
| Period not yet started past the range (adults with regular cycles) | One calm sand-coloured card: common reasons, a pregnancy-test suggestion if relevant, and "if more than a few weeks late, check in with a doctor". No red, no countdown. |
| Pregnancy | Forecasting pauses. Shows week by week, estimated due date (LMP + 280 days), kick counter (from about week 28) and warning signs. |
| Postpartum or breastfeeding | Forecasting pauses until "My period came back today". Shows postpartum warning signs. |
| Fewer than 1 complete cycle | Population prior, Low badge, "narrows as you log". |

---

## 2. Paid-feature parity, rebuilt to work offline first

Our premium tier focuses on depth, but everything safety-related is free.

| Competitor paid feature | Ours | Offline mechanics | When offline |
| --- | --- | --- | --- |
| Flo Premium: daily personalised insights | Pattern engine plus daily card | Local phase-lift statistics on SQLCipher data | Full |
| Flo Premium: expert video courses | Courses (P) | Text and illustration bundles. Video downloads in the background on Wi-Fi | Text full; video only after download |
| Flo Premium: in-depth pregnancy | Free pregnancy mode | Bundled week-by-week JSON, kick counter, checklists | Full |
| Flo: symptom checker (PCOS, endometriosis, fibroids) | Condition diaries plus "worth asking a doctor" prompts, never a verdict | Clinician-authored deterministic rules | Full |
| Flo: virtual health assistant | Offline assistant | Retrieval over the bundled reviewed library, citing article and review date | Full. Optional cloud LLM only when online and turned on |
| Flo: Secret Chats (community) | Not built (moderation and privacy risk) | n/a | n/a |
| Clue Plus: Conceive, Pregnancy, Perimenopause modes | All life-stage modes, free | Mode switches the prior and the content | Full |
| Clue Plus: advanced predictions including PMS and fertile window | Bayesian ranges plus PMS window = 7 days before the predicted start | Closed-form on the phone | Full |
| Clue Plus: 200+ tracking options | 72 built-in options plus custom tags (v2.1) | Local enum plus a user-defined tag table | Full |
| Clue Connect (partner sharing) | E2EE partner sharing with chosen scopes | X25519 key exchange, sealed boxes, revoke by rotating keys | Queued until online |
| Stardust: friend cycle sharing | Friends circle sharing only a "period soon" status | Same E2EE channel, minimal payload | Queued until online |
| Stardust: astrology | Not built (not evidence-based) | n/a | n/a |
| Natural Cycles: temperature algorithm and wearables | Symptothermal refinement (Section 1.4) | Local rules | Full |
| Natural Cycles: FDA-cleared contraception | **Not claimed.** We refer to clinicians | n/a | n/a |
| Doctor report (Clue sells one separately) | Free one-page report | Rendered on the phone; PDF via the platform print API | Full |

### 2.1 Symptoms and condition diaries

- **72 built-in options:** 38 body, 20 mood, 8 life-context and 6 discharge types. Search sits on top, and the 6 most-used options are pinned for 5-second logging.
- **PMDD diary:** daily 0–4 mood-weight rating. Compares the premenstrual and follicular means over at least 2 cycles, in line with how clinicians ask for daily ratings (DRSP-style). A difference of 1.0 or more is flagged as "worth sharing with a doctor". It never says "you have PMDD".
- **PCOS, endometriosis and fibroids:** a condition-specific symptom set is shown. Red flags fire on patterns (cycles out of range, severe pain plus missed days, pain during sex or bowel movements, heavy bleeding).
- **Perimenopause score:** 10 items rated 0–4 over the last 30 days (score out of 40), inspired by validated scales such as the Menopause Rating Scale. Labelled "a tracking score, not a diagnosis".

### 2.2 Pattern and red-flag engine

- **Patterns:** for each symptom, the rate in a phase ÷ the overall rate ("lift"). Surfaced when lift ≥ 2 and the symptom appears 3 or more times in that phase. Example output: "Headache shows up about 4.6× more often in the days before your period (12 times)."
- **Red flags:** each is a pure function `(state) → flag | null`, with an id, level, title, body and whether it goes in the report.

| Rule | Trigger | Level |
| --- | --- | --- |
| Crisis | Self-harm check-in in the last 14 days, or crisis words in the assistant | Crisis help card shown first, before anything else |
| Heavy flooding | "Soaked a pad or tampon in 2 hours or less" | See a doctor soon; ER if faint |
| Long bleed | More than 7 consecutive bleeding days | See a doctor |
| Severe pain | Pain ≥ 8 plus missed school or work | See a doctor |
| Out-of-range cycles | 2 or more cycles outside 21–45 days (teen) or 24–38 days (adult) | See a doctor |
| Unprotected sex plus a missed pill or a likely fertile day | In the last 5 days, not in TTC mode | Calm emergency contraception guidance |
| Recurring pain or bleeding with sex | 2 or more in 90 days | Mention to an OB-GYN, added to the report |
| Postmenopausal bleeding | Bleeding after 12 months with no period | See a doctor |

### 2.3 Offline assistant

- Index: a bundled JSON library, scored by keywords (production: BM25 plus a small on-device embedding index, under 5 MB).
- Every answer shows the article title and its review status and date.
- Crisis terms in English and Filipino ("magpakamatay", "saktan ang sarili") skip retrieval and show the crisis card.
- The cloud LLM is off by default. When the user turns it on, it works only online, on a zero-retention contract, grounded on the same library, and still never diagnoses.

### 2.4 Sync, partner and friends

- **Data model:** the v1 8-table schema, plus `sync_op(id, table, row_id, field, value_ct, hlc, device_id)` as an append-only encrypted operation log.
- **Conflicts:** last-writer-wins per field, ordered by hybrid logical clock (HLC). Deletes are tombstones. Sets (symptoms) merge as observed-remove sets, so two phones adding different symptoms keep both.
- **Offline queue:** operations are encrypted on write and sent when connectivity and the backup switch allow. The prototype shows "Encrypted changes waiting to sync".
- **Sharing:** each share is a scope (for example `period_soon`, `fertile_window`, `mood_today`), encrypted to the recipient's X25519 public key. Revoking rotates the scope key and deletes the server copies.

---

## 3. Intimacy logging

**Purpose:** a warm, private record that is also clinically useful (contraception, emergency contraception timing, dyspareunia, post-coital bleeding).

| Field | Values | Required |
| --- | --- | --- |
| When | Today, yesterday, 2 days ago (full app: any date) | Yes |
| Protection | Protected, unprotected, not sure | Yes |
| Method | Condom, pill, IUD, implant, injectable, withdrawal, emergency contraception, none (multi-select) | No |
| Desire | Low, medium, high | No |
| Feelings | Relaxed, connected, tender, anxious, playful, tired | No |
| Satisfaction | Not great, okay, good, wonderful | No, skippable |
| Body check-in | Pain during sex; spotting or bleeding afterwards | No |

**Clinical logic**

- **Unprotected or unsure sex, plus a missed pill in the last 7 days or a day in the likely fertile window (not TTC mode):** a calm card explains that emergency contraception works best the sooner it is used, within 3 to 5 days depending on the method. It says plainly that dedicated emergency contraceptive pills are **not registered in the Philippines** (Postinor's registration was revoked in 2001), so the user should talk to a doctor, midwife or family-planning clinic today. A pregnancy test is most accurate from the day the period is due, or 3 weeks after sex. It shows the hours remaining as information, not a countdown, with the words "No rush to panic, just a reason to call today". It gives no dosing or regimen instructions.
- **Pain or bleeding with sex 2 or more times in 90 days:** suggests mentioning it to an OB-GYN and adds it to the doctor report automatically.

**Discretion**

- Hidden in First-periods (teen) mode unless the user turns it on.
- Behind the PIN or biometric lock. The decoy PIN opens a separate empty data store; no real data is ever loaded into memory for that session.
- Notifications are neutral ("Reminder"). The app can be disguised as "Notes". Hiding the app or switching away locks it.

---

## 4. Performance and animation

Hands-on testing showed scroll jank in Android WebView. The cause was the GPU cost of `backdrop-filter` on sticky surfaces, plus always-running animations. v2.2 removes both.

| Budget | Target | How |
| --- | --- | --- |
| Binary size | Under 40 MB | Flutter with tree-shaking, no Lottie, vector icons, text-first content; video only by opt-in download |
| Cold start | Under 2 s on a 3 GB RAM Android phone | Lazy-load content packs; engine is closed-form; first frame shows Today from cached state |
| Frame rate | 60 fps scrolling on low-end GPUs | See the rendering rules below |
| Offline | 100% of core flows in airplane mode | Zero network dependencies in core |

**Rendering rules (enforced in QA):**

- **No `backdrop-filter` anywhere.**
  - The header, bottom nav and logger header and footer use a solid "silk" surface: `rgba(255,255,255,0.97)` in Dawn and `#19161D` in Dusk, with a 1 px hairline.
  - The PIN keypad uses solid white keys with a hairline.
- **No infinite animations.** The breathing ring and the drifting wave are gone. Motion is limited to 180–260 ms `transform` and `opacity` transitions on deliberate actions:
  - sheet open (260 ms);
  - tab switch (200 ms fade and lift);
  - tile tap bounce (240 ms);
  - check-badge pop (200 ms);
  - wrong-PIN shake (260 ms);
  - arc segment changes (260 ms).
- **Light elevation:** one crisp shadow, `0 2px 10px rgba(45,25,32,0.05)`, plus tonal surface contrast. No layered blurred spreads.
- **Render efficiency:**
  - `React.memo` on the week strip, calendar month grid, logger tile and tile grid, cycle-history bars and pattern cards.
  - Click handlers are stabilised with `useCallback`: tile toggle, calendar tap, sheet open and close, toast.
  - The logger renders only the active category tab instead of all sections.
  - The privacy counter polls every 2 s instead of every 1 s.
- **Containment:** `contain: layout style` on every card. `overscroll-behavior: contain` and `-webkit-overflow-scrolling: touch` on every scroll container.
- **Reduced motion:** `prefers-reduced-motion` turns off every transition and animation.

The prototype bundle is 326 KB in one file (React 19 and compiled Tailwind 4 inlined), with no CDN and no web fonts.

---

## 5. Laine brand, visual system and navigation

### 5.1 Identity

- **Wordmark:** "Laine" in a geometric UI sans, weight 800, tracking −0.03em.
- **Mark:** an inline SVG. One continuous wave arc inside an open tide or crescent ring, drawn with a 2.25 px rounded stroke in Silk Rosewood `#C9526B`.
- **Avatar:** in the header, the mark sits in a blush circle that opens You.
- **Disguise mode** swaps it for a note icon and "Notes".

### 5.2 Type

`-apple-system, BlinkMacSystemFont, "SF Pro Display", "Plus Jakarta Sans", "Inter", "Segoe UI", Roboto, sans-serif`, with no web fonts (offline).

- Hero: 32 px, weight 800, tracking −0.03em.
- Card titles: 17 px.
- Body: 15–16 px.
- Labels: at least 12.5 px.

### 5.3 "Silk Rosewood & Champagne" palette

| Token | Dawn (default) | Dusk ("Velvet Night") |
| --- | --- | --- |
| Canvas | Warm Silk Cream #FCF9F7 | Plum-Obsidian #151117 |
| Cards / hairline | Porcelain #FFFFFF / #EFE6E4 | Velvet Charcoal #1F1A23 / #312936 |
| Solid bars (header, nav, logger) | rgba(255,255,255,0.97) | #19161D |
| Ink / muted | Espresso Plum #261D22 / Warm Taupe #6E5E66 | #F5EFF2 / #BBAEB6 |
| Brand & period: Silk Rosewood | accent #C9526B · solid #B9475F · text #9E334B · blush #FDEFF2 | accent and solid #E98AA0 · text #F4A9BA · tint #3A2430 |
| Fertile: Botanical Sage-Teal | #3A8E83 · solid #2C7A70 · text #246B62 · mist #EBF6F4 | #6CC3B6 · text #8AD6CA · tint #1B302D |
| Luteal / mood: Honey Peach | #D4844A · text #8F4F1E · apricot #FDF3EA | #EBA77A · text #F2BE98 · tint #36271D |
| Intimacy: Velvet Mauve-Plum | #8A5DA8 · text #623B7D · lilac #F5EFFA | #BE9BDA · text #D3B8EA · tint #2D2339 |

**Contrast decisions (WCAG 2.2 AA).** Measured contrast for text or icons on the brief's accent fills:

| Fill | With | Contrast | Result |
| --- | --- | --- | --- |
| Rosewood #C9526B | White text | 4.3:1 | Just under 4.5:1 |
| Sage #3A8E83 | White text | 3.9:1 | Fails for small text |
| Peach #D4844A | White icons | 2.9:1 | Fails |

So:

- **Rosewood** is kept exactly for the mark, the arc, bars, rings, dots and dashed borders.
- **Buttons, the selected-day capsule and logged-period circles** use a slightly deeper "solid" rosewood, #B9475F (5.1:1 with white).
- **Active sage chips** use #2C7A70 (5.1:1).
- **Active peach tiles** use dark espresso icons and text.
- **In Dusk**, every solid fill carries dark text.

Text on tints always uses the specified text-safe shades.

### 5.4 Craft

- **Radii:** cards 24 px, sheets 28 px, pills 999 px.
- **Icons:** Lucide-style line icons (1.75 px stroke) with a 16% duotone fill.
- **Pattern cards:** each surfaced symptom has its own matching icon (headache, bloating, irritable, cramps, energetic, acne and others).

### 5.5 Navigation and top bar (Flo-familiar, decluttered)

- **Top bar, 3 slots:**
  - Left: the Laine avatar, which opens You. A small mode pill appears only in Pill, Pregnancy, First periods, After birth or Perimenopause mode.
  - Center: the date title ("Today · Dec 16", or the selected day, or the tab name).
  - Right: Quick lock and More (⋯). More holds the Dawn/Dusk toggle and the sample-history switcher.
  - The visible "Offline" and "Demo" chips are removed. Offline status lives in You › Live privacy monitor.
- **Bottom bar:** Today, Calendar, a raised Rosewood "+" button, Insights, You.

### 5.6 Today

1. **Week strip:**
    - Plain numbers on ordinary days.
    - The selected day is an elevated Rosewood capsule.
    - Logged period: a solid Rosewood circle with a white number.
    - Predicted period: a blush circle with a dashed Rosewood ring.
    - Fertile days: a small sage bar underneath, longer on the estimated ovulation peak.
    - Intimacy: a mauve 4 px dot. Symptoms: a peach 4 px dot.
2. **Open hero:** a full-width static radial glow in the phase tint (CSS gradient, no filters) frames a thin 6 px semicircular progress arc showing period days, the fertile window, the predicted window and a day marker. Under the arc:
    - eyebrow: "Follicular phase · Cycle Day 12";
    - headline: **"Period around Jan 3"**;
    - countdown: "in 15–21 days · Window Dec 31 – Jan 6";
    - a two-line porcelain **trust pill** with a sage shield: "High-trust / Steady model / Still learning · 6 cycles", then "Why this window? ›";
    - the centred Rosewood **Log period** button ("Edit period" on period days).
3. **Directly below the hero:** crisis help (always first), the 65-day skip check, a calm late note, red flags.
4. **"Your body today":** 2–3 warm lines for the selected day's phase or mode (period day 1–2 vs later, follicular, fertile, luteal, premenstrual, pill, pregnancy by trimester, after birth, perimenopause), tagged "Cycle science · Offline".
    - **Tag wording:** the brief asked for "Medically guided". That would claim clinical review, which this draft copy has not had. Switch the tag once the medical board signs the copy off.
5. **My daily insights:** snap-scrolling 158 px pastel cards, each with its own icon:
    - "Log today's symptoms", showing today's count;
    - "Intimacy & Connection", which opens the logger on Intimacy;
    - "Cycle regularity", e.g. "Normal · 27–31d", which opens Insights;
    - "Ask Laine offline".

### 5.7 "How Laine calculated this" (trust sheet)

Opened from the trust pill. It shows:

- the predicted day and the 80% window, with a probability bar ("8 in 10 chance inside the window");
- every logged cycle as a pill (a suspected skip is dashed and marked "not counted");
- the personal average ± natural variation (sample SD, e.g. "29d ± 1.5d") and the number of cycles used;
- the engine's plain-language reasons and whether BBT, LH or mucus signals narrowed the window;
- how the Bayesian model works and what the confidence thresholds are;
- the clinical and research basis: ACOG CO 651, FIGO AUB System 1, Bull et al. 2019, Johnson et al. 2020, Li et al. 2022 and SkipTrack 2025;
- the "not a method of birth control" line.

### 5.8 Logger

- **Sheet:** slide-up with a solid header and footer. The header has day arrows, "Search 72 symptoms…" and close.
- **Quick tap:** the 4 most-used items from the last 120 logs, falling back to Medium flow, Cramps, Headache, Bloating.
- **Category tabs:** All, Flow, Intimacy, Mood, Symptoms, Discharge, Body & Meds. A specific tab renders only that section.
- **Tile colours:** 4-column 54 px tiles. Rosewood for flow, Velvet Mauve for intimacy, Honey Peach for mood, Sage for symptoms, discharge and body.
- **Intimacy labels:** Protected, Unprotected, Not sure, High or Low desire, Connected, Relaxed, Tender, Pain during sex, Bleeding after sex. Picking any expands chips for contraception method, feelings and satisfaction.
- **Footer:** a live "N selected" pill and a Rosewood **Save log** button.
- **Data mapping:** tiles write the same `log` and `intimacy` fields, so the engine and rules are untouched.

### 5.9 Calendar, Insights, Lock

- **Calendar:**
    - Rosewood logged and predicted period days, Sage fertile underlines, mauve and peach dots.
    - The selected-day card shows logged items as coloured icon chips, with a "+ Log" button and **Edit period dates**.
- **Insights:**
    1. Cycle health summary: average cycle, average period length, and a regularity badge ("In range" with a sage check when every used cycle is within 24–38 days).
    2. Static Rosewood cycle-history bars over the shaded 24–38 day zone.
    3. Pattern cards: each with the symptom's own icon, varied phrasing ("shows up most…", "tends to arrive…"), and a plain explanation of *why* that phase brings it on. For example, falling estrogen and headaches, progesterone and bloating, prostaglandins and cramps.
    4. Mood before/after (PMDD diary).
    5. The One-page OB-GYN report.
- **Lock:** a silk-cream or velvet-night full screen with the glow, the Rosewood mark, rosewood dot fills, a "Private · Stored only on this phone" badge, solid white 70 px keys with hairlines, a shake on a wrong PIN, and the prototype PIN note.

### 5.10 v2.3 audit fixes

**Clinical and logic**

1. **Crisis card:**
    - The internal reminder ("Numbers checked Dec 2026. Re-verify every quarter before release.") is no longer shown to users on Today or in Ask.
    - It lives only as a code comment in `rules.js` and in this blueprint.
    - Release checklist item: re-verify NCMH numbers (1553, 0919-057-1553, 0917-899-8727) every quarter.
2. **Report ↔ Insights sync:**
    - When the mood-diary rule fires (premenstrual mean − follicular mean ≥ 1.0 across 2 or more cycles), the doctor report adds a "Things to ask about" bullet with the cycle count and both means.
    - "Nothing flagged" can no longer appear while Insights says the pattern is in the report.
3. **Pregnancy mode:**
    - Before week 24, the kick counter is replaced by a calm locked card: "Kick counter · Unlocks around Week 28". It notes that most people first feel movement between weeks 16 and 25.
    - From week 24 the active counter appears, with its same-day "fewer movements" guidance.
    - The "Cycle regularity" card becomes a "Prenatal checklist" card. It opens a trimester checklist with the current trimester highlighted, and checks are kept in memory only.
    - The Today disclaimer reads "Educational tracking only. Always follow your OB-GYN or midwife's guidance."
4. **First-periods (teen) mode:**
    - In the fertile window, the hero eyebrow reads "Mid-cycle · Body adjusting".
    - The body card is renamed "Your body is learning" and uses puberty-appropriate copy for each phase.
    - Fertile indicators are hidden on the Today week strip, the hero arc, the calendar and the trust sheet.
    - The engine still computes the window internally, so the emergency contraception rule works if a teen turns on intimacy logging.

**Visual and copy**

5. **Header:** strictly [Laine mark] | [title/date] | [lock + ⋯]. The life-stage mode ("Pill mode", "Pregnancy", "First periods", "Perimenopause", "After birth") appears as a centred pill above the page content. It is never truncated (tested: scrollWidth = clientWidth).
6. **Hero:**
    - The arc marker is a white dot with a 3.5 px ring in the active phase colour: sage #246B62, rosewood #B9475F, peach or mauve text shades, with lighter shades in Dusk.
    - The trust button is now a lighter transparent hairline pill at 13 px.
    - **Log period** is larger (17 px, 52 px tall, lifted shadow), so it leads clearly.
7. **Calendar:**
    - The predicted day uses a 2 px dashed ring and bold text. Dusk uses a brighter blush (#4A2A38 fill, #FFC2CF text, #F49DB0 ring), measured at 8.3:1.
    - In edit mode, future dates use muted text instead of 40% opacity (8.0:1 in Dusk). The calendar card gets a 2 px Rosewood outline and an "Editing period dates" label.
8. **Keypad:** the delete key is an inline SVG backspace icon.
9. **Ask Laine:**
    - Retrieval ignores generic words ("period", "my", "normal" and others) and matches whole words only (title ×2, tags ×1). It returns only results scoring at least half of the best match.
    - "my period is late" now returns only "My period is late. What now?".
    - Each answer carries a "Draft · Pending OB-GYN review" tag instead of the repeated source line.
10. **Copy:**
    - Pattern phrasing follows the symptom's number: "Cramps tend to show up during your period"; "Headache shows up most…".
    - Report: "1 time (Nov 5)" or "2 times (…)".
    - Pill mode's hero button reads **Log bleed**.

### 5.11 Microcopy and bans

- **Microcopy:** Grade-6, warm, validating. Never "abnormal", "warning", "late!" or "you have…".
- **Banned (and audited):**
    - paywall pop-ups, countdown timers, guilt copy;
    - red alarm banners, neon or hot-pink palettes, hearts;
    - dental-teal dominance;
    - monospace labels, diagnosis wording, contraceptive guarantees.

### 5.12 v2.4 design lock

The color system, layout structure, performance rules and engine did not change. These seven refinements are now the reference for the Flutter build.

1. **Pregnancy mode:**
    - "Fewer baby movements than usual" is hidden in the "Get care quickly" list before week 24, so it never contradicts the locked kick-counter card. It appears from week 24.
    - When the cycle arc is hidden (pregnancy, after birth, and the empty decoy or first-run welcome), the hero collapses to a compact stack with no reserved arc space. The eyebrow now sits 24 px from the top of the hero.
    - In pregnancy, a **Week X of 40** progress bar fills that space. It has three segments (weeks 0–13, 14–27 and 28–40), each sized to its length, filled in Silk Rosewood #B9475F. The current trimester label is bold, and the bar is an accessible `progressbar` with `aria-valuenow`.
    - The headline reads "Week 10 of 40".
2. **Mood-weight scale:**
    - Labels are now **None / Mild / Moderate / Heavy / Very heavy**. The stored values are the same 0–4, so the PMDD rule (difference ≥ 1.0) is unchanged.
    - The calendar day card shows a mood chip only at level 1 or higher: a calm icon at Mild or Moderate, the cloud icon only at Heavy or Very heavy. It is labelled "Mood weight: …".
    - Insights reads "0 none to 4 very heavy".
3. **"How Laine calculated this":**
    - The calendar-estimate bullet now only explains why the window is wide on purpose (ovulation shifts by several days between cycles, even with regular periods). This is a display-only rewording; the engine string and its tests are untouched.
    - The sage callout alone carries the action: "No waking temperature or LH tests logged yet — add either under Body & Meds to narrow your fertile window."
4. **Warm strokes:**
    - The pain-slider thumb border is now Deep Rosewood (`var(--rose-solid)`, #B9475F in Dawn) instead of the ink colour.
    - Today's ring on the calendar is Rosewood: #B9475F in Dawn, #E98AA0 in Dusk. Both exceed 3:1 for non-text graphics.
5. **Doctor report:** "Plain text version" has an inline SVG chevron on the right. It rotates 180° when open, uses a 180 ms transition (off under reduced motion), and hides the native disclosure marker.
6. **Copy:**
    - US/Philippine English throughout ("practises" → "practices"; "spots" → "pimples" in First-periods copy).
    - Pill mode's trust pill reads **Pill pack schedule · Active**, because withdrawal bleeds follow the pack, not a predicted ovulation cycle.
7. **Blueprint sync:** sample-history location corrected under Assumptions, and v2.4 verification recorded in Section 6 (rows 7a–7c).

---

## 6. QA matrix and self-verification gate

Re-run on 16 Dec 2026 after the v2.2 overhaul: 16 engine unit tests (Node), plus the built single-file prototype in headless Chromium at 390×844 and 400×860, in both Dawn and Dusk (4 sessions, 44 screen audits: lock, Today, Why, logger, logger with intimacy, Today with alerts, Calendar, Insights, You, report, Ask with crisis).

| # | Check | Method | Result |
| --- | --- | --- | --- |
| 1a | Logging, intimacy entry, recalculation, patterns, red flags, report, vault all work with zero network | Browser request listener plus in-app counter through a full walkthrough | **Pass:** 0 external requests, counter 0 |
| 1b | No third-party scripts, fonts or images | Build inlines everything; no external URLs in the HTML | **Pass** |
| 2a | Interval widens for irregular input | Regular (27–31 days) vs irregular (24–46 days) history | **Pass:** 5 days vs 15 days |
| 2b | 65-day skipped log handled cleanly | Gap flagged and excluded; average unchanged; confirm then re-includes it | **Pass:** typical 28 → 28; 32 after confirming |
| 2c | Fertile window off in pill mode | Engine plus UI | **Pass:** `fertile = null`, "Withdrawal bleed" label, UI notice shown |
| 2d | Teen: wider range, no late alert | Same history in teen mode; teen history 60 days since last start | **Pass:** 8 days vs 5 days; no late card |
| 2e | Pregnancy pauses forecasting | Mode switch | **Pass** |
| 2f | BBT and LH tighten ranges | Synthetic 3-over-6 shift; positive LH test | **Pass:** next-period range 5 → 4 days; fertile window 15 → 7 days |
| 3a | Decoy PIN shows an isolated clean state | PIN 0000 after using real data | **Pass:** empty welcome screen, separate store |
| 3b | Crisis help appears immediately | Self-harm check-in in the log; crisis words in the assistant | **Pass:** crisis card is the first card on Today and in Ask |
| 3c | Emergency contraception guidance is calm and local | Unprotected sex in the fertile window, and missed pill plus unprotected sex | **Pass:** info-level (moss) card; notes Philippine registration status; no dosing |
| 4a | Microcopy audit | Manual read of all strings against Section 5 rules | **Pass:** no "abnormal", "late!" or diagnosis wording |
| 4b | Disclaimers present without fear | Fertile window, report, Settings, assistant | **Pass** |
| 4c | Reduced motion respected | Emulated `prefers-reduced-motion` | **Pass:** animation-name is none |
| 4d | No runtime errors | Console and pageerror listeners, all 4 sessions | **Pass:** 0 errors |
| 5f | No backdrop-filter anywhere | Computed `backdrop-filter` / `-webkit-backdrop-filter` on every element, all 44 audits | **Pass:** 0 elements |
| 5g | No infinite or idle animation | `document.getAnimations()` with infinite iterations on every audit; running animations after 1.5 s idle, a 600 px scroll and 1.2 s settle | **Pass:** 0 infinite, 0 running at idle in all 4 sessions |
| 7a | v2.4 clinical and layout | Week 10: no "Fewer baby movements" warning; `progressbar` "Week 10 of 40" (valuenow 10); headline "Week 10 of 40"; hero eyebrow or bar 24 px from hero top in pregnancy and decoy (no empty arc gap) | **Pass**, Dawn and Dusk |
| 7b | v2.4 scale, copy and strokes | Logger shows None/Mild/Moderate/Heavy/Very heavy and no old labels; no level-0 mood chip on the calendar; calc sheet has no repeated "Logging waking temperature…" bullet and shows the new callout; slider-thumb rules use `--rose-solid`, never `--ink`; calendar today ring rgb(185,71,95) Dawn / rgb(233,138,160) Dusk; report chevron is SVG and rotates to 180° when open; no "practises" or "spots"; pill trust pill "Pill pack schedule · Active" | **Pass**, Dawn and Dusk |
| 7c | v2.4 full regression | 16/16 engine tests; full gate (44 audits at 390 and 400 wide, Dawn and Dusk); v2.3 checks (14 audits); v2.4 audits (14: calendar, logger, calc, report open, pregnancy, pill, decoy). 0 network requests, 0 console errors, 0 backdrop-filter, 0 infinite or idle animations, 0 overflow, tap-target or AA contrast issues | **Pass** |
| 6a | v2.3 clinical fixes | Crisis card without the dev note (Today and Ask); report includes the mood-diary bullet with no "Nothing flagged"; Week 10 pregnancy shows the locked kick card, no active counter, the Prenatal checklist card and the OB-GYN disclaimer; teen hero reads "Mid-cycle · Body adjusting" with no fertile or pregnancy wording on any day of the week | **Pass**, Dawn and Dusk |
| 6b | v2.3 visual and copy fixes | Header has no mode text, centred mode pill unclipped; marker ring sage #246B62 (Dawn) / #8AD6CA (Dusk); predicted-day contrast 6.2:1 / 8.3:1; edit-mode outline present; backspace is SVG; "my period is late" returns one relevant article with the draft tag; "Cramps tend…"; "1 time (Nov 5)"; pill button "Log bleed" | **Pass**, Dawn and Dusk |
| 6c | v2.3 extra audits | Overflow, touch targets, AA contrast, blur and infinite animations on Ask crisis, Calendar, Calendar edit, Pregnancy Today, Prenatal sheet, Teen Today, Pill Today (14 audits) | **Pass**: 0 issues |
| 5a | No horizontal overflow | `scrollWidth − innerWidth` on every audited screen | **Pass:** 0 px on all 44 audits |
| 5b | Touch targets ≥ 44 px | Every visible button, link, input (via its label), summary and option | **Pass:** 0 under 44 px (category pills were 37 px wide, fixed with no-shrink) |
| 5c | WCAG 2.2 AA text contrast, Dawn and Dusk | Computed text colour vs composited background for every visible text node; 4.5:1 normal, 3:1 large | **Pass:** 0 failures. Limitation: text over the hero's soft gradient aura is measured against the solid layer beneath it |
| 5d | Logger and hero behaviour | Unprotected tile + Save log → EC card; Self-harm tile + Save log → crisis card first; Calendar "Edit period dates" toggles a day; pill mode shows "Bleed around…" with the fertile-off note | **Pass** |
| 5e | Wrong PIN feedback | PIN 1111 | **Pass:** shake plus calm retry message |
| — | Under 2 s cold start and 60 fps on a 3 GB Android phone; under 40 MB binary | Needs the native build on a device lab | **Not yet testable.** Gate for the MVP build |

---

## 7. Milestone 3 (v2.5)

### 7.1 Ask Laine: guided offline chat
- Opens with a context-aware greeting ("Hi — you're on Cycle Day 13. Everything here stays on your phone.") and 11 quick-start chips: late period, missed pill, today's body, pain or bleeding with sex, PMS vs PMDD, heavy bleeding or clots, emergency contraception (PH), irregular cycles and PCOS, first periods, pregnancy and postpartum, perimenopause.
- Six multi-step decision trees (late period, missed pill, heavy bleeding/clots, pain or bleeding with sex, mood/PMS vs PMDD, first periods) end in calm guidance plus action chips ("Open Doctor Report", "Ask another topic", "Log flow now").
- Emergency contraception copy states that dedicated levonorgestrel EC pills are not registered in the Philippines and never gives dosing.
- Free text in English or Taglish: crisis phrases (English and Filipino, including "magpakamatay" and "saktan ang sarili") always return the NCMH crisis card first (1553, 0919 057 1553, 0917 899 8727, 911) with dialer buttons. Other questions use whole-word, stopword-filtered retrieval weighted by word rarity, and offer the matching guided flow.
- Library: 47 Grade-6 articles across all 13 branches (cycle basics, puberty, bleeding and flow, pain, mood and PMDD, sex and intimacy, contraception, STIs and vaginal health, fertility, pregnancy, postpartum, conditions, perimenopause and menopause), tagged with English and Filipino keywords (regla, mens, delay, buntis, pills, masakit, puson, discharge). Every article shows "Draft · Pending OB-GYN review" and "Does not diagnose".

### 7.2 Reminders, biometrics, disguise, backup
- **Reminders:** daily pill or medicine (chosen time), period coming soon (09:00, 2 days before the predicted window, only while forecasting), and an optional daily check-in. Stored in Drift (schema v2), scheduled with AlarmManager, rescheduled after reboot. POST_NOTIFICATIONS is requested only when a reminder is turned on. With neutral notifications on (default) every reminder reads "Reminder / Check your notes"; the lock screen always shows that neutral version.
- **Biometric unlock (real vault only):** the real database key is wrapped by an Android Keystore AES-GCM key that requires a strong biometric and is invalidated when new biometrics are enrolled. The PIN keypad stays on screen, so the decoy PIN is always one tap away and nothing reveals whether a decoy exists.
- **Disguise:** two permanent launcher aliases, `.MainActivityDefault` ("Laine") and `.MainActivityDisguised` ("Notes"), swapped with PackageManager; in-app lock and header branding switch to "Notes".
- **Encrypted backup (.laine):** a 12-word phrase (128-bit entropy plus 4-bit checksum, BIP-39 English word list) generated on the phone; key from PBKDF2-HMAC-SHA256 with 210,000 iterations; AES-256-GCM with the magic, length and header bound as associated data. Header (format version 1) records the KDF, iterations, salt, cipher and nonce. A wrong phrase or any changed byte fails before any data is touched; a valid restore replaces the real vault in one transaction and recalculates predictions. Decoy data is never included.

### 7.3 Isolated in-app updater and honest privacy monitor
- `AppUpdater.kt` is the only networking code (CI fails the build if network APIs or non-GitHub URLs appear anywhere else). It may only reach `github.com`, `objects.githubusercontent.com` and `release-assets.githubusercontent.com` over HTTPS, checking every redirect hop.
- It fetches `releases/latest/download/update-manifest.json` (versionName, versionCode, apkUrl, sha256, sizeBytes, notes), offers the update only when the remote versionCode is higher, streams the APK to `cacheDir/updates/` with live progress and Cancel, rejects and deletes it on any SHA-256 or size mismatch, and hands it to Android's installer through a FileProvider. Auto-check is optional, at most every 12 hours after unlock, and silent offline.
- Live privacy monitor: Health data sent online: Never (0 bytes) · Network scope: GitHub Releases updater only · Encrypted database: On · chacha20 · Trackers, ads or analytics: None · Cloud backup of app data: Off.
- Permissions are allowlisted in CI: INTERNET and REQUEST_INSTALL_PACKAGES (updater only), POST_NOTIFICATIONS and RECEIVE_BOOT_COMPLETED (reminders), and USE_BIOMETRIC / USE_FINGERPRINT (from androidx.biometric).

### 7.4 Releases
- Release APKs are signed with the project's upload key from CI secrets (falling back to debug signing only when no key is configured; debug-signed builds are never published). Each push to main builds with `--build-number` set to the run number, then updates the live "latest" GitHub Release with `Laine-arm64-v8a.apk`, `update-manifest.json` and `SHA256SUMS.txt`, and verifies the live download against the manifest checksum.

### 7.5 M2 real-device QA fixes
- You → Discretion: clear 12 px separation, full-width outlined "Lock now" pill with a drawn padlock; tested at 360, 390 and 412 px with 1.2x text.
- Logger icons: Light, Medium and Heavy are outlined, half-filled and solid drops; Flooding is a drop over waves; calmer Cramps and Bloating glyphs.
- Bottom bar: Today uses a sun icon, distinct from Calendar.
- No hearts anywhere: "Intimacy & Connection" and the "Connected" tile use interlocking rings.

---

## 8. Milestone 4 (v2.6)

### 8.1 Live zero-knowledge Partner Mode
- **Pairing:** "Link your partner" shows a 6-digit code (valid 10 minutes, single use) and a Share invite button. The relay stores only SHA-256 of the code and a handshake sealed with a key derived from the code (PBKDF2-HMAC-SHA256, 150,000 iterations, AES-256-GCM). It is deleted on claim, on expiry, or after 5 failed claims. The partner receives the room id and the 256-bit room key; the write token stays on her phone, so only she can update or erase the room.
- **Sync:** each change re-encrypts one payload with AES-256-GCM (random 96-bit nonce, room id bound as associated data) and pushes it through native `PartnerRelay.kt`. Offline changes are queued in Drift (`partner_links.dirty`) and pushed when the connection returns. Room secrets live in Keystore-backed secure storage, never in the database or a backup.
- **Relay:** `supabase/partner_relay.sql` (two tables with RLS on and no policies, five SECURITY DEFINER RPCs). The server never sees a date, symptom, mood or name. Honest limit: during the 10-minute pairing window, whoever operates the database could try all 1,000,000 codes against the handshake, which is why each person runs their own Supabase project.
- **Network isolation:** `PartnerRelay.kt` reaches only the host set at build time (`LAINE_RELAY_URL`), over HTTPS, without redirects, and only after she links a partner. CI allows network APIs only in `AppUpdater.kt` and `PartnerRelay.kt`. Without relay secrets the app builds with sync off and "Preview Partner View" shows exactly what a partner would see, locally.
- **Her controls:** scopes for phase and countdown, mood and energy, comfort signals (on by default), pregnancy week (Pregnancy mode) and fertile window (off by default). The payload is an allowlist: private notes, intimacy entries, self-harm logs, mood scores, discharge, tests and anything in the decoy vault can never be serialized. Partner Mode is unavailable in First periods mode. "Disconnect & wipe" erases the server copy and local keys (retried later if offline).
- **Care Signals:** Extra hugs please, Craving comfort food, Cramps kicking in, Low battery — quiet time, Feeling great today; one tap on Today, synced immediately.
- **Laine for Partners:** live hero arc with her phase and countdown (or pregnancy week and a Philippine size comparison), the Care Signal banner, "Why she might feel this way today", 3 support ideas as a personal checklist, a 2-week "Coming up next" with an optional discreet reminder, and 4 swipeable guides. Works offline from the last update.

### 8.2 Laine Check-In
After "Save log" (when something meaningful was logged), and from "Today's check-in" under the hero: why she might feel this way (phase × symptoms, prolonged bleeding, egg-white discharge…), her own pattern from on-device history ("headaches show up 3.8x more often for you in the days before your period"), two practical tips, and "Worth checking with a doctor" for red flags, with crisis help always first and report items confirmed. Deterministic, pure Dart (`lib/engine/log_feedback.dart`), never names a condition as hers. Footer: "Based on your logs & cycle science · Not a medical diagnosis".

### 8.3 Ask Laine
Every article and guided answer is a 1–2 sentence bottom line plus 2–3 bullets, 35–65 words. Replies type in word by word (about 16 ms per word, at most 800 ms) with a cursor only while typing; one bounded controller run, tap to finish, instant under reduced motion and always instant for crisis help. 4–5 starter chips are picked for today (for example "Period lasting over 7 days" first), with a compact "More topics" strip; answered choices collapse.

### 8.4 Visual guides
"See your cycle" (lining, follicle and egg, estrogen and progesterone curves; Pill and Teen variants) and "How baby looks now" (weeks 4–40 with poppy seed → calamansi → rambutan → mango → papaya → watermelon). Pure CustomPainter. They animate only after Play (one finite run of 7 or 8 seconds) or while scrubbing, and Play is hidden under reduced motion.

### 8.5 Switch from Flo, first run and You
- **Switch from Flo:** quick-tap past period starts (12 months, usual length 4/5/6), or Flo's JSON/TXT export (guide, "Copy request message", Android file picker). The parser follows the layout independent open-source importers agree on, counts what it cannot read, shows a preview ("0 bytes sent online"), and saves in one transaction where Laine's own entries always win.
- **First run:** welcome and privacy promise → "Track my cycle / health" or "I'm a partner" → life stage → history → PIN (decoy and fingerprint optional). Choices are applied once the vault exists.
- **You:** four rows (My Health & Life Stage; Partner Mode & Reminders; Privacy, Vault & Disguise; Switch from Flo, Backup & Updates). Every sheet and sub-screen closes the moment the vault locks.
- **Polish:** haptics on PIN keys, logger tiles, calendar taps, scrub ticks and save; "Logged today" chips; prolonged-bleed copy on Day 8+; no fertile underline on bleeding days; "—" and "Learning" with fewer than 2 cycles; simpler report actions.

## 9. Milestone 5 (v2.7)

### 9.1 Fixes
- **Hero:** the text sits in a box of 216 × 96 grid units at (52, 100) on the 320-unit arc grid, wraps onto two centered lines ("Period around / Jan 15") and scales down with FittedBox. Its top corners are 123.5 units from the arc center, inside the marker's inner edge (129.25), so the dot never touches the text at 360, 390 or 412 px (tested).
- **Date sync:** alerts and "Logged" chips follow the selected day; the Calendar opens on the selected month; a "Back to Today" pill appears off today. When days since the last period exceed max(45, 1.6 × typical), Today shows "Long cycle gap · Day X" and "Missed logging a period, or having a late cycle?", never an old window as upcoming; Partner Mode shares no phase then.
- **Polish:** Honey Apricot active Mood tiles (#F2B880 Dawn, #EBA77A Dusk) with Espresso Plum icons; borderless Silk Rosewood switches; real partner milestones in "Coming up next"; reader sheets for partner guides; a tappable Life Stage pill; smooth Catmull-Rom hormone curves (estrogen with two peaks, progesterone one bell).

### 9.2 3D keyframe scrubber
Six 640 × 640 WebP renders (q82, about 20 KB each) in `assets/visuals/cycle/`. `AnatomicalScrubber` cross-fades the two nearest frames with Opacity, adds at most a 2% breathing scale, a rounded frame and a radial vignette, precaches only the current and adjacent frames, and moves only with the slider or a finite Play run (none under reduced motion). Tappable pins give one sentence per frame. Today shows a "See inside your cycle · Day X" teaser. Pregnancy uses the same engine once `w04 … w40.webp` are added (see `assets/visuals/README.md`); until then a curled silhouette is painted.

### 9.3 v0.5.1: quick-tap fix and UI/UX laws
- **Quick-tap periods:** a lone tap is a first day filled to her usual length (4–7 days). Taps within 10 days of a first day, or on the next day, belong to the same period and set its exact length. So taps on the 1st–4th save one 4-day period; before, each tap was its own 5-day period and the union showed the 1st–8th. The calendar previews every day that will be saved, a summary line lists the periods, and gentle warnings flag starts under 18 days apart or periods over 8 days. Future taps are ignored and nothing is filled past today.
- **Import hardening:** Flo records that start less than 8 days apart, or that begin during or the day after another, are joined into one period (`split_period_joined`), so no import can invent an impossible cycle.
- **Pinned actions:** Save, Done, Continue, Share PDF, Save PDF, Restore and See my result sit in a bottom action bar (SafeArea, top hairline) under scrolling content, in the Flo wizard, pattern check, report, check-in, weight and restore sheets and every onboarding step. Tests check them at 360 × 740 and 390 × 844.
- **Feedback:** buttons, chips, cards and switches give a selection haptic and a 0.97–0.985 press scale within one frame; chips are at least 48 dp tall.
- **Brand:** a Silk Rosewood crescent with a champagne silk ribbon, shared by the in-app LaineMark, the adaptive launcher icon (with an Android 13 monochrome layer) and the launch splash. The disguised "Notes" icon is unchanged.
- **Companion:** a layered vector moon-sprite (calm, happy, caring, curious) on the welcome screen, in Ask Laine and in the Check-In. It fades in once and then stays still.

### 9.4 Flo gaps closed
- **Daily Insight Stories:** 3–4 decks for her phase, recent symptoms and life stage, at the top of "My daily insights". Full-screen viewer with segmented progress, left/right tap zones, a 200 ms fade, no auto-advance or loops, and "Ask Laine more" on the last slide.
- **Guided Symptom Pattern Check:** PCOS-type, endometriosis-type, PMDD-type and heavy bleeding/low iron checks (5–6 questions each), pre-filled from her logs with the reason shown. The result says "Patterns worth discussing with an OB-GYN", never "you have X", and its questions go into the OB-GYN report. From Insights and Ask Laine.
- **Pregnancy:** contraction timer (from week 34, or turned on earlier) with durations, start-to-start intervals and 5-1-1 guidance, saved in the vault; weight log on Today and in the report. You → Health offers "Baby was born" (After birth) and "Pregnancy ended / loss".
- **Loss support:** leaves pregnancy mode at once, hides all baby content, pauses period reminders and partner sharing until her first period, and shows a gentle "Recovery" hero plus grief and recovery guidance with NCMH and emergency numbers for 12 weeks.
- **Custom tags:** created in the logger (My tags), stored in the vault (schema v4, backup schema 3) and logged as `tag:<name>`, so they count in Insights pattern lift like any symptom.

## 10. Milestone 6 (v2.8)

### 10.1 Identity and companion
- **Logo:** a single cycle ring with a marker riding on it (the Today "you are here" dot), in Silk Rosewood. Used by the in-app LaineMark, the adaptive launcher icon (with monochrome layer) and the splash. The disguised "Notes" icon is unchanged. The logo is separate from the companion.
- **Companion:** a small pearl-pink robot with a dark visor, glowing digital eyes and a digital mouth (`lib/ui/bot/`). The states are idle, happy, excited, thinking, listening, speaking and concerned, and every pose value eases toward its target, so changes are smooth.
  - **Idle life:** breathing, floating, natural blinks every 2.5 to 6 seconds (sometimes doubled) and small glances.
  - **Battery:** one ticker runs only while it is busy, or for 8 seconds after it appears or is tapped. Then it rests and stops ticking. Hidden routes mute it, reduced motion shows a still pose, and painting is gradients only, with no blur.
- **Talking mouth:** Ask Laine has no audio, so the mouth follows the exact word-by-word reveal of each reply. Open vowels open it, lip consonants close it, and gaps between words rest it (`SpeechTrack`). This is tied to the text timeline, not a loop. If audio output is ever added, the same `BotController.speak` input can take amplitude.
- **Context:**
  - Ask Laine: listens while she types, thinks for a short beat (none for crisis help), speaks the answer, and looks concerned after urgent or crisis replies.
  - Check-In: concerned when there are alerts. Welcome screen: happy.
  - Today: a companion card with a phase-aware line ("Go easy today. Need cramp tips?").

### 10.2 Ask Laine and the library
- **Filipino and Taglish:** phrase and word maps (for example "masakit ang puson", "malakas ang regla", "may lumalabas") are added to the English query before ranking. Taglish questions get Filipino lead-ins. Articles stay in English until translated and reviewed.
- **Content quality** (`docs/CONTENT_REVIEW.md`):
  - Each article records its sources (WHO, NHS, ACOG, AAFP, FIGO), the month they were checked, and a review state: needs sources, sources linked, or clinically reviewed.
  - The app shows the honest state, for example "Sources checked Dec 2026 · Not yet reviewed by an OB-GYN". 39 articles have sources and 8 are queued. None claims OB-GYN review.
  - PCOS is updated to its 2026 name, PMOS.
- **Library:** search (English or Taglish), category filters, saved articles, reading progress (opened, then read at the end), related articles, and source links you can copy. Bookmarks and progress are stored in the vault (schema v5) and in encrypted backups (backup schema 4).

### 10.3 Transparency and insights
- "How Laine calculated this" adds "Why the estimate moves" (adapted for teens and perimenopause) and a "not birth control" card. The calendar notes that fertile days are estimates, not birth control. Long gaps in perimenopause say longer gaps are common, rather than "late".
- Insights add Cycle to cycle (last cycle and period against her usual, and variation after 3 cycles) and an evidence line under patterns: logged days, cycles, and "what tends to happen together, not what causes it".

### 10.4 Security
- Android 13+ hides Laine from recent-apps thumbnails. A full review and threat model is in `docs/SECURITY_REVIEW.md`, and a competitor snapshot is in `docs/COMPETITOR_ANALYSIS.md`.

## 11. v0.7.0 (v2.9)

### 11.1 Symptom system
- **Details per symptom (optional):** severity (mild, moderate, severe), time of day (morning, afternoon, evening, night, all day) and a private note of up to 140 characters. A chip strip under Symptoms in the logger opens the details sheet; "Remove this symptom" unticks it and drops its details.
- **Storage:** `symptom_entries` gains `time_of_day` and `note` (schema v6). The migration only adds nullable columns, so existing rows, codes, days and v5 severities are kept. A test on the real encrypted database turns a v6 file back into v5, reopens it and checks every row.
- **History:** Insights › Symptom history lists every logged symptom (searchable, most frequent first). Each symptom shows days logged, episodes (consecutive days, worst severity, ongoing), severity split, usual time (only when it is most of the rated days) and "this cycle vs last cycle vs your usual", which appears only after 2 full cycles.
- **Calendar:** symptom chips show severity and time ("Cramps · Severe · night"). The day panel has one status line that keeps facts and estimates apart ("Cycle day 3 · Period logged", "Likely fertile (estimate)").
- **Condition diaries:** PMOS (PCOS), endometriosis, fibroids, PMDD and perimenopause each add a short list of relevant symptoms in the logger, only when she has turned that condition on (perimenopause also follows the life stage). 74 symptoms in total, each with a one-line description.

### 11.2 Companion (final identity)
- A small floating robot: warm cream body, rosewood ear pods, a dark visor with glowing pink eyes and a digital mouth. Simplified below 44 px (no arms or fine lines) so it reads at icon size.
- **Nine states:** idle, happy (small bounce), curious (head tilt), thinking (eyes up, dots), listening (leans in), speaking, caring (soft eyes, blush), concerned (slanted lids) and sleeping (closed eyes, dim glow, two static "z" strokes; no blinking). Three short reactions sit on top: cheer, nod and greet.
- **Separation:** `BotController` (conversation side) knows nothing about drawing; `targetPose` is a pure function; `LaineBotPainter` only paints. Every change blends from the current pose, so any state can interrupt any other (tested).
- **Mouth:** follows the displayed text only: openness, roundness (o, u) and width (e, i) from the word-by-word reveal. There is no audio, and nothing simulates audio.
- **Context:** greets once when Today opens, rests at night (11 pm to 5 am), is caring during loss support, cheers after a check-in with no alerts, nods (not bounces) when tapped while caring or concerned. Ask shows the state in words too ("Listening…", "Looking in the library…"). It never jokes and never comments on missed logs.
- **Battery:** unchanged rule: the ticker runs only while busy, reacting, or for 8 seconds after it appears or is touched, then stops (tested). Reduced motion shows a still pose.

### 11.3 Screens
- **Today:** a range strip under the hero makes uncertainty visible (earliest, most likely, latest, also read aloud). The body card shows one sentence with "More about today"; safety copy (doctor, care team, urgent) always shows in full. Quick actions are a two-column grid, so none is cut off. Story labels wrap to two lines.
- **Ask:** suggestion chips sized to their labels; the "More topics" strip fades at the edge to show it scrolls.
- **Library:** browse mode with a featured article ("Start here" or "Continue reading"), topic tiles with progress, and list mode for a topic, search or saved. Each row shows its source organizations or "Sources being added". The reader has an "In short" box, "Good to know" points, sources, review line and related articles.
- **Ask understanding:** misspellings of 5+ letters are read as the nearest library word (1 edit up to 7 letters, 2 from 8; adjacent swaps count as 1) and the reply says how it read them. Filipino affixes and reduplication reduce to known roots ("nagdudugo" → dugo, "sumakit" → sakit). A one- or two-word question that fits two topics equally gets "Which of these do you mean?" Crisis help still comes first.

### 11.4 QA
- A `screens` CI job renders the real screens (Roboto and Material icons loaded) in Dawn and Dusk at 393 dp and publishes them to the `qa/screens` branch. These are **test-engine renders**, not screenshots from a phone. They catch layout, clipping and contrast problems, but they do not replace testing on a real device.

## 12. v0.7.1 (v3.0): hardening and real-device validation

No major features. Fixes come from screenshots taken on a Redmi Note 14 Pro 5G (HyperOS 3)
and from a deeper review. Evidence for each check, and what is still missing, is in
`docs/VALIDATION_v0.7.1.md`.

### 12.1 Fixes from the phone
- **Estimated period days.** When only day 1 of a period is logged, days 2–5 read "Period · Day N (estimated)" with "Still bleeding? Log today's flow", the arc shows a faint estimate instead of a one-day stub, and the calendar says "Period likely, not logged" instead of "Nothing logged". The hero says "Next period around …" so it is not confused with the current one.
- **Ask Laine.** Greetings, thanks, help and goodbye get a friendly reply with topics, not a see-a-doctor message. Vague period questions in English or Taglish ("bakit ganon ang regla ko?") get "Which one?" with late, heavy, cramps, color, irregular and spotting. Crisis help still comes first. Article cards and the reader can show the Filipino draft, labelled as a draft.
- **Layout.** "Cycle day N" never splits across lines; library topic tiles are equal height; the calendar selection is a ring only; the logger's category bar fades at the edge; dates in the week strip and calendar shrink to fit at very large text instead of being cut off.
- **Symptoms.** Long-press any symptom to add severity, time and a note.

### 12.2 Privacy and security
- PIN attempt limits: 5 wrong → 30 s, 10 → 5 min, 15+ → 15 min, kept across restarts.
- Report text is copied as sensitive, so Android hides it from clipboard previews. Text fields turn off keyboard learning.
- Delete everything also removes cached report files and revokes the partner room. Cached reports older than 10 minutes are cleared on start.
- A full privacy notice in You, and `docs/PRIVACY_NOTICE.md`, `docs/PH_DATA_PRIVACY_REVIEW.md`. Both say they need a lawyer's review.

### 12.3 Content
- All 47 articles have sources and were claim-checked (14 sentences changed); every article has a Filipino draft. `docs/OBGYN_REVIEW_PACKET.md` is ready for a clinician. No clinical review has happened.

### 12.4 Integrations
- Wearables are not implemented. `docs/WEARABLE_INTEGRATION_PROPOSAL.md` proposes an optional, read-only, on-device Health Connect import of temperature, pending a decision and a check of what Mi Fitness writes.

---

## Assumptions and verification

- **Citation years.** The brief cites "Li et al. 2023". The paper we rely on is Li, Urteaga, Elhadad et al., *JAMIA* 2022 (arXiv 2021). We cite it that way; tell us if you meant a different 2023 paper.
- **Unverified citations.** The FIGO 24–38-day adult range and the WHO emergency contraception window (up to 5 days) are stated from standard clinical knowledge and must be checked by the medical board before release. No POGS-specific claims are made yet; POGS reviewers sign off local adaptation.
- **Tuning values.** Population prior (29.3 days) is from Bull et al. 2019. The σ₀ values, the 1.6× skip threshold, the confidence cut-offs (5 and 9 days), the PMDD difference of 1.0 and the luteal window of 11–15 days are product tuning values, to be recalibrated on beta data. Calibration target: 80% of actual starts fall inside the 80% range.
- **Emergency contraception in the Philippines.** Dedicated levonorgestrel emergency pills are listed as unavailable in the Philippines (ICEC), after Postinor's registration was revoked in 2001. Re-check FDA Philippines status before launch. The app never gives regimen or dosing advice.
- **Crisis lines.** NCMH Crisis Hotline 1553, 0919-057-1553 (Smart) and 0917-899-8727 (Globe), plus 911. Checked Dec 2026; re-verify every quarter.
- **Colour deviations from the brief.** Silk Rosewood #C9526B is kept for the mark, arc and indicators. Surfaces that carry white text use #B9475F, because #C9526B reaches only 4.3:1 against white. Active sage chips use #2C7A70, and active peach tiles carry dark icons (Section 5.3).
- **"Your body today" tag.** It reads "Cycle science · Offline", not "Medically guided", until the medical board has reviewed the copy.
- **What the prototype is, and isn't.**
  - The prototype is web React, not the Flutter app. It keeps data in memory only; SQLCipher, libsodium and sync are specified here but not implemented in it.
  - The sample library articles are marked "Draft, awaiting OB-GYN review"; no clinician has reviewed them yet.
  - Prototype PINs are 2468 (sample data) and 0000 (decoy).
  - Sample histories are under the ⋯ More menu in the header.
- **Regulatory.** General Wellness positioning still needs a regulatory lawyer's review against the Jan 2026 FDA guidance and FDA Philippines rules, especially for the symptothermal refinement and the emergency contraception card.

### Sources

- Bull JR et al. Real-world menstrual cycle characteristics of more than 600,000 menstrual cycles. npj Digit Med 2019. https://pmc.ncbi.nlm.nih.gov/articles/PMC6710244
- Real-life insights on menstrual cycles and ovulation using big data. Hum Reprod Open 2020. https://pubmed.ncbi.nlm.nih.gov/32328534/
- Findings from a mobile application-based cohort… Fertil Steril 2019. https://pubmed.ncbi.nlm.nih.gov/31272722/
- Li K et al. A predictive model for next cycle start date that accounts for adherence in menstrual self-tracking. https://pmc.ncbi.nlm.nih.gov/articles/PMC8714275
- Duttweiler L et al. SkipTrack. arXiv 2025. https://arxiv.org/abs/2508.05845v1
- ACOG Committee Opinion 651. https://pubmed.ncbi.nlm.nih.gov/26595586/
- ACOG Committee Opinion 785 summary, AAFP 2020. https://www.aafp.org/afp/2020/0515/p633
- Australian Government: perimenopause. https://www.health.gov.au/perimenopause/understanding/perimenopause
- Flo on the App Store (premium features). https://apps.apple.com/app/1038369065
- Clue Plus features. https://helloclue.com/articles/about-clue/introducing-clue-plus
- Natural Cycles FDA authorization. https://www.fda.gov/NewsEvents/Newsroom/PressAnnouncements/ucm616511.htm
- ICEC emergency contraception availability. https://www.ec-ec.org/?p=3843
- Postinor registration history (ABS-CBN). https://www.abs-cbn.com/life/12/07/21/many-pinoys-unaware-of-emergency-contraception-survey
- NCMH Crisis Hotline numbers (Manila Bulletin, Jan 2026). https://mb.com.ph/2026/01/03/doh-nearly-1000-callers-seek-help-from-mental-health-hotline
- FDA General Wellness and CDS updates, Jan 2026 (DLA Piper). https://www.dlapiper.com/en-at/insights/publications/2026/01/fda-updates-its-clinical-decision-support-and-general-wellness-guidances-key-points
