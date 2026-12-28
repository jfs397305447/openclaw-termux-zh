# OpenClaw Android 中文版 待办清单

> 更新时间：2026-12-28
> 当前分支：`main`，fork：`jfs397305447/openclaw-termux-zh`（`origin`），上游：`JunWan666/openclaw-termux-zh`（`upstream`）

## 已完成

- [x] **P0 兼容修复**（提交 `a802fe9`，已推送到 fork）
  - [x] `gateway.nodes` 命令配置按 OpenClaw 版本写入新旧 schema（`node_command_config_policy.dart`）
  - [x] rootfs 权限：`/` 0755，`/tmp`、`/var/tmp`、`/dev/shm` 01777 粘滞位（`RootfsPermissions.kt`）
  - [x] proot-compat 补充 `/proc/sys/kernel/random/boot_id` 与 `ns/pid` 稳定回退，固定 `os.hostname()`（`ProotProcIdentityShim.kt`）
  - [x] 在线 npm latest 不再自动标为推荐/Experimental；未验证版本显示 proot 风险提示
- [x] **P1 修复**（提交 `a802fe9`）
  - [x] `UpgradeConfigGuard.normalizeForTargetVersion`：按目标版本迁移 `gateway.nodes` 键并清理 `meta.lastTouchedAt`，接入升级、恢复内置版本、doctor 前与网关启动前
  - [x] doctor 自动修复在硬链接不可用（proot `--link2symlink`）时跳过 `doctor --fix`，依赖升级事务快照
  - [x] Node 升级到 `24.24.0`，重建内置 runtime（`runtimeRevision: 2`），新增 `node-v24.24.0-linux-arm64.tar.xz` 资源并移除旧 `24.14.1`
- [x] **P2 修复**（提交 `a802fe9`）
  - [x] 环境恢复流程新增清理残留 `gateway` / `sqlite-maintenance` 进程与 `openclaw gateway recover-lock`
  - [x] 设置页与环境恢复页新增“修复状态锁”入口
- [x] **basic-resource 资源迁移到 fork**
  - [x] 在 `jfs397305447/openclaw-termux-zh` 创建 `basic-resource` Release，上传 `node-v24.24.0-linux-arm64.tar.xz`、`openclaw-rootfs-noble-arm64.tar.gz`、`ubuntu-base-24.04.3-base-arm64.tar.gz`
  - [x] `constants.dart` 的 `basicResourceReleaseBaseUrl` 与 `basic-resource-release.zh.md` 链接改为指向 fork
- [x] **构建脚本修复**（提交 `a802fe9`）
  - [x] Windows 下 `build-apk.sh` 的 `jniLibs` 路径、Flutter 命令解析与 ARM64 分包构建
  - [x] `build-prebuilt-rootfs.sh` 透传 `OPENCLAW_VERSION` / `NODE_VERSION` / `RUNTIME_REVISION` 到 Docker 容器，校验 `openclaw --version`，限制 arm64，重建后清理旧归档
- [x] **内置 OpenClaw 切换为 2026.12.21 的代码/脚本/测试/文档**（提交 `6740ce6`，已推送到 fork）
  - [x] 版本策略：`stableVersion = knownLatestVersion = '2026.12.21'`，`stableNodeRequirement = '>=24.16.0 <25 || >=26.1.0'`，`verifiedVersions` 加入 12.21，新增 `nodeRequirementFor`
  - [x] `buildReleaseCatalog` 在 stable == knownLatest 时不再产生独立 Experimental 通道
  - [x] `_restoreBundledVersion` 恢复前检查/升级 Node，恢复后刷新兼容层并执行 `config validate` + doctor 检查
  - [x] 网关版本卡片、欢迎页、环境恢复页按 `runtime-manifest.json` 显示实际内置版本；恢复确认标题使用 `{version}` 占位符
  - [x] 安装向导默认选中顺序：上次选择 → 已安装版本 → `catalog.stableRelease`
  - [x] 新增示例配置 `flutter_app/assets/sample_configs/openclaw/2026.12.21.json`
  - [x] 更新测试与文档（`flutter analyze` 无新增问题，`flutter test` 169 项通过）
