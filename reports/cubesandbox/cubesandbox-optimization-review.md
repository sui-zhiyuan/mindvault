# CubeSandbox 优化回溯

> 更新：2026-12-28

## 简介

同一优化出现在 GitHub 上游与 GitCode 分支时只计一次；工程配套和已回退尝试不计作已落地性能优化。

相关背景：[CubeSandbox Rust 技术栈分析](../../docs/rust-kunpeng/cubesandbox-rust-analysis.md)。

## 术语列表

- **C1 / C10 / C50 / C100**（Concurrency 1 / 10 / 50 / 100）：并发数；请求均值与整轮墙钟时间是不同指标。
- **FD**（File Descriptor）：文件描述符。**KVM**（Kernel-based Virtual Machine）：Linux 内核虚拟化机制。**vGIC**（Virtual Generic Interrupt Controller）：ARM 虚拟通用中断控制器。**VMM**（Virtual Machine Monitor）：虚拟机监控器。
- **RPC**（Remote Procedure Call）：远程过程调用。**ASGI**（Asynchronous Server Gateway Interface）：Python 异步应用服务接口。**LRU**（Least Recently Used）：按最近使用情况淘汰条目的缓存策略。**NUMA**（Non-Uniform Memory Access）：非一致性内存访问。

## 核心内容

### 回溯与归属口径

