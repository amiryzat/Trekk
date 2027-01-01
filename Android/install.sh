#!/bin/bash
# Builds Trekk and installs it on the Android phone, over Wi-Fi when there is no cable. It keeps the app's data.
#   ./install.sh                          build and install
#   ./install.sh 192.168.0.5:41234        use this address (Wireless debugging → IP address & Port)
#   ./install.sh pair 192.168.0.5:41234 123456   only if this Mac was never allowed on the phone
# Run it once with the cable: it switches Wireless debugging on and remembers the phone's address in .phone.
# After that the phone only needs to be on the same Wi-Fi. A restart switches Wireless debugging off again.
set -eo pipefail
cd "$(dirname "$0")"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
adb="$ANDROID_HOME/platform-tools/adb"

if [ "$1" = pair ]; then exec "$adb" pair "$2" "$3"; fi
python3 ../validate-release-notes.py android
python3 ../icons/generate.py --check
if [ -n "$1" ]; then "$adb" connect "$1"; fi

# Real phones only. The emulator is left alone. A name found on the network can hold a space: "adb-…-… (2)._adb-tls-connect._tcp".
phones() { "$adb" devices | awk -F'\t' '$2 == "device" && $1 !~ /^emulator-/ { print $1 }'; }

# Wireless debugging uses a new port each time. Many routers don't pass on its announcement, so look on the phone itself.
ports() {
    python3 - "$1" <<'PY'
import resource, socket, sys
from concurrent.futures import ThreadPoolExecutor
resource.setrlimit(resource.RLIMIT_NOFILE, (2048, resource.getrlimit(resource.RLIMIT_NOFILE)[1]))
def is_open(port):
    with socket.socket() as s:
        s.settimeout(0.5)
        return s.connect_ex((sys.argv[1], port)) == 0
with ThreadPoolExecutor(1000) as pool:
    for _ in range(2):  # a phone that is asleep can miss the first round
        found = [p for p, hit in zip(range(30000, 50000), pool.map(is_open, range(30000, 50000))) if hit]
        if found: break
print(*found)
PY
}

if [ -z "$(phones)" ]; then
    for address in $("$adb" mdns services | awk '$2 ~ /^_adb-tls-connect/ { print $3 }'); do "$adb" connect "$address" || true; done
fi
# .phone holds the last address and port. A sleeping phone ignores pings but still answers here.
if [ -z "$(phones)" ] && [ -f .phone ]; then "$adb" connect "$(cat .phone)" || true; sleep 1; fi
if [ -z "$(phones)" ] && [ -f .phone ]; then
    address="$(cut -d: -f1 .phone)"
    echo "Looking for the phone at ${address}..."
    for port in $(ports "$address"); do "$adb" connect "$address:$port" || true; done
    sleep 1
fi
phone="$(phones | head -1)"  # one phone can be listed twice, by cable and by Wi-Fi
if [ -z "$phone" ]; then
    echo "No phone found. Check that it is on the same Wi-Fi and that Wireless debugging is on"
    echo "(Settings → Additional settings → Developer options). Or plug in the cable once."
    echo "If it is on, use the address that page shows: ./install.sh 192.168.0.5:41234"
    exit 1
fi

# Release: Android runs a debug build without its optimisations, which shows in everything that follows a finger.
./gradlew -q :app:assembleRelease
"$adb" -s "$phone" install -r app/build/outputs/apk/release/app-release.apk
# Otherwise Android optimises the app only after days of use, and each update starts over.
"$adb" -s "$phone" shell cmd package compile -m speed -f com.amiryzat.trekk || true

if [[ "$phone" == *:* ]]; then
    echo "$phone" > .phone
elif [[ "$phone" != *_adb-tls-connect* ]]; then
    # By cable: get ready for next time without it.
    "$adb" -s "$phone" shell settings put global adb_wifi_enabled 1
    "$adb" -s "$phone" shell ip -f inet addr show wlan0 | awk '$1 == "inet" { sub("/.*", "", $2); print $2 }' > .phone
fi
