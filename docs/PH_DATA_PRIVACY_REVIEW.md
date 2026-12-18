# Laine and the Philippine Data Privacy Act: requirements review

Prepared 18 December 2026 for v0.7.1. **This is not legal advice.** It maps public NPC
requirements to what Laine's code does, so a Philippine data-privacy lawyer can review it
quickly. Every "Laine does" statement below was checked against the code in this repository.

## 1. What kind of data Laine handles

- Menstrual, sexual-activity, pregnancy, symptom and mood logs are **sensitive personal
  information**: RA 10173 Section 3(l) covers information about an individual's health and
  sexual life. Processing sensitive personal information is prohibited except in the cases in
  Section 13, the first of which is the data subject's specific consent.
  Source: [RA 10173 (NPC)](https://www.privacy.gov.ph/data-privacy-act/),
  [IRR as amended (NPC)](https://privacy.gov.ph/wp-content/uploads/2023/06/IRR_RA-10173-as-amended.pdf).

## 2. Who is the controller, and for what

This is the main open legal question.

| Processing | Where it happens | Developer's likely role (to confirm) |
| --- | --- | --- |
| Logging, predictions, library, reports | Only on her phone; the developer never receives it | Probably not processing by the developer at all. Confirm with counsel. |
| Encrypted backups (.laine) | Created on the phone, stored wherever she saves them | Same as above |
| Update checks | Phone ↔ GitHub Releases | GitHub receives IP address and user agent; no health data |
| Partner Mode relay | Phone ↔ Supabase project run by the developer | **Likely a personal information controller**, with Supabase as processor. The relay holds hashes, random IDs, AES-256-GCM ciphertext, timestamps and sees IP addresses. |

Even though relay contents are encrypted, the fact that a person uses a period-tracking
partner feature, plus IP addresses and timing, may itself be personal information.

## 3. Requirements and Laine's status

| Requirement | Source | Laine today | Gap |
| --- | --- | --- | --- |
| Consent: freely given, specific, informed, recorded | RA 10173 Sec. 3(b), 13; IRR | Partner Mode is off until she turns it on and pairs; data entry is her own action | Record an explicit consent screen (with notice version) before first Partner Mode pairing |
| Transparency: privacy notice with purpose, data, recipients, rights, contact | IRR Sec. 34(a); NPC draft consent guidelines describe at-set-up and just-in-time notices | Full notice in the app and in `docs/PRIVACY_NOTICE.md` (v0.7.1) | Controller name, address and private contact are missing |
| Data subject rights: informed, object, access, correct, erasure/blocking, portability, damages, complaint | IRR Sec. 34–36; NPC Advisory 2021-01 | Access, correction, erasure (Delete everything), portability (backup, report) all work offline; relay room deleted on "stop sharing" | A channel to request deletion of relay data if the phone is lost |
| Security: reasonable organizational, physical and technical measures | RA 10173 Sec. 20; IRR Sec. 25; NPC Circular 2023-06 | Encrypted DB, keystore keys, PIN throttling, no backups, E2EE relay, CI guards (see SECURITY_REVIEW.md) | No independent security audit yet; no written security policy |
| Breach notification within 72 hours to NPC and affected people | RA 10173 Sec. 20(f); NPC Circular 16-03 | Not applicable to on-phone data; applies to the relay | Write a breach response plan for the relay |
| Registration of DPO and data processing systems | NPC Circular 2022-04 Sec. 5: 250+ employees, sensitive PI of 1,000+ individuals, or processing likely to pose a risk | Not registered | If the relay counts as processing sensitive PI of 1,000+ people, registration is mandatory. Counsel should decide; voluntary registration is possible |
| Children | NPC Advisory on child-oriented transparency (Dec 2024) | Teen mode; no names, birthdays or contacts collected | A child-friendly notice for teen mode |
| Privacy by design | NPC Advisory 2025-02 | No analytics, no accounts, local-first, minimal permissions | Document a privacy impact assessment (PIA) |
| Cross-border transfer | RA 10173 Sec. 21 (accountability for transfers) | Relay region depends on the Supabase project | Record the region and the processor agreement |

Sources:
[NPC Circular 2022-04 (PDF)](https://privacy.gov.ph/wp-content/uploads/2023/05/Circular-2022-04.pdf),
[NPC reminder on mandatory registration](https://privacy.gov.ph/?p=43514),
[NPC Circular 16-03](https://privacy.gov.ph/?p=553),
[NPC on 72-hour breach notification](https://privacy.gov.ph/?p=1859),
[NPC Advisory 2021-01 on data subject rights](https://www.dataguidance.com/sites/default/files/npc-advisory-2021-01-final.pdf),
[NPC child-oriented transparency FAQ](https://privacy.gov.ph/wp-content/uploads/2024/12/FAQs-Advisory-on-Guidelines-on-Child-Oriented-Transparency.pdf),
[NPC draft guidelines on consent](https://privacy.gov.ph/wp-content/uploads/2023/05/DRAFT-Circular-Guidelines-on-Consent-For-Public-Consultation.pdf),
[Baker McKenzie on NPC Advisory 2025-02](https://insightplus.bakermckenzie.com/bm/employment-compensation/philippines-npc-issues-guidelines-on-privacy-engineering-in-systems-life-cycle).

## 4. Questions for counsel

1. Is the developer a personal information controller for data that never leaves the user's
   phone? (Our working assumption: no, but we want this confirmed.)
2. For the Partner Mode relay: do encrypted blobs, hashes and IP addresses of users of a
   reproductive-health feature count as sensitive personal information for the 1,000-person
   registration threshold?
3. What consent record is sufficient for an app with no accounts (for example a locally stored
   consent receipt with notice version and date)?
4. Teen users: what consent and notice are needed, and at what age?
5. Is a written agreement with Supabase required, and does the relay's hosting region need to
   be disclosed?

## 5. What we will not claim

- We do not claim NPC registration, a DPO, or a legal review until they exist.
- We do not claim "zero-knowledge" without the pairing limit described in the notice.
