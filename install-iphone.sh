#!/bin/zsh
# Builds Trekk and installs it on the iPhone, over Wi-Fi or by cable. Nothing on the phone is erased.
# The phone must be unlocked, on the same Wi-Fi, and have been paired with this Mac by cable once.
set -eu
cd "$(dirname "$0")"
phone=00008150-00021CC836F3C01C
ready() { xcrun devicectl list devices 2>/dev/null | grep "$phone" | grep -qE "available \(|connected"; }

if ! ready; then
    # Some routers drop the announcement Xcode finds the phone by. Ask every address for it, then repeat it on this Mac.
    echo "Looking for the iPhone on the Wi-Fi..."
    service=_remotepairing._tcp.local
    ask() { dig +short +time=2 +tries=2 "@$1" -p 5353 "$2" "$3" 2>/dev/null | grep -v '^;' || true; }
    net=$(ipconfig getifaddr en0 | cut -d. -f1-3)
    found=$(for i in {1..254}; do ( name=$(ask $net.$i $service PTR | head -1); [ -z "$name" ] || echo "$net.$i $name" ) & done; wait)
    helpers=()
    trap 'kill $helpers 2>/dev/null || true' EXIT
    for line in ${(f)found}; do
        ip=${line%% *}; name=${line#* }
        port=$(ask $ip $name SRV | awk '{ print $3; exit }')
        dns-sd -P "${name%%.*}" _remotepairing._tcp local "$port" "trekk-${ip##*.}.local" "$ip" ${=$(ask $ip $name TXT | tr -d '"')} >/dev/null &
        helpers+=($!)
    done
    for i in {1..10}; do ready && break; sleep 2; done
    ready || { echo "iPhone not found. Unlock it and check that it is on the same Wi-Fi, or plug it in."; exit 1; }
fi

out="${TMPDIR:-/tmp}/trekk-iphone"
# Release: a Debug build runs Swift code without optimisation, which shows in everything that follows a finger.
xcodebuild build -quiet -configuration Release -project Trekk.xcodeproj -scheme Trekk -destination 'generic/platform=iOS' -derivedDataPath "$out"
xcrun devicectl device install app --device "$phone" "$out/Build/Products/Release-iphoneos/Trekk.app"
