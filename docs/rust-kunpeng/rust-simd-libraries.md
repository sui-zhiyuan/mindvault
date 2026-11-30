# Rust 社区主流 SIMD / 向量加速库分析

> 更新：2026-11-30

## 简介

Rust stable 至今没有可移植 SIMD 类型系统：官方 `std::simd` 长期停留在 nightly，而 `core::arch` 的 intrinsics 只能按平台分别使用。围绕这个缺口，社区长出了多层库——从裸 intrinsics 的安全封装，到固定宽度向量类型，再到带运行时分派的跨 ISA 抽象。本文按"抽象层次"而非"知名度"梳理这些库，给出截至 2026-11 的版本与状态，并给出选型矩阵与 ARM/Kunpeng 视角的注意事项。

## 术语列表

| Term | Full Name | Meaning |
|---|---|---|
| SIMD | Single Instruction, Multiple Data | 单指令多数据，一条指令处理多个 lane |
| ISA | Instruction Set Architecture | 指令集架构，如 x86-64、AArch64 |
| intrinsics | — | 编译器内建的、与具体指令一一对应的函数 |
| target_feature | — | Rust 属性，标记函数可使用的目标特性（如 `avx2`） |
| lane | — | 向量中的一个元素通道 |
| NEON | — | AArch64 的 128 位 SIMD 扩展（ARMv8 起为基线） |
| SVE | Scalable Vector Extension | ARM 可伸缩向量扩展，向量长度运行时决定 |
| portable SIMD | — | 用泛型向量类型写一份代码、由编译器映射到各 ISA |
| runtime dispatch | — | 运行时检测 CPU 特性并选择最优实现 |
| multiversioning | — | 同一函数编译多份带不同特性的版本，运行时择一 |

## 核心内容

### 为什么必须分层

这些库不在同一个抽象层上，横向比较"谁更好"没有意义。按"离硬件多远"可以排成六层：

| 层 | 形态 | 代表 | 代价 |
|---|---|---|---|
| L5 | 语言级可移植向量类型 | `std::simd` | 仅 nightly |
| L4 | 给普通函数生成多版本 | `multiversion` | 依赖 LLVM 自动向量化，效果不可控 |
| L3 | 运行时分派 + 显式 SIMD 抽象 | `pulp`、`fearless_simd`、`macerator`、`simdeez` | 二进制膨胀；API 学习成本 |
| L2 | 定宽安全向量类型 | `wide`（历史位置：`packed_simd`） | 无运行时分派，宽度上限 256 位 |
| L1 | safe intrinsics 封装 | `safe_arch` | 仅 x86，无分派 |
| L0 | 裸 intrinsics | `core::arch`（stdarch） | 平台绑定、unsafe、需自己分派 |

规律：**越往上越可移植、unsafe 越少，但能表达的操作越受限、优化上限越低；越往下性能上限越高，但平台绑定与 unsafe 越多。**

### L0：core::arch（rust-lang/stdarch）

官方 intrinsics，稳定情况按平台分裂：

| 平台/特性 | 状态 |
|---|---|
| x86 SSE → AVX2 | stable（很早） |
| x86 AVX-512 | stable，Rust 1.89（2025-08-07） |
| aarch64 NEON | stable，Rust 1.59（2021-08） |
| AVX-512 FP16 / BF16 | 仍 nightly |
| 32 位 ARM NEON | 仍 nightly |
| aarch64 SVE / SVE2 | 仍 nightly（`stdarch_aarch64_sve`，issue #145052） |

实际含义：**stable 上能用的 ARM SIMD 只有 NEON**；SVE 内核目前只能走 nightly intrinsics、`-C target-feature=+sve` 靠自动向量化，或内联汇编。

### L5：std::simd（rust-lang/portable-simd）

提供 `Simd<f32, 8>` / `f32x8` 这类泛型向量，一份代码映射到 SSE/AVX/NEON/wasm。现状（2026-11）：

- **仍必须 nightly**（`#![feature(portable_simd)]`），仓库 README 未给出稳定时间表。
- 开发活跃：2026-04 合入 f16 向量支持，2026-11 开始用 josh 同步回 rust-lang/rust 主仓。
- 是唯一"语言级"方案，但正因为不稳定，**没有生产库敢依赖它**——所以生态位长期空着，才催生了下面这些库。

### L3：运行时分派 + 显式 SIMD（生产主力）

