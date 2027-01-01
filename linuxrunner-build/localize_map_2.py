# -*- coding: utf-8 -*-
"""zh-CN UI string mappings for LinuxRunner (part 2)."""

MAPPING = {
    # ── ManagerView：文件共享 ─────────────────────────────────────
    "Link any folder from the Files app (iCloud Drive, a USB drive, a server). Linux sees it at /mnt/<name>.":
        "可关联“文件”App 中的任意文件夹（iCloud 云盘、U 盘、服务器）。Linux 会在 /mnt/<名称> 看到它。",
    "Moved, disconnected or access revoked. Reconnect it, or remove and add it again.":
        "文件夹已被移动、断开连接或撤销了访问权限。请重新连接，或移除后重新添加。",
    "Add Folder…": "添加文件夹…",
    "Start Linux to add folders.": "启动 Linux 后才能添加文件夹。",
    "Linux programs read and write the folder where Files allows it; new files belong to the default Linux user. iCloud files download when opened. Removing a link never deletes the files.":
        "Linux 程序在“文件”授权范围内读写该文件夹；新文件归属于默认 Linux 用户。iCloud 文件在打开时下载。移除关联绝不会删除文件。",
    "Remove Linked Folder?": "移除已关联的文件夹？",
    "Destination in Linux": "Linux 中的位置",
    "The selected Linux user also gets ~/Shared when that name is free. In iOS Files: On My iPhone/iPad → LinuxRunner → Shared → \\(environment.rootfsName). Each environment has its own folder.":
        "如果名称可用，所选 Linux 用户还会获得 ~/Shared。在 iOS“文件”中：我的 iPhone/iPad → LinuxRunner → Shared → \\(environment.rootfsName)。每个环境都有自己的文件夹。",
    "Import File Here": "导入文件到此",
    "New Folder": "新建文件夹",
    "Cancel Transfer": "取消传输",
    "Export Folder as ZIP": "导出文件夹为 ZIP",
    "No visible files in this folder.": "此文件夹中没有可见文件。",
    "Export This Folder as ZIP": "将此文件夹导出为 ZIP",
    "Existing Files": "已有文件",
    "Transfers stream data up to 512 MiB. Existing names are preserved. Exporting a directory creates a ZIP; links and special files are refused. Save changes before exporting a file that another app is editing.":
        "传输最多支持 512 MiB 的流式数据。已有文件名保持不变。导出目录会生成 ZIP；符号链接和特殊文件会被拒绝。导出正被其他应用编辑的文件前请先保存。",
    "Refresh": "刷新",
    "Export File": "导出文件",
    "Save to Files…": "保存到“文件”…",
    "Folder name": "文件夹名称",
    "Create": "创建",
    "Copy files here in Linux to export them. Import supports regular files up to 512 MiB and preserves existing names.":
        "在 Linux 中把文件复制到这里即可导出。导入支持最大 512 MiB 的普通文件，并保留已有文件名。",
    "Import File": "导入文件",
    "Files — tap to export": "文件 — 点按导出",
    "No files in the shared folder.": "共享文件夹中没有文件。",
    # ── ManagerView：诊断与日志 ───────────────────────────────────
    "Runtime": "运行时",
    "Guest: ARM64 · ": "客户机：ARM64 · ",
    "Host Interface Addresses": "宿主接口地址",
    "Categories: EXEC, SYSCALL, FS, MEMORY, SIGNAL, NETWORK, LOADER, UI. This export includes app events and instruction-fault metadata. Detailed syscall tracing is a developer build option.":
        "类别：EXEC、SYSCALL、FS、MEMORY、SIGNAL、NETWORK、LOADER、UI。此导出包含应用事件和指令故障元数据。详细的系统调用跟踪是开发者构建选项。",
    "Export Diagnostics": "导出诊断",
    "Runtime health": "运行时健康状态",
    "Logging": "日志",
    "Level": "级别",
    "TRACE records successful calls and has substantial overhead. Logs rotate at 1 MiB.":
        "TRACE 会记录成功的调用，开销较大。日志在 1 MiB 时轮转。",
    "Guest PID/TID (optional)": "客户机 PID/TID（可选）",
    "Syscall number (optional)": "系统调用号（可选）",
    "Apply tracing filters": "应用跟踪过滤器",
    "Live logs": "实时日志",
    "Category": "类别",
    "All": "全部",
    "Severity": "严重级别",
    "Search messages": "搜索消息",
    "Copy Filtered Logs": "复制已过滤日志",
    "Export Full Diagnostic Bundle": "导出完整诊断包",
    "Export includes redacted diagnostic records and recent display logs. Browser profiles, cookies, keys, input payloads and arbitrary application output are excluded.":
        "导出内容包含脱敏的诊断记录和最近的显示日志。浏览器配置文件、Cookie、密钥、输入载荷和任意应用输出均不包含。",
    "Developer Diagnostics": "开发者诊断",
    "Persistent storage": "持久存储",
    "Clean Temporary Files": "清理临时文件",
    "Removes only LinuxRunner's inactive installation staging files. User files, environments, packages and browser profiles are preserved.":
        "仅清理 LinuxRunner 未使用的安装暂存文件。用户文件、环境、软件包和浏览器配置文件都会保留。",
    "Remove inactive temporary installation files?": "移除未使用的临时安装文件？",
    "Retry JIT Activation?": "重试 JIT 激活？",
    "Retry JIT": "重试 JIT",
    "An earlier activation ended before verification. Save your Linux work first: another attempt may close LinuxRunner. This retries the method for this iOS version once; automatic retries remain blocked if it fails again.":
        "上一次激活在验证完成前结束。请先保存 Linux 中的工作：再次尝试可能关闭 LinuxRunner。此操作对当前 iOS 版本的方法重试一次；若再次失败，自动重试仍保持禁用。",
    "Use StikDebug Instead": "改用 StikDebug",
    "Check Again": "再次检查",
    "Enables JIT inside LinuxRunner, without opening another app. It needs this iPhone's pairing file once and LocalDevVPN connected while it enables JIT.":
        "在 LinuxRunner 内部启用 JIT，无需打开其他应用。需要先导入本机的配对文件，并在启用期间连接 LocalDevVPN。",
    "Open LocalDevVPN": "打开 LocalDevVPN",
    "Check Setup": "检查设置",
    "Enable JIT": "启用 JIT",
    "Enable at Launch": "启动时启用",
    "When LocalDevVPN is connected, JIT is enabled each time LinuxRunner opens.":
        "只要 LocalDevVPN 已连接，LinuxRunner 每次打开都会启用 JIT。",
    "Enter this code in Settings": "在设置中输入此代码",
    "Copy Code": "复制代码",
    "Waiting for Settings": "等待设置完成",
    "Open Settings": "打开设置",
    "Remove pairing": "移除配对",
    "Get StikDebug": "获取 StikDebug",
    "Mode": "模式",
    "Interpreter": "解释器",
    "Automatic checks each time you return to LinuxRunner and starts the JIT once iOS allows it; until then the interpreter runs. Interpreter never uses the JIT.":
        "“自动”会在你每次回到 LinuxRunner 时检查，并在 iOS 允许后启动 JIT；在此之前使用解释器。解释器永远不会使用 JIT。",
    "Environment": "环境",
    "Select this environment for the next launch, then reopen LinuxRunner. Its installed packages and files are preserved.":
        "选择此环境用于下次启动，然后重新打开 LinuxRunner。已安装的软件包和文件都会保留。",
    "Launch": "启动",
    "Discovery identifies installed launchers; it does not certify application compatibility. Applications launch into the shared desktop. Returning to LinuxRunner retains its windows; Stop Desktop ends the owned session.":
        "发现功能会识别已安装的启动器，但不保证应用兼容性。应用会在共享桌面中启动。回到 LinuxRunner 会保留其窗口；“停止桌面”结束其所属会话。",
    "Applications": "应用程序",
    "Status": "状态",
    "Host app resident memory, including the interpreter and guest workloads.":
        "宿主应用常驻内存，包括解释器和客户机负载。",
    "Display": "显示",
    "Shared Image Capture": "共享图像捕获",
    "Applies after restarting the desktop. Turn off to use socket capture. If shared capture is unavailable, socket capture is used automatically.":
        "重启桌面后生效。关闭后使用套接字捕获。若共享捕获不可用，会自动改用套接字捕获。",
    "Fit": "适应",
    "Actual Size": "实际大小",
    "Full Screen": "全屏",
    "External Desktop Output": "外接桌面输出",
    "Fit preserves aspect ratio. Guest resolution applies at the next desktop start; the current Xvfb session is retained while changing viewer scaling.":
        "“适应”保持纵横比。客户机分辨率在下次桌面启动时生效；调整查看器缩放不会中断当前 Xvfb 会话。",
    "Input": "输入",
    "Enables external output and opens trackpad controls when a separate display and desktop frame are available.":
        "当有独立显示器和桌面画面可用时，启用外接输出并打开触控板控制。",
    "Touchpad below the desktop in portrait": "竖屏时在桌面下方显示触控板",
    "Uses the space under the desktop on iPhone in portrait. It hides while the keyboard is open; landscape and external displays are unchanged.":
        "在 iPhone 竖屏时使用桌面下方的空间。键盘打开时会隐藏；横屏和外接显示不受影响。",
    "Touchpad sensitivity": "触控板灵敏度",
    "Mouse sensitivity": "鼠标灵敏度",
    "Scrolling sensitivity": "滚轮灵敏度",
    "Paste Clipboard Text": "粘贴剪贴板文本",
    "Slide to move, tap to click, hold and slide to drag; two fingers scroll or tap for right click in touchpad mode. Clipboard text is sent only when requested.":
        "触控板模式下：滑动移动指针、点按单击、长按拖动；双指滚动或双指点按为右键。剪贴板文本仅在请求时发送。",
    "Desktop Session": "桌面会话",
    "Restart Desktop": "重启桌面",
    "Install / Repair Desktop Components": "安装 / 修复桌面组件",
    "Changing the viewer does not replace X11 or create another Linux session. No GPU utilization or wireless performance is inferred from connection state.":
        "更换查看器不会替换 X11，也不会创建新的 Linux 会话。连接状态不代表 GPU 利用率或无线性能。",
    "Continue": "继续",
    "Save documents first. This closes applications in this desktop. Linux files and other terminal sessions are retained.":
        "请先保存文档。此操作会关闭此桌面中的应用程序。Linux 文件和其他终端会话会保留。",
    "Filters": "过滤器",
    "Component": "组件",
    "Application output is filtered and redacted. Log-tail timestamps are file modification times, not invented per-line event times.":
        "应用输出会被过滤和脱敏。日志尾部的时间戳是文件修改时间，并非逐行事件时间。",
    "Desktop Diagnostics": "桌面诊断",
    "No matching diagnostic records. Start the desktop or refresh after a failure.":
        "没有匹配的诊断记录。请启动桌面，或在失败后刷新。",
    "Share": "分享",
    "Export Diagnostic Bundle": "导出诊断包",
    "Desktop Logs": "桌面日志",
    "Next Desktop Start": "下次桌面启动",
    "Resolution": "分辨率",
    "Fit Screen": "适应屏幕",
    "Immersive Landscape": "沉浸横屏",
    "Applies after saving documents and stopping the current desktop. The existing session is not resized or interrupted.":
        "保存文档并停止当前桌面后生效。现有会话不会被调整大小或中断。",
    "Interaction": "交互",
    "Landscape uses the available display while preserving aspect ratio. Pinch to zoom; two fingers pan while zoomed, or scroll while fitted. Long press provides right click.":
        "横屏使用可用显示区域并保持纵横比。捏合缩放；缩放时双指平移，适应模式下双指滚动。长按为右键。",
    "Desktop Settings provides Fit, Actual Size and Full Screen. Use the restore button to bring controls back.":
        "桌面设置提供“适应”“实际大小”和“全屏”。使用恢复按钮可找回控件。",
    "Framebuffer Presentation": "帧缓冲呈现",
    "Metal Presentation · Experimental": "Metal 呈现 · 实验性",
    "Applies when reopening the viewer. Presents received display updates through Metal, with Core Graphics fallback. Enabled by default for SteamOS on iPad when the Linux Metal GPU is active. The Linux GPU and execution engine are selected separately in Settings › Graphics.":
        "重新打开查看器时生效。通过 Metal 呈现收到的显示更新，并支持 Core Graphics 回退。iPad 上的 SteamOS 在 Linux Metal GPU 激活时默认启用。Linux GPU 与执行引擎在 设置 › 图形 中单独选择。",
    "Execution": "执行",
    "ARM64 interpreter; JIT is not required. The renderer for Linux applications is chosen in Settings › Graphics.":
        "ARM64 解释器；不依赖 JIT。Linux 应用的渲染器在 设置 › 图形 中选择。",
    "Display & Gestures": "显示与手势",
    "System path": "系统路径",
    "Connection": "连接",
    "iOS Network Path": "iOS 网络路径",
    "Path availability is not a test of a particular server or of local-network permission. Changes are reported by iOS while this screen is open.":
        "路径可用性不代表特定服务器或本地网络权限可用。此页面打开期间，变化由 iOS 上报。",
    "Refresh Addresses": "刷新地址",
    "Host Interface Addresses": "宿主接口地址",
    "These are real host addresses, shared with iOS and other apps; LinuxRunner has no separate network namespace. Review addresses before sharing a screenshot. No network requests are sent by this screen.":
        "这些是真实的宿主地址，与 iOS 和其他应用共享；LinuxRunner 没有独立的网络命名空间。分享截图前请检查地址。此页面不会发送任何网络请求。",
    "Interfaces Available to iOS": "iOS 可用的网络接口",
    "An Ethernet adapter recognized by iOS can carry LinuxRunner connections through the host route. This list does not identify its USB chipset or grant Linux direct adapter ownership. The active connection type appears above.":
        "iOS 识别的以太网适配器可通过宿主路由承载 LinuxRunner 的连接。此列表不识别其 USB 芯片组，也不会把适配器直接交给 Linux。当前连接类型见上方。",
    "Linux TCP and UDP sockets use host sockets. Linux interface queries expose a read-only compatibility view. Host routing and local-network permission remain controlled by iOS.":
        "Linux 的 TCP/UDP 套接字使用宿主套接字。Linux 接口查询提供只读的兼容视图。宿主路由和本地网络权限仍由 iOS 控制。",
    "Nearby Wi-Fi scanning and raw interface control are unavailable through ordinary public iOS APIs. This screen does not request location access or a Wi-Fi entitlement.":
        "普通公开 iOS API 无法进行附近 Wi-Fi 扫描和原始接口控制。此页面不请求定位权限或 Wi-Fi entitlement。",
    "Capabilities": "能力",
    "Open the desktop, use the mouse, then return here to see which events iOS delivered.":
        "打开桌面并使用鼠标，然后回到这里查看 iOS 实际投递了哪些事件。",
    "Show the desktop on a connected display": "在已连接的显示器上显示桌面",
    "Connect with AirPlay": "通过 AirPlay 连接",
    "A USB-C or AirPlay display shows the desktop in its own window while input stays on this device. Choose Desktop → Use This Device as Touchpad for a separate display; mirroring alone shows the same screen on both.":
        "USB-C 或 AirPlay 显示器会在独立窗口中显示桌面，输入仍在本机进行。选择 桌面 → 将此设备用作触控板 可获得独立显示器；仅镜像时两边显示相同画面。",
    "Resolution is chosen when a desktop starts: restart it with Fit Screen for a new monitor. Software rendering is limited to 1600 × 1200.":
        "分辨率在桌面启动时确定：更换显示器后用“适应屏幕”重启桌面。软件渲染最大 1600 × 1200。",
    "Linux cannot control raw USB devices; devices iOS supports work through the interfaces above.":
        "Linux 无法直接控制原始 USB 设备；iOS 支持的设备通过上述接口工作。",
    "Wireless Linux Desktop": "无线 Linux 桌面",
    "Connect to the same Wi-Fi as an AirPlay-compatible TV, Apple TV or Mac. Open iOS Control Center → Screen Mirroring and choose it. Then open the Linux desktop. A separate display uses External Desktop Output; otherwise choose Desktop → Wireless Display → Use Full-Screen Desktop. Receiver compatibility varies. Miracast-only receivers are not supported.":
        "连接到与支持 AirPlay 的电视、Apple TV 或 Mac 相同的 Wi-Fi。打开 iOS 控制中心 → 屏幕镜像并选择目标设备，然后打开 Linux 桌面。独立显示器使用外接桌面输出；否则选择 桌面 → 无线显示 → 使用全屏桌面。接收端兼容性各异，仅支持 Miracast 的接收器不受支持。",
    "Notices & Credits": "声明与致谢",
    "Text Sharpness": "文字锐度",
    "Sharp": "锐利",
    "Balanced": "均衡",
    "Battery Saver": "省电",
    "Sharp draws terminal text at the screen's full resolution. Battery Saver uses one pixel per point, as earlier versions did on iPhone: lighter, but blurry on Retina screens.":
        "“锐利”以屏幕全分辨率绘制终端文字。“省电”每点使用一个像素（与旧版 iPhone 行为一致）：更省电，但在 Retina 屏上发虚。",
    "Font Size": "字号",
    "Cursor": "光标",
    "Block": "方块",
    "Bar": "竖线",
    "Underline": "下划线",
    "Blinking Cursor": "光标闪烁",
    "Colors": "颜色",
    "Match System": "跟随系统",
    "Caps Lock": "Caps Lock",
    "Control": "Control",
    "Escape": "Esc",
    "Option Sends Escape": "Option 发送 Esc",
    "Backtick Sends Escape": "反引号键发送 Esc",
    "Ctrl-Space Goes to Linux": "Ctrl+空格 发送到 Linux",
    "Hide Extra Keys with Hardware Keyboard": "连接实体键盘时隐藏扩展按键",
    "Keyboard": "键盘",
    "The terminal's key bar provides Esc, Tab, Ctrl, Alt and arrow keys on screen. Changes apply to open terminals.":
        "终端按键条在屏幕上提供 Esc、Tab、Ctrl、Alt 和方向键。更改对已打开的终端生效。",
    "Linux Sound": "Linux 声音",
    "Plays sound from Linux programs (browsers, media players, games) through the iPhone, mixed with other apps. Applies to the next desktop or app session. Sound stops while LinuxRunner is in the background.":
        "将 Linux 程序（浏览器、媒体播放器、游戏）的声音通过 iPhone 播放，并与其他应用混音。对下一个桌面或应用会话生效。LinuxRunner 退到后台时声音会停止。",
    "Current Session": "当前会话",
    "Microphone": "麦克风",
    "Not available yet: Linux programs cannot record from the iPhone microphone in this version.":
        "暂不可用：本版本中 Linux 程序无法从 iPhone 麦克风录音。",
    "Linux programs see each folder at the path shown, with read and write access where Files allows it. New files there belong to the default Linux user. Removing a folder here only removes the link; the files stay where they are.":
        "Linux 程序按所示路径访问各文件夹，在“文件”授权范围内读写。其中新文件归属于默认 Linux 用户。在此移除文件夹只是解除关联，文件本身不受影响。",
    "Shared Folders": "共享文件夹",
    "No folders shared yet.": "尚未共享任何文件夹。",
    "Unavailable: the folder was moved, its drive is disconnected, or access was revoked. Reconnect it, or remove and add it again.":
        "不可用：文件夹已被移动、所在驱动器已断开或访问权限被撤销。请重新连接，或移除后重新添加。",
    "Remove Shared Folder?": "移除共享文件夹？",
    "Available on \\(DesktopCatalog.distributionName(distro))": "可用于 \\(DesktopCatalog.distributionName(distro))",
    "Effects": "特效",
    "Performance": "性能",
    "Visual": "视觉",
    "Applies next session. Performance turns effects off; Balanced adds light shadows and animations; Visual adds blur. Software rendering always turns effects off. Your other Hyprland settings are kept.":
        "下一个会话生效。“性能”关闭特效；“均衡”添加轻量阴影与动画；“视觉”额外启用模糊。软件渲染始终关闭特效。其余 Hyprland 设置保持不变。",
    "Takes effect after LinuxRunner restarts": "LinuxRunner 重启后生效",
    "Vulkan for Linux": "Linux Vulkan 支持",
    "Venus on KosmicKrisp (Metal 4). Experimental": "KosmicKrisp 上的 Venus（Metal 4）· 实验性",
    "Start a desktop to see which renderer it uses.": "启动桌面以查看其使用的渲染器。",
    "Software fallbacks: ": "软件渲染回退：",
    "Local Linux ARM64 userspace for iPhone.": "iPhone 本地 Linux ARM64 用户态。",
    "Developer Build": "开发者构建",
    "Source: ": "来源：",
    "Linux userspace → ARM64 interpreter → Linux ABI compatibility → iOS/XNU": "Linux 用户态 → ARM64 解释器 → Linux ABI 兼容层 → iOS/XNU",
    "Third-Party Notices & Credits": "第三方声明与致谢",
    "LinuxRunner includes open-source components. Their licenses and attribution remain available; no kernel or virtual machine is booted.":
        "LinuxRunner 包含开源组件。其许可证与署名保持可用；不会启动内核或虚拟机。",
    "No guest application failures recorded.": "没有记录到客户机应用故障。",
    "Application Crashes": "应用崩溃",
    "Copy Error": "复制错误",
    "Copy Full Report": "复制完整报告",
    "Share Report": "分享报告",
    "Full Report": "完整报告",
    "Crash Details": "崩溃详情",
    "Keep LinuxRunner open until it finishes": "完成前请保持 LinuxRunner 前台运行",
    "Dismiss": "关闭",
    "Task Manager": "任务管理器",
    "Linux is not running.": "Linux 未在运行。",
    "Search name or PID": "按名称或 PID 搜索",
    "Process": "进程",
    "Resources": "资源",
    "End Process (SIGTERM)": "结束进程（SIGTERM）",
    "Force Kill (SIGKILL)": "强制结束（SIGKILL）",
    "Start with: ": "启动方式：",
    "Repair or Reset This Environment": "修复或重置此环境",
    "Start Linux": "启动 Linux",
}
