---
name: bilitv-verification
description: 在 BiliTV 工作区解析 Flutter 依赖、运行测试、构建 APK、协调 ADB 或验收、交接和回收前使用。
---

# BiliTV 验收

1. 在 Orca 任务记录中对齐实际 Git 根、基线、候选 SHA、执行者和产物目录。任务文件夹可能还包含成员目录，以 `git rev-parse --show-toplevel` 为准。核对 `git status --short`。
2. 主代理按实际路径协调 Flutter SDK、Pub 缓存、Android SDK 和 Gradle 用户目录。共享同一套可写工具链时串行调度依赖解析、测试与构建，待相关进程和文件锁释放后再交下一单。并发构建使用独立 SDK 和缓存、Gradle 用户目录与临时目录。并发时从各自 SDK 的 bin 启动 Flutter，分别指定 `PUB_CACHE`、`GRADLE_USER_HOME`、`ANDROID_HOME`、`TEMP`、`TMP`，核对 `Get-Command flutter` 和实际 SDK 路径。各树独占 `.dart_tool`、平台生成文件、`android/local.properties`、项目 Gradle 缓存和 `build`。测试用独立临时目录、数据库、账号样本与端口。
3. 串行共用本机工具链时，在专用 PowerShell 进程中，从当前工作区按下例加载已协调的本机工具链。先核对脚本存在和路径。其他环境使用项目匹配的 Flutter、JDK 和 Android SDK。保留锁文件，离线缺包时核实缓存和网络授权。

   ```powershell
   $taskRoot = git rev-parse --show-toplevel
   $mainRoot = (git worktree list --porcelain | Select-Object -First 1).Substring(9)
   if (!$taskRoot -or !(Test-Path "$taskRoot/pubspec.yaml")) { throw '检查项目根目录' }
   if (!(Test-Path "$mainRoot/build/tv-qa/env.ps1")) { throw '检查本机工具链' }
   Push-Location -LiteralPath $mainRoot
   try { . ./build/tv-qa/env.ps1 } finally { Pop-Location }
   Set-Location -LiteralPath $taskRoot
   flutter pub get --offline --enforce-lockfile
   if ($LASTEXITCODE) { throw '依赖解析失败' }
   git diff --exit-code HEAD -- pubspec.lock pubspec.yaml
   if ($LASTEXITCODE) { throw '核对依赖变化' }
   ```

4. Windows 桌面插件创建符号链接失败时，只验证 Android 可用 `dart pub get --offline --enforce-lockfile` 后复核锁文件，并以实际测试和 APK 构建结果验收。对改动的 Dart 源码和测试运行 `dart analyze`，再运行 `flutter test --no-pub -r expanded`。需要电视调试包时运行 `flutter build apk --debug --no-pub --target-platform android-arm --dart-define=pili.tv=true`。逐项检查退出码。按实际设备选择 ABI。记录本次生成的 APK 绝对路径、提交、构建模式、ABI、包名与 SHA-256，归档时以任务、提交和 ABI 区分，避免覆盖其他任务的同名包。
5. 实机操作须有对应授权。统一使用已运行的 ADB 服务及匹配版本的客户端，避免重启共享服务。主代理根据 `adb devices -l` 与型号确认设备，按物理设备独占分配并登记序列号、包名、测试数据和端口。无线地址或连接方式变化后重新核对，同一台设备的多个连接共用一个占用记录。每条设备命令显式使用 `adb -s <serial>`。在 Orca 任务中记录分配，在集成记录的 `resources` 中统一使用 `adb:<物理设备标识>` 和 `apk:<规范化输出绝对路径>`。用 `aapt dump badging` 核对调试包的 `.debug` 后缀及 ABI，保留正式版数据。结束时核对测试进程、转发端口和设备状态再释放资源。
6. 合入前复核差异、锁文件和生成物，记录失败与重测结果。发生合入时核对候选与集成树内容，若代码或依赖变化，在工作区对最终候选复测。回收前核实提交可从主树到达、工作区干净、所需日志与 APK 已保存、后台进程及资源已释放。仅用 Orca 回收本次创建且已交付的临时树，复核 Git 与 Orca 列表。遇到未交付修改保留原树。
