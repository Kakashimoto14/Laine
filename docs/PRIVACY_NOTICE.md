# Laine privacy notice

Version 2026-12-18 (v0.7.1). This file mirrors the notice shown in the app (You › Privacy monitor › Read the full privacy notice). The app text is the source: `lib/engine/privacy_notice.dart`.

## The short version

Laine keeps your health information on this phone, in an encrypted database. There is no account, no advertising, no analytics and no tracking.

Nothing about your body leaves the phone unless you choose to share it: by exporting a report or backup, or by turning on Partner Mode, which sends only encrypted data.

## What Laine stores, and where

On this phone only: the dates and flow you log, symptoms with their severity, time and notes, moods, sex and intimacy entries, contraception and pregnancy details, temperatures and test results, your own tags, saved articles, reminders and settings.

This is sensitive personal information under the Philippine Data Privacy Act (RA 10173), because it is about your health and sexual life.

Your data is encrypted with a random 256-bit key held in the Android Keystore (hardware-backed on most phones). Your PIN is stored only as a salted hash. Android cloud backup and phone-to-phone transfer are switched off for Laine, so the database is not copied to Google.

## When something leaves the phone

Update checks: Laine asks GitHub (github.com) whether a newer version exists, and downloads it if you choose. GitHub sees your IP address and that you use Laine. No health information is sent. Checks happen at most every 12 hours, and you can turn them off in You › App & Updates.

Partner Mode, only if you turn it on: your phone encrypts what you chose to share (for example your phase or mood signal) and sends the encrypted data to a relay server run on Supabase. The relay stores random identifiers, hashes and encrypted data. It never receives your dates, symptoms, notes or name in readable form. The relay can see your IP address and when you sync.

Pairing uses a 6-digit code that lasts 10 minutes. Someone who controls the relay server could try every code during those 10 minutes, so pair when you are with your partner, and stop sharing in Partner Mode if you are worried.

Reports and backups: a doctor report (PDF) or an encrypted backup file only leaves the phone when you share or save it yourself. Backups are encrypted with your 12-word phrase. Copied report text is marked sensitive so the clipboard preview and keyboard history hide it where Android allows.

## What Laine never does

No ads, no analytics, no crash reporting, no data brokers, and no selling or sharing of your data.

No account, email or phone number is needed.

Laine does not read your contacts, location, photos, microphone or camera.

Typing in Laine asks the keyboard not to learn your words, so they are less likely to appear as suggestions in other apps.

## Permissions

Internet: only for update checks and Partner Mode.

Install updates: to install a new Laine version you choose to download.

Notifications and start at boot: for reminders you set. Reminder text is neutral, such as "Check your notes".

Biometrics, if you turn it on: Android checks your fingerprint or face; Laine never sees it.

## Your rights and choices

You can see, correct and delete anything you logged at any time, in the app.

You can export your data as an encrypted backup or a doctor report.

You can delete everything with You › Delete everything. This removes both databases and every key from the phone. It cannot be undone. Uninstalling Laine also removes its data.

If you used Partner Mode, stopping sharing deletes the encrypted room from the relay.

Under the Data Privacy Act you have the right to be informed, to object, to access, to correct, to erasure or blocking, to data portability, to claim damages and to file a complaint with the National Privacy Commission (privacy.gov.ph).

## Children and teens

Laine has a teen mode with simpler, age-appropriate content. Laine never asks for a name, birthday, email or phone number, at any age. If you are under 18, it is a good idea to talk with a parent or trusted adult about using a health app.

## Health information is not medical advice

Laine’s predictions are estimates, it is not birth control, and it does not diagnose. The health library cites its sources and has not yet been reviewed by an OB-GYN.

## Changes and contact

The date at the top shows which version of this notice you are reading. Changes are listed in the release notes.

Questions or requests about this notice: use the contact details on the Laine release page. Please do not post health details in public issue trackers.

---

## Before public release: items the developer must complete

These are not part of the notice shown to users. They are gaps a lawyer should close.

1. **Name the personal information controller.** The notice must identify who is responsible
   (legal name and address of the developer or company) and give a private contact channel
   (an email address, not a public issue tracker). The app currently says "use the contact
   details on the Laine release page", and the release page has none yet.
2. **Designate a Data Protection Officer** and publish how to reach them, if a lawyer confirms
   Laine's developer is a covered personal information controller (see
   `docs/PH_DATA_PRIVACY_REVIEW.md`).
3. **Confirm the lawful basis for the Partner Mode relay** and record the relay's region and
   Supabase's role as a personal information processor in a written agreement.
4. **Retention of relay data**, including database backups, must be stated in days.
5. **Have the notice reviewed** by a Philippine data-privacy lawyer. Nothing in this document is
   legal advice.
