# Contributing / 参与贡献

**English** | [简体中文](#参与贡献)

Thank you for your interest in contributing to **AppleMusicChorus**!

## Development Setup

Only macOS 13+ and Apple Command Line Tools (`xcode-select --install`) are required (full Xcode is not needed).

```bash
# Run unit tests (Swift Testing)
swift test --disable-xctest --enable-swift-testing

# Build native .app for quick local testing
./scripts/build_app.sh

# Build Universal Binary (.app + .dmg)
./scripts/build_app.sh --universal --dmg
```

## Refreshing the Built-in Hot-Songs Seed

```bash
python3 scripts/generate_hot_seed.py
```

## Pull Request Guidelines

- Keep `ChorusCore` free of AppKit / SwiftUI dependencies so it stays cleanly unit-testable and reusable across Apple platforms.
- Add or update tests in `Tests/ChorusCoreTests/ChorusCoreTests.swift` for any chorus detection, normalization, caching, or state machine changes.
- Keep both English (`L10n.swift`, `README.md`) and Simplified Chinese (`L10n.swift`, `README_CN.md`) updated when adding or modifying user-facing features.
- Ensure shell scripts (`scripts/*.sh`) use Unix LF (`\n`) line endings and executable permissions.

---

## 参与贡献

感谢你对 **AppleMusicChorus** 的关注与支持！

### 本地开发环境

仅需 macOS 13+ 与 Apple Command Line Tools（`xcode-select --install`），无需安装完整 Xcode：

```bash
# 运行单元测试（Swift Testing）
swift test --disable-xctest --enable-swift-testing

# 编译本机架构 .app 用于本地调试
./scripts/build_app.sh

# 编译 Apple Silicon + Intel 双架构 .app 与 .dmg
./scripts/build_app.sh --universal --dmg
```

### 更新内置热歌种子库

```bash
python3 scripts/generate_hot_seed.py
```

### Pull Request 规范

- 保持 `ChorusCore` 仅依赖 `Foundation`（不引入 AppKit / SwiftUI），以便单元测试与跨平台复用。
- 涉及副歌识别、文本归一化、缓存存储或巡航状态机改动时，请在 `Tests/ChorusCoreTests/ChorusCoreTests.swift` 中补充或更新对应测试。
- 新增或修改面向用户的功能时，请同步更新中英文界面文案（`L10n.swift`）及双语文档（`README.md`、`README_CN.md`）。
- 请确保脚本文件（`scripts/*.sh`）使用 Unix LF（`\n`）换行符并保留可执行权限。
