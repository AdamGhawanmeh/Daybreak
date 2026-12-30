set -euo pipefail
id=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for version,devices in json.load(sys.stdin)["devices"].items() if "iOS" in version and int(version.split("iOS-")[-1].split("-")[0]) >= 26 for d in devices if d["name"].startswith("iPhone")))')
xcrun simctl boot "$id" || xcrun simctl bootstatus "$id" -b
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" build/dd/Build/Products/Release-iphonesimulator/Daybreak.app
xcrun simctl launch "$id" com.adamghawanmeh.daybreak
sleep 4
xcrun simctl io "$id" screenshot build/home.png
xcrun simctl spawn "$id" launchctl list | grep com.adamghawanmeh.daybreak
