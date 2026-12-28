# Madeira 路1 上游审计：willfaust 0.3.30（1f8d9b0）+ 512 forks 近期独有提交

日期：2026-12-29（JST）。只读审计：`icey9527/Madeira-15.6` 的 `dev`（20962dc）未动、未合并任何上游代码；本报告落在分支 `audit/upstream-0.3.30-scan`（自 dev 切出，仅加本文件，`[skip ci]`）。

## 0. 方法与覆盖（先说清边界）

- 上游：`willfaust/Madeira` main = `1f8d9b0`（Merge PR #759，Madeira 0.3.30 build 330，2026-12-28）。注意 tag `v0.3.30` 指向 `5f71373`（Docs 提交），merge 提交才是 `1f8d9b0`。
- 分叉点：dev 与上游 main 的 merge-base = `fbad430`；上游独有 149 提交，dev 独有 720 提交。**整分支合并不可行**，只能 hunk/开关级摘取（与 2026-12-25 审查结论一致）。
- 2026-12-25 已审 `dfb44c4..34a2c9c` 并已摘大量 opt-in 开关（dev 12-25 一天几十个 backport 提交可证），本次重点是 **12-25 之后新增**：camhoc/wenze 的 PR 组 + 0.3.13/0.3.19/0.3.23/0.3.30 四个快照版本。快照提交（Engine/App/d3d12）无正文说明，只能按文件与 patch 内容分类，摘取时必须逐 hunk apply-check。
- Forks：上游 `forks_count=512`，但 forks API 三种排序都只枚举出 **473** 个（差 39 个，疑私有/已删/被封，API 不可见，如实标注不凑数）。以 2026-12-13 生态速查为界，`pushed_at >= 2026-12-13` 的活跃 fork 共 49 个（含自家 Madeira-15.6，剔除后 48 个），共 880 个分支、624 个去重分支尖端，逐个与上游 `1f8d9b0` compare。7 个尖端无共同祖先（camhoc 4 个孤儿分支、sinesterrr/sidestore、bakonpancakz/runner-test、abubaler3/noor-motion），无法 compare，已单列。compare 接口每尖端最多返回 250 提交，ahead 超过 250 的尖端（camhoc 部分分支、aminegold1970-bot）近期提交数是下限不是全量。
- GPT 合作：按规矩走 xingchiapi 交互式 Codex TUI（high，只给公开信息）尝试两次，均以 TUI error/无输出结束，未伪造 GPT 意见。**本报告分类为我方单方判断，真正摘取合并前仍须 GPT 逐提交审计 + 用户审**（既有规矩不变）。
- 红线锚点在 dev 上实测存在：`app/Madeira/Compat15.swift`（Duration/OSAllocatedUnfairLock/ProposedViewSize 的 15.6 等价物）、`WineProcessBridge.m:719 madeira_force_gbk_codepage`（ACP/OEMCP→936）+ `:2363 zh_CN.GBK`、`MADEIRA_JAPANESE` opt-in 日文 locale。

## 1. 可摘（按优先级）

### 1.1 直接价值高、风险低（多为 opt-in 开关/独立 patch）

