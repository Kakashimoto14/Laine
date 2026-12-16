#!/usr/bin/env bash
# Runs one CI command with a time limit, keeps its output, and on failure turns the
# last lines into a GitHub annotation so the error is readable from the run summary.
# Usage: tool/ci_step.sh <name> <minutes> <command...>
set -uo pipefail
name="$1"; minutes="$2"; shift 2
log="$(mktemp)"
timeout --signal=INT --kill-after=30 "$((minutes * 60))" "$@" 2>&1 | tee "$log"
code=${PIPESTATUS[0]}
if [ "$code" -ne 0 ]; then
  [ "$code" -eq 124 ] && echo "::error title=${name}::timed out after ${minutes} min"
  # One annotation with the tail of the log (newlines encoded for the workflow command).
  # Progress bars use carriage returns; split them and drop download/unzip noise first.
  tr '\r' '\n' < "$log" | grep -vE 'Unzipping|Downloading|^\s*\[=*' > "$log.clean" || true
  tail -n 60 "$log.clean" | sed -e 's/%/%25/g' | awk 'BEGIN{ORS="%0A"} {print}' > "$log.tail"
  echo "::error title=${name} failed (exit ${code})::$(cat "$log.tail")"
  # A second annotation with the key error lines from anywhere in the log.
  grep -nE -A6 "EXCEPTION CAUGHT|overflowed|Expected:|Which:|error •|Error:|Unhandled|What went wrong|^e: |error:" "$log.clean" | head -n 160 \
    | sed -e 's/%/%25/g' -e 's/\r//g' | awk 'BEGIN{ORS="%0A"} {print}' > "$log.keys"
  [ -s "$log.keys" ] && echo "::error title=${name} key lines::$(cat "$log.keys")"
fi
exit "$code"
