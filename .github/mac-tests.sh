#!/bin/bash
# Builds and tests the native Virtuve app on the owner's Mac mini.
# .github/mac-part.txt: parts joined with + : unit | ui | variants | large | join (join sheet, 6 times)
# Uses only simulators made here (by ID) and deletes them at the end.
set -uo pipefail
cd "$(dirname "$0")/../native" || exit 1
PART="+$(awk 'NR==1{print $1}' ../.github/mac-part.txt)+"; OUT="$RESULTS_DIR"; mkdir -p "$OUT"
has() { case "$PART" in *"+$1+"*) return 0;; *) return 1;; esac; }
stamp() { echo "== $(date -u '+%H:%M:%S') $*" | tee -a "$OUT/timeline.txt"; }
{ git rev-parse HEAD; xcodebuild -version; sw_vers; } > "$OUT/BUILD-INFO.txt"
SIMS=(); cleanup() { for s in "${SIMS[@]:-}"; do [ -n "$s" ] && { xcrun simctl shutdown "$s"; xcrun simctl delete "$s"; } >/dev/null 2>&1; done; }; trap cleanup EXIT
RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x.get('isAvailable') and x.get('platform')=='iOS']; r.sort(key=lambda x:[int(p) for p in x['version'].split('.')]); print(r[-1]['identifier'])")
newsim() { UDID=""; local n=$1; shift
  for t in "$@"; do UDID=$(xcrun simctl create "Virtuve-$n-$$" "com.apple.CoreSimulator.SimDeviceType.$t" "$RT" 2>/dev/null) && { echo "$n: $t $RT" >> "$OUT/devices.txt"; break; }; done
  [ -n "$UDID" ] || { echo "no simulator $n"; exit 1; }; SIMS+=("$UDID"); xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b >/dev/null; }
RC=0
XC=(-project Virtuve.xcodeproj -scheme Virtuve -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$PACKAGES_DIR" CODE_SIGNING_ALLOWED=NO)
stamp build; xcodegen generate || exit 1
xcodebuild build-for-testing "${XC[@]}" -destination "id=$SIMULATOR_ID" > "$OUT/build.txt" 2>&1
grep -E "error:|warning:" "$OUT/build.txt" | grep -v SourcePackages | sort -u > "$OUT/problems.txt"; grep "error:" "$OUT/problems.txt" | head -80
cp Virtuve.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved "$OUT/" 2>/dev/null
grep -qF "** TEST BUILD SUCCEEDED **" "$OUT/build.txt" || { tail -30 "$OUT/build.txt"; exit 1; }
APP="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/Virtuve.app"
run() { # name, device id, -only-testing …
  local n=$1 d=$2; shift 2; stamp "$n"; mkdir -p "$OUT/$n"
  TEST_RUNNER_SCREENSHOT_DIR="$OUT/$n" xcodebuild test-without-building "${XC[@]}" -destination "id=$d" -parallel-testing-enabled NO "$@" > "$OUT/$n.txt" 2>&1 || RC=1
  grep -E "Test [Cc]ase.*(passed|failed)|error:|Executed" "$OUT/$n.txt" | tee "$OUT/$n-summary.txt" | grep -E "failed|error:|Executed"; }
if has unit || has ui || has join; then newsim main iPhone-17-Pro-Max iPhone-16-Pro-Max; MAIN=$UDID; fi
has unit && run unit "$MAIN" -only-testing:VirtuveTests
has ui && run ui "$MAIN" -only-testing:VirtuveUITests
has join && run join "$MAIN" -only-testing:VirtuveUITests/OnboardingShots/testJoinSheet -test-iterations 6
if has variants; then
  # Small phone with Reduce Motion: the journeys must still work, nothing may stay invisible.
  newsim small iPhone-SE-3rd-generation iPhone-16e; SMALL=$UDID
  xcrun simctl spawn "$SMALL" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
  run small-reduce-motion "$SMALL" -only-testing:VirtuveUITests/JourneyTests -only-testing:VirtuveUITests/DinnerShots -only-testing:VirtuveUITests/TonightShots
fi
if has variants || has large; then
  has variants || { newsim small iPhone-SE-3rd-generation iPhone-16e; SMALL=$UDID; }
  stamp large-text; xcrun simctl install "$SMALL" "$APP"; xcrun simctl ui "$SMALL" content_size accessibility-extra-large; mkdir -p "$OUT/large-text"
  for s in tab/tonight tab/recipes tab/kitchen tab/shopping tab/household settings plan sheet/composer; do
    xcrun simctl terminate "$SMALL" lv.virtuve.app >/dev/null 2>&1; xcrun simctl launch "$SMALL" lv.virtuve.app -demo default -uitest -open "virtuve://$s" >/dev/null
    sleep 9; xcrun simctl io "$SMALL" screenshot "$OUT/large-text/${s//\//-}.png" >/dev/null 2>&1; done
fi
mkdir -p "$OUT/crashes"; find ~/Library/Logs/DiagnosticReports -iname "Virtuve*" -newer "$OUT/BUILD-INFO.txt" -exec cp {} "$OUT/crashes/" \; 2>/dev/null
stamp "end $RC"; exit $RC
