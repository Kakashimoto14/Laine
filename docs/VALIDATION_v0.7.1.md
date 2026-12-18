# Laine v0.7.1: what has been validated, and how

Written 18 December 2026. **Laine is not production-ready.** It has passed automated and
emulator checks. It has not had clinical review, legal review or an independent security
audit, and physical-device testing so far is one person's screenshots from one phone.

## 1. Automated tests (CI, every push)

| Check | Result |
| --- | --- |
| `flutter analyze` (fails on infos too) | Clean |
| Unit and widget tests | 254 passed on the last green run (`23e67c8`), plus new 200%-text date checks |
| Accessibility guideline matchers: 48 dp tap targets, labelled tap targets, WCAG text contrast | Pass on Today, Calendar, Insights and You, in Dawn and Dusk |
| Large text 130% and 200% on every tab | No layout exceptions |
| Encrypted database: symptom edit, clear, tag delete, no orphan rows; migrations v1→v6 (existing tests) | Pass |
| PIN lockout steps and clock-cap | Pass |
| Library: 47 sourced articles, no false review claim, Filipino drafts labelled as drafts | Pass |
| Build guards: no banned SDKs, network only in the updater and partner relay, permission allowlist, APK under 40 MB | Pass (arm64 APK 23.1 MB) |

These test code in a test engine with a test font. They do not prove how it looks or feels on
a phone.

## 2. Rendered screens (CI, test engine)

20+ screens rendered to images on every push and inspected by eye, including Today at 130%
and 200% text. Inspection at 200% found the week-strip dates cut to "1" (now fixed, with a
test). Renders use the test engine's fonts, not HyperOS fonts.

## 3. Emulator (CI, Android 14 x86_64, release APK)

| Measurement | Result |
| --- | --- |
| Cold start, 3 runs | 2476, 1984, 1164 ms (first run includes one-time setup) |
| Memory after launch (total PSS) | about 74 MB |
| Launch in airplane mode | Starts (643 ms); no crash |
| Launch at 130% font scale | Starts; welcome screen lays out without clipping |
| Crashes in logcat | None |
| Accessibility tree from `uiautomator` | 15 nodes, 0 clickable. **Not meaningful:** Flutter only builds its full accessibility tree when a screen reader is on. TalkBack testing has not been done |

An emulator is not a phone: no HyperOS, no real Keystore hardware, no OEM battery rules.

## 4. Physical device

| Device | Evidence | Done by |
| --- | --- | --- |
| Redmi Note 14 Pro 5G, HyperOS 3 | 5 screenshots of v0.7.0 (Today, Calendar, Logger, Ask, Library) | Owner |

Every defect visible in those screenshots was fixed in v0.7.1. **v0.7.1 itself has not been
run on a real phone yet.** Still to test by hand on the Redmi:

- Install over v0.7.0; data and PIN survive the update.
- TalkBack: move through Today, the logger and the lock screen.
- Phone font size at its largest; Dusk theme; "Remove animations" on.
- Wrong PIN 5 times shows the 30-second wait; the wait survives closing the app.
- Copy a report, then check the HyperOS clipboard preview hides it.
- Partner Mode pairing between two phones; Delete everything ends the partner's access.
- A day of normal use: battery use in Settings › Battery.

## 5. Clinical review

**None.** All 47 articles have sources and were claim-checked by the developer, who is not a
clinician. `docs/OBGYN_REVIEW_PACKET.md` is ready for a licensed OB-GYN, with 15 specific
questions. The Filipino drafts also need a native-speaking clinician. No reviewer has been
engaged, and the app does not claim one.

## 6. Legal review

**None.** `docs/PRIVACY_NOTICE.md` and `docs/PH_DATA_PRIVACY_REVIEW.md` map Laine against the
Data Privacy Act of 2012 and NPC guidance and list questions for a lawyer. They are not legal
advice. Before public release: name the data controller and contact, confirm whether NPC
registration applies, put a processing agreement in place for the relay, and have counsel
sign off.

## 7. Security

Technically verified by the developer (code reading, tests and CI guards): database
encryption at rest with a Keystore-held key; PIN lockout; no keyboard learning; sensitive
clipboard; cache cleanup; Delete everything also removes the partner room; network limited
to two files. **Not independently audited.** Known open weaknesses, documented in
`SECURITY_REVIEW.md`:

1. The partner relay operator could brute-force a 6-digit pairing code.
2. The PIN gates the app but does not encrypt the database key.

An independent audit should cover the vault, the backup format, Partner Mode cryptography and
the relay's database functions.

## Release gate

Before calling Laine production-ready, all of these need to be true:

- [x] CI green: analyze, tests, guards, renders, emulator
- [ ] v0.7.1 tested on the Redmi with the checklist above
- [ ] At least one more phone (another brand, older Android)
- [ ] OB-GYN review of the library, and Filipino review
- [ ] Lawyer review of the privacy notice and DPA position
- [ ] Independent security assessment, and the pairing weakness fixed
