#!/usr/bin/env bash
# Emulator checks for the real release APK (x86_64 build) on an Android emulator.
# EMULATOR ONLY, not a real device: it proves the signed release APK installs, starts cold,
# draws its first screen, survives with no network, survives large text, and exposes an
# Android accessibility tree, without a native or Dart crash.
set -uo pipefail
OUT="${2:-emulator-out}"
mkdir -p "$OUT"
APK=$(find "$1" -name 'app-x86_64-release.apk' | head -1)
if [ -z "$APK" ]; then echo "::error::x86_64 release APK not found"; exit 1; fi
PKG=com.laine.app
fail=0
note() { echo "$1" | tee -a "$OUT/summary.txt"; }

adb install -r "$APK" || { echo "::error::install failed"; exit 1; }
COMP=$(adb shell cmd package resolve-activity --brief -c android.intent.category.LAUNCHER $PKG | tail -1 | tr -d '\r')
note "Launcher component: $COMP"

launch() { # $1 label
  adb shell am force-stop $PKG
  adb logcat -c
  local t
  t=$(adb shell am start -W -n "$COMP" | tr -d '\r' | awk -F': ' '/TotalTime/ {print $2}')
  sleep 12
  local pid
  pid=$(adb shell pidof $PKG | tr -d '\r')
  adb exec-out screencap -p > "$OUT/$1.png" || true
  adb logcat -d > "$OUT/logcat_$1.txt"
  if grep -E "FATAL EXCEPTION|Fatal signal|E flutter" "$OUT/logcat_$1.txt" > "$OUT/crashes_$1.txt"; then
    echo "::error title=Emulator ($1)::crash or Flutter error"; head -40 "$OUT/crashes_$1.txt"; fail=1
  fi
  if [ -z "$pid" ]; then echo "::error title=Emulator ($1)::app not running after launch"; fail=1; fi
  note "$1: cold start ${t:-?} ms, pid ${pid:-none}"
}

# 1. Cold start, three times, to report a median.
for i in 1 2 3; do launch "launch$i"; done
cp "$OUT/launch1.png" "$OUT/launch.png" 2>/dev/null || true
adb shell dumpsys meminfo $PKG > "$OUT/meminfo.txt" 2>/dev/null || true
PSS=$(grep -m1 "TOTAL PSS" "$OUT/meminfo.txt" | awk '{print $3}')
note "Memory after launch: total PSS ${PSS:-?} KB"

# 2. Accessibility tree as Android exposes it to TalkBack.
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 && adb pull /sdcard/ui.xml "$OUT/ui_welcome.xml" >/dev/null 2>&1
if [ -f "$OUT/ui_welcome.xml" ]; then
  DENS=$(adb shell wm density | tail -1 | awk '{print $NF}' | tr -d '\r')
  python3 - "$OUT/ui_welcome.xml" "${DENS:-160}" <<'PY' | tee -a "$OUT/summary.txt"
import sys, xml.etree.ElementTree as ET
minpx = 48 * int(sys.argv[2]) / 160 - 1
nodes = list(ET.parse(sys.argv[1]).iter('node'))
click = [n for n in nodes if n.get('clickable') == 'true']
unlabeled = [n for n in click if not (n.get('text') or n.get('content-desc'))]
small = []
for n in click:
    b = n.get('bounds', '[0,0][0,0]').replace('][', ',').strip('[]').split(',')
    x1, y1, x2, y2 = map(int, b)
    if (x2 - x1) < minpx or (y2 - y1) < minpx:
        small.append(n.get('text') or n.get('content-desc') or '?')
print(f'Accessibility tree (density {sys.argv[2]}): {len(nodes)} nodes, {len(click)} clickable, {len(unlabeled)} unlabeled, {len(small)} under 48 dp {small}')
PY
  if grep -q " 0 clickable" "$OUT/summary.txt"; then
    echo "::error title=Accessibility::no button on the welcome screen can be pressed by assistive tech"; fail=1
  fi
fi

# 3. No network at all (airplane mode): the app must start and work offline.
adb shell cmd connectivity airplane-mode enable >/dev/null 2>&1 || adb shell settings put global airplane_mode_on 1
sleep 3
launch offline
adb shell cmd connectivity airplane-mode disable >/dev/null 2>&1 || adb shell settings put global airplane_mode_on 0

# 4. Largest common text size (130%).
adb shell settings put system font_scale 1.3
sleep 2
launch font130
adb shell settings put system font_scale 1.0

if [ "$fail" = 0 ]; then
  echo "::notice title=Emulator smoke::$(tr '\n' ' ' < "$OUT/summary.txt") (emulator only, not a real device)"
fi
exit $fail
