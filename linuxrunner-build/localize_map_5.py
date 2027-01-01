# -*- coding: utf-8 -*-
"""zh-CN UI string mappings for LinuxRunner (part 5): interpolated UI strings."""

MAPPING = {
    "Launch ": "启动 ",
    "Needs ": "需要 ",
    "Desktop status: \\(title)": "桌面状态：\\(title)",
    "\\(coreSummary) · \\(deviceGB) GB memory": "\\(coreSummary) · \\(deviceGB) GB 内存",
    "Recommended \\(Self.format(recommendedMB))": "推荐 \\(Self.format(recommendedMB))",
    "iOS allows LinuxRunner about \\(Self.format(allowanceMB)) now": "iOS 当前允许 LinuxRunner 使用约 \\(Self.format(allowanceMB))",
    "Downloading \\(Int(progress * 100))%": "下载中 \\(Int(progress * 100))%",
    "Install with \\(installer.name)": "用 \\(installer.name) 安装",
    "Install \\(installer.image.name)": "安装 \\(installer.image.name)",
    "Install \\(option.title)": "安装 \\(option.title)",
    "Create \\(username) in the active Linux environment?": "在当前 Linux 环境中创建 \\(username)？",
    "Password for \\(name)": "\\(name) 的密码",
    "Paired with \\(device)": "已与 \\(device) 配对",
    "Remove \\(removeName) and keep its home?": "移除 \\(removeName) 并保留其主目录？",
    "Other installed packages depend on \\(item.package) and are removed with it.":
        "其他已安装软件包依赖 \\(item.package)，将随之一并卸载。",
    "Nothing to change: \\(item.package) is already in the requested state.":
        "无需更改：\\(item.package) 已处于目标状态。",
    "All Packages (\\(filtered.count))": "全部软件包（\\(filtered.count)）",
    "Transferred \\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))":
        "已传输 \\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))",
    "Last checked \\(checked.formatted(.relative(presentation: .named)))":
        "上次检查：\\(checked.formatted(.relative(presentation: .named)))",
    "\\(mode.title) Log": "\\(mode.title) 日志",
    "QR code for \\(lan)": "\\(lan) 的二维码",
    "\\(shown.count) of \\(sampler.processes.count)": "\\(shown.count) / \\(sampler.processes.count)",
    "Elapsed \\(Int(state.elapsed)) seconds": "已用时 \\(Int(state.elapsed)) 秒",
    "Pairing code \\(code)": "配对代码 \\(code)",
    "Shared folder: /home/mobile/Downloads": "共享文件夹：/home/mobile/Downloads",
    "Start the Linux runtime to add folders.": "启动 Linux 运行时后才能添加文件夹。",
    "LinuxRunner runs real ARM64 Linux programs on this iPhone with its own interpreter — no virtual machine.":
        "LinuxRunner 用自带解释器在这台 iPhone 上运行真正的 ARM64 Linux 程序——无需虚拟机。",
    "Kali's official ARM64 root filesystem (\\(KaliImage.version)), checked against its published SHA-256; packages come from Kali's signed archive. The image's preset root and kali passwords are locked at first start; you create your own account next. Runs with LinuxRunner, without a Linux kernel or systemd.":
        "Kali 官方 ARM64 根文件系统（\\(KaliImage.version)），对照其公布的 SHA-256 校验；软件包来自 Kali 签名仓库。镜像预置的 root 和 kali 密码会在首次启动时锁定，随后由你创建自己的账户。与 LinuxRunner 一起运行，无 Linux 内核和 systemd。",
    "Void Linux's official ARM64 ROOTFS (\\(VoidImage.version)), checked against Void's signed checksum; packages come from Void's signed xbps repositories. The image's preset root password is locked at first start; you create your own account next. Runs with LinuxRunner, without a Linux kernel or runit.":
        "Void Linux 官方 ARM64 ROOTFS（\\(VoidImage.version)），对照 Void 签名校验和验证；软件包来自 Void 签名的 xbps 仓库。镜像预置的 root 密码会在首次启动时锁定，随后由你创建自己的账户。与 LinuxRunner 一起运行，无 Linux 内核和 runit。",
    "Repair runs native maintainer scripts and keeps a package-database metadata checkpoint inside Linux. It is not a full snapshot or automatic rollback. APT dependency repair asks for confirmation before changing packages. Safe diagnostic mode: use Diagnose and Check Dependencies before repair.":
        "修复会运行原生维护脚本，并在 Linux 内保留软件包数据库元数据检查点。它不是完整快照或自动回滚。APT 依赖修复在更改软件包前会请求确认。安全诊断模式：修复前先使用“诊断”和“检查依赖”。",
    "Server Mode keeps the screen awake while LinuxRunner is open (iOS never pauses an app that is on screen) and turns on Keep Linux Running in Background for when you leave it. The screensaver is black with dim text that moves every 20 seconds, so nothing stays lit in one place on OLED screens. For a phone that stays plugged in: turn on iOS Settings › Battery › Charging › 80% Limit (or Optimized Charging) to protect the battery, keep the iPhone somewhere cool and out of a case, and use Wi-Fi. Guided Access (iOS Settings › Accessibility) can keep LinuxRunner on screen.":
        "服务器模式在 LinuxRunner 打开时保持屏幕常亮（iOS 不会暂停屏幕上的应用），并为你离开时开启“后台保持 Linux 运行”。屏保为黑底暗字，文字每 20 秒移动一次，避免 OLED 屏幕局部长期发光。对于长期插电的手机：建议开启 iOS 设置 › 电池 › 充电 › 80% 上限（或优化充电）以保护电池，把 iPhone 放在阴凉处并取下保护壳，使用 Wi-Fi。引导式访问（iOS 设置 › 辅助功能）可让 LinuxRunner 保持在屏幕上。",
    "JIT works on the iOS versions StikDebug supports; on iOS 26 and later, newer devices use its universal.js script. It needs Wi-Fi with LocalDevVPN while activating; once active it lasts until LinuxRunner is closed. The JIT translates guest code to native ARM64 and falls back to the interpreter for anything it does not handle, so programs behave the same either way. Measured speed-ups depend on the workload.":
        "JIT 在 StikDebug 支持的 iOS 版本上可用；iOS 26 及以上，较新设备使用其 universal.js 脚本。激活期间需要连接 Wi-Fi 和 LocalDevVPN；激活后持续到 LinuxRunner 关闭为止。JIT 把客户机代码转译为原生 ARM64，遇到无法处理的指令回退到解释器，因此两种模式下程序行为一致。实际提速取决于工作负载。",
}
