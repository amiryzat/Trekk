#!/bin/zsh
# Runs iPhone tests on the simulator "Trekk UITest", never on the phone. Used by the agent in .claude/agents/trekk-tester.md.
#   ./test-iphone.sh build                                    builds app and tests; run it after every change to the code
#   ./test-iphone.sh TrekkTests TrekkUITests/BillsUITests     runs these one after another, each on a fresh install
# Prints one line for each test, each failure, and where the pictures (and the video of a failed UI test) are.
set -u
cd "$(dirname "$0")"
simulator=DA0BD216-4B36-4824-AD89-B9260379C1D2
out=${TREKK_TEST_DIR:-${${TMPDIR:-/tmp}%/}/trekk-tests}/iphone
mkdir -p "$out"
common=(-project Trekk.xcodeproj -scheme Trekk -destination "platform=iOS Simulator,id=$simulator" -derivedDataPath "$out/build")
[ $# -gt 0 ] || { sed -n 2,5p "$0"; exit 2; }

if [ "$1" = build ]; then
    # Without this check the tests would quietly run the build from before.
    if xcodebuild build-for-testing $common > "$out/build.log" 2>&1; then echo "Built."; touch "$out/built"; exit; fi
    rm -f "$out/built"; grep "error:" "$out/build.log" | sort -u | head -20; echo "BUILD FAILED, see $out/build.log"; exit 1
fi
[ -e "$out/built" ] || { echo "Run ./test-iphone.sh build first."; exit 2; }

restart() { xcrun simctl shutdown $simulator 2>/dev/null; xcrun simctl boot $simulator; xcrun simctl bootstatus $simulator > /dev/null; }
run() {
    rm -rf "$result" "$shots"
    xcrun simctl uninstall $simulator com.amiryzat.trekk 2>/dev/null
    xcodebuild test-without-building $common -resultBundlePath "$result" "-only-testing:$suite" > "$log" 2>&1
}
xcrun simctl bootstatus $simulator -b > /dev/null
failed=0
for suite in "$@"; do
    name=${suite//\//-}; log=$out/$name.log; result=$out/$name.xcresult; shots=$out/$name
    run; code=$?
    # The simulator hangs now and then before any test has started. That says nothing about Trekk.
    if grep -qE "AX loaded notification|failed to initialize for UI testing" "$log"; then echo "The simulator hung. Restarted it and ran $suite again."; restart; run; code=$?; fi
    [ $code = 0 ] && echo "PASSED $suite" || { echo "FAILED $suite, see $log"; failed=1; }
    grep -E "error:|^✘|^✔ Test run|Test Case.*(passed|failed)" "$log" | grep -v "started\.$" | sort -u | head -30
    xcrun xcresulttool export attachments --path "$result" --output-path "$shots" > /dev/null 2>&1
    python3 - "$shots" <<'P'
import json, os, sys
folder = sys.argv[1]
if os.path.exists(folder + "/manifest.json"):
    for test in json.load(open(folder + "/manifest.json")):
        for a in test["attachments"]:
            kind = os.path.splitext(a["exportedFileName"])[1]
            if kind in (".png", ".mp4"):
                name = a["suggestedHumanReadableName"].split("_0_")[0].replace(" ", "-").replace("/", "-")
                os.rename(folder + "/" + a["exportedFileName"], folder + "/" + os.path.splitext(name)[0] + kind)
    found = sorted(f for f in os.listdir(folder) if f.endswith((".png", ".mp4")))
    if found: print("Pictures in", folder + ":", ", ".join(found))
P
done
exit $failed
