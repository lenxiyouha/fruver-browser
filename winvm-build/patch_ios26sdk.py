#!/usr/bin/env python3
"""Patch UTM v5.0.9-2 sources to compile with the iOS 26 SDK (Xcode 26.x).

The upstream release was built with the iOS 27 SDK. A handful of call sites use
iOS 27-only SwiftUI symbols without a `canImport(_version:)` guard, which breaks
compilation against the iOS 26 SDK even inside `#available(iOS 27, *)` branches
(the symbols do not exist in the older SDK at all). Every one of them has an
iOS 26 fallback branch, so we drop the iOS 27 path entirely:

1. Platform/iOS/UTMExternalSceneDelegate.swift - external display scene accessory
   (Info.plist based scene configuration keeps working on all iOS versions).
2. Platform/Shared/VMToolbarModifier.swift - toolbar item visibility priority
   (falls back to groupedToolbarContent).
3. Platform/iOS/VMWindowView.swift - dismissal confirmation dialog before
   closing a running VM window.

Usage: python3 patch_ios26sdk.py /path/to/UTM
"""
import sys

REPLACEMENTS = [
    # (path, old, new)
    (
        "Platform/iOS/UTMExternalSceneDelegate.swift",
        """        if #available(iOS 27, *) {
            sceneAccessory {
                ExternalNonInteractiveAccessory {
                    UTMSingleWindowView()
                }
            }
        } else {
            self
        }
""",
        """        self
""",
    ),
    (
        "Platform/Shared/VMToolbarModifier.swift",
        """        #if os(iOS)
        if #available(iOS 27, *) {
            content.toolbar {
                prioritizedToolbarContent
            }
        } else {
            content.toolbar {
                groupedToolbarContent
            }
        }
        #else
""",
        """        #if os(iOS)
        content.toolbar {
            groupedToolbarContent
        }
        #else
""",
    ),
    (
        "Platform/iOS/VMWindowView.swift",
        """        if #available(iOS 27, *) {
            content.dismissalConfirmationDialog("This virtual machine is still running.", shouldPresent: isLastWindowOfRunningVM) {
                Button("Stop", role: .destructive) {
                    session.powerDown()
                }
            } message: {
                Text("Closing the window stops the virtual machine. Any unsaved changes will be lost.")
            }
        } else {
            content
        }
""",
        """        content
""",
    ),
]

# VMToolbarModifier.swift: remove the whole prioritizedToolbarContent property
# (it uses iOS 27-only .visibilityPriority and is only called from the branch
# patched away above).


def strip_prioritized_toolbar(text: str) -> str:
    lines = text.splitlines(keepends=True)
    decl = next(i for i, l in enumerate(lines) if "var prioritizedToolbarContent" in l)
    start = next(j for j in range(decl, -1, -1) if "/// Separate items" in lines[j])
    end = None
    depth = 0
    seen_brace = False
    for k in range(decl, len(lines)):
        depth += lines[k].count("{") - lines[k].count("}")
        if "{" in lines[k]:
            seen_brace = True
        if seen_brace and depth == 0:
            end = k  # closing "    }" line
            break
    if end is None:
        raise SystemExit("could not find end of prioritizedToolbarContent")
    if lines[end + 1].strip() != "#endif":
        raise SystemExit(f"unexpected line after property: {lines[end + 1]!r}")
    del lines[start:end + 1]  # remove the property; keep the #endif that closes #if os(iOS)
    return "".join(lines)


def main() -> None:
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    import os

    root = os.path.abspath(root)
    for rel, old, new in REPLACEMENTS:
        path = os.path.join(root, rel)
        with open(path, "r", encoding="utf-8") as f:
            text = f.read()
        if text.count(old) != 1:
            raise SystemExit(f"{rel}: expected exactly 1 match, found {text.count(old)}")
        text = text.replace(old, new)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"patched: {rel}")

    rel = "Platform/Shared/VMToolbarModifier.swift"
    path = os.path.join(root, rel)
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    text = strip_prioritized_toolbar(text)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    print("patched: removed prioritizedToolbarContent (iOS 27-only)")


if __name__ == "__main__":
    main()
