# CubeSandbox 优化回溯｜会话交接

> 交接时间：2026-12-26（Asia/Shanghai）。下文中的 PR 状态与分支头是本次会话的核对结果，不代表未来仍未变化。

## 从哪里接续

本会话为 Rust 年终总结回溯 CubeSandbox 的创建、暂停和恢复优化。**优化清单已整理完毕**，后续从同目录的 [CubeSandbox 优化回溯](cubesandbox-optimization-review.md) 继续，不需要重跑整轮调研。当前总表有 **25 条记录：平台发现 12、公开发现 7、计算发现 6**。其中含工程配套和已回退尝试，不能把 25 条都算成已落地性能优化。

- 主报告原先在 mdBook 中，后来按要求移到仓库内的独立目录 `reports/cubesandbox/`。旧文件和旧目录项均已移除；不要为了恢复会话而把它重新加入 mdBook。
- 原始材料（仓库相对路径）：`heavy/Rust-年终总结.pptx`、`heavy/x1/pr1.png`、`heavy/x1/pr2.png`。换环境时若缺少这些材料，可先用主报告和公开 PR 链接继续；需要逐页或逐行复核时，再带上原文件。
- 只恢复讨论时，带走本交接稿即可；若要继续编辑**完整的逐项台账**，请一并复制主报告。两者都不依赖 Git 临时库、工具缓存、本机绝对路径或旧会话 ID。

## 已确认的表格和归类规则

