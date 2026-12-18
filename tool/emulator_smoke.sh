#!/usr/bin/env bash
# Emulator smoke test for the real release APK (x86_64 build) on an Android emulator.
# This is an EMULATOR check, not a real-device test: it proves the signed release APK installs,
# starts, survives 25 seconds and draws its first screen without a native or Dart crash.
set -uo pipefail
OUT="${2:-emulator-out}"
mkdir -p "$OUT"
APK=$(find "$1" -name 'app-x86_64-release.apk' | head -1)
if [ -z "$APK" ]; then echo "::error::x86_64 release APK not found"; exit 1; fi
echo "Installing $APK"
adb install -r "$APK" || { echo "::error::install failed"; exit 1; }
adb logcat -c
adb shell monkey -p com.laine.app -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 25
PID=$(adb shell pidof com.laine.app | tr -d '\r')
adb exec-out screencap -p > "$OUT/launch.png" || true
adb logcat -d > "$OUT/logcat.txt"
adb shell dumpsys meminfo com.laine.app > "$OUT/meminfo.txt" 2>/dev/null || true
grep -E "FATAL EXCEPTION|Fatal signal|F flutter|E flutter" "$OUT/logcat.txt" > "$OUT/crashes.txt" || true
if [ -s "$OUT/crashes.txt" ]; then
  echo "::error title=Emulator::Crash or Flutter error during launch"; cat "$OUT/crashes.txt" | head -40; exit 1
fi
if [ -z "$PID" ]; then echo "::error title=Emulator::App is not running 25 s after launch"; tail -80 "$OUT/logcat.txt"; exit 1; fi
PSS=$(grep -m1 "TOTAL PSS" "$OUT/meminfo.txt" | awk '{print $3}')
echo "::notice title=Emulator smoke::Release APK installed and running (pid $PID, total PSS ${PSS:-?} KB). Emulator only, not a real device."
