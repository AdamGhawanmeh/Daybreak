set -euo pipefail
id=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for version,devices in json.load(sys.stdin)["devices"].items() if "iOS" in version and int(version.split("iOS-")[-1].split("-")[0]) >= 26 for d in devices if d["name"].startswith("iPhone")))')
xcrun simctl boot "$id" || xcrun simctl bootstatus "$id" -b
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" build/dd/Build/Products/Release-iphonesimulator/Daybreak.app
xcrun simctl launch "$id" com.adamghawanmeh.daybreak
sleep 4
xcrun simctl io "$id" screenshot build/home.png
xcrun simctl spawn "$id" launchctl list | grep com.adamghawanmeh.daybreak
if [[ "${1:-}" == Daybreak ]]; then
  for scene in list editor math quick sleep; do
    SIMCTL_CHILD_DAYBREAK_DEMO="$scene" xcrun simctl launch --terminate-running-process "$id" com.adamghawanmeh.daybreak
    sleep 3
    xcrun simctl io "$id" screenshot "build/$scene.png"
    xcrun simctl spawn "$id" launchctl list | grep com.adamghawanmeh.daybreak
  done
fi
