#!/usr/bin/env python3
"""Patch LinuxRunner to default package managers to China mirrors (TUNA/USTC).

Only the package repository configuration is touched; archive keys, trust and
download-side integrity checks are kept unchanged. Files patched:

- app/iSH.xcconfig                      bundled Alpine rootfs download URL
- app/gen_apk_repositories.py           Alpine apk repositories.txt
- app/LinuxRunner/DebianBootstrap.c     Debian apt sources.list + Arch pacman mirrorlist
- app/LinuxRunner/ArchInstaller.swift   Arch rootfs download mirror list
- GUISupport.bundle/initialize-*.sh     first-start mirror setup for
                                        ubuntu/kali/fedora/void/manjaro

Usage: python3 patch_china_mirrors.py /path/to/LinuxRunner
"""
import os
import sys

TUNA = "https://mirrors.tuna.tsinghua.edu.cn"
USTC = "https://mirrors.ustc.edu.cn"

REPLACEMENTS = [
    # 1. Bundled Alpine rootfs download (protocol prefix added by download-root.sh)
    (
        "app/iSH.xcconfig",
        "ROOTFS_URL = dl-cdn.alpinelinux.org/alpine/v3.24/releases/aarch64/alpine-minirootfs-3.24.2-aarch64.tar.gz",
        "ROOTFS_URL = mirrors.tuna.tsinghua.edu.cn/alpine/v3.24/releases/aarch64/alpine-minirootfs-3.24.2-aarch64.tar.gz",
    ),
    # 2. Alpine apk repositories.txt shipped in the app bundle
    (
        "app/gen_apk_repositories.py",
        "repos_file.append(f'https://dl-cdn.alpinelinux.org/alpine/{version}/{repo}')",
        "repos_file.append(f'" + TUNA + "/alpine/{version}/{repo}')",
    ),
    # 3a. Debian bootstrap: apt sources.list (trixie)
    (
        "app/LinuxRunner/DebianBootstrap.c",
        "CONFIG(\"etc/apt/sources.list\",\"deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://deb.debian.org/debian trixie main\\ndeb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://security.debian.org/debian-security trixie-security main\\n\",0644);",
        "CONFIG(\"etc/apt/sources.list\",\"deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] " + TUNA + "/debian trixie main\\ndeb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] " + TUNA + "/debian-security trixie-security main\\n\",0644);",
    ),
    # 3b. Arch bootstrap: pacman mirrorlist fallback list -> China mirrors first
    (
        "app/LinuxRunner/DebianBootstrap.c",
        "\" for m in dk.mirror de.mirror fl.us.mirror eu.mirror; do echo \\\"Server = http://$m.archlinuxarm.org/\\\\$arch/\\\\$repo\\\"; done >> /etc/pacman.d/mirrorlist\\n\"",
        "\" for m in mirrors.tuna.tsinghua.edu.cn mirrors.ustc.edu.cn; do echo \\\"Server = https://$m/archlinuxarm/\\\\$arch/\\\\$repo\\\"; done >> /etc/pacman.d/mirrorlist\\n\"",
    ),
    # 4. Arch rootfs download mirrors (app-side fetch order)
    (
        "app/LinuxRunner/ArchInstaller.swift",
        "static let mirrors = [\"https://fl.us.mirror.archlinuxarm.org/aarch64\", \"https://de.mirror.archlinuxarm.org/aarch64\", \"https://eu.mirror.archlinuxarm.org/aarch64\"]",
        "static let mirrors = [\"" + TUNA + "/archlinuxarm/aarch64\", \"" + USTC + "/archlinuxarm/aarch64\", \"https://fl.us.mirror.archlinuxarm.org/aarch64\"]",
    ),
    # 5. Manjaro first start: pacman mirrorlist
    (
        "app/LinuxRunner/GUISupport.bundle/initialize-manjaro.sh",
        "printf 'Server = https://mirror.manjaro.org/arm-stable/$repo/$arch\\nServer = https://ftp.halifax.rwth-aachen.de/manjaro/arm-stable/$repo/$arch\\n' > /etc/pacman.d/mirrorlist",
        "printf 'Server = " + TUNA + "/manjaro/arm-stable/$repo/$arch\\nServer = " + USTC + "/manjaro/arm-stable/$repo/$arch\\n' > /etc/pacman.d/mirrorlist",
    ),
]

