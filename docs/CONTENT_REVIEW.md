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

## Current queue (December 2026)

- 39 articles: `sources-linked`, awaiting OB-GYN review.
- 8 articles: `needs-sources`: `libido`, `consent`, `uti`, `ttc`, `lh`, `test`, `prenatal`,
  `lochia`.

## Not yet done

- No Philippine guidance (POGS, DOH) is cited yet. No POGS clinical practice guideline was
  available to check against during this pass. These should be added during clinical review.
- Articles are in English. Ask Laine understands Filipino and Taglish questions and replies
  with Filipino lead-ins, but full Filipino article translations need a native-speaker
  translator and the same clinical review.
