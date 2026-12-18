# Laine health library: content review workflow

The library (`assets/ask/library.json`) has 47 short articles in 13 categories. Each one
records its sources and review state, and the app shows that state under every article.
**No article has been reviewed by an OB-GYN yet.** The app never claims otherwise.

## Fields per article

| Field | Meaning |
| --- | --- |
| `id`, `branch`, `title`, `tags` | Identity, one of 13 categories, search words (English and Filipino) |
| `answer`, `points`, `body` | Bottom line first, 2–3 points, and the full text for search and the PDF |
| `sources` | `{org, title, url?}` for each page or paper that was actually consulted |
| `checked` | Month the sources were last checked (`YYYY-MM`) |
| `review` | `needs-sources` · `sources-linked` · `clinically-reviewed` |
| `reviewer` | Clinician name and credential. Only set after a real, documented review |

## States

1. **needs-sources**. Written in plain language but with no source attached yet. The app shows
   "Sources being added · Not yet reviewed by an OB-GYN".
2. **sources-linked**. The topic is covered by the linked WHO, NHS, ACOG, AAFP or FIGO material,
   and the links were checked in the `checked` month. The app shows "Sources checked Dec 2026 ·
   Not yet reviewed by an OB-GYN". This is not a clinical sign-off.
3. **clinically-reviewed**. A licensed OB-GYN (for the Philippines, ideally a POGS fellow) read
   the article against the sources and local practice, made corrections, and agreed to be named.
   Record `reviewer` and a new `checked` month. Only then does the app say "Reviewed by …".

## Review steps

1. Export the review queue: every article whose `review` is not `clinically-reviewed`.
2. For each article, the reviewer checks:
   - each claim against the listed sources;
   - that warning thresholds match current guidance;
   - Philippine specifics: emergency contraception availability, DOH and PhilHealth services,
     NCMH 1553;
   - that the wording never diagnoses.
3. Edit the article, then set `review`, `reviewer` and `checked`. Bump the library `version`.
4. Run the tests. `m6_test.dart` fails if an article claims clinical review without a reviewer,
   or if a source has an empty organization or title.
5. Re-check sources every 12 months, or whenever guidance changes. In 2026, for example, PCOS
   was renamed PMOS, and the `pcos` article was updated.

## v0.7.0 source pass (18 December 2026)

Five articles had sources that only partly supported them. Each was re-checked against the
page itself and re-sourced:

| Article | Before | After |
| --- | --- | --- |
| `products` | ACOG CO 651 only | + FDA, *The Facts on Tampons and Tampon Safety*. Text corrected to FDA wording: change tampons every 4 to 8 hours, never more than 8. The unsourced "pads every 4–6 hours" and "cup every 12 hours" lines were replaced by "when they feel full" and "as its instructions say". |
| `lowmood` | AAFP PMS/PMDD | WHO, *Depressive disorder (depression)* fact sheet |
| `pelvic` | AAFP dysmenorrhea + WHO endometriosis | NHS, *Ovulation pain* + WHO endometriosis |
| `pregwarn` | NHS baby movements only | + CDC, *Urgent Maternal Warning Signs* (covers every sign listed) |
| `color` | NHS vaginal discharge only | + Cleveland Clinic, *What does the color of your period mean?* |

Library file version 5.

## v0.7.1 source and claim pass (18 December 2026)

The 8 articles that had no sources (`libido`, `consent`, `uti`, `ttc`, `lh`, `test`,
`prenatal`, `lochia`) now have them, and all 47 were re-checked claim by claim.

**How claims were checked.** For each sentence, the developer found the statement in the
linked page (from the page text or its search-indexed excerpt) or changed the sentence until
it matched. This is a consistency check by a non-clinician. It is not clinical review.

Sentences changed because the source did not support them:

| Article | Change |
| --- | --- |
| `kicks` | Removed "count kicks". NHS: no set number; know your baby's pattern; first felt 16–24 weeks |
| `test` | Removed "use first-morning urine", which the linked NHS page does not ask for |
| `first` | "Change pads every 4–6 hours" → "when they feel full"; added "see a doctor if no period by 15" |
| `late` | Rewritten around NHS *Missed or late periods* |
| `cramps` | "Heat for 15–20 minutes" → "a heat pad or hot water bottle" |
| `lowmood` | Added the NCMH mobile line 0917 899 8727 alongside 1553 |
| `postcoital` | "See a doctor even if it is light" (NHS) |
| `libido` | Removed the claim that desire peaks at ovulation |
| `consent` | 911 takes VAWC calls (DILG); barangay VAW desk (PCW) |
| `ttc` | See a doctor after 12 months, or 6 if 35 or older (NHS, CDC) |
| `lh` | Ovulation 24–36 hours after the LH surge (MedlinePlus); kit timing |
| `lochia` | Up to 6 weeks; pads not tampons until the postnatal check |
| `ppreturn` | Periods 5–6 weeks if not exclusively breastfeeding; pregnancy possible from 3 weeks; contraception within 21 days |
| `menopause` | Usual age 45–55 |

Library file version 6. `test/m71_test.dart` now fails if any article loses its sources or
check date, claims clinical review, or has a Filipino draft that is missing, not labelled as
a draft, or has a different number of points from the English.

## Filipino drafts

Every article has a `tl` block: `{title, answer, points, status}`. All are `status: draft`.
The app shows them only when the reader picks Filipino (or asks in Filipino) and labels each
one "Draft translation · not yet clinically reviewed". Medical terms keep the word Filipino
readers meet at clinics (for example *regla*, *napkin*, *IUD*, *pills*, *OB-GYN*) rather than
coined translations. A draft becomes `reviewed` only after a native-speaking clinician signs
it off in the review packet.

## OB-GYN review packet

`python3 tool/review_packet.py` writes `docs/OBGYN_REVIEW_PACKET.md`: each pending article
with its English text, Filipino draft, sources, a specific reviewer question where one is
needed (15 articles), and blank decision and sign-off fields. No reviewer has been engaged.
Nothing in the app or these documents names or implies one.

## Current queue (December 2026)

- 47 articles: `sources-linked`, awaiting OB-GYN review.
- 0 articles: `needs-sources`.
- 47 Filipino drafts awaiting a native-speaking clinician.

## Not yet done

- No Philippine guidance (POGS, DOH) is cited yet. No POGS clinical practice guideline was
  available to check against during this pass. These should be added during clinical review.
- Philippine-specific sources are limited to DILG, PCW, the NCMH (via WHO Philippines),
  APCEC, RA 10354 and one news article. DOH and POGS sources should replace or join these
  during clinical review.
