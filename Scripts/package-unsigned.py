#!/usr/bin/env python3
"""Package a compiled .app preserving modes. This is not a signed installable IPA."""
import argparse
import plistlib
import stat
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--external-vpn", action="store_true")
args = parser.parse_args()
derived_data = "DerivedDataExternalVPN" if args.external_vpn else "DerivedData"
app = root / ".build" / derived_data / "Build/Products/Debug-iphoneos/CellUseDemo.app"
if not app.is_dir() or not (app / "CellUseDemo").is_file():
    raise SystemExit("Compiled CellUseDemo.app not found; run the macOS build first.")
if args.external_vpn:
    for extension in (app / "PlugIns").glob("*.appex"):
        with (extension / "Info.plist").open("rb") as info:
            point = plistlib.load(info).get("NSExtension", {}).get("NSExtensionPointIdentifier")
        if point == "com.apple.networkextension.packet-tunnel":
            raise SystemExit("External-VPN build unexpectedly contains a packet tunnel extension.")
# DeviceHub used dlopen, so checking only linked frameworks misses regressions.
# Xcode may put the app code in a debug dylib instead of the main executable.
for binary in [app / "CellUseDemo", *app.glob("*.dylib")]:
    data = binary.read_bytes()
    if b"AVConference.framework/" in data or b"DHAVConferenceReceiver" in data:
        raise SystemExit(f"Unexpected private AVConference receiver in {binary.name}")
filename = "skydive-external-vpn-unsigned.ipa" if args.external_vpn else "cell-use-demo-unsigned.ipa"
output = root / ".build" / filename
with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(app.rglob("*")):
        name = "Payload/CellUseDemo.app/" + path.relative_to(app).as_posix()
        if path.is_symlink():
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = (stat.S_IFLNK | 0o777) << 16
            archive.writestr(info, str(path.readlink()))
        elif path.is_file():
            archive.write(path, name)
print(f"Unsigned archive created: {output.name}. Signing and developer-image readiness are separate steps.")
