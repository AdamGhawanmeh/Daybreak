set -euo pipefail
xcodegen generate
build_app() {
  xcodebuild -project Daybreak.xcodeproj -scheme Daybreak -configuration Release -derivedDataPath build/dd -destination "$1" CODE_SIGNING_ALLOWED=NO build
}
build_app 'generic/platform=iOS Simulator'
build_app 'generic/platform=iOS'
cd build
mkdir -p Payload
ditto dd/Build/Products/Release-iphoneos/Daybreak.app Payload/Daybreak.app
ditto -c -k --keepParent Payload Daybreak.ipa
shasum -a 256 Daybreak.ipa > Daybreak.sha256
