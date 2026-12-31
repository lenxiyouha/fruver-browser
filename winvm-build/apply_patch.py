#!/usr/bin/env python3
"""Apply WinVM customization to a UTM source checkout.

Usage: python3 apply_patch.py /path/to/UTM
- Replaces Platform/AppIcon.icon with our own Icon Composer icon (blue gradient
  background + white 2x2 window grid).
- Sets CFBundleDisplayName / CFBundleName to WinVM in Platform/iOS/Info.plist.
"""
import os
import plistlib
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
APP_NAME = "WinVM"


def main() -> None:
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    root = os.path.abspath(root)

    icon_dir = os.path.join(root, "Platform", "AppIcon.icon")
    assets_dir = os.path.join(icon_dir, "Assets")
    if not os.path.isdir(icon_dir):
        raise SystemExit(f"icon dir not found: {icon_dir}")
    os.makedirs(assets_dir, exist_ok=True)
    for name in os.listdir(assets_dir):
        if name.endswith(".svg"):
            os.remove(os.path.join(assets_dir, name))
    shutil.copy(os.path.join(HERE, "Grid.svg"), assets_dir)
    shutil.copy(os.path.join(HERE, "icon.json"), icon_dir)
    print("icon replaced: Platform/AppIcon.icon -> WinVM window grid")

    plist_path = os.path.join(root, "Platform", "iOS", "Info.plist")
    with open(plist_path, "rb") as f:
        pl = plistlib.load(f)
    pl["CFBundleDisplayName"] = APP_NAME
    pl["CFBundleName"] = APP_NAME
    with open(plist_path, "wb") as f:
        plistlib.dump(pl, f)
    print("Info.plist patched: CFBundleDisplayName/CFBundleName =", APP_NAME)


if __name__ == "__main__":
    main()