| 项 | 来源 | 说明 |
|---|---|---|
| dxmt 0106-bcn-neon-decode | 0.3.19 `b8b1500` | BCn NEON CPU 解码，与自家 #77 BC 问题同域；摘时确认不绕过 `query_bc_support()` 的 iOS 16.4 门控（15.6 上 BC 能力误报的旧结论不变） |
| dxmt 0098-int-target / 0099-dec3n-for-all / 0102-temp-regs / 0112-list-growth | 0.3.13/0.3.19 | airconv/D3D11 正确性小修，独立 patch 文件，落 dxmt 源码 rebase |
| dxmt 0103-async-pso / 0104-dyn-fast / 0107-dyn-reserve / 0110-small-buffers | 0.3.13/0.3.19 | 性能类，默认关或有开关；与 dev 已摘的 dyn-keep 等同域，逐个 A/B，别一包全开 |
| dxmt 0109-vis-merge | 0.3.19 | occlusion query 合并 render pass 时计数修正，默认开的真 bug 修 |
| fex 0113-kuser-hot / 0115-vex-unasked / 0118-vmeta-quiet-blocks / 0119-codebuf-once / 0120-x87-i64-blocks | 0.3.13/0.3.19 | FEX 性能/正确性 patch；注意 dev 的 FEX 版本与上游 pin 不同，patch 上下文可能漂移 |
| fex 0114-arena-lend + virtual_ios `MADEIRA_ARENA_LEND`/`MADEIRA_JUMBO_PLAN`/`MADEIRA_PUKEY_ROOM_FIT` | 0.3.13 `7fbed7b` | 与 63GB VA/PUKEY 48GB reserve 同域（上游也有 `pukey_binned3.h`）；dev 已有本地 FMallocBinned3 替换，上游这套是另一条路线，**只借鉴不替换**，真机验 |
| wg_parser WMV/WMA 组（`129e72c`/`08a78ff`/`82d0fd7`/`bade8a1`/`d37013f`/`4adaa8b`） | camhoc/wenze PR #631/#624 | WMVideo 解码 + EVR DXVA2 render target（Senren Banka 黑屏电影）+ decode-ahead；dev 已摘 wg_transform AVC（`547c244`）与 mfplay（`095fc39`），WMV 部分大概率未摘，补齐对视觉小说 OP 有直接价值 |
| d3d12 msc-crash-retry（默认开）/ msc-serial | 0.3.23 `c55bd6a` | Metal Shader Converter 崩溃重试+坏 shader 备忘，独立逻辑，摘取面小 |
| d3d12 cross-wait / barrier-split / nan-clean | 0.3.13 `e9cd353` | fence 跨队列等待、barrier 分 pass、NaN 清理；保留 BCD GPL-3.0+section7 署名（旧规矩） |
| mesa 0015-zink-samplers | 0.3.13 | Zink/MoltenVK 每 stage 32 纹理，带开关；与 #58 OpenGL 相邻，opt-in 摘 |
| xgameruntime QueuedEvents（`a66bd43`）+ XStore/XNetworking | 0.3.23/0.3.30 | 独立模块补文件，冲突面小；Xbox 线本身价值低，排后 |

### 1.2 价值高但须适配（冲突区，见 §2）

- **中文 Windows 语言**（`3e7de77` + `0e6e259` 思源黑体 SC 8.3MB）：上游把日文 locale 开关扩成 Automatic/日文/简中/繁中四选一（`MADEIRA_GAME_LOCALE`），解决中文 Siglus 游戏字宽重叠。dev 现状是**强制 GBK**（936 + zh_CN.GBK 全局），与上游 per-game 模型冲突：摘取时只能做「GBK 强制为默认、per-game 可覆盖为日文/繁中」，绝不能让 Automatic 回落到 1252 把中文游戏打回原形；字体可摘（GBK+Big5 全覆盖），注意包体积 +8.3MB 与 prefix 拷贝条件。
- **d3d12 table-reuse（默认开）**（0.3.19 `780439a`，+682 行）：DXBC argument table 复用，性能收益大但默认开+改提交路径，须单独一包真机 A/B，不能跟其它 d3d12 项混包。
- **App 数据安全/启动组**：0.3.30 `DockStartProgram.swift` +171、`SessionSummary`、`RecommendedMerge/RemoteRecs`、0.3.23 `RuntimeDownload` 与 VCRedist/WineMono/Gecko 改动——逐 hunk 挑 bugfix，UI 新功能跳过（旧规矩）。
- **iPhone rumble**（0.3.30 `PadOutput.m`/`WiniosPadRumble.h`/ControllersSettings）：功能本身可摘，但须查 GCController/haptics API 在 15.5/15.6 的可用性，Compat15 适配后摘。

### 1.3 已摘/已覆盖，不要重复摘

- denormal/MF 别名（`10e42fc`）：dev `862ae13` 已 backport。
- PR #727 四性能提交、b1dc67ca/64751858 开关群：12-25 已大批摘入 dev。
- nil-PSO skip（`7415f4b`）：dev 已 rework 默认关摘入。
- Aokana/Senren/CS2 推荐设置（`4e539c6`/`a70ad47`/`e40b728`）：纯配置数据，dev 若已有同名推荐则跳过，摘也只是数据行。

## 2. 冲突 / 红线风险

