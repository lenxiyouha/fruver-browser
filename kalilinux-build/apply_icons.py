#!/usr/bin/env python3
"""Replace every PNG in the Xcode AppIcon.appiconset with the Kali dragon icon,
resized to the pixel dimensions the iconset already uses."""
import os, sys
from PIL import Image

repo = sys.argv[1]
src_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icon-1024.png")
iconset = os.path.join(repo, "app", "Assets.xcassets", "AppIcon.appiconset")
src = Image.open(src_path).convert("RGB")
done = 0
for name in sorted(os.listdir(iconset)):
    if not name.endswith(".png"):
        continue
    p = os.path.join(iconset, name)
    w, h = Image.open(p).size
    src.resize((w, h), Image.LANCZOS).save(p, "PNG")
    done += 1
print("replaced %d icon files with Kali artwork" % done)
