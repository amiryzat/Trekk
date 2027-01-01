#!/bin/zsh
# Builds Trekk and installs it on the iPhone, over Wi-Fi or by cable. Nothing on the phone is erased.
# The phone must be unlocked, on the same Wi-Fi, and have been paired with this Mac by cable once.
#   ./install-iphone.sh            build and install
#   ./install-iphone.sh schedule   once per Mac: from then on the Mac renews Trekk by itself
#   ./install-iphone.sh auto       what the Mac runs every hour. It does nothing until 4 days are left, a day before
#                                  the phones start to remind.
#   ./install-iphone.sh renew      at the start of a coding session: the job above gets 7 new days now, in the background
# TREKK_RENEW_DAYS=8 in front of it asks Apple for 7 new days now.
# Apple signs for 7 days with a free account. The log is ~/Library/Logs/trekk-renew.log.
set -eu
cd "$(dirname "$0")"
here=$PWD
phone=00008150-00021CC836F3C01C
soon=$(( $(date +%s) + ${TREKK_RENEW_DAYS:-4} * 86400 ))
# No .iphone-ends means 7 new days were asked for (`renew`). It stays so until an install has succeeded.
[ -f .iphone-ends ] || soon=$(( $(date +%s) + 8 * 86400 ))
# When the signing in a profile ends, in seconds since 1970.
ends() { date -juf %Y-%m-%dT%H:%M:%SZ "$(security cms -D -i "$1" 2>/dev/null | plutil -extract ExpirationDate raw -)" +%s; }

if [ "${1:-}" = schedule ]; then
    job=~/Library/LaunchAgents/com.amiryzat.trekk.renew.plist
    rm -f "$job"
    plutil -create xml1 "$job"
    plutil -insert Label -string com.amiryzat.trekk.renew "$job"
    plutil -insert ProgramArguments -json '[]' "$job"
    for word in /bin/zsh "$PWD/install-iphone.sh" auto; do plutil -insert ProgramArguments -string "$word" -append "$job"; done
    # A time of the hour, not an interval: a Mac that slept through it runs it on waking up.
    plutil -insert StartCalendarInterval -json '{"Minute": 17}' "$job"
    plutil -insert RunAtLoad -bool true "$job"
    for out in StandardOutPath StandardErrorPath; do plutil -insert $out -string ~/Library/Logs/trekk-renew.log "$job"; done
    launchctl bootout "gui/$UID/com.amiryzat.trekk.renew" 2>/dev/null || true
    launchctl bootstrap "gui/$UID" "$job"
    echo "This Mac now renews Trekk by itself."
    exit
fi

if [ "${1:-}" = renew ]; then
    rm -f .iphone-ends
    # launchd runs it apart from the session, never twice at once, and again every hour until it has worked.
    launchctl kickstart "gui/$UID/com.amiryzat.trekk.renew"
    exit
fi

# One install at a time, or a renewal could lay an older build over a newer one.
zmodload zsh/system
: >> .iphone-lock
zsystem flock -t 1800 .iphone-lock

if [ "${1:-}" = auto ]; then
    [ "$(cat .iphone-ends 2>/dev/null || echo 0)" -gt $soon ] && exit
    date
    # Only what was shipped goes on the phone: main as committed, never work in progress, also while a session edits files.
    src="${TMPDIR:-/tmp}/trekk-main"
    rm -rf "$src"
    mkdir -p "$src"
    git archive main | tar -x -C "$src"
    cd "$src"
fi

python3 validate-release-notes.py ios
python3 icons/generate.py --check

ready() { xcrun devicectl list devices 2>/dev/null | grep "$phone" | grep -qE "available \(|connected"; }

if ! ready; then
    # Some routers drop the announcement Xcode finds the phone by. Ask every address for it, then repeat it on this Mac.
    echo "Looking for the iPhone on the Wi-Fi..."
    service=_remotepairing._tcp.local
    ask() { dig +short +time=2 +tries=2 "@$1" -p 5353 "$2" "$3" 2>/dev/null | grep -v '^;' || true; }
    net=$(ipconfig getifaddr en0 | cut -d. -f1-3)
    # A dozing iPhone doesn't answer every time.
    for try in {1..6}; do
        found=$(for i in {1..254}; do ( name=$(ask $net.$i $service PTR | head -1); [ -z "$name" ] || echo "$net.$i $name" ) & done; wait)
        [ -z "$found" ] || break
        sleep 5
    done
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
# Xcode keeps using its saved signing until that ends, so one that ends soon is put aside and Apple is asked for 7 new days.
aside=$(mktemp -d)
for profile in ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/*.mobileprovision(N); do
    security cms -D -i "$profile" 2>/dev/null | grep -q '\.com\.amiryzat\.trekk</string>' || continue
    [ "$(ends "$profile")" -gt $soon ] || mv "$profile" "$aside/"
done
# Release: a Debug build runs Swift code without optimisation, which shows in everything that follows a finger.
if ! xcodebuild build -quiet -allowProvisioningUpdates -configuration Release -project Trekk.xcodeproj -scheme Trekk -destination 'generic/platform=iOS' -derivedDataPath "$out"; then
    for profile in "$aside"/*(N); do mv "$profile" ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/; done
    echo "The build failed. If it is about signing, log in again in Xcode → Settings → Apple Accounts."
    exit 1
fi
app="$out/Build/Products/Release-iphoneos/Trekk.app"
xcrun devicectl device install app --device "$phone" "$app"
ends "$app/embedded.mobileprovision" > "$here/.iphone-ends"
echo "Trekk on the iPhone works until $(date -r "$(cat "$here/.iphone-ends")")."
# Started in the background, Trekk says that a new build has arrived and moves its renew reminder.
# Reinstalling the same build stays quiet.
for attempt in {1..3}; do
    if xcrun devicectl device process launch --quiet --timeout 30 --no-activate --device "$phone" com.amiryzat.trekk; then
        exit 0
    fi
    [ "$attempt" -eq 3 ] || sleep 3
done
echo "Installed, but Trekk could not start to post the update notification."
exit 1
