# Laine vs Flo, Clue, Stardust and Natural Cycles (December 2026, re-checked for v0.7.0)

Based on public app-store listings, privacy reviews and news coverage checked in December 2026.
Competitor features change often. Treat this as a snapshot, not a feature audit of their apps.

## Where they stand

| | Flo | Clue | Stardust | Natural Cycles | **Laine** |
| --- | --- | --- | --- | --- | --- |
| Business model | Freemium; many features in Premium | Freemium (Clue Plus); some analysis is paid | Freemium | Paid; FDA-cleared birth control | **Free, no ads, no paywall** |
| Where health data lives | Cloud account; optional Anonymous Mode | Cloud (EU, GDPR) | Cloud; Mozilla found data shared with an analytics firm (2026) | Cloud account | **Encrypted on the phone only** |
| Third-party SDKs | Advertising partners named in its 2026 policy | Not covered in this snapshot | Ad-measurement tools named (2026) | Not covered in this snapshot | **None (CI-enforced)** |
| Offline | Partly | Partly | Partly | Needs an account | **Fully offline** |
| Prediction transparency | AI-based, little shown | Shows cycle analysis | Astrology framing | Medical-device algorithm (temperature) | **Shows window, confidence, cycles used, reasons, and why it moves** |
| Contraception claim | None | Conceive mode only; not for contraception | None | Yes (FDA-cleared, 93% typical use) | **No. Says plainly it is not birth control** |
| AI assistant | 24/7 Health Assistant (cloud) | Not covered in this snapshot | AI features | Not covered in this snapshot | **Offline Ask Laine with sources and review status; never diagnoses** |
| Partner sharing | Flo for Partners | Not covered in this snapshot | Friend compatibility | Partner view | **End-to-end-encrypted Partner Mode with scopes** |
| Filipino / Taglish | No | No | No | No | **Understands Taglish questions** |
| Library | Large, expert-written | 300+ guides | Light | Fertility-focused | 47 short articles, 39 with sources; OB-GYN review pending |

## Where Laine is weaker

1. **Library depth.** 47 articles against Clue's 300+ and Flo's large library. None has been
   clinically reviewed yet.
2. **Wearables and temperature.** Clue and Natural Cycles sync wearables. Laine logs BBT
   by hand.
3. **Community.** Flo has anonymous community forums. Laine has none, which is a deliberate
   privacy choice.
4. **Filipino content.** Ask Laine understands Taglish, but the articles are English.

## What v0.6.0 changes because of this

- **Trustworthy library.** Every article shows its sources and an honest review line. Bookmarks
  and reading progress. Search in English or Taglish. Related articles. PCOS updated to its
  2026 name, PMOS.
- **The companion.** An expressive, battery-aware robot whose mouth follows Ask Laine's words.
  No other app here pairs an assistant persona with a fully offline engine.
- **Transparency.** A "Why the estimate moves" card. A "not birth control" note wherever
  fertile days appear. Gentler long-gap wording in perimenopause.
- **Insights with evidence.** A cycle-to-cycle comparison, a "based on N cycles" line, and a
  plain correlation-is-not-causation note on patterns.
- **Taglish Ask.** Filipino phrases are mapped to the right topics, with Filipino lead-ins.

## Re-check for v0.7.0 (18 December 2026)

New since the v0.6.0 snapshot, from public sources:

- **Flo** launched a four-tool perimenopause suite for Premium users in May 2026
  ([Flo newsroom](https://flo.health/newsroom/the-perimenopause-conversation-has-arrived-but-clarity-has-not-flo-health-aims-to-change-that)),
  announced a multiyear partnership with Google Health on wearables and AI guidance
  ([Flo newsroom](https://flo.health/newsroom/flo-health-and-google-health-join-forces-to-put-women-s-health-at-the-center-of-wearable-tracking-and-personalized-coaching)),
  is adding clinician access through its Elektra Health acquisition
  ([MobiHealthNews](https://www.mobihealthnews.com/news/flo-health-acquires-elektra-health-expand-telemedicine)),
  and on 8 Dec 2026 shipped a year-in-review with a mascot character
  ([Flo newsroom](https://flo.health/newsroom/flo-health-releases-your-year-in-flo-giving-users-a-personal-look-back-at-2026)).
  App Store reviews keep complaining that basic features moved behind Premium
  ([App Store](https://apps.apple.com/app/1038369065)). The 2016–2019 data-sharing class action
  ended in 2025 with Flo paying $8M and Google $48M, without admitting liability
  ([Malwarebytes](https://www.malwarebytes.com/fr/blog/news/2025/09/google-and-flo-to-pay-56-million-after-misusing-users-health-data)).
- **Clue** now syncs Oura, WHOOP and Fitbit for temperature, sleep and heart rate, and lists
  300+ expert guides ([Google Play](https://play.google.com/store/apps/details?id=com.clue.android)).
  Mozilla's 2026 review rates its privacy defaults as trustworthy
  ([Mozilla Foundation](https://www.mozillafoundation.org/en/nothing-personal/clue-period-tracker-app-privacy-review/)).
  Some reviews say parts of the rebuilt app need a connection
  ([App Store](https://apps.apple.com/ua/app/id657189652)).

What this means for Laine:

- Flo's perimenopause tools and clinician access are paid and cloud-based. Laine's
  perimenopause diary, symptom history and Doctor Report stay free and offline.
- Wearable sync is now table stakes at Clue and Flo. Laine still has none; an on-device Health
  Connect import is the most valuable gap to close next.
- A mascot is no longer unique (Flo's year-in-review character). Laine's companion is a
  standing part of the app, with states tied to what she is doing, not a seasonal feature.

## What v0.7.0 adds

- **Symptom detail.** Severity, time of day and a private note per symptom; a symptom history
  with episodes, severity split and "this cycle vs your usual".
- **Condition diaries** in the logger for PMOS (PCOS), endometriosis, fibroids, PMDD and
  perimenopause, shown only when she turns the condition on.
- **Ask Laine** reads misspellings (and says how it read them), Filipino verb forms
  ("nagdudugo", "sumakit"), and asks "which one?" when a short question fits two topics.
- **Library** browse with a featured article, topic tiles and a calmer reader; five articles
  re-sourced (FDA, WHO, NHS, CDC, Cleveland Clinic), and tampon guidance corrected to FDA wording.

## Next opportunities (not in v0.7.0)

- Clinical review of the library with a POGS-affiliated OB-GYN, then Filipino translations.
- Optional import of temperature from Health Connect, still on-device.
- 6-digit PINs.
- Filipino article translations, after clinical review of the English.