- **分支范围**：GitCode 没有 `0.7.1` 或 `v0.7.1` 正式 tag，只有 `v0.7.1-rc1`。[GitHub 正式发布 tag `v0.7.1`](https://github.com/TencentCloud/CubeSandbox/releases/tag/v0.7.1) 指向 `31d911e4`，是 [GitCode 分支头 `51f48102`](https://gitcode.com/boostkit/CubeSandbox/commit/51f48102082f9c153c113786a124d0547a8cceaa) 的祖先。该范围有 39 个提交（含 11 个合并提交）。
- **发现团队**：同时出现在 GitCode 和 `heavy/x1/pr2.png` 的优化点只标「公开发现」，GitCode 的 PR、提交和合入状态仍保留为证据，不再并标「计算发现」。
- **计数**：[GitCode #47](https://gitcode.com/boostkit/CubeSandbox/pull/47/commit) 仍开放，10 个提交拆为 11 条措施。`173ae5b0` 的两条缓存措施分别记录，共用一组实测。GitHub 与 GitCode 同源项保留两边证据，不重复计数。

### 优化点总表

| 优化点 | 发现团队 | 修改主要模块&语言 | PR / 提交 | 优化效果 | 时延变化 | 边界与状态 |
| --- | --- | --- | --- | --- | --- | --- |
| **`meta.db` 改用 bbolt map freelist**：替代数组空闲页列表。 | 平台发现 | Cubelet 元数据插件（Go） | GitCode #47 · `fa32891a` | 减少写锁内的空闲页扫描，缩短锁持有时间；未给出端到端数据。 | create：无单项时延数据 | 未合入。 |
| **启动时预扩 FD 表到 8192**：把内核扩表等待移出并发创建路径。 | 平台发现 | Cubelet 启动入口（Go） | GitCode #47 · `5867dedb` | 将扩表等待移到启动阶段；鲲鹏 920 原创建路径观测到约 72.7 ms 的扩表停顿。 | create：仅有基线停顿，未见改动后对照 | 未合入；72.7 ms 是原停顿，不是端到端收益。 |
| **cgroup v1 的 `UsageSnapshot` 直接读统计文件**：只读所需的 6 个文件，不重复解析挂载表。 | 平台发现 | Cubelet cgroup v1 资源采样（Go） | GitCode #47 · `5ad9e531` | 指标采样 p50 5.6 → 1.3 ms，整段 cgroup p50 5.9 → 1.6 ms。 | create −4.3 ms（cgroup 整段 P50，实测） | 未合入。 |
| **创建中间态跳过 bbolt 持久化**：`WithNoSync` 只更新内存索引、派发事件，最终 `Save` 仍落盘。 | 平台发现 | Cubelet 沙箱存储、创建 / 容器操作（Go） | GitCode #47 · `44452286` | 每次创建的完整持久化写入 2 → 1 次。 | create：只有写入次数，无时延对照 | 未合入；最终状态仍持久化。 |
| **健康监控复用 agent 主连接**：复用已有 ttrpc client，主连接缺失才新建。 | 平台发现 | CubeShim 沙箱监控（Rust） | GitCode #47 · `cf4ce1e1` | 每个沙箱少一次 vsock 握手。 | create 约 −5 ms（握手环节，估算） | 未合入。 |
| **日志脱敏改用 `proto.Clone`**：替代 JSON 编解码往返，只在输出时序列化。 | 平台发现 | Cubelet 沙箱服务 `safePrint`（Go） | GitCode #47 · `c7e31a32` | `safePrint` 微基准 317 → 约 15.5 µs。 | create 约 −0.302 ms（单次 `safePrint`，微基准） | 未合入；日志输出不变。 |
| **缓存快照绑定的副本列表**：副本更新、删除或模板清理时主动失效。 | 平台发现 | CubeMaster 模板中心的快照绑定与副本缓存（Go） | GitCode #47 · `28671d80` | 缓存命中少一次 `ListReplicas` 数据库往返。 | create：只有查询次数，无时延对照 | 未合入。 |
| **创建请求改用结构化 `DeepCopy`**：直接复制嵌套结构、切片和映射，替代 JSON 往返。 | 平台发现 | CubeMaster 创建请求类型、模板中心（Go） | GitCode #47 · `33a275a9` | 提交报告内存分配量下降约一个数量级。 | create：只有分配量变化，无时延对照 | 未合入；未给出绝对分配量。 |
| **创建后段并行化**：跨容器并行执行探针与后处理，让 guest 指标初始化、宿主 cgroup 限额设置与创建工作重叠。 | 平台发现 | Cubelet 容器创建、就绪探针、资源限额（Go） | GitCode #47 · `5a93ea6b` | 减少创建后段的串行等待；无单项端到端数字。 | create：无单项时延数据 | 未合入；返回前仍汇总错误。 |
| **快照行缓存**：快照记录做 5 秒进程内缓存，写路径主动失效。 | 平台发现 | CubeMaster 模板中心的快照表读取、缓存（Go） | GitCode #47 · `173ae5b0` | 避免多个创建子步骤重复查询同一快照行；未单独拆测。 | create：未单测，合测值见下一行 | 未合入；与下条共用一组实测。 |
| **locality 缓存前置与探测回填**：逐节点查库前先查缓存，探测命中后回填。 | 平台发现 | CubeMaster 模板中心的副本就绪判断与 locality 缓存（Go） | GitCode #47 · `173ae5b0` | 命中时省去逐节点查询。与快照行缓存合测，C1 模板解析约 15 → 1 ms，C100 热点行密集查询消失。 | create 约 −14 ms（C1 模板解析段，两项合测） | 未合入；合测收益只计一次。 |
| **ARM64 按需注册传统中断 `irqfd`**：恢复时保留中断路由信息，首次触发该中断线时才注册 `irqfd` 并提交路由，避免为从未使用的中断线做注册。 | 平台发现 | Hypervisor VMM 中断路由与 KVM 中断注册（Rust） | [GitCode #38](https://gitcode.com/boostkit/CubeSandbox/pull/38) · `fee3b583` / `8f4dc861`；基准报告 `8031bc2c` | 鲲鹏 950、`bench-2g`、C5 创建实测：恢复段 p50 **23.41 → 17.63 ms（−24.7%）**，端到端 p50 **53.25 → 48.60 ms（−8.7%）**。换用 `sandbox-code` 模板后，恢复段 p50 −4.9%，端到端 p50 −2.2%。 | create −4.65 ms（C5 端到端 P50）；同一批创建的恢复段 −5.78 ms（P50） | 草稿，未合入；PR 分支内默认启用，收益随模板而变。x86_64 原分支需兼容补丁才能编译，补丁后的对照未见明确收益。 |
| **Pause 的重型资源释放后台化**：只异步释放 guest 内存映射和关闭 KVM VM FD；vCPU 停机和 socket 清理仍在响应前。 | 公开发现 | Hypervisor VMM 暂停与资源释放（Rust） | [GitHub #1731](https://github.com/TencentCloud/CubeSandbox/pull/1731)；[GitCode #28](https://gitcode.com/boostkit/CubeSandbox/pull/28) · `b6d5280` | 上游 PR 实测 C1 Pause 149.8 → 88.4 ms（−41%），C50 Pause 请求均值 −20%，Resume 基本持平。 | pause −61.4 ms（C1 实测）；resume 基本持平 | GitHub 和 GitCode 分支均已合入。 |
| **Pause 保留 agent 连接，恢复时再重置和重连**：去掉固定 50 ms 等待；最终版连健康监控连接也保留到冻结，并加入有界重试。 | 公开发现 | CubeShim 沙箱与容器生命周期（Rust）；端到端测试说明（Python） | [GitHub #1771](https://github.com/TencentCloud/CubeSandbox/pull/1771)、[#1923](https://github.com/TencentCloud/CubeSandbox/pull/1923)、[#1925](https://github.com/TencentCloud/CubeSandbox/pull/1925)；[GitCode #29](https://gitcode.com/boostkit/CubeSandbox/pull/29) · `3200450` | 移除固定 50 ms 等待。#1925 实测 C1 Pause 请求均值由 167.8–169.8 ms 降至 119.2 ms。 | pause −(48.6–50.6) ms（C1 请求均值，按基线范围计算） | 上游初版回退后由 #1925 修正重入；GitCode 分支也已合入。 |
| **无挂载注解时，快照恢复跳过 `CreateContainer` RPC**：guest 已有容器，Shim 只初始化本地状态；冷启动及带相关注解不变。 | 公开发现 | CubeShim 容器恢复（Rust） | [GitHub #1773](https://github.com/TencentCloud/CubeSandbox/pull/1773) | PR 实测 C50 Create 均值 163.9 → 136.2 ms。 | create −27.7 ms（C50 请求均值） | PR 已关闭、未合入；仅适用于无相关挂载注解的快照恢复。 |
| **跳过 ARM64 vGIC 恢复时无效的零值写入**：只跳过允许的寄存器，系统寄存器仍照常恢复。 | 公开发现 | Hypervisor KVM ARM64 GIC 寄存器恢复（Rust） | [GitHub #1865](https://github.com/TencentCloud/CubeSandbox/pull/1865) | 每次恢复的 ioctl 总数 1327 → 831，C1 Create 平均缩短 0.38 ms。 | create −0.38 ms（C1 均值） | 上游已合入；仅 ARM64。 |
| **Pause 增量快照直接用 KVM 脏页位图**：累计各读取窗口的脏页，不再逐页扫描；全量快照请求仍全写。 | 公开发现 | Hypervisor 内存快照、CubeShim 恢复（Rust）；Cubelet 策略与配置（Go / YAML） | [GitHub #1977](https://github.com/TencentCloud/CubeSandbox/pull/1977)；[GitCode #32](https://gitcode.com/boostkit/CubeSandbox/pull/32) · `86f6d9b` | GitHub PR 同版本开关对比：C1 Pause 请求均值 36.7 → 28.7 ms，C10 74.7 → 67.6 ms。 | pause −8.0 ms（C1）、−7.1 ms（C10）；均为请求均值 | GitHub PR 已关闭、未合入；GitCode 分支已合入，`host.memory.dirty_log` 默认关闭。 |
| **沙箱详情携带 `create_at`，取消宿主列表查询**：真实创建时间用有界 LRU 缓存并用于暂停态列表；GitCode 版 READY 暂停态还可免查 Cubelet。 | 公开发现 | CubeAPI 沙箱详情（Rust）；CubeMaster 详情、列表与时间缓存（Go）；接口定义（Protocol Buffers） | [GitHub #2092](https://github.com/TencentCloud/CubeSandbox/pull/2092)；[GitCode #43](https://gitcode.com/boostkit/CubeSandbox/pull/43) · `0c1be57` / `e1ec741` / `c6ab3d9` | GitCode 版 C10 Pause 确认段 18–24 → 3–5 ms，含 READY 快路径。 | pause 确认段 18–24 → 3–5 ms（C10，无配对差值） | 两边已合入；受益的是状态确认与详情查询，不是 Create/Resume 的 POST。 |
| **缩短 `sandbox-code` 恢复后的首次探测**：精确匹配 `GET /health` 直接返回 `200 OK`，其余请求仍交给 FastAPI；Uvicorn 改用 `httptools`、`uvloop`。 | 公开发现 | `sandbox-code` 派生镜像：ASGI 包装层（Python）、启动脚本（Shell）、镜像构建（Dockerfile） | [GitCode #52](https://gitcode.com/boostkit/CubeSandbox/pull/52) | 基于 `51f48102`，C10 Resume 整轮墙钟除以并发数：arm64 58.556 → 29.490 ms，x86 91.774 → 54.212 ms。 | resume −29.07 ms（ARM64）、−37.56 ms（x86）；C10 整轮墙钟 ÷ 并发数 | 示例仍开放、未合入；只做平台内前后对比。示例全局关闭访问日志，生产建议仅过滤 `/health`。 |
| **ARM64 guest 控制台改用 virtio-console**：`hvc0` 批量传输日志，替代模拟 PL011 串口逐字节输出。 | 计算发现 | CubeShim Hypervisor 启动配置（Rust） | [GitCode #21](https://gitcode.com/boostkit/CubeSandbox/pull/21) · `d700ed3` | PR 实测 C100 整轮墙钟中位数 307.2 → 188.3 ms（−38.7%）。 | create −118.9 ms（C100 整轮墙钟中位数） | 分支已合入；旧模板需重建才获益。 |
| **AppSnapshot 冻结前等待 guest 稳定**：采样 vCPU 活跃度，达标后冻结，超时或采样失败时放行。 | 计算发现 | Cubelet AppSnapshot、稳定性判定与配置（Go） | [GitCode #27](https://gitcode.com/boostkit/CubeSandbox/pull/27) · `792f05d` | 减少 ARM64 同镜像模板的恢复时延波动。鲲鹏实践报告 C50N500 恢复时延均值约 −45%、标准差约 −40%。 | resume 均值约 −45%（C50N500，无绝对 ms 基线） | 分支已合入，默认仅 ARM64 开启；不属于模板构建提速。 |
| **挂载用例权限检查与轻量构建、单测门禁**。 | 计算发现 | Cubelet 挂载与存储测试（Go）；构建与 CI（Make / Shell / YAML） | [GitCode #12](https://gitcode.com/boostkit/CubeSandbox/pull/12) | 在轻量门禁中验证构建产物和单测，并按权限覆盖挂载相关用例。 | 不适用（工程配套） | 分支已合入；工程配套，不计作运行时提速。 |
| **卷挂载桩测试串行化**，修复偶发执行失败。 | 计算发现 | Cubelet 卷插件测试（Go） | [GitCode #35](https://gitcode.com/boostkit/CubeSandbox/pull/35) | 修复卷挂载桩测试并发执行时偶发失败。 | 不适用（测试稳定性） | 分支已合入；测试稳定性改进，不计作运行时提速。 |
| **模板中心默认按 Go 工具链的原生架构构建**，不再硬编码 amd64。 | 计算发现 | CubeTemplateCenter 构建目标配置（Make；产物为 Go 二进制） | [GitCode #41](https://gitcode.com/boostkit/CubeSandbox/pull/41) | ARM64 主机默认产出原生目标的二进制，仍可显式指定目标架构。 | 不适用（构建兼容性） | 分支已合入；构建兼容性改进，不计作运行时提速。 |
| **尝试提前加入沙箱池 cgroup 并重置 CPU 亲和性**：由 Shim 在 VMM 启动前处理。 | 计算发现 | CubeShim 启动和亲和性（Rust）；Cubelet 沙箱池信息传递（Go） | [GitCode #20](https://gitcode.com/boostkit/CubeSandbox/pull/20)、[#44](https://gitcode.com/boostkit/CubeSandbox/pull/44) | 默认 cgroup v1 且 Cubelet 未绑核时，未测出明确收益。 | create：已测，未见明确收益 | 已回退；结论不外推到 cgroup v2 或 NUMA 绑定部署。 |

**注：**

- **基线对照实测**：负号表示时延缩短；毫秒差值来自各项测试中优化版与对应基线的差，不是统一环境下的横评。请求均值、P50、整轮墙钟、整轮墙钟除以并发数、阶段耗时和微基准不可混用，也不可相加。`irqfd` 的恢复段是同一轮 create 的子阶段，两项缓存的合测值只计一次。
- **估算**：连接复用的 `create 约 −5 ms` 根据负载下单次 vsock 握手约 5–10 ms 的记录估算，未做单项时延对照。FD 表的 72.7 ms 是鲲鹏 920 基线观测到的停顿，不作为收益填写。Pause 确认段只保留前后区间，不把区间端点相减写成实测差值。
- **只有相对数据或没有时延对照**：AppSnapshot 的相对变化来自[鲲鹏实践 §5.4.4](https://raw.gitcode.com/KunpengSDK/CubeSandbox/raw/4c0bf2134e1b515d584f078aa31c2f3f4d4d6282/kunpeng/CubeSandbox-kunpeng-optimization-practice.md)，未报告绝对基线，不换算毫秒。「无时延对照」表示现有材料未提供；「未见明确收益」表示在所列条件下做过测试，不能等同于 `0 ms`。

## 总结

### 无单项时延对照的优化估值

| 优化点 | 建议时延变化 | 估算依据 |
| --- | --- | --- |
| `meta.db` 改用 bbolt map freelist | create 约 −0.5 ms（预计节省 0–1 ms） | 假设写锁内相关工作约 2 ms，少扫描能省约四分之一；不计整笔事务耗时。 |
| 启动时预扩 FD 表 | create 约 −4 ms（扩表敏感场景，预计节省 0–7 ms） | 鲲鹏 920 基线观测到 72.7 ms 扩表停顿；假设约 10% 请求碰到扩表、一半停顿落在请求关键路径，折合请求均值约 3.6 ms。热态无扩表时不计收益。 |
| 创建中间态跳过 bbolt 持久化 | create 约 −2 ms（预计节省 0–4 ms） | 每次少一次完整持久化；假设被省略的提交在关键路径上占约 2 ms，不采用 containerd 另一条 bbolt 路径的锁等待数据。 |
| 健康监控复用 agent 主连接 | create 约 −5 ms（预计节省 0–10 ms） | 根据负载下单次 vsock 握手约 5–10 ms 的记录取低端；若握手与其他工作重叠，端到端收益可能接近 0。 |
| 缓存快照绑定的副本列表 | create 约 −1 ms（预计节省 0–2 ms） | 假设每次 `ListReplicas` 查询约 2 ms、有效命中率约 50%；不能与模板解析段的缓存合测收益直接相加。 |
| 创建请求改用结构化 `DeepCopy` | create 约 −0.3 ms（预计节省 0–0.5 ms） | 假设原 JSON 往返约 0.5 ms、替换后节省约六成。提交报告的分配量变化不等于时延变化。 |
| 创建后段并行化 | create 约 −2 ms（预计节省 0–4 ms） | [950 分段分析](../../cube-data/REPORT-PROFILE.zh-CN.md#L6-L12)中探针及收尾约 12 ms；只假设约 2 ms 的串行工作能和其他步骤重叠。 |

**注：**以上为补测前的估值，区间是场景假设，不是统计置信区间。快照行缓存与 locality 缓存已有 C1 模板解析段合测（create 约 −14 ms），不拆成两个单项收益。AppSnapshot 保留 C50N500 的 resume 均值约 −45%；仅在**假设基线为 100 ms**时，才可示意折算为约 −45 ms，不能写成实测。

### 贡献归因：create / pause / resume 等权

| 阶段 | 平台贡献 | 公开发现 | 计算发现 | 内核发现 |
| --- | ---: | ---: | ---: | ---: |
| create | 4.2% | 13.0% | 29.8% | 53.1% |
| pause | — | 100.0% | — | — |
| resume | — | 52.4% | 47.6% | — |
| **三阶段等权平均** | **1.4%** | **55.1%** | **25.8%** | **17.7%** |

- **create**：平台取 `irqfd` 在 `bench-2g` 和 `sandbox-code` 两种模板上的创建端到端 P50 降幅（分别为 8.7% 和 2.2%），按模板等权得到归因输入 5.45%；等权是统计假设，不是线上模板占比。公开取跳过 `CreateContainer` RPC 的创建均值降幅约 16.9%；计算取 virtio-console 的 C100 整轮墙钟中位数降幅 38.7%；内核取 [TLBI 三项补丁合测](rust-year-end-slides-handoff.md#L61-L69)的鲲鹏 920B C100 客户端均值降幅 69.0%，不是「按需补刷」的单项收益。
- **pause**：公开取后台释放重型资源的 C1 Pause 降幅约 41%；其余团队未纳入代表案例，不代表实测收益为零。
- **resume**：公开取 `sandbox-code` 首次探测优化在 ARM64 上约 49.6% 的降幅（C10 整轮墙钟 ÷ 并发数）；计算取 AppSnapshot 的 C50N500 恢复均值降幅约 45%。

**注：**每个团队在每个阶段取一个代表案例，按各自基线的降幅在该阶段归一化，再对三阶段各取三分之一。汇总使用未四舍五入的份额，逐项显示值相加可能略偏离 100%。未纳入的阶段项不计分。估值、工程配套和 cube-bench TUI 计时修正不参与计算。百分比是复盘用的归因权重，不是统一基线下的实测收益分摊，也不代表团队的全部贡献。

百并发创建复盘不能停在 Cubelet、CubeShim 或快照恢复本身：TLBI 案例的大头出现在 guest 开始运行后，需继续查宿主缺页、写时复制和 TLB 刷新。暂停则应优先核对资源释放和快照是否阻塞请求。

#### 按阶段耗时减少量分摊

| 阶段 | 优化前 → 优化后 | 耗时减少 | 平台贡献 | 公开发现 | 计算发现 | 内核发现 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| create | 390 → 132 ms | 258 ms（66.2%） | 10.8 ms | 33.5 ms | 76.8 ms | 136.9 ms |
| pause | 274 → 72 ms | 202 ms（73.7%） | — | 202.0 ms | — | — |
| resume | 242 → 151 ms | 91 ms（37.6%） | — | 47.7 ms | 43.3 ms | — |
| **三阶段算术合计** | **906 → 355 ms** | **551 ms（60.8%）** | **10.8 ms** | **283.2 ms** | **120.1 ms** | **136.9 ms** |
| **占总减少量** | — | **100.0%** | **2.0%** | **51.4%** | **21.8%** | **24.8%** |

**注：**每阶段按该阶段的归因权重分摊，再把各团队的毫秒数相加，最后除以 551 ms。因三个阶段减少量不同，这里的占比不是前文的三阶段等权平均。平台的代表模块是 VMM `irqfd`；公开是 CubeShim / Hypervisor 及 `sandbox-code` 探测；计算是 virtio-console / AppSnapshot；内核是宿主 ARM64 / KVM TLBI。模块是归因依据，不代表有独立的毫秒实测。`—` 表示该阶段未分配，不代表实测无收益。906 → 355 ms 是三阶段各取一次的算术合计，不冒充串行生命周期的直接实测。

## 参考资料

- 第 3 页汇报：[ARM64 控制台改用 virtio-console](cubesandbox-page3-virtio-console.html)（`reports/cubesandbox/cubesandbox-page3-virtio-console.html`）。
- 本地汇报与截图（工作区相对路径）：`heavy/Rust-年终总结.pptx`、`heavy/x1/pr1.png`、`heavy/x1/pr2.png`。
- [GitCode #47 提交列表](https://gitcode.com/boostkit/CubeSandbox/pull/47/commit)、[GitCode #52 方案与测量](https://gitcode.com/boostkit/CubeSandbox/pull/52)（查阅：2026-12-26）。
- [GitHub v0.7.1 发布页](https://github.com/TencentCloud/CubeSandbox/releases/tag/v0.7.1)、[GitCode v0.7.1 分支历史](https://gitcode.com/boostkit/CubeSandbox/commits/v0.7.1)（查阅：2026-12-26）。各项 PR 已在正文对应条目中链接。
