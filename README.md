# fruver browser

一个为「服务器网速快、手机网速差」场景设计的浏览器 App。

- **浏览器**：可选「本机网络 / 服务器网络」。服务器网络模式下，网页由服务器抓取、压缩后回传，省手机流量。
- **下载 / 视频**：把链接交给服务器高速下载；视频按离线 H.265 高质量转码，压小后慢慢下到手机，本地播放器零卡顿播放。
- **自动删除**：服务器在任务完成后按设定时间自动清理文件。
- **图标**：Flutter 官方 logo。
- **名称**：Fruver Browser（Bundle ID：`com.fruver.fruver_browser`）。

## 项目结构

```
fruver_browser/
├── lib/                     # Flutter 客户端源码
│   ├── main.dart            # 入口 + 底部导航
│   ├── config.dart          # 服务器配置 / 网络模式（持久化）
│   ├── api.dart             # 与服务器通信
│   ├── models.dart          # 任务数据模型
│   ├── browser_page.dart    # 浏览器（本机/服务器网络切换）
│   ├── tasks_page.dart      # 下载/视频任务提交、进度、下载到手机
│   ├── player_page.dart     # 本地视频播放器
│   └── settings_page.dart   # 服务器设置与连接测试
├── server/                  # 服务器端中转服务（Flask）
│   ├── server.py
│   ├── requirements.txt
│   └── README.md
├── .github/workflows/
│   └── build_ipa.yml        # GitHub Actions 自动编译 IPA
└── ios/ , android/          # 平台工程（图标已替换为 Flutter logo）
```

## 一、部署服务器

见 [`server/README.md`](server/README.md)。简要：

```bash
sudo apt install -y python3-pip ffmpeg
pip3 install -r server/requirements.txt
cd server && python3 server.py     # 默认 0.0.0.0:8899
```

建议设置令牌与自动清理时间：

```bash
FRUVER_TOKEN=mysecret FRUVER_TTL_HOURS=24 python3 server.py
```

## 二、手机端使用

1. 打开 App → 「设置」→ 填服务器 IP、端口、令牌 → 点「测试连接」。
2. 「浏览」页输入网址，用顶部开关切换网络模式：
   - **本机网络**：手机直接访问。
   - **服务器网络**：经服务器中转（省流量）。
3. 想把当前页当视频/文件下载：点底部下载按钮，会跳到任务页并自动填入链接。
4. 「下载/视频」页粘贴链接 → 选类型 → 提交 → 等待服务器处理 → 进度 100% 后点「下载」存到手机 → 视频可直接播放。

## 三、编译 IPA（GitHub Actions）

源码已托管到 GitHub，推送 tag（如 `v1.0`）或手动触发 workflow 即可在 macOS 运行器上编译：

- 工作流：`.github/workflows/build_ipa.yml`
- 产物：在 Actions 运行页的 Artifacts 下载 `fruver-browser-ipa`；tag 构建会自动附加到 Release。

### 关于签名（重要）

GitHub Actions 产出的是**未签名 IPA**（`flutter build ios --no-codesign`）。未签名 IPA **不能直接安装到未越狱的 iPhone**。安装方式三选一：

1. **AltStore / SideStore**：在电脑上安装 AltStore，用它给 IPA 签名后侧载到手机（需 Apple ID，免费，每 7 天重签）。
2. **个人开发者签名（$99/年）**：用你的证书和描述文件重签名，可装到指定设备。
3. **TestFlight / App Store**：用 Xcode 归档并上传到 App Store Connect。

如需在 CI 里直接产出签名 IPA，可在仓库 Secrets 中放入 `.p12` 证书与 `.mobileprovision` 描述文件，并在 workflow 中增加 `flutter build ipa --export-options-plist=...` 步骤。

## 四、本地开发

```bash
flutter pub get
flutter analyze
flutter run
```

> 本地需 macOS + Xcode 才能运行/构建 iOS；Android 需 Android SDK。Linux 环境只能做静态分析。