1. 全部优化点放在**一张表**，表头为「优化点｜发现团队｜修改主要模块&语言｜PR / 提交｜优化效果｜边界与状态」。不再保留「发现者」列，也不把 PR 提交者或合入者当成首发现者。
2. 发现团队沿用「平台发现」「公开发现」「计算发现」三个值。GitCode 上存在、且出现在 `pr2.png` 的同一优化只标「公开发现」；GitCode #28、#29、#32、#43、#52 都按此处理。仍保留两边的 PR 和分支合入证据，但不重复计数。
3. [GitCode #47](https://gitcode.com/boostkit/CubeSandbox/pull/47/commit) 有 10 个 commit，写成 11 条平台发现。`173ae5b0` 下的「快照行缓存」与「locality 缓存前置与探测回填」必须分两行，**共同测得的收益只报一次**。[GitCode #38](https://gitcode.com/boostkit/CubeSandbox/pull/38) 是后来追加的第 12 条平台发现。
4. 「优化效果」写指标、场景和前后值；「边界与状态」写适用条件及已合入、草稿、未合入或已回退。无单项实测就写明，不能把阶段耗时当成端到端耗时，也不要直接相加不同测试里的提升百分比。

## 已核实的范围与证据

| 范围 | 已核实的要点 |
| --- | --- |
| 平台发现：GitCode #47 | 目标 `v0.7.1`，本轮核对时仍开放、未合入。涉及元数据 bbolt freelist、启动时预扩 FD 表、cgroup v1 直接采样、减少创建中间态落盘、agent 连接复用、日志脱敏拷贝、模板副本列表缓存、创建请求 DeepCopy、创建后段并行、快照行缓存、locality 缓存。 |
| 公开发现：`pr2.png` | 对应 GitHub [#1731](https://github.com/TencentCloud/CubeSandbox/pull/1731)、[#1771](https://github.com/TencentCloud/CubeSandbox/pull/1771) / [#1923](https://github.com/TencentCloud/CubeSandbox/pull/1923) / [#1925](https://github.com/TencentCloud/CubeSandbox/pull/1925)、[#1773](https://github.com/TencentCloud/CubeSandbox/pull/1773)、[#1865](https://github.com/TencentCloud/CubeSandbox/pull/1865)、[#1977](https://github.com/TencentCloud/CubeSandbox/pull/1977)、[#2092](https://github.com/TencentCloud/CubeSandbox/pull/2092)，加上对应截图末行的 [GitCode #52](https://gitcode.com/boostkit/CubeSandbox/pull/52)。其中 #1771 初版被回退，#1925 修正后重入；#1773 和 #1977 在 GitHub 都已关闭未合入，但 #1977 同方案的 GitCode #32 已合入版本分支。 |
| 计算发现：`v0.7.1` 分支回溯 | GitCode 没有 `v0.7.1` 正式 tag，只有 `v0.7.1-rc1`。用 [GitHub 正式发布 `v0.7.1`](https://github.com/TencentCloud/CubeSandbox/releases/tag/v0.7.1) 指向的 `31d911e4` 作起点，确认它是 [GitCode 分支头 `51f48102`](https://gitcode.com/boostkit/CubeSandbox/commit/51f48102082f9c153c113786a124d0547a8cceaa) 的祖先，两者间有 **39 个提交（含 11 个合并提交）**。去掉归入公开发现的重叠方案后，保留控制台切换、AppSnapshot 稳定门控、三项构建或测试配套，以及一项已回退的 NUMA 尝试。 |

## 年终汇报可直接接用的三项技术结论

### 平台代表：locality 缓存前置与探测回填

CubeMaster 模板中心（Go）原先会对候选节点查库确认模板副本，再检查已有缓存，命中缓存也可能已经付了查询成本。改动先找**符合当前节点健康与调度条件**的缓存副本；未命中才回数据库探测，并把刚验证的副本写回缓存供后续请求复用。它和同一提交的快照行缓存合测，**C1 模板解析约 15 → 1 ms，C100 热点行密集查询消失**。这是 **#47 的阶段合测收益**，不是 locality 单项或整次创建的收益；PR 未合入。

### 计算代表：ARM64 guest 控制台改用 virtio-console

[GitCode #21](https://gitcode.com/boostkit/CubeSandbox/pull/21)（`d700ed3`）把 guest agent 日志从模拟 PL011 的逐字节寄存器操作切换到 virtio-console。日志经 virtqueue 成批提交，设备线程负责写出，不再让 vCPU 线程为每个字节处理模拟设备输出。PR 实测 C1 返回用户态处理的 MMIO 次数 **1811 → 2**，C100 整轮创建墙钟中位数 **307.2 → 188.3 ms（−38.7%）**。已合入 GitCode `v0.7.1`；旧模板仍可恢复，但须重建才能采用新控制台，早期启动日志仍保留 PL011 路径。

### 后续补充：ARM64 按需注册传统中断 `irqfd`

[GitCode #38](https://gitcode.com/boostkit/CubeSandbox/pull/38) 在 Hypervisor VMM（Rust）把传统中断线的 `irqfd` 注册从恢复阶段推迟到首次触发，避免为从未使用的中断线做注册。实现提交 `fee3b583`、`8f4dc861`，报告提交 `8031bc2c`。鲲鹏 950、`bench-2g`、C5 创建实测：恢复段 p50 **23.41 → 17.63 ms（−24.7%）**，端到端 p50 **53.25 → 48.60 ms（−8.7%）**；换 `sandbox-code` 模板后收益更小。**仍是草稿、未合入**；x86_64 对照未见明确收益。此项在选定上述两项代表案例之后补录，不应误写成已落地收益。

## 继续工作时的检查项

- 先以主报告和本交接稿恢复上下文；除非任务要求重新核对，不要悄悄把历史比较中的 `51f48102` 换成更新的分支头。若要更新版本范围或 PR 状态，重新核对公开引用，并区分旧口径与新口径。
- 有多个实现版本时，说明指标测的是哪版。例如 #1731 最终版只把 guest RAM 映射释放和 KVM VM FD 关闭移出 Pause 响应路径；#2092 的 **18–24 → 3–5 ms** 来自还包含 READY 暂停态快路径的 GitCode 版本，不归为 GitHub 版的独立收益。
- 本会话核查的是公开提交、PR、原始材料和附带基准报告，没有重新运行性能基准。后续若要补充尚未测量的指标，标明是待验证，不补造数据。

可复制到新会话的续接提示：

> 请先读这份 CubeSandbox 会话交接和同目录的优化回溯 Markdown。沿用一张总表、六列表头及三种发现团队归属；上游与分支同源项只算一次，`173ae5b0` 的两条措施单列、合测收益不重复算。以报告中的已核实提交、实测场景和合入状态为基线，再继续我接下来指定的年终总结工作。
