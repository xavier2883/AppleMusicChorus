<div align="center">

# Apple Music 副歌助手 (AppleMusicChorus)

**自动识别 Apple Music 歌曲高潮区间、自动跳到副歌起点、只听高潮部分，播完平滑淡出并切下一首。**

轻量（约 2.3 MB）、零外部依赖的原生 SwiftUI macOS 菜单栏工具 —— 原生支持 Apple Silicon 与 Intel 双架构。

[English](README.md) | **简体中文**

[![macOS](https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Arch](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-blue)](https://github.com/xavier2883/AppleMusicChorus/releases)
[![Swift](https://img.shields.io/badge/Swift-5.9%20%2F%206.0-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Release](https://img.shields.io/github/v/release/xavier2883/AppleMusicChorus?color=pink)](https://github.com/xavier2883/AppleMusicChorus/releases)
[![CI](https://github.com/xavier2883/AppleMusicChorus/actions/workflows/ci.yml/badge.svg)](https://github.com/xavier2883/AppleMusicChorus/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

</div>

---

## 目录

- [核心特性](#核心特性)
- [系统与硬件兼容](#系统与硬件兼容)
- [安装方式](#安装方式)
- [快速上手](#快速上手)
- [详细使用说明](#详细使用说明)
  - [1. 顶部菜单栏状态与可视化高潮进度条](#1-顶部菜单栏状态与可视化高潮进度条)
  - [2. 快捷操作栏与单曲循环副歌](#2-快捷操作栏与单曲循环副歌)
  - [3. 调节高潮进入与结束节奏（前多播 / 后多播）](#3-调节高潮进入与结束节奏前多播--后多播)
  - [4. 手动精确编辑、重新识别与缓存管理](#4-手动精确编辑重新识别与缓存管理)
  - [5. 播放列表队列预缓存](#5-播放列表队列预缓存)
  - [6. 一键喜爱歌曲与自定义全局快捷键](#6-一键喜爱歌曲与自定义全局快捷键)
  - [7. 写入 Apple Music 资料库（同步 iPhone）](#7-写入-apple-music-资料库同步-iphone)
  - [8. 偏好设置完整说明](#8-偏好设置完整说明)
- [项目架构与数据存储](#项目架构与数据存储)
- [隐私与权限说明](#隐私与权限说明)
- [常见问题（FAQ）](#常见问题faq)
- [参与贡献与更新日志](#参与贡献与更新日志)
- [开源协议](#开源协议)

---

## 核心特性

- **6 级多数据源副歌识别 + 本地缓存 + 队列预缓存**（全程异步后台请求，绝不阻塞 UI）：
  1. **P0 用户手动标记**：最高优先级，永久持久化保存，跨重启与更新不丢失。
  2. **P1 本地持久化缓存 + 自定义队列预缓存**：听歌时后台静默预加载当前播放列表后续 `0–30` 首（默认后 `5` 首），切歌直接命中本地缓存 **0 ms 秒跳**。
  3. **P1.5 内置轻量热歌种子库（约 19 KB）**：内置 353 首实测校验的华语、欧美、日韩热门曲目副歌节点（内存占用 < 100 KB），歌单第 1 首热门歌也能 0 ms 秒切。
  4. **P2 网易云音乐副歌接口**：直连获取毫秒级官方副歌起止时间，严格校验歌手、歌名、简繁归一化、时长误差 ≤ 4 秒，并自动剔除 Live / Remix / 翻唱 / MV / 伴奏。
  5. **P3 LRCLIB 同步歌词重复段落算法**：免登录免 Key、跨语种稳定，利用空时间戳行精准定位人声收尾，并针对「预副歌 + 副歌连唱」超长重复块按停顿智能切分核心高潮。
  6. **P4 比例估算兜底**：可自定义默认起点比例（`25% / 32% / 40%`）与时长（`30s / 40s / 50s`）；自动跳过电台直播与 `< 30 秒` 短音频。
- **高潮前/后自定义多播秒数（`0–15 秒`）**：独立调节进入高潮前提前播放的秒数与结束高潮后延长播放的秒数，在进度条上以半透明侧翼直观呈现，且不覆盖底层缓存或手动标记坐标。
- **平滑音量淡出 / 淡入切歌**：到副歌终点前柔和淡出音量，切歌或跳高潮时平滑淡入；暂停、切歌、关闭巡航或退出软件时自动恢复原音量。
- **单曲循环副歌（`repeat.1`）**：一键开启当前歌曲副歌单曲循环，反复畅听最上头片段。
- **一键喜爱当前歌曲（❤️）+ 全功能自定义全局快捷键**：一键添加/取消 Apple Music「喜爱歌曲」（兼容 macOS 14+ `favorited` 与 macOS 13 `loved`）；全部 5 项全局快捷键均可在面板内直接录制自定义，且**无需开启系统「辅助功能」权限**。
- **中 / 英双语实时切换**：点击浮窗顶部 `EN / 中` 按钮即时切换，设置自动保存，无需重启。
- **一键写入 Apple Music 资料库（同步 iPhone）**：将当前有效副歌起止时间写入 Apple Music 曲目属性，通过 iCloud 音乐资料库同步到手机播放，也可一键恢复完整播放。
- **原生开机自启动**：基于 macOS 13+ `SMAppService`。

---

## 系统与硬件兼容

| 项目 | 说明 |
| :--- | :--- |
| **macOS 版本** | macOS 13.0 (Ventura)、14 (Sonoma)、15 (Sequoia) 及更高版本 |
| **Mac 芯片** | 原生 Universal Binary 双架构，同时原生支持 **Apple Silicon (M1/M2/M3/M4)** 与 **Intel**（无需 Rosetta 2） |
| **支持播放器** | macOS 系统自带 Apple Music（`音乐.app`） |
| **iOS 手机端** | 无法直接在 iOS 运行；可通过 Mac 端「更多 → 写入资料库」将高潮区间经 iCloud 同步到 iPhone 播放 |

---

## 安装方式

### 方式一：直接下载预编译安装包（推荐）

1. 前往 [**Releases**](https://github.com/xavier2883/AppleMusicChorus/releases) 下载最新版 `AppleMusicChorus-x.y.z.dmg`（或 `AppleMusicChorus-x.y.z-universal.zip`）。
2. 双击打开 `.dmg`，将 **AppleMusicChorus.app** 拖入 `/Applications`（应用程序）。
3. 从「应用程序」启动，顶部菜单栏会出现音符 / 波形图标（程序以 `LSUIElement` 模式运行，不占 Dock 栏）。

> **首次打开若提示「Apple 无法验证此 App 是否包含恶意软件」**
> 本项目为开源免费自签名（ad-hoc）构建，未购买付费开发者公证证书。在访达中 **右键 App → 打开**，或在终端执行一次清除隔离属性命令即可正常双击运行：
> ```bash
> xattr -cr /Applications/AppleMusicChorus.app
> open /Applications/AppleMusicChorus.app
> ```

4. **授予自动化权限**：首次控制 Apple Music 时，系统会弹窗请求 **「允许控制『音乐』」**，点击 **好** 即可（也可稍后在 **系统设置 → 隐私与安全性 → 自动化** 中开启）。

### 方式二：从源码本地编译

只需系统自带的 Command Line Tools（`xcode-select --install`），**无需安装完整 Xcode**：

```bash
git clone https://github.com/xavier2883/AppleMusicChorus.git
cd AppleMusicChorus

# 运行单元测试（Swift Testing）
swift test --disable-xctest --enable-swift-testing

# 编译 Apple Silicon + Intel 双架构 .app 与 .dmg（输出至 dist/）
chmod +x scripts/build_app.sh
./scripts/build_app.sh --universal --dmg

# 安装并启动
cp -R dist/AppleMusicChorus.app /Applications/
open /Applications/AppleMusicChorus.app
```

> **开发调试进阶技巧**：ad-hoc 签名（`-`）在每次重新打包后签名都会变化，可能触发重新确认自动化权限。你可以在 **钥匙串访问** 中创建一张本地自签名代码签名证书（例如命名 `AppleMusicChorus Local`），打包时固定签名即可免去反复授权：
> ```bash
> SIGN_IDENTITY="AppleMusicChorus Local" ./scripts/build_app.sh
> ```

---

## 快速上手

1. **启动 AppleMusicChorus**，并在系统弹窗中允许控制 **音乐（Apple Music）**。
2. **在 Apple Music 中播放任意歌单或专辑**（默认已开启「副歌巡航」模式）。
3. **自动畅听高潮**：
   - 程序自动定位高潮起点并平滑淡入跳转；
   - 播至副歌终点前自动柔和淡出并切下一首；
   - 同时后台自动预缓存歌单后续 `5` 首歌曲的高潮时间，切歌 **0 ms** 瞬跳。

---

## 详细使用说明

### 1. 顶部菜单栏状态与可视化高潮进度条

- **动态菜单栏图标**：
  - 波形图标（`waveform`）：副歌巡航运行中且 Apple Music 正在播放；
  - 双音符（`music.quarternote.3`）：副歌巡航已开启，当前暂停或空闲；
  - 单音符（`music.note`）：副歌巡航已暂停。
- **浮窗顶栏**：
  - **`EN` / `中` 按钮**：一键实时切换英文 / 简体中文界面并持久化保存；
  - **右上角总开关**：随时暂停或恢复副歌巡航。
- **可视化进度条**：
  - **亮粉红渐变段**：核心识别 / 手动标记的副歌区间；
  - **两端半透明侧翼**：你设置的**前多播 / 后多播**缓冲区间；
  - **点击进度条任意位置**：可直接拖动 Apple Music 播放进度。
- **数据源徽章**：
  - `手动`（绿）— 用户手动标记（最高优先级）；
  - `热歌库`（青）— 内置 353 首热歌种子库（0 ms 命中）；
  - `网易云`（红）— 网易云音乐官方副歌时间；
  - `LRCLIB`（蓝）— 同步歌词重复段落高潮算法；
  - `估算`（橙）— 比例估算兜底区间；
  - `识别中`（紫）— 正在异步请求在线接口；
  - `不适用`（灰）— 电台直播（时长 `0`）或短音频（`< 30 秒`），自动跳过。

### 2. 快捷操作栏与单曲循环副歌

位于当前歌曲卡片下方：
- **跳高潮**（`⌃⌥J`）：立即跳转到当前有效副歌起点；
- **设起点**（`⌃⌥[`）：将当前播放进度保存为该曲目的手动副歌起点；
- **设终点**（`⌃⌥]`）：将当前播放进度保存为该曲目的手动副歌终点；
- **单曲循环副歌（`repeat.1` 图标）**：开启后，播完副歌不会切下一首，而是平滑跳回本曲副歌起点循环播放。

### 3. 调节高潮进入与结束节奏（前多播 / 后多播）

- 在主浮窗的 **`前多播`**（`0–15s`）与 **`后多播`**（`0–15s`）处点击 `+ / -`：
  - **前多播**：在高潮开始前多保留几秒预副歌铺垫；
  - **后多播**：在高潮结束后多留几秒尾音余韵再淡出切歌；
- 调整后即时生效（时间显示切换为 `实播 mm:ss – mm:ss`），过程完全**无损**，不会覆盖底层缓存或手动标记的原始副歌坐标。

### 4. 手动精确编辑、重新识别与缓存管理

- **编辑**：点击 **编辑** 展开内联输入框，精确填写核心副歌起止时间，支持 `0:52`、`1:35.2`、`52.5`、`0:01:35` 及中文全角冒号 `：`。
- **重识别**：点击 **重识别** 忽略本地缓存，重新向网易云 / LRCLIB 请求该歌曲的高潮区间。
- **清除手动标记**：点击 **更多 → 清除当前歌曲手动标记**，恢复自动识别。
- **查看与清理缓存**：展开 **偏好设置、预缓存与快捷键** 可查看 `缓存：手动 X · 在线 Y · 热歌 Z`，点击 **清在线** 可仅清空在线识别缓存（不会删除你的手动标记）。

### 5. 播放列表队列预缓存

- 展开 **偏好设置、预缓存与快捷键 → `自动预缓存后续曲目`**，可自由设置 **`0`（关闭）到 `30` 首**（默认 `后 5 首`）。
- 播放当前曲目时，程序读取当前播放列表后续曲目（开启列表循环时自动回绕），跳过已缓存歌曲，并以低并发（`≤ 2`）静默解析其余曲目写入本地缓存。
- 也可点击 **更多 → 立即预缓存当前歌单后 20 首**，一键预热整张歌单。

### 6. 一键喜爱歌曲与自定义全局快捷键

- 点击歌曲标题右侧的 **❤️ 图标**（或直接按快捷键）即可将当前曲目一键加入 / 移出 Apple Music **「喜爱歌曲」**：
  - 自动适配 macOS 14+（`favorited`）与 macOS 13（`loved`）；
  - 若当前流媒体曲目尚未加入资料库，程序会尝试先将其加入资料库再标星喜爱。
- 所有全局快捷键通过 Carbon `RegisterEventHotKey` 注册，**无需系统「辅助功能」权限**，在任意软件前台都生效。
- **自定义录制快捷键**：
  1. 展开 **偏好设置、预缓存与快捷键**，确保已开启 **启用全局快捷键**；
  2. 点击任意按键框进入录制状态（`按下快捷键…`），按下想要的组合键（需含 `⌘ / ⌃ / ⌥ / ⇧` 中至少一个修饰键）即可保存；
  3. 冲突组合键会自动去重；按 `Esc` 取消，点 `×` 清空绑定，点 **恢复默认** 一键还原。

| 功能 | 默认快捷键 |
| :--- | :---: |
| 开关副歌巡航 | `⌃⌥C` |
| 立即跳到副歌起点 | `⌃⌥J` |
| 喜爱 / 取消喜爱当前歌曲 | `⌃⌥L` |
| 设当前播放位置为起点 | `⌃⌥[` |
| 设当前播放位置为终点 | `⌃⌥]` |

### 7. 写入 Apple Music 资料库（同步 iPhone）

1. 确保当前歌曲已加入你的 **Apple Music 资料库**；
2. 点击 **更多 → 写入资料库（同步手机起止时间）**，将当前实播起止时间写入 Apple Music 曲目属性；
3. 等待 iCloud 音乐资料库同步后，iPhone / iPad 端 Apple Music 播放该曲目即自动只播高潮段；
4. 随时可点击 **更多 → 恢复当前歌曲完整播放** 还原为 `0:00 – 完整曲长`。

### 8. 偏好设置完整说明

| 设置项 | 可选范围 | 默认值 | 说明 |
| :--- | :--- | :---: | :--- |
| **自动预缓存后续曲目** | `0`（关闭）– `30` 首 | `后 5 首` | 听歌时后台自动预取的后续歌单曲目数量 |
| **平滑淡出 / 淡入切歌** | 开 / 关 | 开 | 跳高潮时平滑淡入、结束切歌前平滑淡出 |
| **开机自动启动** | 开 / 关 | 关 | 基于 macOS 原生 `SMAppService` 登录项启动 |
| **启用全局快捷键** | 开 / 关 | 开 | 启用全部 5 项全局快捷键及自定义录制器 |
| **默认估算起点** | `25%` / `32%` / `40%` | `32%` | 仅当 P0–P3 均未命中时使用的兜底起点比例 |
| **默认估算时长** | `30秒` / `40秒` / `50秒` | `40秒` | 仅当 P4 比例估算时使用的默认副歌播放时长 |
| **清在线** | 操作按钮 | — | 清空在线识别缓存（含未命中记录），保留手动标记 |

---

## 项目架构与数据存储

```text
Sources/
├── ChorusCore/                    # 纯 Foundation 核心库（完整单元测试，可复用于 iOS）
│   ├── Models.swift               # TrackInfo、ChorusWindow、前后多播、偏好设置、快捷键模型
│   ├── TextNormalizer.swift       # 简繁归一化、Live/Remix/翻唱/MV 过滤与双键生成
│   ├── HotChorusSeed.swift        # ~19 KB 内置热歌种子库加载与索引
│   ├── NeteaseClient.swift        # 网易云 /cloudsearch + /song/chorus 客户端
│   ├── LRCLIBClient.swift         # LRCLIB /api/get + /api/search 客户端
│   ├── LRCLIBChorusDetector.swift # 同步 LRC 解析器与重复段落高潮识别算法
│   ├── ChorusStore.swift          # 原子写盘 JSON 存储、双键索引、旧版数据迁移
│   ├── ChorusResolver.swift       # 6 级识别调度、并发去重与队列预缓存
│   ├── CruiseStateMachine.swift   # 流媒体缓冲重试、淡出触发与单曲循环状态机
│   ├── PlaybackSnapshotStabilizer.swift # 跳转/切歌保护窗、瞬时暂停与元数据防闪烁稳定器
│   └── Resources/
│       └── hot_chorus_seed.json   # 353 首实测校验热门曲目副歌数据（~19 KB）
└── AppleMusicChorus/              # macOS SwiftUI MenuBarExtra 菜单栏应用
    ├── AppleMusicChorusApp.swift  # 菜单栏应用生命周期与动态状态图标
    ├── MusicBridge.swift          # 严格串行带超时的 AppleScript 桥接层
    ├── ChorusController.swift     # 事件驱动主控、防闪烁去抖与音量淡入淡出控制器
    ├── GlobalHotKeyManager.swift  # 动态 Carbon RegisterEventHotKey 快捷键管理器
    ├── LaunchAtLoginManager.swift # macOS 13+ SMAppService 开机自启封装
    ├── L10n.swift                 # 中 / 英双语实时本地化文案
    └── MenuBarContentView.swift   # 进度条、喜爱按钮、快捷键录制器与设置界面
```

### 数据与缓存机制

- **本地数据路径**：`~/Library/Application Support/AppleMusicChorus/chorus_db.json`
  - 采用原子写盘防止意外断电或崩溃导致数据损坏；
  - 使用 `persistentID` + 归一化 `歌手|歌名|时长` 双键索引，重新导入资料库后依然可命中缓存；
  - 在线未命中的冷门曲目会记录 **7 天**负缓存以减少重复请求（随时可点 **重识别** 强制刷新）。
- **旧版自动迁移**：如果存在旧版 Python 脚本生成的 `~/.apple_music_chorus.json`，首次启动会自动导入手动标记。
- **更新内置热歌种子库**：执行 `python3 scripts/generate_hot_seed.py` 即可重新抓取并校验最新热门榜单生成 `Sources/ChorusCore/Resources/hot_chorus_seed.json`。

---

## 隐私与权限说明

- **仅需「自动化（音乐）」权限**：仅用于读取当前播放曲目与进度，以及执行跳转、切歌、淡入淡出音量、喜爱与可选资料库同步操作。
- **无需「辅助功能」权限**：全局快捷键基于 Carbon `RegisterEventHotKey` 实现，不会监听全局键盘输入，也不读取其他应用内容。
- **零统计、零追踪**：仅在曲目未命中本地缓存与内置热歌库时，向公开音乐/歌词接口（`music.163.com`、`lrclib.net`）发送歌名、歌手与时长用于查询副歌区间。

---

## 常见问题（FAQ）

- **提示缺少「自动化」权限怎么办？**
  前往 **系统设置 → 隐私与安全性 → 自动化**，找到 `AppleMusicChorus` 并勾选 **音乐**。若覆盖更新了自签名版本导致权限失效，可关闭再重新勾选，或在终端执行以下命令后重启 App 重新授权：
  ```bash
  tccutil reset AppleEvents io.github.xavier2883.AppleMusicChorus
  ```
- **为什么极少数冷门歌第一次切过去会等半秒？**
  未命中热歌库和本地缓存的首曲会在后台请求网易云 / LRCLIB，查询完成后会永久缓存；且后续 N 首已由预缓存队列提前加载，切歌几乎无等待。
- **点击「写入资料库」或「喜爱」提示失败？**
  Apple Music 仅允许对**已加入资料库**的曲目写入起止时间；请先在 Apple Music 中点击 `+` 将该歌曲加入资料库后再试。
- **电台直播或很短的过渡曲会被误切吗？**
  不会，程序会自动跳过时长为 `0`（直播流）或 `< 30 秒` 的短音频。
- **如何彻底卸载？**
  在顶部菜单栏浮窗中点击 **退出**，将 `/Applications/AppleMusicChorus.app` 移到废纸篓，并按需删除 `~/Library/Application Support/AppleMusicChorus` 即可。

---

## 参与贡献与更新日志

- 欢迎提交 Issue 与 Pull Request！请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。
- 完整版本变更记录请见 [CHANGELOG.md](CHANGELOG.md)。

---

## 开源协议

[MIT](LICENSE) © 2026 [xavier2883](https://github.com/xavier2883)
