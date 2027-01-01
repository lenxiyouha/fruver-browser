# -*- coding: utf-8 -*-
"""zh-CN UI string mappings for LinuxRunner (part 3): ModesView, SetupWizard, etc."""

MAPPING = {
    # ── ModesView ─────────────────────────────────────────────────
    "Self-Hosting": "自托管服务",
    "Media, books and file servers for your home network. They run while LinuxRunner is open, or in the background when Keep Linux Running in Background is on; iOS can still pause them.":
        "面向家庭网络的媒体、图书和文件服务器。LinuxRunner 打开时运行；开启“后台保持 Linux 运行”后也可在后台运行，但 iOS 仍可能将其暂停。",
    "Modes are off until you start them and stop when Linux stops. Installs use \\(DesktopCatalog.distributionName(DesktopCatalog.activeDistribution()))'s own packages (network needed once). Network modes are reachable only by devices on the same Wi-Fi while LinuxRunner is open or running in the background.":
        "模式在你启动前保持关闭，Linux 停止时随之停止。安装使用 \\(DesktopCatalog.distributionName(DesktopCatalog.activeDistribution())) 自带的软件包（需联网一次）。只有 LinuxRunner 打开或后台运行时，同一 Wi-Fi 下的设备才能访问这些网络服务。",
    "Modes": "模式",
    "~/": "~/",
    "A folder inside your Linux home, for example Media or Music/Films, or an external drive shared in Settings › File Sharing (/mnt/…). Home folders are created if missing; used the next time \\(mode.title) starts.":
        "Linux 主目录内的文件夹（例如 Media 或 Music/Films），或在 设置 › 文件共享 中共享的外接驱动器（/mnt/…）。主目录中的文件夹若不存在会自动创建；在 \\(mode.title) 下次启动时使用。",
    "External Drives and Shared Folders": "外接驱动器与共享文件夹",
    "Folder": "文件夹",
    "Uninstall": "卸载",
    "Removes the server program. Your media, libraries, settings and the folders in your home stay, so installing again picks up where you left off.":
        "仅移除服务程序。你的媒体、库、设置和主目录中的文件夹都会保留，重新安装后可继续使用。",
    "Turn \\(DesktopCatalog.distributionName(DesktopCatalog.activeDistribution())) into an AI workstation, a remote desktop, a web lab, a file server or a retro console, only when you want.":
        "把 \\(DesktopCatalog.distributionName(DesktopCatalog.activeDistribution())) 变成 AI 工作站、远程桌面、Web 实验室、文件服务器或复古游戏机，需要时才开启。",
    "Connect with any Remote Desktop app, then type this password on the LinuxRunner login screen that appears (leave the app's own user name and password empty). It changes every time the desktop starts.":
        "用任意远程桌面应用连接，然后在弹出的 LinuxRunner 登录界面输入此密码（把该应用自带的用户名和密码留空）。密码在每次桌面启动时更换。",
    "Finder, Windows and Files (SMB)": "访达、Windows 和文件（SMB）",
    "Web browser and WebDAV apps": "网页浏览器与 WebDAV 应用",
    "New Password": "新密码",
    "Shared folder": "共享文件夹",
    "From any device in your tailnet": "来自 tailnet 中的任何设备",
    "Sign In to Tailscale": "登录 Tailscale",
    "Sign in with your Tailscale account in Safari and approve this iPhone; it then joins your tailnet.":
        "在 Safari 中登录你的 Tailscale 账户并授权这台 iPhone，它便会加入你的 tailnet。",
    "Connecting to Tailscale…": "正在连接 Tailscale…",
    "To block ads on a device, set its DNS server to this iPhone's Wi-Fi address (Wi-Fi settings › Configure DNS › Manual). Keep Linux Running in Background so it keeps answering.":
        "要屏蔽某设备上的广告，把它的 DNS 服务器设为这台 iPhone 的 Wi-Fi 地址（Wi-Fi 设置 › 配置 DNS › 手动）。请开启“后台保持 Linux 运行”以便持续生效。",
    "Transcoding: software (FFmpeg on the CPU). LinuxRunner gives Linux no video hardware, so prefer clients that play your files directly.":
        "转码：软件方式（CPU 上的 FFmpeg）。LinuxRunner 未给 Linux 提供视频硬件，建议使用直接播放文件的客户端。",
    "Show Log": "显示日志",
    "Server Mode (24/7)": "服务器模式（全天候）",
    "Keep this iPhone running your services around the clock": "让这台 iPhone 全天候运行你的服务",
    "Connect a charger: a server drains the battery in hours.": "请连接充电器：服务器模式数小时就会耗尽电池。",
    "Screensaver after": "屏保延时",
    "1 minute": "1 分钟",
    "2 minutes": "2 分钟",
    "10 minutes": "10 分钟",
    "Lowest brightness while the screensaver shows": "屏保显示时使用最低亮度",
    "Restart running services after LinuxRunner restarts": "LinuxRunner 重启后自动重启正在运行的服务",
    "Restarted after launch: ": "启动后已重启：",
    # ── SetupWizard ───────────────────────────────────────────────
    "Setup installs Linux, creates your account and prepares the graphical desktop. Everything can be changed later in Settings.":
        "设置向导会安装 Linux、创建你的账户并准备图形桌面。之后随时可在“设置”中修改。",
    "Configure an existing environment or install another distribution. Your files and accounts are preserved.":
        "配置现有环境或安装其他发行版。你的文件和账户都会保留。",
    "Debian is recommended. Arch Linux ARM is a rolling release with pacman and experimental X11/Wayland desktops. Fedora offers experimental DNF userspace with a lightweight X11 desktop. Ubuntu Base uses APT; Pop!_OS and Zorin OS build on it, and Void Linux is an independent, very light rolling release. Kali Linux is the official Kali userspace with its Xfce desktop and optional standard tools; kernel-level features such as monitor-mode Wi-Fi, raw packet capture and kernel modules are not available on iOS. Alpine is small and mainly for the terminal. SteamOS ARM64 is experimental: it is installed from Valve's SteamFrame recovery image (not official SteamOS support; Steam games are not supported). Desktop compatibility varies.":
        "推荐 Debian。Arch Linux ARM 是使用 pacman 的滚动发行版，带实验性的 X11/Wayland 桌面。Fedora 提供实验性的 DNF 用户态和轻量 X11 桌面。Ubuntu Base 使用 APT；Pop!_OS 和 Zorin OS 基于它构建；Void Linux 是独立、极轻量的滚动发行版。Kali Linux 是官方 Kali 用户态，带 Xfce 桌面和可选标准工具；iOS 上无法使用监听模式 Wi-Fi、原始抓包和内核模块等内核级功能。Alpine 体积小，主要面向终端。SteamOS ARM64 为实验性：从 Valve 的 SteamFrame 恢复镜像安装（非官方 SteamOS 支持；不支持 Steam 游戏）。各发行版桌面兼容性不一。",
    "Debian GNU/Linux 13 (ARM64) — recommended": "Debian GNU/Linux 13 (ARM64) — 推荐",
    "Arch Linux ARM (ARM64)": "Arch Linux ARM (ARM64)",
    "Fedora Linux 44 (ARM64)": "Fedora Linux 44 (ARM64)",
    "Pop!_OS 24.04 (ARM64)": "Pop!_OS 24.04 (ARM64)",
    "Zorin OS 18 (ARM64)": "Zorin OS 18 (ARM64)",
    "Void Linux (ARM64)": "Void Linux (ARM64)",
    "NixOS \\(ImageDistribution.nixos.version) (ARM64) — experimental": "NixOS \\(ImageDistribution.nixos.version) (ARM64) — 实验性",
    "Manjaro ARM (ARM64) — experimental": "Manjaro ARM (ARM64) — 实验性",
    "openSUSE Tumbleweed (ARM64) — experimental": "openSUSE Tumbleweed (ARM64) — 实验性",
    "Gentoo (ARM64) — experimental": "Gentoo (ARM64) — 实验性",
    "Kali Linux \\(KaliImage.version) (ARM64)": "Kali Linux \\(KaliImage.version) (ARM64)",
    "Alpine Linux 3.24 (ARM64)": "Alpine Linux 3.24 (ARM64)",
    "SteamOS ARM64 — experimental": "SteamOS ARM64 — 实验性",
    "Already Installed": "已安装",
    "Configure ": "配置 ",
    "Uses the existing environment, accounts and files. Switching environments takes effect after relaunch.":
        "使用现有环境、账户和文件。切换环境在重新启动后生效。",
    "Linux is installed and selected. Close LinuxRunner completely (swipe it away in the app switcher) and open it again — setup continues with your account.":
        "Linux 已安装并选定。请彻底关闭 LinuxRunner（在应用切换器中上滑移除）后重新打开——设置将接着配置你的账户。",
    "iOS allows one Linux runtime per app launch, so this restart is needed once.":
        "iOS 限制每次启动只允许一个 Linux 运行时，因此需要重启一次。",
    "Linux is ready": "Linux 已就绪",
    "Add applications any time from Packages › App Catalog.":
        "随时可在 软件包 › 应用目录 中添加应用。",
    "Open Desktop": "打开桌面",
    "Try Again": "重试",
    "Official Debian packages, checked against Debian's signed index. The desktop, sound and account tools are added in the next steps.":
        "官方 Debian 软件包，对照 Debian 签名索引校验。桌面、声音和账户工具将在后续步骤安装。",
    "Official signed Arch Linux ARM packages. Verified downloads are kept for retry. First-start configuration finishes before desktop packages are installed.":
        "官方签名的 Arch Linux ARM 软件包。校验过的下载会保留以便重试。首次启动配置完成后才安装桌面组件。",
    "Install Fedora Linux": "安装 Fedora Linux",
    "Install Kali Linux": "安装 Kali Linux",
    "Install Void Linux": "安装 Void Linux",
    "Install Alpine": "安装 Alpine",
    "Close LinuxRunner completely and open it again to continue.":
        "请彻底关闭 LinuxRunner 后重新打开以继续。",
    "Use an existing account": "使用现有账户",
    "Lowercase letters, digits, - and _. LinuxRunner stores only Linux's own password hash, never the password.":
        "小写字母、数字、- 和 _。LinuxRunner 只保存 Linux 自身的密码哈希，绝不保存明文密码。",
    "SteamOS Plasma X11": "SteamOS Plasma X11",
    "SteamOS includes the Plasma desktop; LinuxRunner adds its display bridge. This experiment uses software rendering.":
        "SteamOS 自带 Plasma 桌面；LinuxRunner 添加其显示桥接。此实验使用软件渲染。",
    "Desktop components checked": "桌面组件已检查",
    "Check SteamOS Desktop": "检查 SteamOS 桌面",
    "Choose a Desktop": "选择桌面",
    "Each desktop comes from \\(DesktopCatalog.distributionName(distro))'s own packages (network needed). The display, input and file-sharing components every desktop uses are installed first. You can add or switch desktops later in Settings › Desktop Environment; existing settings and files are kept.":
        "每个桌面都来自 \\(DesktopCatalog.distributionName(distro)) 自带的软件包（需联网）。所有桌面都要用到的显示、输入和文件共享组件会先安装。之后可在 设置 › 桌面环境 中添加或切换桌面；现有设置和文件都会保留。",
    "Retry": "重试",
    "The package log is kept; Settings › Repair Center can check and repair the package database without deleting your files.":
        "软件包日志会保留；设置 › 修复中心 可以检查并修复软件包数据库，不会删除你的文件。",
    "Kali Tools (Optional)": "Kali 工具（可选）",
    "Kali's standard tool selection (kali-linux-default) from Kali's signed archive: about 1.5 GB to download and 6 GB installed. Tools that need kernel access, such as monitor-mode Wi-Fi, raw packet capture or kernel modules, install but cannot use those features on iOS.":
        "来自 Kali 签名仓库的标准工具集（kali-linux-default）：约 1.5 GB 下载、6 GB 安装。需要内核权限的工具（如监听模式 Wi-Fi、原始抓包、内核模块）可以安装，但在 iOS 上无法使用相应功能。",
    "Kali standard tools installed": "Kali 标准工具已安装",
    "Install Kali Standard Tools": "安装 Kali 标准工具",
    "Install Prepared SteamOS Archive": "安装已下载的 SteamOS 归档",
    "This build has no supported SteamOS manifest.": "此构建没有受支持的 SteamOS 清单。",
    "Keep LinuxRunner open while it installs.": "安装期间请保持 LinuxRunner 前台运行。",
    # ── SteamOSInstaller ─────────────────────────────────────────
    "Experimental SteamOS image: installed-package inspection is available. Repository updates and package changes are not enabled.":
        "实验性 SteamOS 镜像：可查看已安装软件包。未启用仓库更新和软件包变更。",
    # ── Environment / Diagnostics / UbuntuInstaller ──────────────
    "Verified: passed LinuxRunner's automated Mac tests. Partial: works with known gaps. Experimental: works in testing with open issues. Untested: no test evidence yet. Installation uses Debian's package manager in a Linux terminal.":
        "Verified：通过了 LinuxRunner 的自动化 Mac 测试。Partial：可用但有已知缺口。Experimental：测试中可用且仍有未决问题。Untested：尚无测试依据。安装通过 Linux 终端使用 Debian 的软件包管理器完成。",
    "Output, dependency plans and progress open in a Linux terminal. Removal asks for confirmation there. Close the terminal when finished, then refresh the installed list. Cancellation during configuration may require Repair Center.":
        "输出、依赖方案和进度会在 Linux 终端中显示。卸载会在终端中请求确认。完成后关闭终端，然后刷新已安装列表。配置阶段取消操作可能需要使用修复中心。",
    "GPU utilisation cannot be measured through public iOS APIs and is not shown. Values refresh every \\(Int(TaskSampler.interval)) seconds.":
        "公开 iOS API 无法测量 GPU 利用率，因此不显示。数值每 \\(Int(TaskSampler.interval)) 秒刷新。",
    "Private guest memory (shared mappings counted separately)": "客户机私有内存（共享映射单独计数）",
    "Enables external output and opens trackpad controls when a separate display and desktop frame are available.":
        "当有独立显示器和桌面画面可用时，启用外接输出并打开触控板控制。",
    "Wireless Display (AirPlay)…": "无线显示（AirPlay）…",
    "iOS screen capability: up to \\(maximum) Hz. This is not measured Linux frame rate.":
        "iOS 屏幕能力：最高 \\(maximum) Hz。这不是实测的 Linux 帧率。",
    "Host screen capabilities; these are not additional guest resolution or refresh-rate controls.":
        "宿主屏幕能力；这不是额外的客户机分辨率或刷新率控制。",
    "Hyprland effects": "Hyprland 特效",
    "Open Desktop starts": "打开桌面即启动",
    "This installation has no Vulkan driver (Frameworks/KosmicKrisp.framework). If you re-signed the app, keep its frameworks when signing.":
        "此安装缺少 Vulkan 驱动（Frameworks/KosmicKrisp.framework）。如果你重签了应用，签名时请保留其 frameworks。",
    "Linux gets a virtual GPU through Mesa's virgl driver, translated to Metal by ANGLE. Desktops, Hyprland, Plasma and SteamOS composite with it; each application picks its own renderer below. If the GPU does not start, LinuxRunner uses software and says why.":
        "Linux 通过 Mesa 的 virgl 驱动获得虚拟 GPU，由 ANGLE 转译为 Metal。桌面、Hyprland、Plasma 和 SteamOS 用它合成画面；每个应用在下方自选渲染器。若 GPU 无法启动，LinuxRunner 会使用软件渲染并说明原因。",
    "Linux applications get Vulkan through the distribution's own Mesa Venus driver, run on the iPhone GPU by KosmicKrisp (Mesa's Vulkan driver on Metal). With Vulkan (Zink) below, OpenGL applications use it too: OpenGL 4.6 instead of virgl's. Needs Metal 4: an A14 or later GPU and iOS 26. Tested on a Mac; iPhone results are still being collected. If Vulkan does not start, OpenGL keeps working as before.":
        "Linux 应用通过发行版自带的 Mesa Venus 驱动获得 Vulkan，由 KosmicKrisp（Mesa 在 Metal 上的 Vulkan 驱动）运行于 iPhone GPU。配合下方的 Vulkan (Zink)，OpenGL 应用也会使用它：OpenGL 4.6 取代 virgl。需要 Metal 4：A14 或更新 GPU 与 iOS 26。已在 Mac 上测试；iPhone 结果仍在收集中。若 Vulkan 无法启动，OpenGL 将照常工作。",
    "Vulkan and OpenGL 4.6 (Zink) work with Arch Linux ARM, Manjaro, Fedora, openSUSE and NixOS. \\(DesktopCatalog.distributionName(DesktopCatalog.activeDistribution()))'s Mesa does not run them on LinuxRunner yet; its apps keep using GPU (Metal) below.":
        "Vulkan 和 OpenGL 4.6 (Zink) 适用于 Arch Linux ARM、Manjaro、Fedora、openSUSE 和 NixOS。\\(DesktopCatalog.distributionName(DesktopCatalog.activeDistribution())) 的 Mesa 暂不能在 LinuxRunner 上运行它们；其应用仍使用下方的 GPU (Metal)。",
    "Keeps the latest 20 failures across restarts. Handled guest signals are not crashes. Nonzero exits are labeled separately. Reports omit arbitrary application output and webpage contents.":
        "跨启动保留最近 20 条故障。已被处理的客户机信号不算崩溃。非零退出单独标注。报告不包含任意应用输出和网页内容。",
    "Memory Dispatch Fusion: on by default from build 884. Applies after fully closing and reopening LinuxRunner. Uses the same Asbestos engine with fewer dispatch steps per memory access (Mac: Python and Node startup 4-5% faster, ABI suites and browser tests pass). Turn off to restore the previous memory dispatch path if an app misbehaves.":
        "内存分发融合：从构建 884 起默认开启。完全关闭并重新打开 LinuxRunner 后生效。使用同一 Asbestos 引擎，每次内存访问的分发步骤更少（Mac 实测：Python 与 Node 启动快 4-5%，ABI 套件与浏览器测试全部通过）。若某个应用表现异常，可关闭以恢复旧的内存分发路径。",
    "Experimental SteamOS image: installed-package inspection is available. Repository updates and package changes are not enabled.":
        "实验性 SteamOS 镜像：可查看已安装软件包。未启用仓库更新和软件包变更。",
    "Experimental. Downloads official Arch Linux ARM packages; each must match its SHA-256 and carry a valid signature by the Arch Linux ARM Build System key. Use Set Up Linux to configure an account and install X11 desktop components. Wayland is not supported. Requires 1.5 GB free space. Existing environments are kept.":
        "实验性功能。下载官方 Arch Linux ARM 软件包；每个包都必须通过 SHA-256 校验并带有 Arch Linux ARM 构建系统密钥的有效签名。使用“设置 Linux”配置账户并安装 X11 桌面组件。不支持 Wayland。需要 1.5 GB 可用空间。现有环境会被保留。",
}
