"""Run on each unsigned device build, before publishing to the private repository."""
import plistlib, sys, zipfile
from pathlib import Path
ipa = Path(sys.argv[1])
root = "Payload/Daybreak.app/"
with zipfile.ZipFile(ipa) as z:
    assert z.testzip() is None
    info = plistlib.loads(z.read(root+"Info.plist"))
    for key in ("AlarmKit","Microphone","Camera","Motion","SpeechRecognition"):
        assert info.get("NS"+key+"UsageDescription"), key+" permission missing"
    assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
    assert z.getinfo(root+info["CFBundleExecutable"]).file_size > 0
    for name in ("Pulse","Beacon","Noise"):
        assert z.getinfo(root+name+".wav").file_size > 44
    extension = root+"PlugIns/DaybreakWidget.appex/"
    assert (extension+"Info.plist" in z.namelist()) == ("Widgets" in ipa.name)
    if "Widgets" in ipa.name:
        widget = plistlib.loads(z.read(extension+"Info.plist"))
        assert widget["CFBundleIdentifier"].startswith(info["CFBundleIdentifier"]+".")
        assert widget["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
    print(ipa.name, "validated", info["CFBundleIdentifier"])
