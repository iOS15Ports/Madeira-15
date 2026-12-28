# DXMT 缺纹理 / 空桌面 / PUKEY 排查（fix/dxmt-empty-desktop，2026-12-29）

基线 dev 20962dc。本分支不合并 dev，未真机验证；以下“已修”均指代码路径，
不是真机结论。GPT 合作：Codex TUI（gpt-6.3-astra）本轮无产出（会话消失，
日志只有标题），未取得交叉审查结论，不冒充。

## dev 已落地（本轮复核，不重复改）

- BC6H 流式 UpdateTexture：确定性 fill，禁止 raw block 上传（d9140a66）。
- 纹理视图 nil：本地路径回退物理格式 + `[tex-view-nil]` 日志（f3a212e4、
  9c2155ef gpu_resource_id 守卫）。
- SRV/RTV/DSV/UAV mip-clamp 视图范围平移 AdjustViewMipRange（f3a212e4）。
- 空桌面第一步：desktop-mode surface present 12s grace（647e0f97）。
- PUKEY：FMallocBinned3 替换（`[ue5-malloc]`，48GB reserve 不再发生）；
  alert-rescue 切片（prepare-sync.py，wait word 变化才 STATUS_ALERTED）。

## 本分支新修

### 1. 空桌面：12s grace 对慢启动游戏必现

`LibraryModel.poll()` 旧条件：desktop-mode 下
`surface > launchSurface && elapsed > 12` 即撤启动画面。explorer 桌面
约 1s 就 present，条件在 12s 时早已成立；游戏窗口/D3D present 晚于
12s（UE 着色器编译、启动器、冷启动）就必然在 12s 露出空桌面。
点日志相关性主要是时间相关（等得久才点），非日志按钮耦合。

改法：普通 desktop-mode 启动也启用窗口 census，复用 Dock 的
`SteamLaunchScene.decide` owner 路径分类（`DockStartScreen.desktopScene()`）：

- game 窗口 → 立即撤（`desktop-game-window`），纯 GDI 游戏比旧 12s 更快；
- dialog/caption 窗口持续到 4s 后 → 撤（`desktop-dialog`，可能要用户操作）；
- decide 判 waiting 但已有非 Windows 程序 drawn 窗口（splash/工具条）或
  owner 不可读的 game-sized drawn 窗口 → 保持旧 12s 撤
  （`desktop-drawn-window`），不回归；
- 只有 helper 窗口（空 explorer 桌面）→ 继续 hold，90s 兜底撤
  （`surface-desktop-timeout` + `[launch-view] desktop hold timeout shown=`）；
  30s launchSlow 手动按钮不变。D3D present+3 仍立即撤。

风险：owner 不可读且未 drawn 的纯 GDI 游戏会 hold 到手动按钮（30s）或
90s 兜底；census 在非 Dock desktop 启动期间常开（撤画面时关）。

### 2. DXMT 缺纹理：BC6H staging copy 整段丢弃 + 远程视图 nil 无日志

- staging→texture BC copy（d3d11_context_impl.cpp）：`bc_kind==0`
  （BC6H）旧代码直接 return，目标纹理保持创建时的零/fill，与流式路径
  已修的缺纹理同形。本分支改走同一确定性 fill 上传 + `[bc-fill]
  staging-copy` 日志。真 BC6H 解码仍未做（fill 是中性灰，探针/天空
  仍不对，只是可见、可定位）。
- winemetal 远程（wmtr）newTextureView 返回 null handle 时旧代码静默
  交回空视图；本地路径有日志+回退，远程无。本分支加限速
  `[tex-view-nil] remote` 日志（父纹理在 host 侧，本地无法回退）。
- TextureView 构造拿到 null texture 时加限速 `[tex-view-null]`，
  带 DXMT descriptor（fmt/type/levels/slices/plane）。

判读：真机日志出现 `[tex-view-nil]`/`[tex-view-null]` → 视图创建失败
是缺纹理主因，记 req_fmt/parent_fmt；只有 `[bc-fill]` → BC6H fill
范围；两者皆无而仍缺纹理 → 查 SRV mip 范围与流式解码首像素
（上一轮报告的日志点 2/3 仍未埋）。

### 3. PUKEY：alert-rescue 静默未武装

旧 rescue 只在 `timeout==NULL && address && probe 成功 && cfg>0` 时
武装；任一不成立就无限 futex 睡眠且零日志——与 PUKEY 现场
“INFINITE alert wait、零 rescue 日志”吻合，无法区分是哪一种。

- 新增限速 `[alert-arm] why=armed|no-address|cfg-off|probe-fail
  addr= slice-ms=`（每类前 8 条 + 每 1024 条）。
- no-address 的 INFINITE 等待改为 max(alert-rescue-ms, 30s) 切片，
  超时返回 STATUS_ALERTED（伪唤醒，调用方重测条件；alert 等待契约
  允许）。`[alert-rescue] why=no-address-slice|wait-word-moved` 区分。
- 残留盲点：wait word 在 snapshot 之前已变化且 alert 丢失 → word
  不再变化，rescue 永不触发；probe-fail（地址不可读）仍无限睡，
  靠 `[alert-arm] why=probe-fail` 先定位。cfg `alert-rescue-ms=0`
  可整体关掉（含 no-address 切片）。

判读：PUKEY 再挂时看最后 `[alert-arm]` 的 why 与是否有
`[alert-rescue]`；why=armed 且无 rescue → snapshot 竞速或 word
本身不是锁字；why=probe-fail → 地址形态问题；no-address 且
30s 切片后仍挂 → 不是丢 alert，是上层条件永不成立。

## 未做 / 下一步

- 真 BC6H 解码到 RGBA16F（替代 fill）：需解码器 + 真机 A/B，未在本分支。
- SRV 绑定日志（viewId/gpuResourceID/mipBias/lostLevels）未埋。
- 本分支未触发 CI、未出包；合并前需用户 review + 真机一测三判读
  （空桌面慢启动游戏、4150720 缺纹理日志、PUKEY alert-arm 日志）。
