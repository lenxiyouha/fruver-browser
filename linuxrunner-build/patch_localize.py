#!/usr/bin/env python3
"""Apply zh-CN localization to LinuxRunner sources.

- Swift UI strings: replaces the first string argument of common SwiftUI APIs
  (Text/Label/Button/Section/TextField/Toggle/Picker/navigationTitle/
  confirmationDialog/alert) when the full literal matches the mapping.
  Strings that are not in the mapping are left untouched, so interpolated or
  truncated matches are safe.
- ObjC UI strings: replaces @"..." literals that match the mapping.

Usage: python3 patch_localize.py /path/to/LinuxRunner
"""
import glob
import importlib.util
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

SWIFT_API = (
    r"\b(Text|Label|Button|Section|TextField|Toggle|Picker|"
    r"navigationTitle|confirmationDialog|alert)\(\s*"
    r'"((?:[^"\\]|\\.)*)"'
)
SWIFT_RE = re.compile(SWIFT_API)
OBJC_RE = re.compile(r'@"((?:[^"\\]|\\.)*)"')


def load_mapping() -> dict:
    mapping = {}
    for i in (1, 2, 3, 4, 5):
        path = os.path.join(HERE, f"localize_map_{i}.py")
        if not os.path.isfile(path):
            continue
        spec = importlib.util.spec_from_file_location(f"localize_map_{i}", path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        mapping.update(mod.MAPPING)
    return mapping


def main() -> None:
    root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
    mapping = load_mapping()
    print(f"loaded {len(mapping)} zh-CN mappings")

    hits = 0
    misses = set()
    files = sorted(glob.glob(os.path.join(root, "app", "LinuxRunner", "*.swift")))
    files += sorted(glob.glob(os.path.join(root, "app", "*.m")))
    for path in files:
        with open(path, "r", encoding="utf-8") as f:
            text = f.read()
        is_swift = path.endswith(".swift")
        regex = SWIFT_RE if is_swift else OBJC_RE

        def repl(m: re.Match) -> str:
            nonlocal hits
            if is_swift:
                api, literal = m.group(1), m.group(2)
            else:
                api, literal = None, m.group(1)
            if literal in mapping:
                hits += 1
                if is_swift:
                    return f'{api}("{mapping[literal]}"'
                return f'@"{mapping[literal]}"'
            if is_swift and not literal.startswith("\\"):
                misses.add(literal)
            return m.group(0)

        new = regex.sub(repl, text)
        if new != text:
            with open(path, "w", encoding="utf-8") as f:
                f.write(new)
            print("localized:", os.path.relpath(path, root))
    print(f"replaced {hits} strings; unmapped simple UI strings: {len(misses)}")
    if os.environ.get("LOCALIZE_VERBOSE"):
        for s in sorted(misses):
            print("  MISS:", repr(s))


if __name__ == "__main__":
    main()