| 库 | 最新版本（日期） | 支持平台 | 分派方式 | 定位 |
|---|---|---|---|---|
| pulp | 0.22.3（2026-06） | x86、aarch64、wasm | `WithSimd` + `Arch::dispatch`，编译期 feature + 运行时检测 | faer 线性代数的底座，性能导向，偏库内部使用 |
| fearless_simd | 1.3.0（2026-11），v1.0 于 2026-09-21 | x86（SSE2/SSE4.2/AVX2/Ice Lake AVX-512）、aarch64 NEON、wasm | `Level::new()` + `dispatch!`，每个 SIMD level 编译一份 | Linebender 出品，零依赖、safe API，偏图像/多媒体，MSRV 1.89 |
| macerator | 0.6.0（2026-11） | x86、aarch64 | 类型级 target 泛型 + 运行时分派 | Burn 深度学习框架自用，多 dtype（f16/bf16/i8），AVX-512 默认开启需 MSRV 1.94 |
| simdeez | 3.0.1（2026-03） | SSE2/SSE4.1/AVX2/AVX-512/NEON/wasm | 宏生成每个 ISA 一份函数 | 2026 年由 arduano 恢复维护，宏风格，用户面小 |

三个注意点：

- **`fearless_simd` 与 `pulp` 都是"库作者用"的定位**，不是给应用层随手调用的。它们都要求调用方理解 token / dispatch 的边界。
- **`macerator` 的 stable 有边界**：AVX-512 默认开启依赖 Rust 1.94，f16/bf16 仍需 nightly；仓库已从 tracel-ai 转到 `wingertge/macerator`。
- **二进制体积**：x86 上每个函数按 level 复制一份，是这类库的固有代价；`fearless_simd` 文档建议用 `codegen-units=1` 或 LTO 缓解。

### L2 / L1：wide 与 safe_arch

- **wide 1.7.1（2026-09）**：纯安全 API 的定宽向量类型（`f32x4`/`f32x8`/`u8x16`…），只覆盖 128/256 位，无运行时分派，靠编译期 `target_feature`。tiny-skia 等在用的成熟选择。**上限是 AVX2**，没有 512 位。
- **safe_arch 1.2.0（2026-08）**：把 x86 intrinsics 包成 safe 函数，用 `cfg` 静态选择，**不做运行时检测**。适合"只发 x86、想少写 unsafe"的场景。

### L4：multiversion

给普通函数加 `#[multiversion(targets("x86_64+avx2", "aarch64+neon"))]`，宏生成多份带 `target_feature` 的副本并在运行时择一。它**不做显式向量化**，性能完全取决于 LLVM 自动向量化；优点是几乎零改动，缺点是收益不可预测、代码体积膨胀。支持 `aarch64+sve`（需 nightly 特性）。

### 淘汰区

| 库 | 状态 |
|---|---|
| packed_simd | 已归档（0.3.9），被 portable-simd 取代，勿用 |
| faster | 最后发布 0.5.2（2021-03），停更 5 年，勿用 |

### 选型矩阵

| 场景 | 推荐 | 理由 |
|---|---|---|
| 库/框架内部热点内核，stable，x86 + aarch64 双端 | `pulp` 或 `fearless_simd` | 运行时分派成熟，性能与安全性有生产验证 |
| 应用代码，不想重写算法，只想让循环跑满 SIMD | `multiversion` | 一个属性搞定，代价是体积与不可控 |
| 简单定宽数学，零 unsafe、零依赖 | `wide` | 安全、稳定、够用（≤256 位） |
| 仅 x86，要 safe intrinsics 直通 | `safe_arch` | 薄封装，静态选择 |
| 深度学习算子、多 dtype | `macerator` | 类型级 target 泛型，但注意 MSRV 与 nightly 边界 |
| 一份源码生成多 ISA 变体、接受宏风格 | `simdeez` | 小众，谨慎 |
| 实验 / 可移植性优先 / 可接受 nightly | `std::simd` | 唯一语言级方案，但无稳定时间表 |
| 需要 SVE 可变长向量 | 暂无成熟抽象 | 只能 nightly intrinsics 或自动向量化 |

### ARM / Kunpeng 视角