1. **Compat15**：0.3.13/0.3.19/0.3.30 App 快照新增 `NavigationStack`（1 处）、`Task.sleep(for:)`（8 处）、双参 `onChange(of:)`（19 处）等 iOS 16+ API。dev 有 Compat15 层但不是万能：NavigationStack 须换 AppNavigationView、双参 onChange 改单参、sleep 换 sleep15。App 快照整文件覆盖必爆，逐 hunk。
2. **JIT**：上游 0.3.13 起 App 侧长出 `JITPoolMeter/JITAllocator/JITBuiltInHost/StikJITHelper/EntitlementChecker/SignedEntitlements`，0.3.19 又加 `BuiltinVPN`+`MadeiraTunnel`（WireGuard loopback 给 JIT）。这是给非 TrollStore 侧载的 JIT 路线，与 dev 的 TrollStore `get-task-allow+allow-jit` 路线**互斥**：整组跳过，尤其不能让 EntitlementChecker 的判断挡住 TrollStore 启动。`start-helper`（0.3.30）同理先查清用途再决定。
3. **GBK**：见 §1.2。另注意上游 `held.tsv`/推荐设置里若带 locale 行，手工补行不整文件覆盖。
4. **63GB VA 相邻**：`MADEIRA_JUMBO_PLAN/JUMBO_FIT_GB/PUKEY_ROOM_FIT/ARENA_LEND/WOW_ALLOC_INSIDE` 与 dev 的 63GB guard、`ios_wow_note_image` 同域，摘任何一个都要真机验 PUKEY 与普通游戏各一轮。
5. **patch 栈编号冲突**：dev 的 dxmt 已是主仓源码维护（不走 Pin），上游 dxmt-patches 0098–0113 是对 willfaust/dxmt pin 的 patch，落源码时编号与上下文都要重对；fex-patches 0113–0124 同理对 dev 的 FEX 版本。`gen-config-catalog.py`/catalog 生成文件整文件覆盖会冲掉 dev 的开关登记，只手工补行。
6. **默认开的性能项**：table-reuse、vis-merge、msc-crash-retry 都是默认开；与 dev 已有优化叠加可能互相掩盖问题，一包一验。

## 3. 无关 / 明确跳过

- Pin 提交（`8e5de07` 等 FEX/wine/dxmt pin）、版本号、README/Docs/指南/AltStore 源、host checks 大测试集、run-status.json、Localizable.xcstrings 整文件（要译文逐条挑）。
- LosslessScaling（dxmt 0113 + App 两文件）：帧生成线，与当前三 bug 无关且体积大，跳过（除非用户另行立项）。
- Report/GetHelp（0.3.30 标题功能）：上游的反馈收集 UI，dev 有自己的 issue 渠道，跳过。
- LibraryHome/NewLook/AutoTune 大改、StoreArt、ModsView 等 App 新功能堆叠：跳过（旧规矩）。
- OW2/Fallout76 专用 fex patch（0121–0124）：反作弊/保护代码专用，dev 目标游戏用不上，跳过；0122 SMC 值处理若将来有游戏撞同类问题再回看。
- dx11-capture（0105）、unreal-rhi（0111）、unreal_click_trace、off-fix-signs（0101/0116，纯日志提示）：诊断类，默认不摘，需要时单摘。
- Xbox/XStore 全线：低价值，QueuedEvents 补文件可留作顺手项，其余跳过。

## 4. Fork 价值（48 个活跃 fork，12-13 后）

