#!/bin/zsh
# Runs Android tests on the Mac and on the emulator, never on the phone. Used by the agent in .claude/agents/trekk-tester.md.
#   Android/test-android.sh unit                       tests of the plain Kotlin rules
#   Android/test-android.sh build                      builds app and tests and puts both on the emulator
#   Android/test-android.sh StoreTest BudgetCardsTest  runs these classes on the emulator (also StoreTest#oneTest)
#   Android/test-android.sh pictures                   fetches what tests saved in getExternalFilesDir
set -u
cd "$(dirname "$0")"
export ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk}
adb=$ANDROID_HOME/platform-tools/adb
# Every command names the emulator, so a phone that is connected can't be reached by mistake.
device=(-s emulator-5554)
app=com.amiryzat.trekk
out=${TREKK_TEST_DIR:-${${TMPDIR:-/tmp}%/}/trekk-tests}/android
mkdir -p "$out"
[ $# -gt 0 ] || { sed -n 2,7p "$0"; exit 2; }

if [ "$1" = unit ]; then
    ./gradlew -q :app:testDebugUnitTest > "$out/unit.log" 2>&1; code=$?
    grep -E "^e:|FAILED" "$out/unit.log" | head -20
    [ $code = 0 ] && echo "PASSED unit tests" || echo "FAILED unit tests, see $out/unit.log"
    exit $code
fi

if ! "$adb" $device get-state > /dev/null 2>&1; then
    echo "Starting the emulator."
    nohup "$ANDROID_HOME/emulator/emulator" -avd Pixel_9 -port 5554 -no-snapshot-save > "$out/emulator.log" 2>&1 &
    "$adb" $device wait-for-device
    until [ "$("$adb" $device shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do sleep 2; done
fi

case $1 in
build)
    ./gradlew -q :app:assembleDebug :app:assembleDebugAndroidTest > "$out/build.log" 2>&1 || { grep -E "^e:|FAILED" "$out/build.log" | head -20; echo "BUILD FAILED, see $out/build.log"; exit 1; }
    for apk in debug/app-debug.apk androidTest/debug/app-debug-androidTest.apk; do "$adb" $device install -r "app/build/outputs/apk/$apk" | tail -1; done;;
pictures)
    "$adb" $device pull "/sdcard/Android/data/$app/files/." "$out/pictures" | tail -1; ls "$out/pictures";;
*)
    classes=$(printf ",$app.%s" "$@")
    "$adb" $device shell am instrument -w -e class "'${classes#,}'" $app.test/androidx.test.runner.AndroidJUnitRunner > "$out/run.log" 2>&1
    grep -E "^OK|^Tests run|^[0-9]+\) |^Error in|AssertionError|Exception:|crashed" "$out/run.log" | cut -c1-900 | sort -u | head -30
    grep -q "^OK" "$out/run.log" && echo "PASSED" || { echo "FAILED, see $out/run.log"; exit 1; };;
esac
