#!/usr/bin/env python3
"""Builds docs/OBGYN_REVIEW_PACKET.md from assets/ask/library.json.

Usage: python3 tool/review_packet.py   (from the repo root)
The packet is for a licensed clinician. It lists every article that is not yet
clinically reviewed, with its English text, the Filipino draft, the sources, any
specific question for the reviewer, and blank sign-off fields. It does not record
or imply any review that has not happened.
"""
import json, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
lib = json.loads((ROOT / 'assets/ask/library.json').read_text(encoding='utf-8'))

# Specific points we want a clinician to rule on. Plain questions, not conclusions.
FLAGS = {
    'shot': 'Uses the CDC limit of 2 weeks late (15 weeks) for a repeat DMPA shot, which is stricter than the WHO 4 weeks. The Today screen uses the same dates. Please confirm which one Philippine clinics follow.',
    'hpv': 'Gives the WHO vaccine and screening ages. Please confirm what the DOH programme offers now.',
    'breast': 'Suggests looking and feeling about once a month (NHS). Please confirm this matches local advice.',
    'heavy': 'Thresholds use "a clot bigger than a ₱5 coin" (about 25 mm) as a local stand-in for the NHS "10p coin". Is that the right size to tell Filipino readers?',
    'anemia': 'Names malunggay, monggo and liver as iron-rich foods. Liver is high in vitamin A, which is advised against in pregnancy. Should liver stay, with a pregnancy caution, or be replaced?',
    'ec': 'Says dedicated emergency pills are not registered in the Philippines and points to a doctor, midwife or clinic, or a copper IUD. Please confirm the registration status is still true in 2026 and the advice is safe.',
    'methods': 'Cites RA 10354. Please confirm what we say about access for minors and about where methods are free.',
    'sti': 'One source is a news article (GMA News) for free HIV testing. Please confirm or suggest a DOH or clinic source.',
    'lowmood': 'Lists NCMH 1553 and 0917 899 8727. Please confirm both numbers are current.',
    'consent': 'Points to 911 and the barangay VAW desk. Please confirm these are the right first contacts for a teen.',
    'kicks': 'Says first movements are usually felt at 16 to 24 weeks (NHS) and does not tell readers to count kicks. Please confirm this matches local antenatal advice.',
    'ovulation': 'Says ovulation is about 14 days before the next period and sperm can live up to 5 days. The app shows a deliberately wide calendar-method fertile window. Please confirm the article and the window do not over-promise accuracy.',
    'ttc': 'Advice to see a doctor after 6 months if 35 or older, 12 months otherwise. Please confirm.',
    'ppreturn': 'States pregnancy is possible from 3 weeks after birth and contraception should start within 21 days. Please confirm for breastfeeding readers.',
    'lochia': 'No tampons until the postnatal check. Please confirm.',
    'pcos': 'Uses the 2026 name PMOS with PCOS in brackets. Please confirm local clinicians use this name.',
    'first': 'Says see a doctor if there is no period by 15. Please confirm.',
    'menopause': 'Gives 45 to 55 as the usual age range and says any bleeding after menopause needs a doctor. Please confirm.',
}

pending = [a for a in lib['articles'] if a.get('review') != 'clinically-reviewed']
out = []
w = out.append
w('# Laine health library: OB-GYN review packet')
w('')
w(f"Generated from library version {lib.get('version')} by `tool/review_packet.py`. "
  f"Articles awaiting clinical review: **{len(pending)} of {len(lib['articles'])}**.")
w('')
w('**Nothing in this packet has been clinically reviewed.** Sources were linked and each claim '
  'was compared with the linked page by the developer, who is not a clinician. Filipino text is a '
  'draft by a non-clinician and needs a native-speaking clinician.')
w('')
w('## How to review')
w('')
w('1. For each article, check every sentence against the sources and current Philippine practice.')
w('2. Write corrections directly under the article, or mark it "approved as is".')
w('3. Answer the reviewer question where there is one.')
w('4. Check the Filipino draft says the same thing, in words a teen would understand.')
w('5. Sign and date. Only signed articles may be set to `clinically-reviewed` with your name in `reviewer`.')
w('')
w('Reviewer name, licence (PRC) number and specialty: ______________________')
w('')
w('Do you agree to be named in the app as the reviewer? Yes / No')
w('')
for a in pending:
    w(f"## `{a['id']}`: {a['title']}")
    w('')
    w(f"**Answer:** {a['answer']}")
    w('')
    for p in a['points']:
        w(f'- {p}')
    w('')
    if a.get('body'):
        w(f"<details><summary>Full text</summary>\n\n{a['body']}\n\n</details>")
        w('')
    tl = a.get('tl')
    if tl:
        w(f"**Filipino draft ({tl.get('status', 'draft')}):** *{tl['title']}*. {tl['answer']}")
        w('')
        for p in tl['points']:
            w(f'- {p}')
        w('')
    w('**Sources:**')
    for s in a.get('sources', []):
        url = f" <{s['url']}>" if s.get('url') else ''
        w(f"- {s['org']}, *{s['title']}*{url}")
    w('')
    if a['id'] in FLAGS:
        w(f"**Reviewer question:** {FLAGS[a['id']]}")
        w('')
    w('Decision: approved as is / approved with changes / rewrite needed. Initials and date: ________')
    w('')
(ROOT / 'docs/OBGYN_REVIEW_PACKET.md').write_text('\n'.join(out) + '\n', encoding='utf-8')
print(f'{len(pending)} articles written')