总判断：**没有出现新的第二主线**。camhoc 仍是唯一系统性上游贡献者且其成果已通过 PR 进入上游 main（本次 §1 的 wg_parser/中文 locale 都是这条线）；其余活跃 fork 多为单点功能、商店/下载外壳、或同步上游的镜像。继承分支（codex/* 等）会在多个 fork 重复出现，下表按 fork 自有近期提交判断，不按分支数。

| Fork | 近期独有 | 价值判断 |
|---|---|---|
| camhoc/Madeira（329 分支，main ahead 80/behind 149） | 12-24 后 main 多为 AltStore 源/指南/FROM-LAPTOP 结果；真代码在 claude/* 分支并已合入上游 | **持续跟踪**。价值不在 main 而在未合入上游的 claude/* 分支；下次审计应单独扫其分支尖端与上游的差（本次 compare 250 上限截断了部分） |
| wenze-allen/Madeira | 中文 locale + wg_parser 作者线，已入上游；audit/* 分支（fault-guards/memory-livelock/session-safety 等）未入上游 | **中高**。audit 分支值得单独看一轮，尤其 memory-livelock/fault-guards 与 dev 的 hang 类问题同域 |
| mugnimaestra/Madeira | ue5-fixes 分支（PUKEY/UE5），12-13 后无新提交 | 中。旧价值已知，dev 已有自己的 Binned3 路线；无新货 |
| nekodesusan-prog/Madeira_vn | VN/NV12 线，12-13 后无新提交 | 中低。旧价值已知 |
| sinesterrr/Madeira（ahead 46，behind 0，已同步 0.3.30） | Hydra 下载源/TorBox 解析 + Autofix（游戏配置自动修复，含 MGSV XAudio2 案例）+ Force iPhone rumble | 中低。Autofix 的「按游戏下发配置修复」思路可借鉴，Hydra 下载线与 dev 定位无关，不摘代码 |
| domainus/Madeira（ahead 128，behind 11） | DLsite/FANZA 商店、SteamGridDB 封面、GamePatchRunner（prefix 内跑补丁 exe/msi/zip） | 中低。GamePatchRunner 对汉化补丁场景有想象力，但 App 层大改+Compat15 适配成本高，暂不摘 |
| awaneku/Madeira | 合并上游后一个大提交：Metal gate/DXMT-FEX QoS/pool warmer/AVC NEON/D3D12 提交优化 | 中。单提交混杂多项优化，须拆开逐项看，不能整摘；QoS/pool warmer 思路可参考 |
| chuzihuang/Madeira（ahead 50） | 缩放/完整度滑杆、ESC/键盘重映射、强制关闭，fix1–fix18 迭代 | 低中。iPad 外接键盘/显示完整度是真实痛点，但补丁形态粗糙（patch 叠 patch），只借鉴需求不摘代码 |
| sky9662/Madeira | 手柄编辑器面板放置/原生复用构建 | 低。App UI 单点，构建复用经验与 dev CI 形态不同 |
| zhou0722jack/mdeck（ahead 239） | NativeGuest ARM64 Linux 运行时原型 + CS2 输入 | 低（对 Madeira 本体）。独立实验，与 Wine 线无关 |
| aminegold1970-bot/Madeira（ahead 1012） | 大量历史堆叠，compare 截断 | 低。疑似自动化堆叠，无明确单点价值，未深挖 |
| biabob/Madeira | Intel runner 上构建 Wine/DXMT 的 CI 适配 | 低中。dev CI 已单 job 化；若将来要 Intel 机器可回看 |
| JeanCaicedo / zeolsas / LongTran9xx 等 | 商店标签翻译、Minecraft Dungeons media、越南语 port 包装 | 低。单点小修/包装，不摘 |
| 其余约 30 个活跃 fork | 仅同步上游（ahead 0）或继承分支无自有提交（hvince1/xyzl1789/kkarayannis/PGSCOM 等已同步到 0.3.30 附近） | 无。镜像类，证明上游 0.3.30 已被广泛同步，仅此而已 |

## 5. 建议摘取顺序（执行时仍须 GPT 逐提交审计 + 用户审 + 一包一验）

1. dxmt 正确性小修组（0098/0099/0102/0109/0112）+ 0106 BCn NEON（守 16.4 门控）。
2. wg_parser WMV 组补齐（视觉小说 OP 直接收益）。
3. d3d12 msc-crash-retry + cross-wait/barrier-split/nan-clean（保留署名）。
4. fex 性能 patch 组（0113/0115/0118/0119/0120）逐个。
5. 中文 locale 适配版（GBK 强制为默认 + per-game 覆盖 + 思源黑体 SC）——单独设计、单独一包。
6. table-reuse 单独 A/B；63GB 相邻开关组单独真机验。
7. App bugfix hunk（DockStartProgram/RuntimeDownload/VCRedist）与 rumble（Compat15 适配后）。

未实测声明：本报告为只读审计，未编译、未真机、未做 apply-check；所有「可摘」均指值得进入摘取流程，不指已验证可合。dev 未动（20962dc），本分支仅含本报告。
