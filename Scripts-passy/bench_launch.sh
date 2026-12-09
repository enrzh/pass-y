#!/bin/bash
# Cold launch, unlock and sync benchmark with a synthetic vault (no server). See Docs/Performance.md.
#
# Builds the app in Release for an existing simulator with PASSY_BENCH defined (a compile condition that no project
# configuration sets; the benchmark code in PassYBench.swift is not part of any normal build), seeds a synthetic
# account with N ciphers, then cold-launches it RUNS times and prints the result files.
#
# Usage: Scripts-passy/bench_launch.sh [items=5000] [runs=5]
# Env:   SIM (simulator UDID, default iPad Pro 13-inch (M5)), DD (derived data), SKIP_BUILD=1
set -u
ITEMS=${1:-5000}
RUNS=${2:-5}
SIM=${SIM:-C27A48CA-5A41-46AC-AAAA-13344E761ACA}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DD=${DD:-$HOME/Library/Developer/passy-build/track-f/dd-bench}
OUT=${OUT:-$HOME/Library/Developer/passy-build/track-f/bench-out}
BUNDLE=com.8bit.bitwarden
mkdir -p "$OUT"

if [ "${SKIP_BUILD:-0}" != 1 ]; then
  xcodebuild build -project "$ROOT/Bitwarden.xcodeproj" -scheme Bitwarden -configuration Release -sdk iphonesimulator \
    -destination "id=$SIM" -derivedDataPath "$DD" -skipPackagePluginValidation -skipMacroValidation \
    SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) PASSY_BENCH' \
    CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO > "$OUT/build.log" 2>&1 || { echo "BUILD FAILED, see $OUT/build.log"; exit 1; }
fi
APP=$(ls -d "$DD"/Build/Products/Release-iphonesimulator/Pass-Y*.app "$DD"/Build/Products/Release-iphonesimulator/Bitwarden*.app 2>/dev/null | head -1)
[ -n "$APP" ] || { echo "no .app in $DD"; exit 1; }
BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")

xcrun simctl boot "$SIM" 2>/dev/null
xcrun simctl terminate "$SIM" "$BUNDLE" 2>/dev/null
xcrun simctl uninstall "$SIM" "$BUNDLE" 2>/dev/null
xcrun simctl install "$SIM" "$APP" || exit 1

echo "seeding $ITEMS items ..."
xcrun simctl launch "$SIM" "$BUNDLE" -PassYBenchSeed "$ITEMS" >/dev/null
DATA=$(xcrun simctl get_app_container "$SIM" "$BUNDLE" data)
for _ in $(seq 1 300); do
  [ -s "$DATA/Documents/passy-bench-sync.json" ] && sleep 8 && break
  sleep 2
done
xcrun simctl terminate "$SIM" "$BUNDLE"
ls -l "$DATA/Documents/passy-bench-sync.json" || { echo "seeding failed"; exit 1; }

for run in $(seq 1 "$RUNS"); do
  rm -f "$DATA/Documents/passy-bench-result.json"
  sleep 3
  START=$(python3 -c 'import time;print(time.time())')
  xcrun simctl launch "$SIM" "$BUNDLE" -PassYBenchRun YES >/dev/null
  LAUNCHED=$(python3 -c 'import time;print(time.time())')
  for _ in $(seq 1 120); do
    [ -s "$DATA/Documents/passy-bench-result.json" ] && break
    sleep 1
  done
  echo "--- run $run (simctl launch returned after $(python3 -c "print(round(($LAUNCHED-$START)*1000))") ms)"
  cp "$DATA/Documents/passy-bench-result.json" "$OUT/result-$run.json" 2>/dev/null && cat "$OUT/result-$run.json"
  xcrun simctl terminate "$SIM" "$BUNDLE"
done
