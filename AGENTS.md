# BiliTV

主代理按全局工作区规则分配工作树。单人、串行、只读及评审优先复用现有工作区，并行写入者各用独立工作树。独立实验、高风险重构或需保护现场时按需隔离。通过 Orca 官方 `orchestration` 核对并续用已有派单，用 `orca-cli` 管理工作区和主代理会话。

- Orca 任务文件夹可能同时挂载其他项目。核对 BiliTV 的 Git 根和 `pubspec.yaml`，只在分配的成员目录工作。
- Flutter 依赖、测试、APK、ADB 或工作树验收与交接，先读 [.agents/skills/bilitv-verification/SKILL.md](.agents/skills/bilitv-verification/SKILL.md)。Codex 与 Claude Code 交接时一并核对构建进程、设备占用和产物归属。
- `build/tv-tooling` 和 `build/tv-qa` 可能含共享 SDK、独立官网仓库、验收证据与本机脚本。存在这些资料时禁止 `flutter clean` 、`git clean -fdx` 或整体清空 `build`。保留本地 `TODO.md` 中的设备和待验收记录。
