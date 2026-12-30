# Drives the app in a simulator, with real AlarmKit registrations. Optional argument: one test name.
set -uo pipefail
mkdir -p build
id=$(bash scripts/device.sh)
xcrun simctl boot "$id" & # Boots while the build runs.
python3 scripts/tones.py && xcodegen generate || exit 1
xcrun simctl uninstall "$id" com.adamghawanmeh.daybreak 2>/dev/null
rm -rf build/lock.xcresult build/lock
xcodebuild test -project Daybreak.xcodeproj -scheme Daybreak -configuration Release -derivedDataPath build/dd -destination "id=$id" \
  -parallel-testing-enabled NO -resultBundlePath build/lock.xcresult CODE_SIGNING_ALLOWED=NO ${1:+-only-testing:DaybreakUITests/LockTests/$1}
status=$?
xcrun xcresulttool export attachments --path build/lock.xcresult --output-path build/lock
exit $status
