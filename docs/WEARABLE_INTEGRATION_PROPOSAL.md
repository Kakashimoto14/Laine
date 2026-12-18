# Wearable and health-data integration: architecture proposal

Status: **proposal only. Nothing here is implemented in v0.7.1.** Written 18 December 2026.
It needs the owner's decision, an on-device check on a real phone, a privacy-notice update and
a security review before any code is written.

## Why consider it

Wearable temperature is now normal in this category. Natural Cycles works with Oura, Apple
Watch, Garmin, WHOOP, Samsung and its own NC° Band. Clue syncs Oura, WHOOP and Fitbit. Stardust
reads sleep and activity data and Apple Watch or Oura temperature. Laine only takes BBT typed by
hand.

## What is feasible without breaking Laine's privacy model

| Option | Network? | Accounts? | Fits Laine? |
| --- | --- | --- | --- |
| **Android Health Connect, read-only, on-device** | No (local IPC) | No | **Yes. Recommended.** |
| Vendor cloud APIs (Oura, Garmin, WHOOP, Fitbit) | Yes | Vendor OAuth plus a Laine server | No. Needs a server and sends tokens and health data off the phone |
| Mi Fitness or Zepp direct | Yes (Xiaomi cloud sync) | Xiaomi account | No. Laine would rely on Xiaomi's cloud |
| Writing Laine data *into* Health Connect | No | No | Not by default. Other apps the user has allowed could then read her period data |
| Import a competitor's export file | No | No | Yes, separate from this proposal |

Health Connect is a store on the phone that apps share with the user's permission. Laine would
ask for specific record types, read them, and copy them into its own encrypted database.
Nothing leaves the phone.

## Record types to request (read only)

| Health Connect type | Permission | Use in Laine |
| --- | --- | --- |
| `BasalBodyTemperatureRecord` | `READ_BASAL_BODY_TEMPERATURE` | Fill the BBT chart |
| `SkinTemperatureRecord` (baseline plus deltas) | `READ_SKIN_TEMPERATURE` | A separate "overnight skin temperature change" line. It is **not** BBT and is never shown as BBT |
| `MenstruationPeriodRecord`, `MenstruationFlowRecord` | `READ_MENSTRUATION` | Optional one-time import of past periods from another tracker |
| `SleepSessionRecord` | `READ_SLEEP` | Optional context in the symptom history |
| History older than 30 days | `READ_HEALTH_DATA_HISTORY` | Only for the one-time import, and only if the user asks |

Not requested: background reading, heart rate, location, exercise routes, or the new
menstrual-cycle-phase type. Each extra permission needs its own reason.

## Data flow

```
Health Connect (on the phone)
   │  androidx.health.connect client, foreground only, on "Import now" or app open
   ▼
HealthConnectBridge.kt  (new; no network code, checked by the existing guard)
   │  MethodChannel: plain values only (day, value, unit, source package, record id)
   ▼
Dart importer  →  encrypted SQLite (new columns: source = 'health_connect', origin, external_id)
```

Rules:

1. **Off by default.** A switch in You › Connections with a plain explanation, then the system
   permission screen.
2. **Hand entries win.** An imported value never overwrites one she typed. Duplicates are
   skipped by Health Connect record id.
3. **Show the source.** Each imported value says where it came from (for example "from
   Mi Fitness").
4. **Easy to undo.** "Remove imported data" deletes only imported rows. Turning the switch
   off stops reads. Delete everything also wipes them.
5. **Predictions do not change silently.** Imported temperature can only confirm, after the
   fact, that ovulation probably happened in a past cycle (a sustained rise of about
   0.2–0.3 °C). It never shows a "safe day" or fertility status. Laine still says it is not
   birth control. Natural Cycles needed FDA clearance to make that kind of claim; Laine will
   not make it.
6. **Reads happen only while the app is open.** No background service, so no extra battery
   use and no new permission.

## What has to change in the build and guards

- Add `androidx.health.connect:connect-client` to the Android module, and allow it in the
  banned-package guard by name.
- Declare the health permissions in the manifest and add them to the permission allowlist.
- Health Connect requires an activity that explains why the app needs the data
  (`ACTION_SHOW_PERMISSIONS_RATIONALE`, and on Android 14+ `VIEW_PERMISSION_USAGE`). It can
  open the in-app privacy notice.
- If Laine is ever published on Google Play, Play requires a health-permissions declaration
  and a public privacy policy. GitHub sideloading does not, but the rationale screen is still
  required.
- Expected APK growth: about 1–2 MB. It must stay under the 40 MB guard.

## Unknowns to check before building

1. **Does Mi Fitness write temperature to Health Connect on HyperOS 3?** Third-party sync
   services say Mi Fitness writes to Health Connect, and Google lists Mi Fitness as a source
   for its own health app. Neither confirms which types Xiaomi writes. On the Redmi Note 14
   Pro 5G: open Health Connect › App permissions › Mi Fitness and note which types it can
   write. If temperature is not there, the feature does little for Xiaomi users.
2. Which wearable the owner and her testers actually use.
3. How skin-temperature deltas from different devices compare. They have different baselines
   and are not interchangeable.

## Security and privacy impact

- New data source, same storage: imported data is encrypted like everything else.
- New permissions are user-granted and can be revoked in system settings at any time.
- Risk: another app on the phone could put misleading data into Health Connect. Mitigation:
  show the source and never let imported data override her entries.
- The privacy notice gets a "Health Connect" section before the feature ships.
- The independent security audit should include the bridge.

## Decision requested

Approve or reject a **read-only Health Connect import of temperature (BBT and skin
temperature), off by default**, as the v0.8 integration, after the on-device check in
"Unknowns" step 1. Period import and sleep can follow later if there is demand.

## Sources

- Android Developers, *Health Connect data types*:
  https://developer.android.com/health-and-fitness/health-connect/data-types
- Android Developers, *Measure skin temperature*:
  https://developer.android.com/health-and-fitness/health-connect/features/skin-temperature
- Android Developers, `HealthPermissions` reference:
  https://developer.android.com/reference/android/health/connect/HealthPermissions
- Google Play Console Help, *Health Connect and health permissions*:
  https://support.google.com/googleplay/android-developer/answer/12991134
- Natural Cycles, compatible wearables: https://help.naturalcycles.com/hc/en-us/articles/11992156471709
- Google Health Help, Mi Fitness as a connected source: https://support.google.com/googlehealth/answer/14236613