INSERTIONS = [
    # Ubuntu (also covers Pop!_OS / Zorin OS, which are layered on this base)
    (
        "app/LinuxRunner/GUISupport.bundle/initialize-ubuntu.sh",
        "printf 'distribution=ubuntu\\nbase_validation=passed\\n'",
        """echo 'UBUNTU_INIT: defaulting apt mirrors to China (TUNA)'
# Keys and repository trust are untouched; only the mirror host is rewritten.
find /etc/apt -type f \\( -name '*.list' -o -name '*.sources' \\) 2>/dev/null | while read -r aptfile; do
    sed -i -e 's|http://archive.ubuntu.com/ubuntu|TUNA_HOST/ubuntu|g' \\
           -e 's|https://archive.ubuntu.com/ubuntu|TUNA_HOST/ubuntu|g' \\
           -e 's|http://security.ubuntu.com/ubuntu|TUNA_HOST/ubuntu|g' \\
           -e 's|https://security.ubuntu.com/ubuntu|TUNA_HOST/ubuntu|g' \\
           -e 's|http://ports.ubuntu.com/ubuntu-ports|TUNA_HOST/ubuntu-ports|g' \\
           -e 's|https://ports.ubuntu.com/ubuntu-ports|TUNA_HOST/ubuntu-ports|g' "$aptfile"
done
printf 'distribution=ubuntu\\nbase_validation=passed\\n'""",
    ),
    # Kali
    (
        "app/LinuxRunner/GUISupport.bundle/initialize-kali.sh",
        "printf 'distribution=kali\\nbase_validation=passed\\n'",
        """echo 'KALI_INIT: defaulting apt mirror to China (TUNA)'
mkdir -p /etc/apt/sources.list.d
cat > /etc/apt/sources.list.d/kali.sources.new <<'KSRCEOF'
Types: deb
URIs: TUNA_HOST/kali
Suites: kali-rolling
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/kali-archive-keyring.gpg
KSRCEOF
mv /etc/apt/sources.list.d/kali.sources.new /etc/apt/sources.list.d/kali.sources
rm -f /etc/apt/sources.list
printf 'distribution=kali\\nbase_validation=passed\\n'""",
    ),
    # Fedora (before the first dnf operation that needs the network)
    (
        "app/LinuxRunner/GUISupport.bundle/initialize-fedora.sh",
        "echo 'FEDORA_INIT: checking the existing RPM database and dependencies'",
        """echo 'FEDORA_INIT: defaulting dnf mirrors to China (TUNA)'
for repoconf in /etc/yum.repos.d/*.repo; do
    [ -f "$repoconf" ] && sed -i -e 's|download.fedoraproject.org/pub/fedora/linux|mirrors.tuna.tsinghua.edu.cn/fedora|g' \\
                                -e 's|download.example/pub/fedora/linux|mirrors.tuna.tsinghua.edu.cn/fedora|g' \\
                                -e 's|dl.fedoraproject.org/pub/fedora/linux|mirrors.tuna.tsinghua.edu.cn/fedora|g' "$repoconf"
done
echo 'FEDORA_INIT: checking the existing RPM database and dependencies'""",
    ),
    # Void Linux (xbps)
    (
        "app/LinuxRunner/GUISupport.bundle/initialize-void.sh",
        "printf 'distribution=void\\nbase_validation=passed\\n'",
        """echo 'VOID_INIT: defaulting xbps mirror to China (TUNA)'
mkdir -p /etc/xbps.d
for repoconf in /usr/share/xbps.d/*-repository-*.conf /etc/xbps.d/*-repository-*.conf; do
    [ -f "$repoconf" ] && sed -i -e 's|repo-default.voidlinux.org|mirrors.tuna.tsinghua.edu.cn/voidlinux|g' \\
                                 -e 's|repo.voidlinux.org|mirrors.tuna.tsinghua.edu.cn/voidlinux|g' "$repoconf"
done
printf 'distribution=void\\nbase_validation=passed\\n'""",
    ),
]


def main() -> None:
    root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
    for rel, old, new in REPLACEMENTS + INSERTIONS:
        path = os.path.join(root, rel)
        with open(path, "r", encoding="utf-8") as f:
            text = f.read()
        if text.count(old) != 1:
            raise SystemExit(f"{rel}: expected exactly 1 match, found {text.count(old)}")
        text = text.replace(old, new.replace("TUNA_HOST", TUNA))
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        print("patched:", rel)
    print("china mirrors patch applied (TUNA primary, USTC fallback)")


if __name__ == "__main__":
    main()