- [x] **2026.12.21 内置 runtime 归档已重建并校验**
  - [x] 归档：`flutter_app/assets/runtime/openclaw-runtime-2026.12.21-arm64.tar.gz`（362,768,515 字节，SHA-256 `d633eb64ae94950d7925bccd8beb661b8db3bfbc33b40e899e4135d6485747e2`）
  - [x] `runtime-manifest.json`：`runtimeRevision: 3`、`openclawVersion: "2026.12.21"`、`nodeVersion: "24.24.0"`、新 archive 名与 SHA-256
  - [x] 旧 `openclaw-runtime-2026.3.23-arm64.tar.gz` 及 `.sha256` 已从 `assets/runtime/` 移除
  - [x] 归档内容校验：64,041 个条目无重复；`openclaw/package.json` 版本 `2026.12.21`（engines `>=24.16.0 <25 || >=26.1.0`）；npm `11.21.3`；Node 二进制大小 123,456,600；`node_modules` 顶层仅 `openclaw` / `npm` / `corepack`；332 个 openclaw 依赖均在 `openclaw/node_modules` 下；关键 linux-arm64 原生依赖（`@openclaw/fs-safe-linux-arm64-gnu`、`@openclaw/proc-safe-linux-arm64-gnu`、`@lydell/node-pty-linux-arm64`、`@resvg/resvg-js-linux-arm64-gnu`、`sqlite-vec-linux-arm64`、`@esbuild/linux-arm64`、`@openclaw/beam-clean-linux-arm64`、`@trycua/cua-driver-linux-arm64-gnu`、`@ubjs/node-linux-arm64-gnu`）全部存在；无 win32/darwin 平台包；`/usr/local/bin/openclaw`、`/root/.openclaw/bionic-bypass.js`、`/root/.openclaw/node-wrapper.js` 存在；`/etc/openclaw-prebuilt-rootfs` 标记 `openclaw_version=2026.12.21`、`runtime_revision=3`

## 待办（高优先级）

### 1. 提交新归档并推送

- [ ] 提交 `assets/runtime/` 下新 LFS 归档、`.sha256`、`runtime-manifest.json` 以及旧 3.23 归档删除
- [ ] 推送到 fork `origin/main`（新归档约 363 MB，会作为新的 LFS 对象上传，注意 GitHub LFS 配额）
- [ ] 运行 `flutter test` 确认新 manifest 下测试仍通过（`runtime_initialization_view_test` 会读取真实 manifest）

### 2. 体积与配额评估

- [ ] 已实测：新归档压缩 362.8 MB / 解压 1.227 GB（旧归档 322.9 MB / 1.156 GB）；OpenClaw 2026.12.21 包本体 unpackedSize 约 256.4 MB（旧 2026.3.23 约 176.7 MB）
- [ ] 评估是否需要更新 `AppConstants.openClawEstimatedSize`（当前 `~95 MB`）、`minimumFreeSpaceBytes`（当前 1 GB，小于解压后 1.227 GB）及欢迎页“至少 1 GB”文案
- [ ] 评估 APK 体积和 GitHub LFS 配额（fork 已上传 323 MB 旧 LFS 对象；新对象 363 MB；免费额度约 1 GB 存储 / 1 GB 月流量）

### 3. 构建 APK 与真机验证

- [ ] 构建 APK（归档已就绪）
  - Git Bash：`bash scripts/build-apk.sh`
  - PowerShell：`& "D:\Program Files\Git\bin\bash.exe" scripts/build-apk.sh`
  - 或 `flutter_app` 下执行 `flutter build apk --release --split-per-abi --target-platform android-arm64`
- [ ] 真机首次离线安装验证：
  - [ ] 欢迎页/环境恢复页显示内置版本 `2026.12.21`
  - [ ] `openclaw --version` 输出 `2026.12.21`
  - [ ] Gateway 正常启动
  - [ ] `openclaw config validate --json` 通过，配置中 `gateway.nodes.commands.allow/deny` 正确
  - [ ] `openclaw doctor --lint` 无 schema/lock 报错；硬链接不可用时 `doctor --fix` 被跳过且升级不失败
  - [ ] `/proc/sys/kernel/random/boot_id` 与 `/proc/self/ns/pid` 回退生效，无 `GatewayLockNamespaceError` / `sqlite-maintenance` 自锁
  - [ ] 设置页“修复状态锁”可用
  - [ ] 已有用户从旧 APK 升级后 `/root/.openclaw` 配置/会话/工作区数据保留（整份 rootfs 重部署路径）
  - [ ] 网关卡片“恢复内置版本”在旧 rootfs 上可正常恢复 2026.12.21

### 4. 发布前收尾

- [ ] 重建归档后更新 `README.md` / `docs/README_en.md` 中“APK 实际内置 2026.12.21”的声明（当前 README 已标注“需重新构建内置 runtime 归档后生效”）
- [ ] 更新 `CHANGELOG.md` 中“待重建 runtime 归档”的表述为已重建
- [ ] 增加发布前校验（脚本或测试）：`runtime-manifest.json.openclawVersion == OpenClawReleasePolicy.stableVersion`、归档存在、SHA-256 匹配
- [ ] 同步上游（可选）：`git fetch upstream && git merge upstream/main`

## 其他待办

- [ ] 轮换之前在对话中暴露过的 Gateway Token：修改 `openclaw.json` 中 `gateway.auth.token` 并更新控制台 URL
- [ ] 检查 `docs/openclaw-bundled-runtime-design.zh.md` 中剩余关于 `tar.zst` 的讨论段落是否保留为备选方案说明
- [ ] 确认 fork 的 `basic-resource` Release 是否需要在 `basic-resource-release.zh.md` 中补充本次 2026.12.21 相关的说明