1. **NEON 是当前唯一稳定可用的 aarch64 SIMD**（Rust 1.59 起）。Kunpeng 920 是 ARMv8.2，无 SVE，实际可用的就是 NEON + 编译器自动向量化。
2. **SVE/SVE2 仍全在 nightly**。Rust 2026 路线图只承诺"把 SVE 类型与 intrinsics 落进 stdarch 供 nightly 实验、继续解稳定阻塞项"[^sve-goal]，SME 才刚开始设计。所以 SVE 优化目前只能：nightly intrinsics、`-C target-feature=+sve` 靠自动向量化、或内联汇编。
3. **主流抽象库都是定宽模型**（128/256/512 位），没有一个能自然表达 SVE 的谓词化变长语义；SVE 内核必须单独写，不能指望 `wide`/`pulp`/`fearless_simd` 帮你抽象掉。
4. 本仓库此前已记录过 `std::simd` 在 ARM 交错数据场景的退化现象（连续数值 4–9x 加速，交错数据可退化到 0.13x），选型时不要只看最好情况，见 [Rust + ARM / Kunpeng 亲和](rust-kunpeng.md)。

## 延伸

### 与 Google Highway 的对照

Highway 是 C++ 的可移植 SIMD 库，一份代码编译出 SSE/AVX/AVX-512/NEON/SVE 版本，按目标分派，是"宽抽象 + 全平台"的代表。Rust 侧没有等价物：`std::simd` 最接近但卡在 nightly，`pulp`/`fearless_simd` 只覆盖定宽，SVE 完全缺位。本仓库的 Rust + Kunpeng 规划中"建设 Highway 的 Rust 版本"正是针对这个空白。

### "把 SIMD 藏在 API 里"的成品库

另一条路线是不暴露 SIMD 抽象，直接提供加速过的 API：`memchr`（字节搜索）、`simdutf8`（UTF-8 校验）、`simd-json`（JSON 解析）、`glam`（游戏数学）、`polars`/`lance`（列式处理）。对应用层而言，这些往往比引入 `pulp` 更划算——**先用成品库，再考虑自己写内核**。

### 工程坑清单

- **`#[target_feature]` 边界**：SIMD 函数必须在带 `target_feature` 的上下文里调用；`fearless_simd` 用 `dispatch!` + `#[inline(always)]`（或 `#[simd]` 宏）擦除中间层边界，直接调用会掉性能。
- **测试要覆盖所有 level**：同一函数在不同 ISA 上的行为需逐 level 验证，`fearless_simd` 用过程宏为每个测试生成所有 level 的版本，值得借鉴。
- **x86 不一定有 AVX2**：不能假设；要么运行时分派，要么在 CI 里用 QEMU/Intel SDE 验证低 level 路径。
- **wasm 没有特性检测**：需要构建 SIMD / 非 SIMD 两份产物，由 JS 侧选择。

## Q&A

**Q：`std::simd` 现在稳定了吗？**
A：没有。截至 2026-11 仍需 nightly，仓库活跃但没有稳定时间表；Rust 2026 路线图里 SVE 也只是"nightly 实验"级别。

**Q：只允许 stable，一份代码要同时跑 x86 和 ARM，选哪个？**
A：库内部内核选 `pulp` 或 `fearless_simd`；应用层不想重写就选 `multiversion`；只需定宽数学选 `wide`。三者都在 stable 上工作。

**Q：为什么 `fearless_simd` 里有的函数没有 `simd` 参数，也在做 SIMD？**
A：token 藏在向量类型里——`f32x4<S>` 带一个零大小的 `simd: S` 字段，`a.simd` 就能取回 level，所以只有"标量数组 ↔ 向量"的边界才需要显式传 token。

**Q：`wide` 够用吗？**
A：如果只需要 ≤256 位、不需要运行时分派、不需要 AVX-512，够用且最省心；超出这个范围就得换 L3 的库。

[^sve-goal]: <https://goals.rust-lang.org/2026/scalable-vectors.html>

## 参考资料

- Rust 1.89 发布说明（AVX-512 intrinsics 稳定）：<https://blog.rust-lang.org/2025/08/07/Rust-1.89.0/>，访问日期 2026-11-30
- portable-simd 仓库：<https://github.com/rust-lang/portable-simd>，访问日期 2026-11-30
- Fearless SIMD v1.0 发布博客：<https://linebender.org/blog/fearless-simd-1-0/>，访问日期 2026-11-30
- Fearless SIMD 仓库与 `MANUAL_INLINING.md`：<https://github.com/linebender/fearless_simd>，访问日期 2026-11-30
- Rust 2026 路线图：可伸缩向量：<https://goals.rust-lang.org/2026/scalable-vectors.html>，访问日期 2026-11-30
- crates.io 各库页面（pulp / wide / multiversion / macerator / simdeez / safe_arch / fearless_simd）：<https://crates.io>，访问日期 2026-11-30
