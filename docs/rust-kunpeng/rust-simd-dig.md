# Rust Simd 相关仓库对比

| 方案 | 跨平台支持 | 可用性（stable / 向量指令支持）| 安全性 (unsafe 代码) | 依赖仓库数量 | 分发/回退模式 | 社区活跃度（下游 crate，下载量=最近 90 天） | 其他 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 新仓库（portal-simd） | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🟢SVE / 🟢SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：根据执行效率自动选择 NEON/SVE，AVX 指令支持待定 | 🟢 必须全 safe 实现 | 0（目前） | TODO | TODO | - |
| core::arch / std::arch | 🔴 需按平台分别编写 | 🟢NEON / 🟡SVE / 🟡SVE2<br>🟢SSE / 🟢AVX2 / 🟢AVX-512<br>备注：SVE/SVE2 需 nightly；AVX-512 自 Rust 1.89，FP16 自 1.94 | 🔴 必须 unsafe | 0 | 编译期（分派/回退自写） | 活跃；memchr（507M）、safe_arch（35M） | - |
| std::simd | 🟢 一套代码覆盖 arm/x86 | 🔴 需要 nightly | 🟢 常用操作 safe | 0 | 编译期（编译器标量回退） | 活跃；glam（73M；可选） | - |
| wide | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🔴SVE / 🔴SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：AVX2/AVX-512 需显式启用编译目标特性；无 SVE 后端 | 🟢 常用操作 safe | 2 | 编译期（窄向量/标量回退） | 活跃；simba（19M；可选） | - |
| pulp | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🟡SVE / 🟡SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：SVE/SVE2 仅底层接口，无向量后端；AVX2 需 V3 组合，AVX-512 需 x86-v4 | 🟢 分派接口 safe | 8 | 编译期+运行时（Arch；标量回退） | 活跃；faer（2.0M）、gemm-common（9.6M） | - |
| fearless_simd | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🔴SVE / 🔴SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：MSRV 1.89；AVX2 按 v3 特性组合，AVX-512 仅 Ice Lake level 指令；无 SVE 后端 | 🟢 调用无需 unsafe | 0 | 编译期+运行时（Level；标量回退） | 非常活跃；roaring（21M）、vello_cpu（12M） | - |
| multiversion | 🟢 一套代码覆盖 arm/x86 | - | 🟢 安全函数安全分派 | 1 | 编译期+运行时（宏分派；基线回退） | 活跃；exr（27M）、encoding_rs（174M；可选） | - |
| simdeez | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🔴SVE / 🔴SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：AVX2 运行时分派还需 FMA；AVX-512 需 F/BW/DQ 子集组合；无 SVE 后端 | 🟢 调用无需 unsafe | 2 | 编译期+运行时（宏选择；标量回退） | 低活跃；xsynth-soundfonts（1K）、anndists（695K；可选） | - |
| macerator | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🔴SVE / 🔴SVE2<br>🟡SSE / 🟡AVX2 / 🟡AVX-512<br>备注：x86 仅 v2/v3/v4 特性组合；可选 x86 FP16/LoongArch 后端需 nightly；无 SVE 后端 | 🟢 分派接口 safe | 6 | 编译期+运行时（std 检测；标量回退） | 非常活跃；burn-ndarray（1.2M；可选） | - |
| safe_arch | 🔴 仅 x86 | 🔴NEON / 🔴SVE / 🔴SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：MSRV 1.89；AVX2/AVX-512 需显式启用编译目标特性；无 ARM 后端 | 🟢 调用无需 unsafe | 0 | 编译期（无内置回退） | 一般；wide（36M） | - |
| packed_simd | 🟢 一套代码覆盖 arm/x86 | 🔴 需要 nightly | 🟢 常用操作 safe | 2 | 编译期（编译器降级，无内置分派） | 已归档 | 已归档 |
| faster | 🟢 一套代码覆盖 arm/x86 | 🔴 需要 nightly | 🟢 迭代接口 safe | 2 | 编译期（x86 加速/标量回退） | 停更 | 长期不活跃（2021-03 末次发版） |

> 下载量单位：K=千、M=百万；1–10M 保留 1 位小数，其余取整。


## 统一示例：阈值统计（所有方案共用）

### 需求

对一批非负、有限的 `f32` 信号强度，统计**严格大于阈值**的样本数及其强度总和；阈值为有限值，假定累计不溢出，返回 `(命中数, 命中值之和)`。

逐元素工作少且重复，适合用 SIMD 批量比较、计数和累加；同一个 mask 同时决定“计几个”和“加哪些”，掩码计数、选择及尾部处理都在关键路径上，原生谓词越能直接参与这些操作，需要的中间转换就越少，但实际收益仍需实测。本需求不要求压缩输出；若扩展为连续保存命中样本，再另行比较 compress/compact 接口与性能。

### 输入与输出

- 输入：`[0.0, 1.0, 2.0, 3.0, 4.0, 2.0, 0.5, 5.0, 2.0, 6.0]`。
- 阈值：`2.0`。
- 命中样本：`[3.0, 4.0, 5.0, 6.0]`；三个等于阈值的 `2.0` **均不计入**。
- 预期输出：`(4, 18.0)`；按八个 lane 分组时，尾部的 `2.0` 不命中、`6.0` 命中。

### 验收口径

- 筛选条件统一为 `x > threshold`，不得改成大于等于。
- 命中数与同一份标量参考实现**精确一致**。
- 求和允许浮点加法重排，按 `abs(sum - reference) <= atol + rtol * abs(reference)` 验收；上述小规模用例约定 `atol = 1e-6`、`rtol = 1e-5`，各方案使用相同容差，不要求位级一致。
- 大规模或不同动态范围的数据，应在测试前统一约定容差，不按某个方案的结果事后放宽；性能对比使用相同输入和优化条件。

### 边界用例

- 空输入：返回 `(0, 0.0)`。
- 短于向量宽度、恰好整倍向量宽度、带尾部三类长度；设每轮处理的逻辑 lane 数为 `w`，至少覆盖 `1`、`w - 1`、`w`、`2 * w`、`w + 1`，wide 示例中 `w = 8`。
- 全命中、全不命中，以及部分命中的混合输入。
- 存在等于阈值的样本，并分别让它落在完整向量块和标量尾部；阈值为零时，零值仍不命中。

## core::arch std::arch

来源：[rust-lang/stdarch](https://github.com/rust-lang/stdarch)；API：[core::arch / std::arch](https://doc.rust-lang.org/stable/core/arch/index.html)。它们随 Rust 的 `core`/`std` 发布，不需要外部依赖，也没有独立于 Rust 工具链的模块版本号；许可证随 Rust 标准库，为 `MIT OR Apache-2.0`。

**代码风格：平台 intrinsic 直通 + 手写 `unsafe` + `#[target_feature]` 上下文。** 调用方显式选择加载、比较、掩码及算术指令，通常接近底层指令映射，但不能据此保证一条 API 必定生成一条机器指令；不同架构需要分别编写。标准库提供 CPU 特性检测工具，却不会自动生成本算法的运行时分派或标量回退，这些逻辑要自行组织。

### 代码样例

需求与验收见上文统一示例，无需添加 Cargo 依赖。两段代码分别用于对应编译目标，函数同名，不能直接放入同一模块；合并到一个跨平台项目时，应在模块上使用 `cfg(target_arch)` 隔离。

#### x86_64：AVX2 检测与手写回退

外层检测 AVX2，成功后才进入私有 `target_feature` 内核，否则执行自写标量版本；这里按 AVX2 设置门槛，实际使用的 `f32` 比较、掩码和加法 intrinsic 属于 AVX，并非这些运算本身必须 AVX2 才能完成。

```rust
use std::arch::x86_64::*;

fn threshold_stats(samples: &[f32], threshold: f32) -> (usize, f32) {
    #[target_feature(enable = "avx2")]
    unsafe fn kernel(xs: &[f32], threshold: f32) -> (usize, f32) {
        unsafe { // 仅由通过 AVX2 检测的外层调用
            let (t, zero) = (_mm256_set1_ps(threshold), _mm256_setzero_ps());
            let (mut sums, mut count, mut i) = (zero, 0usize, 0usize);
            while i + 8 <= xs.len() { // 八个一组，保证加载不越界
                let v = _mm256_loadu_ps(xs.as_ptr().add(i)); // 无需 32 字节对齐
                let mask = _mm256_cmp_ps::<_CMP_GT_OQ>(v, t); // 严格大于掩码
                count += _mm256_movemask_ps(mask).count_ones() as usize; // 位图计数
                sums = _mm256_add_ps(sums, _mm256_and_ps(v, mask)); // 未命中置零
                i += 8;
            }
            let mut lanes = [0.0f32; 8];
            _mm256_storeu_ps(lanes.as_mut_ptr(), sums); // 写回八个部分和
            let mut sum = lanes.into_iter().sum::<f32>(); // 水平求和
            for &x in &xs[i..] { // 标量尾部
                if x > threshold { count += 1; sum += x; }
            }
            (count, sum)
        }
    }
    if std::is_x86_feature_detected!("avx2") { // 手写运行时分派
        return unsafe { kernel(samples, threshold) };
    }
    samples.iter().copied().filter(|&x| x > threshold)
        .fold((0usize, 0.0f32), |(n, s), x| (n + 1, s + x)) // 自写标量回退
}
```

#### aarch64：NEON 基线

常规 Rust `aarch64` 目标默认启用 NEON，无需再做运行时检测；本例不适用于显式禁用 NEON 或不具备该基线的自定义目标。`vcgtq_f32` 是普通的逐 lane 严格大于比较，不能换成绝对值比较 `vcagtq_f32`，因此有限负阈值也保持统一示例的语义。

```rust
use std::arch::aarch64::*;

fn threshold_stats(samples: &[f32], threshold: f32) -> (usize, f32) {
    unsafe { // 常规 aarch64 目标已启用 NEON
        let t = vdupq_n_f32(threshold); // 阈值广播到四个 lane
        let zero = vdupq_n_f32(0.0);
        let mut sums = zero;
        let (mut count, mut i) = (0usize, 0usize);
        while i + 4 <= samples.len() { // 四个一组，保证加载不越界
            let v = vld1q_f32(samples.as_ptr().add(i));
            let mask = vcgtq_f32(v, t); // 普通严格大于，负阈值也正确
            count += vaddvq_u32(vshrq_n_u32::<31>(mask)) as usize; // 全一掩码变 1 后归约
            sums = vaddq_f32(sums, vbslq_f32(mask, v, zero)); // 按掩码选择累加
            i += 4;
        }
        let mut sum = vaddvq_f32(sums); // 四个 lane 水平归约
        for &x in &samples[i..] { // 标量尾部
            if x > threshold {
                count += 1;
                sum += x;
            }
        }
        (count, sum)
    }
}
```

### 其他说明

#### 目标特性与稳定性

这些是编译目标特性，不是 Cargo feature；稳定性指所列 intrinsic API，不等于允许在任意 CPU 上执行，也不代表覆盖同一 ISA 名称下的全部子扩展。

| ISA / API 范围 | Rust 通道与版本 | 对本需求的意义与依据 |
| --- | --- | --- |
| AVX2 | stable；相关 intrinsic 自 Rust 1.27 稳定 | 本例检测与内核的目标门槛；可查 [AVX2 整数加法](https://doc.rust-lang.org/stable/core/arch/x86_64/fn._mm256_add_epi32.html)，本例实际用到的 [AVX 浮点比较](https://doc.rust-lang.org/stable/core/arch/x86_64/fn._mm256_cmp_ps.html)也已稳定 |
| AVX-512 基础浮点运算 | stable，Rust 1.89 起 | 可扩展为更宽向量与 k 掩码实现；见 [`_mm512_add_ps`](https://doc.rust-lang.org/stable/core/arch/x86_64/fn._mm512_add_ps.html)；本例未使用 |
| AVX-512 FP16 | stable，Rust 1.94 起 | 指 x86 半精度 intrinsic，不是本例的 `f32` 路径；见 [`_mm512_add_ph`](https://doc.rust-lang.org/stable/core/arch/x86_64/fn._mm512_add_ph.html) |
| AArch64 NEON | stable；Rust 1.59 中已可用 | 本例的四 lane 路径；见 [1.59 的 `vaddvq_f32` 文档](https://doc.rust-lang.org/1.59.0/core/arch/aarch64/fn.vaddvq_f32.html)，不要与 ARM32 NEON 的稳定性混淆 |
| SVE | nightly，`stdarch_aarch64_sve` | 谓词及可伸缩向量 intrinsic 尚属实验接口；见 [`svadd_f32_x`](https://doc.rust-lang.org/nightly/core/arch/aarch64/fn.svadd_f32_x.html) |
| SVE2 | nightly，`stdarch_aarch64_sve` | SVE2 intrinsic 同样尚未稳定；见 [`svaddlb_s16`](https://doc.rust-lang.org/nightly/core/arch/aarch64/fn.svaddlb_s16.html) |

SVE/SVE2 的 intrinsic 仍需 nightly，不等于单纯设置目标特性、让编译器自动向量化也一律需要 nightly；这里不混淆这两种路径。

#### 安全边界

- **CPU 与上下文**：进入私有 AVX2 内核前必须确认 CPU/系统支持，`#[target_feature]` 只授权编译器生成相应指令，不替调用者做检测；NEON 示例依赖上述常规 `aarch64` 编译基线。
- **长度与指针**：原始指针必须指向仍有效的切片元素；循环条件分别保证剩余至少八个或四个元素，尾部交给标量处理，空输入不会执行向量加载。
- **对齐**：x86 使用 [`loadu`](https://doc.rust-lang.org/stable/core/arch/x86_64/fn._mm256_loadu_ps.html)/[`storeu`](https://doc.rust-lang.org/stable/core/arch/x86_64/fn._mm256_storeu_ps.html)，不要求 32 字节对齐；NEON 的 [`vld1q_f32`](https://doc.rust-lang.org/stable/core/arch/aarch64/fn.vld1q_f32.html)从合法 `f32` 切片加载，本例未额外要求 16 字节对齐，不能擅自替换为带更强对齐前提的加载方式。
- **封装与数值**：示例把 `unsafe` 放在内部，外层签名与 wide 一致；内核维护者仍须保证上述条件及统一示例的输入、不溢出前提，浮点求和按统一容差验收，不要求位级一致。

#### 分派与回退

[标准库检测宏](https://doc.rust-lang.org/stable/std/macro.is_x86_feature_detected.html)是工具，不是算法分派器；x86 示例中的判断、私有优化内核和标量回退均由本例手写，NEON 示例直接使用编译基线。若把整个程序用 `target-cpu=native` 或全局 AVX2 目标编译，检测可能常量化，所谓回退也不能再保证二进制兼容较老 CPU；面向多种 CPU 分发时应保留合适的全局基线。

**验证状态：未编译验证**，已按 stable 文档核对 API，未声称运行过两平台测试或性能基准。API 依据（2026-12-01）：x86 的 [`_mm256_cmp_ps`](https://doc.rust-lang.org/stable/core/arch/x86_64/fn._mm256_cmp_ps.html)、[`_mm256_movemask_ps`](https://doc.rust-lang.org/stable/core/arch/x86_64/fn._mm256_movemask_ps.html)、[`_mm256_and_ps`](https://doc.rust-lang.org/stable/core/arch/x86_64/fn._mm256_and_ps.html)；NEON 的 [`vcgtq_f32`](https://doc.rust-lang.org/stable/core/arch/aarch64/fn.vcgtq_f32.html)、[`vshrq_n_u32`](https://doc.rust-lang.org/stable/core/arch/aarch64/fn.vshrq_n_u32.html)、[`vaddvq_u32`](https://doc.rust-lang.org/stable/core/arch/aarch64/fn.vaddvq_u32.html)、[`vbslq_f32`](https://doc.rust-lang.org/stable/core/arch/aarch64/fn.vbslq_f32.html)、[`vaddvq_f32`](https://doc.rust-lang.org/stable/core/arch/aarch64/fn.vaddvq_f32.html)。

## std::simd

来源：[rust-lang/portable-simd](https://github.com/rust-lang/portable-simd)；API：[std::simd](https://doc.rust-lang.org/nightly/std/simd/index.html)。它随 Rust 的 `core`/`std` 提供，没有独立于工具链的模块版本号，也无需添加外部 crate；目前是 **nightly-only** 实验接口，许可证随标准库，为 `MIT OR Apache-2.0`。

**代码风格：泛型可移植向量 `Simd<T, N>` + 运算符重载 + 独立掩码类型。** [`f32x8`](https://doc.rust-lang.org/nightly/std/simd/type.f32x8.html)是 `Simd<f32, 8>` 的别名，算术运算按 lane 表达，具体指令由编译器按目标生成，不要求调用者分别写 x86/ARM intrinsic。它不内置运行时 CPU 分派，也不提供本算法的独立标量回退内核；目标缺少相应 SIMD 能力时，由编译器拆宽或生成普通标量操作，不是运行时检测后切换。

### 代码样例

需求与验收见上文统一示例。需使用 nightly 工具链，并将 `#![feature(portable_simd)]` 放在 crate 根；`simd_gt`、`reduce_sum`、`select` 分别需要导入 `SimdPartialOrd`、`SimdFloat`、`Select`。

```rust
#![feature(portable_simd)] // crate 根属性，需使用 nightly
use std::simd::{cmp::SimdPartialOrd, f32x8, num::SimdFloat, Select};

fn threshold_stats(samples: &[f32], threshold: f32) -> (usize, f32) {
    let t = f32x8::splat(threshold); // 阈值广播到八个 lane
    let zero = f32x8::splat(0.0);
    let mut count = 0usize;
    let mut sums = zero;
    let mut blocks = samples.chunks_exact(8); // 八个一组，尾部单独处理
    for block in &mut blocks {
        let v = f32x8::from_slice(block); // 安全加载恰好八个元素
        let mask = v.simd_gt(t); // 逐 lane 严格大于，生成独立 Mask
        let bits: u64 = mask.to_bitmask(); // 当前 API 返回 u64，低八位有效
        count += bits.count_ones() as usize; // 统计命中 lane 数
        sums += mask.select(v, zero); // 按掩码选择原值或零并累加
    }
    let mut sum = sums.reduce_sum(); // 水平求和
    for &x in blocks.remainder() { // 标量尾部
        if x > threshold {
            count += 1;
            sum += x;
        }
    }
    (count, sum)
}
```

当前 nightly 的 [`Mask::to_bitmask`](https://doc.rust-lang.org/nightly/std/simd/struct.Mask.html#method.to_bitmask)签名是 `to_bitmask(self) -> u64`，并不会因本例只有八个 lane 就自动变成 `u8`；八个 lane 只对应低八位，不能把有效位数当作返回类型。

### 其他说明

#### feature 与稳定性

| 项目 | 要求与影响 |
| --- | --- |
| `portable_simd` | Rust 编译器的 nightly feature gate，不是 Cargo feature；[官方模块](https://doc.rust-lang.org/nightly/std/simd/index.html)仍标实验状态，跟踪事项为 [#86656](https://github.com/rust-lang/rust/issues/86656) |
| Cargo 配置 | 无需依赖条目，也没有为标准库此模块开启功能的 Cargo feature；仅添加某个同名 Cargo feature 不能解除编译器 gate |
| CPU 目标与 lane 数 | 目标特性影响代码生成；`N` 是编译期固定常量，`f32x8` 始终是八个逻辑 lane，不等于保证一条 256 位指令，也不是随 SVE 硬件向量长度变化的类型 |
| 工具链复现 | nightly API 可能变化，应记录并固定实际使用的 nightly 日期，再做编译和测试；本节按下列官方文档在 2026-12-01 的内容核对 |

#### 与 wide 的差异

| 比较点 | std::simd | wide 1.7.1 |
| --- | --- | --- |
| 类型模型 | 通用 `Simd<T, N>`；`f32x8` 是别名，元素类型和 lane 数可用泛型表达 | 公开 API 以 `f32x4`、`f32x8` 等具体定宽类型为主 |
| 掩码与方法 | 比较得到独立 `Mask`；本例显式导入比较、浮点归约与选择 trait | 比较使用向量掩码；对应 `simd_gt`、`select`、`reduce_add` 为固有方法 |
| 位图计数 | 当前 `Mask::to_bitmask()` 返回 `u64` | `f32x8::to_bitmask()` 返回 `u32`，均不能仅按八个 lane 推断为 `u8` |
| CPU 分派 | 无内置运行时分派，按编译目标生成实现 | 同样无内置运行时分派，按编译条件选择具体后端 |

#### 安全与数值边界

- **调用安全**：本例全部使用 safe API，不需要调用方写 `unsafe`；`from_slice` 在不足八个元素时会 panic，`chunks_exact(8)` 保证向量加载长度，剩余元素走标量。模块另有裸指针和 unchecked 接口，不能把本例的安全用法推广为全部 API 都无前提。
- **比较语义**：逐 lane 筛选必须用 [`simd_gt`](https://doc.rust-lang.org/nightly/std/simd/cmp/trait.SimdPartialOrd.html#tymethod.simd_gt)，不能把普通向量的 `>` 当作返回逐 lane mask 的写法；`select` 按比较所得掩码选取元素，不依赖掩码的内部布局。
- **归约顺序**：按 lane 累加再 [`reduce_sum`](https://doc.rust-lang.org/nightly/std/simd/num/trait.SimdFloat.html#tymethod.reduce_sum)，已经改变原始标量逐项累加顺序，因此求和按统一示例的容差验收，不要求位级一致。
- **FMA 语义**：普通 `a * b + c` 不会仅因使用 SIMD 或 CPU 支持 FMA，就自动获得融合乘加的单次舍入语义；需要这种语义时，应显式调用 [`StdFloat::mul_add`](https://doc.rust-lang.org/nightly/std/simd/trait.StdFloat.html#method.mul_add)。本例只有加法，未涉及 FMA。

**验证状态：未编译验证**，未运行正确性测试或性能基准；当前结论仅来自 nightly API 核对，不承诺任意 nightly 版本都能直接编译。关键 API 依据：[`f32x8`/`from_slice`](https://doc.rust-lang.org/nightly/std/simd/type.f32x8.html)、[`SimdPartialOrd`](https://doc.rust-lang.org/nightly/std/simd/cmp/trait.SimdPartialOrd.html)、[`Mask::to_bitmask`](https://doc.rust-lang.org/nightly/std/simd/struct.Mask.html#method.to_bitmask)、[`Select`](https://doc.rust-lang.org/nightly/std/simd/trait.Select.html)、[`SimdFloat::reduce_sum`](https://doc.rust-lang.org/nightly/std/simd/num/trait.SimdFloat.html#tymethod.reduce_sum)。

## wide

仓库：[Lokathor/wide](https://github.com/Lokathor/wide)；发布包：[crates.io：wide 1.7.1](https://crates.io/crates/wide/1.7.1)。许可证：`Zlib OR Apache-2.0 OR MIT`（任选其一）。

**代码风格：固定宽度类型 + 运算符重载，逐运算显式封装/映射到底层 SIMD intrinsic。** x86 路径通常经 `safe_arch` 间接使用 `core::arch`，AArch64/wasm 路径使用相应平台的 intrinsic；后端由编译期 `target`/`target_feature` 条件选择，**无运行时 CPU 分派**。它不是“一条 API 必定对应一条指令”的纯指令直通，也不是依靠识别整段普通标量循环来生成 SIMD 的模式识别方案；复杂操作可能组合多条指令、拆成窄向量或回退到标量，最终仍受编译器优化影响。

例如，[`f32x8` 的加法实现](https://docs.rs/crate/wide/1.7.1/source/src/f32x8_.rs)在启用 AVX 时，把 `a + b` 映射为 `safe_arch::add_m256`（对应 `_mm256_add_ps`）；否则拆成两个 `f32x4` 的加法，其中 [AArch64 NEON 路径](https://docs.rs/crate/wide/1.7.1/source/src/f32x4_.rs)使用 `vaddq_f32`。调用方写相同的向量运算，不必逐平台写 intrinsic，但也不能据类型宽度推断实际指令宽度。

### 代码样例

需求与验收见上文统一示例。

依赖固定为 `wide = "=1.7.1"`。

```rust
use wide::f32x8;

fn threshold_stats(samples: &[f32], threshold: f32) -> (usize, f32) {
    let t = f32x8::splat(threshold); // 将阈值广播到八个 lane
    let zero = f32x8::ZERO;
    let mut count = 0usize;
    let mut sums = zero;
    let mut blocks = samples.chunks_exact(8); // 八个一组，尾部暂不进入向量循环
    for block in &mut blocks {
        let v = f32x8::from(block); // 加载八个样本
        let mask = v.simd_gt(t); // 逐 lane 严格比较，生成 mask
        count += mask.to_bitmask().count_ones() as usize; // 转为 bitmask 后计数
        sums += mask.select(v, zero); // 按 mask 选择原值或零，再逐 lane 累加
    }
    let mut sum = sums.reduce_add(); // 水平归约：合并八个 lane 的部分和
    for &x in blocks.remainder() { // 标量处理不足八个元素的尾部
        if x > threshold {
            count += 1;
            sum += x;
        }
    }
    (count, sum)
}
```

### 其他说明
wide 1.7.1 的 [Cargo 清单](https://docs.rs/crate/wide/1.7.1/source/Cargo.toml.orig)共声明 **3 个 feature 条目**：`default` 是默认组合入口，实际功能开关为 `std`、`serde` 两个。

| 名称 | 是否默认 | 作用 | 对行为或依赖的影响 |
| --- | --- | --- | --- |
| `default` | 是，默认集合 | 启用 `std`，即 `default = ["std"]` | 禁用默认 features 后，不再自动启用 `std`；不负责选择 SIMD 指令集 |
| `std` | 是，由 `default` 启用 | 允许回退实现调用标准库浮点方法，例如缺少硬件平方根时使用标准库 `sqrt`，部分 `floor`/`ceil` 回退也走标准库 | 使用 Rust 标准库，但不新增第三方 crate；关闭后可使用库的 `no_std`/软件回退路径，不会变为零依赖，也不增加运行时 CPU 检测 |
| `serde` | 否 | 为向量类型增加 Serde 的 `Serialize`/`Deserialize` 实现，按元素序列编码 | 启用可选依赖 `serde_core`，且该依赖关闭默认 features；不改变数值运算或 ISA 选择，也不是序列化原生寄存器布局 |

`serde = ["dep:serde_core"]` 中的 `serde_core` 是依赖名，不额外计作本版本的公开 feature；序列化实现可定位到[发布源码](https://docs.rs/crate/wide/1.7.1/source/src/simd.rs)。AVX2、AVX-512、NEON、wasm SIMD 属于编译目标特性，不是上述 Cargo feature 开关；wide 的[发布 README](https://docs.rs/crate/wide/1.7.1/source/README.md)明确仅在编译时选择 CPU 特性。

核验依据（2026-12-01）：[crates.io 1.7.1 版本元数据](https://crates.io/api/v1/crates/wide/1.7.1)与发布清单均列出 `default`、`std`、`serde`；[docs.rs feature 汇总页](https://docs.rs/crate/wide/1.7.1/features)当前仅显示 `default`/`std`，且明确提示元数据提取支持有限，因此不能据该汇总页漏项认定 `serde` 不存在。

## pulp

仓库：[sarah-quinones/pulp](https://github.com/sarah-quinones/pulp)；发布包：[crates.io：pulp 0.22.3](https://crates.io/crates/pulp/0.22.3)。许可证为 `MIT`，以该版本的[发布清单](https://docs.rs/crate/pulp/0.22.3/source/Cargo.toml.orig)为准。

**代码风格：`Simd`/`WithSimd` trait 抽象 + 零大小特性 token + `Arch::dispatch` 分派。** `WithSimd` 封装要执行的任务，`with_simd<S: Simd>` 为具体后端实例化；`simd: S` 是证明相应 CPU 特性可用的 token，向量数据则通过 `S::f32s` 等关联类型表达，不是由 token 存储。进入正确的特性上下文、调用底层 intrinsic 等工作由库封装，调用方不用手写每个平台的内核。

向量实现包含 AArch64 的 `Neon`/`NeonFcma`、x86 的多个等级及 wasm；须区分“公开的 x86 `V1`–`V4` API”与“自动分派路径”：[x86 `Arch` 源码](https://docs.rs/crate/pulp/0.22.3/source/src/x86.rs)的变体只有 `Scalar`、可选的 `V3`/`V4`，不会自动逐级分派到 `V1`、`V2`，其中 `V1` 主要是低层封装，`V2` 另有 `Simd` 实现。SVE/SVE2 只有底层 [`core_arch` 特性 token](https://docs.rs/crate/pulp/0.22.3/source/src/core_arch/aarch64/mod.rs)，没有实现本例所用 `Simd` 抽象的 SVE 向量运算后端。

### 代码样例

需求与验收见上文统一示例。依赖固定为 `pulp = "=0.22.3"`，使用默认 features，不需要过程宏；每次处理的逻辑 lane 数由 `S` 决定，而不是固定写成八个。

```rust
use pulp::{Arch, Simd, WithSimd};

struct Threshold<'a> { xs: &'a [f32], t: f32 }
impl WithSimd for Threshold<'_> {
    type Output = (usize, f32);
    #[inline(always)]
    fn with_simd<S: Simd>(self, simd: S) -> Self::Output {
        let (blocks, tail) = S::as_simd_f32s(self.xs); // 向量块与标量尾部
        let t = simd.splat_f32s(self.t); // 按后端宽度广播阈值
        let zero = simd.splat_f32s(0.0);
        let one = simd.splat_f32s(1.0);
        let mut count = 0usize;
        let mut sums = zero;
        for &v in blocks {
            let mask = simd.greater_than_f32s(v, t); // 严格大于掩码
            let hits = simd.select_f32s(mask, one, zero); // 命中 lane 选 1
            count += simd.reduce_sum_f32s(hits) as usize; // 每块计数后立即转整数
            sums = simd.add_f32s(sums, simd.select_f32s(mask, v, zero)); // 选值累加
        }
        let mut sum = simd.reduce_sum_f32s(sums); // 库提供的水平归约
        for &x in tail { // 标量尾部仍保持严格大于
            if x > self.t { count += 1; sum += x; }
        }
        (count, sum)
    }
}
fn threshold_stats(xs: &[f32], t: f32) -> (usize, f32) {
    Arch::new().dispatch(Threshold { xs, t }) // 库选择并进入合适后端
}
```

本例不用目标专用的 mask popcount，而是选择 `1.0/0.0` 后调用真实存在的 `reduce_sum_f32s`；无需存回数组手写归约，不能据本例误称 pulp 没有水平求和能力。**计数逐块归约后立即累加到 `usize`**，当前后端每块的少量 `0/1` 能被 `f32` 精确表示，避免将整个输入的命中数长期累计在 `f32` 中、超过其连续整数精度范围后失准；强度总和则允许按统一示例的容差验收。

### 其他说明

#### 分派、回退与 feature

- `Arch::new()` 根据已启用的后端和可检测的 CPU 特性建立选择结果，`dispatch` 将任务送入相应特性上下文；`#[inline(always)]` 保留了官方示例采用的内联边界，避免中间调用阻碍优化。
- 以 x86 为例，自动选择顺序在[发布源码](https://docs.rs/crate/pulp/0.22.3/source/src/x86.rs)中为启用且可用的 `V4`、`V3`，否则 `Arch::Scalar`；这是**库内置的标量后端**，与 core::arch 示例自写回退不同。不同架构的 `Arch` 变体并不完全相同，不能将这份 x86 列表原样套到全部目标。
- [默认 features](https://crates.io/api/v1/crates/pulp/0.22.3)为 `std`、`x86-v3`、`relaxed-simd`；`x86-v4` 需另行开启，`nightly` 用于部分实验扩展，`macro` 才会引入可选的 `pulp-macro`。本例手写 `WithSimd`，没有启用 `macro` 或 `nightly`。
- wasm 依赖编译目标特性，不应理解成在浏览器内自动探测 SIMD；`no_std` 也不必然等于纯编译期分派，部分 x86 路径仍可通过 `raw-cpuid` 检测，具体取决于目标配置与[特性检测实现](https://docs.rs/crate/pulp/0.22.3/source/src/core_arch/mod.rs)。

#### 安全与数值边界

- 本例的切片分组、比较、选择、加法、归约与自动分派均为 safe API，调用方不需要 `unsafe`；只有通过安全检测/分派获得的 token 才能作为特性可用的证明，不能绕过检查构造不真实的 token。
- `S::as_simd_f32s` 按关联向量类型切出完整块和尾部，本例不假定掩码布局、固定向量宽度或更强的切片对齐，不使用裸指针加载。
- [`mask_load_ptr_f32s`](https://docs.rs/pulp/0.22.3/pulp/trait.Simd.html#method.mask_load_ptr_f32s)等裸指针接口仍是 unsafe；token 只证明 CPU 特性，不证明指针有效、长度足够或访存安全，不能据安全示例认定全部 API 都无前提。
- 后端变化会改变分组宽度与浮点加法顺序；命中计数精确对照标量，求和按统一容差验收，不能要求与 wide 或各平台 intrinsic 版本位级一致。

#### 与 wide / core::arch 的差异

| 方案 | 内核表达方式 | CPU 选择与回退 |
| --- | --- | --- |
| pulp | `S: Simd` 泛型、关联向量类型、特性 token；数据任务通过 `WithSimd` 携带 | 库的 `Arch::dispatch` 进入合适后端，并提供标量后端 |
| wide 1.7.1 | `f32x8` 等具体定宽类型及运算符；默认不需要后端 token | 编译期选择实现，可能拆宽/标量化，无内置运行时 CPU 分派 |
| core::arch / std::arch | 分平台 intrinsic、手写 `unsafe` 和目标特性上下文 | 提供检测工具，算法分派与标量内核要自行实现 |

**验证状态：未编译验证**，未运行正确性测试或性能基准。API 依据（2026-12-01）：[`WithSimd::with_simd`](https://docs.rs/pulp/0.22.3/pulp/trait.WithSimd.html)、[`Simd::as_simd_f32s`](https://docs.rs/pulp/0.22.3/pulp/trait.Simd.html#method.as_simd_f32s)、[`splat_f32s`](https://docs.rs/pulp/0.22.3/pulp/trait.Simd.html#tymethod.splat_f32s)、[`greater_than_f32s`](https://docs.rs/pulp/0.22.3/pulp/trait.Simd.html#tymethod.greater_than_f32s)、[`select_f32s`](https://docs.rs/pulp/0.22.3/pulp/trait.Simd.html#method.select_f32s)、[`reduce_sum_f32s`](https://docs.rs/pulp/0.22.3/pulp/trait.Simd.html#tymethod.reduce_sum_f32s)。

## fearless_simd

仓库：[linebender/fearless_simd](https://github.com/linebender/fearless_simd)；发布包：[crates.io：fearless_simd 1.3.0](https://crates.io/crates/fearless_simd/1.3.0)。该版本 [MSRV 为 Rust 1.89，许可证为 `Apache-2.0 OR MIT`](https://crates.io/api/v1/crates/fearless_simd/1.3.0)。核心 crate 在默认 `std` 配置下没有第三方直接依赖；可选 `libm` 会增加依赖，不能把“零依赖”推广到所有 feature 组合；使用 `#[simd]` 还需另加独立发布的 `fearless_simd_macros`，它不是核心 crate 的必需依赖。

**代码风格：`Level` + `dispatch!` + 泛型 `S: Simd`，用 token 携带能力证明。** `Level` 保存所选能力等级，`dispatch!` 把短调用分派到对应特性上下文；内核接收 `simd: S`，通过带 token 的向量类型、运算符和独立掩码完成计算。`S::f32s` 是该 level 的原生宽度关联类型，也可选用显式的定宽类型；与固定写死八个 lane 不同，内核分组宽度随选中的 level 改变。

[1.3.0 的后端列表](https://docs.rs/fearless_simd/1.3.0/fearless_simd/#instruction-set-support)包含 x86 的 SSE2、SSE4.2/v2、AVX2/v3 和 **Ice Lake-class AVX-512**，以及 AArch64 NEON、wasm SIMD/relaxed SIMD 和标量 `Fallback`；不能把 Ice Lake level 理解为任何只支持部分 AVX-512 扩展的 CPU 均可进入。

### 代码样例

需求与验收见上文统一示例。依赖固定为 `fearless_simd = "=1.3.0"`，使用默认 features；本例采用 `#[inline(always)]` 保持目标特性上下文，不使用可选的 `#[simd]` 过程宏。泛型内核增加 `simd` 参数，入口 `threshold_stats_dispatch` 负责建立 level 并返回同样的 `(命中数, 总和)`。

```rust
use fearless_simd::{dispatch, prelude::*, Level};

#[inline(always)]
fn threshold_stats<S: Simd>(simd: S, xs: &[f32], t: f32) -> (usize, f32) {
    let threshold = S::f32s::splat(simd, t); // 按 level 宽度广播阈值
    let zero = S::f32s::splat(simd, 0.0);
    let mut chunks = xs.chunks_exact(S::f32s::LEN); // 使用该后端的 lane 数
    let mut count = 0usize;
    let mut sums = zero;
    for chunk in &mut chunks {
        let v = S::f32s::from_slice(simd, chunk); // 安全加载完整向量
        let mask = v.simd_gt(threshold); // 严格大于，生成独立掩码
        count += mask.to_bitmask().count_ones() as usize; // 每块立即累加整数计数
        sums += mask.select(v, zero); // 按掩码选择原值或零
    }
    let mut sum = sums.reduce_sum(); // 库提供的水平归约
    for &x in chunks.remainder() { // 标量尾部
        if x > t {
            count += 1;
            sum += x;
        }
    }
    (count, sum)
}
fn threshold_stats_dispatch(xs: &[f32], t: f32) -> (usize, f32) {
    let level = Level::new(); // x86 首次检测后缓存，其他目标使用编译基线
    dispatch!(level, simd => threshold_stats(simd, xs, t))
}
```

[掩码接口](https://docs.rs/fearless_simd/1.3.0/fearless_simd/trait.SimdMask.html#tymethod.to_bitmask)确实提供 `to_bitmask() -> u64`，并保证高于 lane 数的位清零，因此可直接做整数 `count_ones`，不需要把整个输入的命中数累计到 `f32`。若改用选择 `1.0/0.0` 后归约的写法，也应逐块转成 `usize`，避免长输入超过浮点连续整数精度范围后失准。

[`SimdBase`](https://docs.rs/fearless_simd/1.3.0/fearless_simd/trait.SimdBase.html)同时提供 `from_slice`、`store_slice` 和 `reduce_sum`：加载/存储切片长度必须恰好等于 `LEN`。本例只输出两个标量，直接水平归约即可，无需人为增加 `store_slice` 写回与临时缓冲；这不是库缺少存储或归约 API。

### 其他说明

#### 分派、回退与 feature

- [`Level::new()`](https://docs.rs/fearless_simd/1.3.0/fearless_simd/enum.Level.html#method.new)在默认 `std` 的 x86/x86_64 上首次检测 CPU 特性并缓存结果，其他目标返回编译时已支持的最强基线；不能泛化为所有平台都执行运行时 CPU 检测。频繁调用内核时，可在外层创建一次 level 并复用，避免反复读取检测缓存。
- [`dispatch!`](https://docs.rs/fearless_simd/1.3.0/fearless_simd/macro.dispatch.html)展开多个 level 的调用，但每次只执行选中的一条；为保持目标特性专用代码生成，内核需使用 `#[simd]`、`Simd::vectorize` 或 `#[inline(always)]` 等方式建立/保留上下文。本例使用最后一种，不应删掉标注后仍假定生成效果不变。
- 无可用 SIMD 基线时提供 `Fallback`；在 x86_64 SSE2、常规 AArch64 NEON 等已有更高基线的目标上，该变体默认可能不编入，测试时可显式启用 `force_support_fallback`。应优先用 `Level::is_fallback()` 查询，而不是假定所有构建都存在可匹配的同名枚举变体；编译器仍可能自动向量化 fallback 路径，不能据名称保证机器码完全没有 SIMD。
- wasm 不做浏览器内 SIMD 检测：需分别构建启用 SIMD 和不启用 SIMD 的产物，由宿主侧检测并选择；relaxed SIMD 同样需要匹配编译目标及运行环境，不能把一份含该指令的产物当作自动兼容全部环境。

| Cargo feature | 默认 | 作用与依赖影响 |
| --- | --- | --- |
| `default` | 是 | 默认组合为 `["std"]` |
| `std` | 是 | 提供标准库浮点实现；允许使用 `Level::new`，但具体是否运行时检测仍取决于架构 |
| `libm` | 否 | 为 `no_std` 等场景提供浮点实现，增加可选依赖 `libm`；与 `std` 同开时优先 `std`；两者至少开启一个 |
| `force_support_fallback` | 否 | 即使目标已有更高基线，也编入标量 fallback 供显式使用和测试；不是自动关闭所有硬件后端 |

上述 [features 与 MSRV 元数据](https://crates.io/api/v1/crates/fearless_simd/1.3.0)及[直接依赖清单](https://crates.io/api/v1/crates/fearless_simd/1.3.0/dependencies)来自 1.3.0 发布记录；`#[simd]` 是另一个 crate 提供的属性宏，不是表内的 Cargo feature。

#### 与 pulp 的关键差异

| 比较点 | fearless_simd 1.3.0 | pulp 0.22.3 |
| --- | --- | --- |
| 任务与 token | 用 `Level` 建立选择结果，`dispatch!` 将 token 传给普通的 `S: Simd` 泛型函数 | 常用 `WithSimd` 结构体携带任务，由 `Arch::dispatch` 调用 `with_simd` |
| 向量操作 | 带 token 的关联向量类型配合方法和运算符，独立 `SimdMask` 支持位图导出 | 常用 `simd.greater_than_f32s`、`simd.select_f32s`、`simd.reduce_sum_f32s` 等 trait 方法 |
| 宏与接入 | `#[simd]` 配套宏可选，本例以强制内联替代；核心默认零第三方直接依赖 | 本页手写 `WithSimd`，同样无需启用可选过程宏；两者都要关注内联和特性上下文边界 |
| AVX-512 范围 | 自动 level 面向 Ice Lake-class 特性组合 | `V4` 有自己的特性组合，且需启用 `x86-v4`；不能把两者的等级名称当作相同条件 |

#### 安全与数值边界

- 本例的 level 获取、分派、切片加载、比较、掩码选择与归约均为 safe API，调用方不需要 `unsafe`；使用手动 `assume_supported` 等入口则必须自行证明全部 CPU 特性前提，不是绕开检测的捷径。
- `chunks_exact(S::f32s::LEN)` 保证向量加载恰好满足长度要求，余下元素走标量；不把掩码当作任意整数向量构造，避免非规范掩码导致未指定行为。
- `reduce_sum` 对固定向量类型及固定 lane 数有文档规定的平台一致性，但本例使用原生宽度 `S::f32s`，不同 level 的 lane 数和整体累加顺序仍可能不同，所以计数精确对照标量，求和按统一示例的容差验收。
- 若需求扩展为压缩输出，[`SimdBase::compress`/`expand`](https://docs.rs/fearless_simd/1.3.0/fearless_simd/trait.SimdBase.html#tymethod.compress)已提供相关接口；本例不需要它们，也不据接口存在推断所有后端都有等价的单条硬件指令或相同性能。

**验证状态：未编译验证**，未运行正确性测试或性能基准。API 依据（2026-12-01）：[`SimdBase` 的 `LEN`、`splat`、`from_slice`、`store_slice`、`simd_gt`、`reduce_sum`](https://docs.rs/fearless_simd/1.3.0/fearless_simd/trait.SimdBase.html)、[`SimdMask::to_bitmask`](https://docs.rs/fearless_simd/1.3.0/fearless_simd/trait.SimdMask.html#tymethod.to_bitmask)、[`Select`](https://docs.rs/fearless_simd/1.3.0/fearless_simd/trait.Select.html)、[`Level`](https://docs.rs/fearless_simd/1.3.0/fearless_simd/enum.Level.html)、[`dispatch!`](https://docs.rs/fearless_simd/1.3.0/fearless_simd/macro.dispatch.html)。

## multiversion

仓库：[calebzulawski/multiversion](https://github.com/calebzulawski/multiversion)；发布包：[crates.io：multiversion 0.9.2](https://crates.io/crates/multiversion/0.9.2)。[发布清单](https://docs.rs/crate/multiversion/0.9.2/source/Cargo.toml.orig)及[版本元数据](https://crates.io/api/v1/crates/multiversion/0.9.2)声明 MSRV 为 Rust 1.86，许可证为 `MIT OR Apache-2.0`。

**代码风格：属性宏给普通函数生成多份 `target_feature` 版本，再组织分派。** `#[multiversion(targets(...))]` 不提供向量类型、intrinsic 或显式 SIMD 运算 API，函数体仍可保持普通标量写法；最终有没有向量化、使用何种指令以及能否加速，取决于 LLVM 的合法性分析、代价模型和编译目标。它提供的是“同一算法的多版本函数”，不是替调用方完成显式向量内核设计。

### 代码样例

需求与验收见上文统一示例。依赖固定为 `multiversion = "=0.9.2"`，使用默认 `std` feature；这里特意保留普通循环，不用其他 SIMD crate。

```rust
use multiversion::multiversion;

#[multiversion(targets("x86_64+avx2", "aarch64+neon"))]
fn threshold_stats(samples: &[f32], threshold: f32) -> (usize, f32) {
    let (mut count, mut sum) = (0usize, 0.0f32);
    for &x in samples { // 普通标量循环，是否向量化由编译器决定
        if x > threshold { // 严格大于，等于阈值不计入
            count += 1;
            sum += x;
        }
    }
    (count, sum) // 自然覆盖空输入、短输入和非整倍长度
}
```

函数体没有手写向量块、mask 或标量尾部；若编译器生成了向量循环，其尾部与收尾逻辑也由编译器安排，不能据此把这段源码称为显式 SIMD。浮点求和存在循环依赖，严格浮点语义还可能限制重排，因此即使生成 AVX2 目标版本，也**不保证该循环一定被向量化或更快**。

调用点仍然使用 `threshold_stats`；[宏文档](https://docs.rs/multiversion/0.9.2/multiversion/attr.multiversion.html)说明会生成对应目标版本和 generic 基线版本，再从入口选择合适版本；内部克隆函数的标识符属于实现细节，不应作为可直接调用的公共 API 依赖。需要确认生成结果时，应检查当前构建的宏展开与反汇编，而不是只看属性标签。

这是一份源码分别面向 x86_64、aarch64 构建的示例，**不是一份二进制同时运行于两种架构**；不适用于当前构建架构的目标会被编译条件排除。常规 aarch64 的 NEON 本就是编译基线，标注该目标未必带来额外指令能力，调度还可能被消除。

### 其他说明

#### 分派模式与回退含义

| `dispatcher` 模式 | 选择方式 | 开发者需要注意的边界 |
| --- | --- | --- |
| `default` | 默认 `std` 配置下在 `direct`/`indirect` 间选择；关闭 `std` 时使用 `static` | 是分派策略选择，不是对每个目标版本做实际性能测试 |
| `static` | 根据编译时的 `target_feature` 选择版本 | 不探测运行机器；构建目标的最低 CPU 要求仍由开发者负责 |
| `direct` | 运行时检测，用直接函数调用进入已选版本 | 可处理一些不适合间接函数指针的函数形式；特性选择结果会被缓存 |
| `indirect` | 运行时检测，通过间接函数调用进入已选版本 | 不能用于带类型/const 泛型、受约束生命周期、async 或 `impl Trait` 等不支持的形式；不兼容时不应强行指定 |

以上来自 [0.9.2 属性宏说明](https://docs.rs/multiversion/0.9.2/multiversion/attr.multiversion.html)。目标列表按从前到后的优先级，选择首个匹配且可用的目标，不是自动测量后挑选耗时最短的实现；特性选择通常只在首次调用时进行并缓存，若最佳目标在编译时已知，整个调度逻辑还可能被消除。

generic 版本是按当前构建基线编译的同一份函数体，属于**基线回退**，不是库另外手写的纯标量算法，也不保证禁用自动向量化或不含 SIMD。关闭 `std` 可以使用静态分派及 `no_std` 路径，却不会自动获得运行时 CPU 检测。

#### Cargo feature 与 SVE 目标

| Cargo feature | 默认 | 作用与依赖影响 |
| --- | --- | --- |
| `default` | 是 | 默认组合为 `["std"]` |
| `std` | 是 | 启用运行时 CPU 特性检测与分派；关闭后仅使用编译期分派 |
| `target-features` | 否 | 添加可选依赖 `target-features`，支持 `selected_target!` 等目标信息功能；不是核心函数多版本分派的必需开关 |
| `nightly` | 否 | 为 `targets = "simd"` 增加部分 nightly-only 目标；相关调用项目仍需相应编译器 feature gate，不能把此开关当作稳定化 API 的手段 |

[模块文档](https://docs.rs/multiversion/0.9.2/multiversion/)支持显式指定 `aarch64+sve`、`aarch64+sve+sve2` 这样的目标特性组合；[已发布的自动目标列表](https://docs.rs/crate/multiversion-macros/0.9.2/source/src/simd.rs)也列有 SVE/SVE2 组合，且它们不是由可选 `nightly` 标志控制的条目。这里的能力是**生成启用这些目标特性的普通函数**，不等于提供 SVE 谓词类型、可伸缩向量 API 或 SVE intrinsic；是否生成相应指令仍由编译器决定，调用实验性的标准库 SVE intrinsic 则是另一项工具链要求。

#### 局限与调试

- **没有显式向量接口**：不能用这个库直接表达逐 lane mask、压缩、gather 或谓词化尾部；需要此类控制时，应选择向量抽象库或 intrinsic，而不是给普通循环加属性后假定能力齐备。
- **构建与体积成本**：保留下来的目标克隆会增加类型检查、代码生成和产物开销；优化也可能合并或消除部分版本，不能简单按目标数推算体积倍数，应实际测量。
- **宏报错边界**：[模块的能力限制](https://docs.rs/multiversion/0.9.2/multiversion/#capabilities)明确不支持使用 `self`/`Self` 的函数及 `impl Trait` 返回类型；显式指定 `indirect` 还要满足其额外限制。遇到错误应先核对函数形式、目标字符串与分派模式，不能把全部宏展开错误都归咎于 CPU 不支持。
- **安全与部署**：本例普通循环与宏入口无需调用方写 `unsafe`，但宏不会让原本 unsafe 的操作或函数凭空变安全；全局 `target-cpu=native` 等参数也可能抬高 generic 基线，不能靠回退名称保证旧 CPU 可运行。
- **性能验收**：应检查向量化报告/反汇编，并在相同数据、相同浮点约束与构建参数下比较；不应为了制造 SIMD 收益，悄悄放宽统一示例的严格大于或求和验收口径。

#### 与 core::arch / wide 的差异

| 方案 | 提供什么 | SIMD 指令如何确定 |
| --- | --- | --- |
| multiversion | 同一普通函数的多个目标版本及调度入口 | 编译器决定普通函数是否向量化；库不提供显式向量运算 |
| core::arch / std::arch | 平台 intrinsic 与检测工具 | 开发者明确组织平台指令、上下文、分派及标量回退 |
| wide 1.7.1 | 具体定宽向量类型和运算符 | 库按编译条件映射运算、拆宽或回退；本身不内置运行时 CPU 分派 |

**验证状态：未编译验证**，未运行宏展开、反汇编、正确性测试或性能基准。API 依据（2026-12-01）：[`#[multiversion]` 的目标列表、`dispatcher` 与 generic 版本说明](https://docs.rs/multiversion/0.9.2/multiversion/attr.multiversion.html)、[Cargo features 与函数限制](https://docs.rs/multiversion/0.9.2/multiversion/)、[SVE/SVE2 自动目标源码](https://docs.rs/crate/multiversion-macros/0.9.2/source/src/simd.rs)、[0.9.2 发布清单](https://docs.rs/crate/multiversion/0.9.2/source/Cargo.toml.orig)。

## simdeez

仓库：[arduano/simdeez](https://github.com/arduano/simdeez)；发布包：[crates.io：simdeez 3.0.1](https://crates.io/crates/simdeez/3.0.1)。[发布清单](https://docs.rs/crate/simdeez/3.0.1/source/Cargo.toml.orig)未声明 `rust-version`，[版本元数据](https://crates.io/api/v1/crates/simdeez/3.0.1)的 `rust_version` 也为空，因此 **MSRV 未声明**，不能据此推导任意 stable 版本均可编译；许可证按双许可表达写为 `Apache-2.0 OR MIT`，原清单字符串为 `Apache-2.0/MIT`。

**代码风格：宏生成多后端入口 + `S: Simd` 泛型向量内核。** `S::Vf32` 表示所选引擎的浮点向量类型，通过方法和运算符表达逐 lane 运算，宏负责把同一函数体放到相应 ISA 上下文；不是只有给普通循环加属性、等待自动向量化。后端包含 Scalar、SSE2、SSE4.1、AVX2、AVX-512、AArch64 NEON 和 wasm SIMD。

须以 [3.0.1 的实际宏源码](https://docs.rs/crate/simdeez/3.0.1/source/src/invoking.rs)区分入口：`simd_runtime_generate!` 提供运行期选择，编译期宏实际导出名为 **`simd_compiletime_select!`**；crate 级说明中仍出现的 `simd_compiletime_generate!` 是旧名称，不能照旧名调用。具名 ISA 直调入口由 `simd_unsafe_generate_all!` 生成，不应把它们当作默认运行期宏都会暴露的函数。

### 代码样例

需求与验收见上文统一示例。依赖固定为 `simdeez = "=3.0.1"`，使用默认配置；`prelude` 也导出宏展开所需的辅助项，不只用于导入向量方法。

```rust
use simdeez::{prelude::*, simd_runtime_generate};

simd_runtime_generate!(
    fn threshold_stats(xs: &[f32], t: f32) -> (usize, f32) {
        let threshold = S::Vf32::set1(t); // 阈值广播到当前引擎宽度
        let zero = S::Vf32::zeroes();
        let one = S::Vf32::set1(1.0);
        let mut count = 0usize;
        let mut sums = zero;
        let mut i = 0usize;
        while i + S::Vf32::WIDTH <= xs.len() { // 只处理完整向量块
            let v = S::Vf32::load_from_slice(&xs[i..i + S::Vf32::WIDTH]);
            let mask = v.cmp_gt(threshold); // 同型向量的全零/全一掩码
            count += zero.blendv(one, mask).horizontal_add() as usize; // 每块计数转整数
            sums += zero.blendv(v, mask); // 掩码为真选 v，否则选 zero
            i += S::Vf32::WIDTH;
        }
        let mut sum = sums.horizontal_add(); // 库提供的水平求和
        for &x in &xs[i..] { // 标量尾部，绝不把补零样本计入
            if x > t {
                count += 1;
                sum += x;
            }
        }
        (count, sum)
    }
);
```

[`cmp_gt`](https://docs.rs/simdeez/3.0.1/simdeez/trait.SimdBaseOps.html#tymethod.cmp_gt)返回与 `S::Vf32` 相同类型的按位掩码，不是独立布尔向量，也不是数值 `0.0/1.0`；比较为真时 lane 的所有位为一。真实的选择调用为 `a.blendv(b, mask)`：掩码为零取 `a`、全一取 `b`，因此本例以 `zero` 为接收者、命中值为第一参数，不能误写成把 mask 当接收者。计数选出数值 `1.0/0.0`，每块立即 `horizontal_add()` 后转为 `usize`，不长期用 `f32` 累计整个输入的命中数。

[`load_from_slice` / `copy_to_slice`](https://docs.rs/simdeez/3.0.1/simdeez/trait.SimdBaseIo.html)是 safe 切片接口：前者遇短切片会补零，后者遇短目标只写能容纳的元素；`*_exact` 变体则在切片短于向量宽度时返回错误，长切片按前一个向量宽度处理，并不要求长度必须相等。本例刻意只加载完整块并标量处理尾部，否则在负阈值下把补入的零当作真实样本会误增计数；统计只返回标量，无需额外调用 `copy_to_slice` 写回暂存数组。

### 其他说明

#### 运行期入口、编译期选择与 ISA 直调

| 3.0.1 的宏 | 生成/选择方式 | 调用边界 |
| --- | --- | --- |
| `simd_runtime_generate!` | 原函数名作为运行期入口，另生成同可见性的 `_scalar`、`_generic` 等入口与辅助实现 | 本例直接调用 `threshold_stats(xs, t)`；运行期入口负责按 CPU 特性选择引擎，不应改为绕过检测的泛型引擎直调 |
| `simd_compiletime_select!` | 按编译时目标特性选择引擎，并有 scalar/generic 相关入口 | 二进制运行机器必须满足编译目标要求，不进行运行时 CPU 能力兜底 |
| `simd_unsafe_generate_all!` | 除运行期入口外，还为对应架构生成 `_sse2`、`_sse41`、`_avx2`、`_avx512`、`_neon`、`_wasm` 等具名入口 | 这些具名 ISA 直调函数是 unsafe，需自行证明相应 CPU/运行环境支持全部所需特性；本例未启用此宏 |

上述后缀来自[发布宏实现](https://docs.rs/crate/simdeez/3.0.1/source/src/invoking.rs)，并受架构 `cfg` 限制，不保证在一个目标下同时存在全部函数；`simd_runtime_generate!` 本身并不生成全部具名 ISA 直调入口。

[运行期选择代码](https://docs.rs/simdeez/3.0.1/src/simdeez/invoking.rs.html#189-222)在 x86 上依次检查 AVX-512 的 `F/BW/DQ` 组合、`AVX2 + FMA`、SSE4.1、SSE2，最后进入 Scalar；**AVX2 路径还要求 FMA**，不能只检测 `avx2` 就强行直调。在 AArch64 上检测 NEON；wasm 路径不做浏览器内 SIMD 探测，需要确保所发产物与运行环境匹配，不能因宏名含 runtime 就假定任何浏览器都可自动回退。

#### 安全、feature 与测试

- **切片安全不替代 CPU 契约**：本例经自动运行期入口执行，向量切片操作不需调用方写 `unsafe`；但手工选择引擎、绕过检测或调用具名 ISA 入口时，仍必须保证所需 CPU 特性。CPU 不支持时可能执行非法指令，不能用一个表面的 safe 方法签名替代能力检查。
- **原始指针接口仍需证明**：[`SimdBaseIo`](https://docs.rs/simdeez/3.0.1/simdeez/trait.SimdBaseIo.html)中的 `load_from_ptr_unaligned`、`copy_to_ptr_unaligned` 等接口为 unsafe，调用者需保证指针有效、可读/写长度及相关对齐前提；非对齐版本不等于允许越界。
- **保持规范掩码**：[`blendv`](https://docs.rs/simdeez/3.0.1/simdeez/trait.SimdBaseOps.html#tymethod.blendv)在不同引擎上对掩码位的判断方式不同，只应使用比较生成的全零/全一 lane，不构造中间位模式，也不把浮点掩码直接当数值累加。
- **feature 与工具链**：默认 feature 集为空；可选 `no_std` feature 声明为 `["dep:libm"]`。这是发布包声明的配置入口，不是 MSRV 或所有目标/宏组合均可用的保证；应固定 Rust 工具链、目标和 feature 组合后验证，不能补写一个未经声明与复现的最低版本。
- **逐后端测试**：除运行期入口外，用 scalar 入口对照统一示例；如需验证具名 ISA 版本，应在支持所需全部特性的真机或合适模拟环境中调用，并覆盖各自宽度下的短输入、整倍长度、尾部与阈值相等边界。只有被实际执行并通过的后端才记为已验证，不把默认机器自动选中的一条路径当作全部后端都已测试。
- **数值验收**：`horizontal_add` 的浮点分组与累加顺序可能随后端改变，命中数逐块精确转整数，强度总和则按统一示例的容差验收；不以跨后端位级一致作为隐含要求。

#### 与 fearless_simd / pulp 的差异

| 比较点 | simdeez 3.0.1 | fearless_simd / pulp |
| --- | --- | --- |
| 内核入口 | 宏引入泛型引擎 `S` 并生成调用包装，向量类型为 `S::Vf32` | 常用显式传入的 `simd: S` token，以及 `Level`/`Arch` 分派 |
| 掩码表达 | 比较返回同型向量的规范全零/全一掩码，使用 `blendv` 选择 | fearless_simd 使用独立掩码 trait，pulp 通过关联掩码类型与 token 方法操作 |
| 宽度与归约 | `WIDTH`、`horizontal_add`；本例每块选 1/0 计数 | 对应关联向量宽度与各自归约 API，不能直接套用其他库的方法名 |
| 工具链与直调 | 发布清单未声明 MSRV；具名 ISA 入口由专门的 unsafe 宏生成 | 各自有不同的版本门槛和 token 安全边界，不能按“同为多后端抽象”视为同一种接入方式 |

**验证状态：未编译验证**，未运行宏展开、逐后端测试或性能基准。API 依据（2026-12-01）：[`SimdBaseOps` 的 `cmp_gt`、`blendv`、`horizontal_add`](https://docs.rs/simdeez/3.0.1/simdeez/trait.SimdBaseOps.html)、[`SimdBaseIo` 的切片与裸指针接口](https://docs.rs/simdeez/3.0.1/simdeez/trait.SimdBaseIo.html)、[实际宏与分派源码](https://docs.rs/crate/simdeez/3.0.1/source/src/invoking.rs)、[`prelude` 导出](https://docs.rs/crate/simdeez/3.0.1/source/src/prelude.rs)、[3.0.1 发布清单](https://docs.rs/crate/simdeez/3.0.1/source/Cargo.toml.orig)。

## macerator

仓库：[wingertge/macerator](https://github.com/wingertge/macerator)；发布包：[crates.io：macerator 0.6.0](https://crates.io/crates/macerator/0.6.0)。仓库已从 `tracel-ai` 迁到 `wingertge`，本版本以当前地址和[发布清单](https://docs.rs/crate/macerator/0.6.0/source/Cargo.toml)为准；[版本元数据](https://crates.io/api/v1/crates/macerator/0.6.0)声明 MSRV 为 Rust 1.94，许可证为 `MIT OR Apache-2.0`。

**代码风格：类型/目标两级泛型的 `Vector<S, T>` + 自动后端选择。** `S: Simd` 表示编译出的后端，`T: Scalar` 及 `VOrd`、`VAdd`、`ReduceAdd` 等 trait 表达数据类型与运算能力；比较生成 `Mask<S, T>`，选择与归约使用相应向量方法。调用者可用 `AutoArch` 自动检测后安全分派，或用 `#[with_simd]` 生成这样的入口，不必把值级 token 逐次传给每项运算。

默认 feature 组合走 stable 路径；部分后端仍按该版本的可选 `nightly` 开关启用。这里的“x86 FP16”和“AVX-512 FP16”指同一条 x86 半精度扩展路径，不是两个独立后端，也不意味着本例的 `f32` 运算需要 nightly。

### 代码样例

需求与验收见上文统一示例。依赖固定为 `macerator = "=0.6.0"`，使用默认 features；`#[with_simd]` 将首个后端类型参数从生成入口移除，所以调用形式是 `threshold_stats(xs, t)`，不需要调用方指定 `S` 或传入 token。

```rust
use macerator::{with_simd, Scalar, Simd, VAdd, Vector};

#[with_simd]
fn threshold_stats<S: Simd>(xs: &[f32], t: f32) -> (usize, f32) {
    let width = f32::lanes::<S>(); // 后端决定每块的逻辑 lane 数
    let threshold: Vector<S, f32> = t.splat(); // Scalar trait 广播阈值
    let zero: Vector<S, f32> = 0.0f32.splat();
    let one: Vector<S, f32> = 1.0f32.splat();
    let mut count = 0usize;
    let mut sums = zero;
    let mut chunks = xs.chunks_exact(width); // 只处理完整向量块
    for chunk in &mut chunks {
        let v = Vector::<S, f32>::load(chunk); // 安全切片加载
        let mask = v.gt(threshold); // 严格大于，得到 Mask<S, f32>
        count += mask.select(one, zero).reduce_add() as usize; // 每块计数转整数
        sums = f32::vadd(sums, mask.select(v, zero)); // VAdd trait 的向量加法
    }
    let mut sum = sums.reduce_add(); // 库提供的水平归约
    for &x in chunks.remainder() { // 标量尾部
        if x > t {
            count += 1;
            sum += x;
        }
    }
    (count, sum)
}
```

真实 API 分别为 `Scalar::lanes`/`splat`、`Vector::load`/`gt`/`reduce_add`、`Mask::select` 和 `VAdd::vadd`；不把其他库的 `simd_gt`、`blendv` 或 `reduce_sum` 名称套进来。命中 lane 选出数值 `1.0/0.0`，每块立即归约并累加到 `usize`，避免长期用 `f32` 计数而丢失整数精度；强度总和则允许按统一容差验收。

[`Vector::load` / `store`](https://docs.rs/macerator/0.6.0/macerator/struct.Vector.html)从切片前 `T::lanes::<S>()` 个元素加载或写回，短于该长度时 panic，不会自动给缺失样本补零。本例用完整块与真实标量尾部，统计仅返回标量，无需人为增加向量写回或临时缓冲。

### 其他说明

#### 自动分派与 feature

[`AutoArch::new().dispatch(...)` 的实现](https://docs.rs/crate/macerator/0.6.0/source/src/backend/arch.rs)将检测结果封装起来，再提供安全分派；本例采用无参数 [`#[with_simd]`](https://docs.rs/macerator/0.6.0/macerator/attr.with_simd.html)自动生成入口。宏把函数体内联到相应后端上下文；若再拆出辅助函数，辅助函数也需要适当内联，官方建议 `#[inline(always)]`，不能只看到后端类型参数就假定全部调用链都已继承目标特性。

| Cargo feature | 默认 | 作用与限制 |
| --- | --- | --- |
| `default` | 是 | 默认组合为 `["std", "avx512", "fp16"]` |
| `std` | 是 | 启用运行时 CPU 特性检测，并启用 `half/std`、`num-traits/std`；关闭后按编译目标特性选后端，标量数学可使用 `libm` |
| `avx512` | 是 | 启用 x86-64-v4 后端，在该版本声明的 Rust 1.94 工具链范围内可走 stable；不等于任意 AVX-512 子扩展都默认可用 |
| `fp16` | 是 | 启用 NEON 原生半精度路径；x86 的 AVX-512 FP16 还需相应后端、`nightly` 开关及 CPU 支持，不能因该 feature 默认开启就认定 x86 原生 FP16 默认可用 |
| `nightly` | 否 | 按 0.6.0 的发布实现开启 LoongArch SIMD 与 x86 AVX-512 FP16 等实验路径；未开启时不编入这些 SIMD 路径 |

以上来自 [0.6.0 feature 元数据](https://crates.io/api/v1/crates/macerator/0.6.0)、[后端/feature 文档](https://docs.rs/macerator/0.6.0/macerator/)及[`build.rs` 门控](https://docs.rs/crate/macerator/0.6.0/source/build.rs)。**MSRV 1.94 是整个发布包的声明**，不是关闭 `avx512` 就自动变成更低 MSRV；标准库某些 FP16 intrinsic 已稳定，也不能直接推出该发布版本已移除自身的可选 nightly 门控。

#### 后端覆盖

| 目标 | 0.6.0 的路径 | 需要注意的边界 |
| --- | --- | --- |
| x86_64 | v2（SSE4.2）、v3（AVX2）、v4（AVX-512）；标量回退 | 这些是特性组合，不等同只检查单个 ISA 名称；v4 由 `avx512` 开关控制 |
| aarch64 | NEON、NEON + FP16；标量回退 | NEON 原生半精度是另一项硬件能力，不能与所有 NEON CPU 等同 |
| wasm32 | SIMD128，可按目标启用 relaxed SIMD | 按编译目标启用，非浏览器内运行时特性探测；运行环境必须匹配产物 |
| loongarch64 | LSX/LASX | SIMD 路径需可选 `nightly`；未开启时仍可使用标量后端 |
| 其他目标 | Scalar | 能构建/回退不代表获得硬件向量加速；实际目标仍需验证 |
| SVE / SVE2 | 无相应向量运算后端 | 不能因支持 aarch64/NEON 就推导为支持可伸缩向量或 SVE 谓词 |

#### 安全与数值边界

- **安全入口并非全部分派接口**：默认 `#[with_simd]` 及 `AutoArch::dispatch` 封装了安全的自动选择；直接使用 `Arch::dispatch` 则是 unsafe。尤其 `#[with_simd(arch = expr)]` 会生成 unsafe 入口，**即使 `expr` 是 `AutoArch` 也如此**，调用者必须遵守[宏文档](https://docs.rs/macerator/0.6.0/macerator/attr.with_simd.html)的契约，不能把这个变体与默认形式混为一谈。
- **切片与裸指针不同**：本例的切片加载、比较、选择和归约无需调用方写 `unsafe`；[`vload` / `vstore`](https://docs.rs/macerator/0.6.0/macerator/)等裸指针接口仍需自行保证指针有效、可读/写长度及对齐，非对齐变体也不能越界。安全切片接口内部使用非对齐访存并检查长度，不要求调用者另行保证整个向量宽度的对齐。
- **后端类型不是免检通行证**：不应绕过自动入口，在不支持相应 CPU 特性的环境中手工选择后端类型执行内核；类型参数表达后端，不替任何被绕开的检测补上事实依据。
- **数值验收**：`reduce_add` 的浮点加法顺序随后端改变，分组宽度也可能不同；本例命中数逐块精确转整数，求和按统一示例的容差验收，不要求跨后端或与其他库位级一致。

#### 与 pulp / fearless_simd 的差异

| 比较点 | macerator 0.6.0 | pulp / fearless_simd |
| --- | --- | --- |
| 向量与类型模型 | `Vector<S, T>` 同时参数化后端和元素类型，标量类型实现各项向量运算 trait | 常用关联向量类型，如 `S::f32s`；API 方法与约束并不通用 |
| 自动入口 | `#[with_simd]` 在生成入口移除后端参数，内部自动选择；也有 `AutoArch` 与手写分派接口 | pulp 常用 `WithSimd` 任务，fearless_simd 常用 `Level` + `dispatch!`，内核通常显式接收 token 值 |
| 本例操作表达 | `v.gt(...)`、`mask.select(...)`、`reduce_add()`，向量加法使用 `VAdd::vadd` | 分别使用各自的 token 方法或带 token 向量方法/运算符，不能仅替换导入名称迁移 |
| 工具链与半精度 | 包级 MSRV 1.94，NEON 原生 FP16 与可选 x86 FP16/LoongArch 路径有明确边界 | 各自有不同版本门槛和后端能力，不能按“都支持 ARM/x86”视为同等覆盖 |

**验证状态：未编译验证**，未运行宏展开、逐后端正确性测试或性能基准。API 依据（2026-12-01）：[`Vector` 的 `load`、`store`、`gt`、`reduce_add`](https://docs.rs/macerator/0.6.0/macerator/struct.Vector.html)、[`Scalar` 的 lane 数与广播实现](https://docs.rs/crate/macerator/0.6.0/source/src/base.rs)、[`Mask::select` 实现](https://docs.rs/crate/macerator/0.6.0/source/src/select.rs)、[`VAdd::vadd`](https://docs.rs/macerator/0.6.0/macerator/trait.VAdd.html)、[`#[with_simd]`](https://docs.rs/macerator/0.6.0/macerator/attr.with_simd.html)、[`AutoArch` 安全分派源码](https://docs.rs/crate/macerator/0.6.0/source/src/backend/arch.rs)。

## safe_arch

仓库：[Lokathor/safe_arch](https://github.com/Lokathor/safe_arch)；发布包：[crates.io：safe_arch 1.2.0](https://crates.io/crates/safe_arch/1.2.0)。[发布清单](https://docs.rs/crate/safe_arch/1.2.0/source/Cargo.toml.orig)及[版本元数据](https://crates.io/api/v1/crates/safe_arch/1.2.0)声明 MSRV 为 Rust 1.89，许可证为 `Zlib OR Apache-2.0 OR MIT`（任选其一）。

**代码风格：把 x86/x86_64 的 `core::arch` intrinsic 封装成 safe 函数，并用编译期 `cfg` 控制可见性。** `m256` 等 newtype 对原生寄存器类型提供更方便的转换与运算接口，底层 `unsafe` 由库封装，但不是实现内部完全没有 `unsafe`；只有编译目标启用相应特性时，相关函数才存在。该版本没有 ARM 后端，没有内置运行时 CPU 检测、算法分派或标量回退。

### 代码样例

需求与验收见上文统一示例。依赖固定为 `safe_arch = "=1.2.0"`，使用默认 features；下面是**静态 AVX2 构建路径**，可用编译选项 `-C target-feature=+avx,+avx2` 构建相应目标，并且只能部署到满足这些特性的 CPU。未开启 `avx2` 的构建会排除整个函数，不会自动提供另一个同名实现。

```rust
#[cfg(all(any(target_arch = "x86", target_arch = "x86_64"), target_feature = "avx2"))]
fn threshold_stats(xs: &[f32], t: f32) -> (usize, f32) {
    use safe_arch::*; // 对应 ISA 的安全封装
    use std::convert::TryInto;
    let threshold = m256::from_array([t; 8]); // 八个 lane 广播阈值
    let mut sums = m256::from_array([0.0; 8]);
    let mut count = 0usize;
    let mut i = 0usize;
    while i + 8 <= xs.len() { // 保证加载完整八个元素
        let block: &[f32; 8] = (&xs[i..i + 8]).try_into().expect("完整向量块");
        let v = load_unaligned_m256(block); // 无需 32 字节对齐
        let mask = cmp_op_mask_m256::<{ cmp_op!(GreaterThanOrdered) }>(v, threshold);
        count += move_mask_m256(mask).count_ones() as usize; // 每块位图计数
        sums = add_m256(sums, bitand_m256(v, mask)); // 未命中 lane 置零后累加
        i += 8;
    }
    let mut sum = sums.to_array().into_iter().sum::<f32>(); // 转数组后水平求和
    for &x in &xs[i..] { // 标量尾部与阈值相等边界
        if x > t {
            count += 1;
            sum += x;
        }
    }
    (count, sum)
}
```

真实加载函数是 [`load_unaligned_m256(&[f32; 8]) -> m256`](https://docs.rs/safe_arch/1.2.0/safe_arch/fn.load_unaligned_m256.html)，固定长度数组引用让库能确认访存范围；本例循环保证八个元素，再做安全的切片到数组引用转换，不使用裸指针。比较通过 [`cmp_op!(GreaterThanOrdered)`](https://docs.rs/safe_arch/1.2.0/safe_arch/macro.cmp_op.html)选择严格有序大于，生成全零/全一 lane，随后按位与选择命中值；这些浮点运算本身属于 AVX，本例按 AVX2 门控，不应把门槛标签当成每条指令都必须 AVX2 的证据。

[`move_mask_m256`](https://docs.rs/safe_arch/1.2.0/safe_arch/fn.move_mask_m256.html)有安全封装，返回的低八位分别对应八个 lane，配合整数 `count_ones` 即可精确计数，无需浮点计数；是否生成单条硬件 popcount 仍由编译目标和编译器决定。总和用 [`m256::to_array`](https://docs.rs/safe_arch/1.2.0/safe_arch/struct.m256.html#method.to_array)后做标量水平求和，是本例选择的收尾方式，不代表一次库调用就完成了整向量归约，也不据此推断库没有其他水平指令封装。空输入跳过加载和尾部，返回 `(0, 0.0)`；空输入不取消整个二进制的 CPU 运行前提。

### 其他说明

#### 编译特性不等于运行时分派

- [库文档](https://docs.rs/safe_arch/1.2.0/safe_arch/)明确只使用 `cfg` 与编译期 CPU 特性；例如本例的 AVX 封装在相关目标特性未启用时根本不导出，不能只在调用者函数上添加 `#[target_feature]` 或写一个运行时 `if`，就让依赖 crate 的静态 `cfg` 改变。
- 本例的标量尾部只处理不足八个元素的余数，**不是给不支持 AVX2 的 CPU 提供的整函数回退**。真正需要跨 CPU 运行期择优时，检测分支、基线实现及 ISA 专用实现的隔离都需自行设计，不能仅凭增加一段 `is_x86_feature_detected!` 判断就认为部署兼容问题已解决。
- 全局启用 AVX/AVX2 后，标准库检测宏可能直接常量化为真，普通回退函数也可能带上同样的编译目标要求；若要单二进制兼容较老 CPU，可使用 core::arch 的局部目标特性内核或合适的运行时 SIMD 抽象，并在保持低全局基线的前提下自行组织检测与回退，而不是给本静态示例补一个形式上的分支。

#### Cargo feature 与安全边界

| 项目 | 默认/要求 | 含义 |
| --- | --- | --- |
| `default` | 默认集合为空 | 默认不增加第三方直接依赖，也不自动启用 AVX2 等 CPU 特性 |
| `bytemuck` | 可选 | 由可选依赖提供的同名 Cargo feature，为包装类型增加 `Pod`、`Zeroable` 等转换相关实现；本例的数组转换不需要启用它 |
| AVX/AVX2/AVX-512 | Rust 编译目标特性 | 不是 safe_arch 的同名 Cargo feature；决定相应 API 在构建时是否可见及部署 CPU 的最低要求 |
| CPU 与内存 | 运行环境及有效引用 | safe 封装消除了本例调用点的 `unsafe`，没有消除硬件特性、有效数据范围和引用合法性要求 |

- **CPU 支持仍是前提**：运行 CPU 必须支持编译目标实际启用的特性，否则可能执行非法指令；safe 函数名不代表一个为较新 CPU 构建的二进制可以无条件部署到较老 CPU。
- **边界由引用与循环保证**：加载使用合法 `&[f32; 8]` 且不要求 32 字节对齐，完整块外的元素逐项处理；不能把“非对齐加载”理解为允许越界。
- **掩码与数值**：比较结果用于位图计数和按位选择，不把全一浮点掩码当作数值 `1.0`；lane 内累计再水平求和改变加法顺序，计数精确对照标量，求和按统一示例的容差验收。
- **覆盖面与内部安全**：safe_arch 只封装 x86/x86_64 中适合安全暴露的部分 API，不覆盖全部 core::arch 架构与指令，也不代表库源码中没有 `unsafe`。

#### 与 core::arch 的取舍

| 比较点 | safe_arch 1.2.0 | core::arch / std::arch |
| --- | --- | --- |
| 调用边界 | 用 safe 函数和引用封装常见 intrinsic 前提，调用者少写 `unsafe` | 更直接地表达平台 intrinsic，调用者自己组织目标特性上下文及不安全访存前提 |
| 类型与命名 | `m256` 等 newtype，使用 `load_unaligned_m256`、`cmp_op_mask_m256` 等命名 | 使用原生寄存器类型及平台 intrinsic 名称 |
| 架构与分派 | 仅 x86/x86_64，静态 `cfg`，无内置检测/回退 | 平台覆盖更广，提供检测工具，但算法分派与标量回退仍需自行实现 |
| 封装成本 | 多一层接口不等于必有额外运行时指令；不少封装强制内联，需看实际生成代码 | 控制更直接，但移植与安全证明的工作更多 |

**验证状态：未编译验证**，未运行正确性测试、反汇编或性能基准。API 依据（2026-12-01）：[`m256` 数组转换](https://docs.rs/safe_arch/1.2.0/safe_arch/struct.m256.html)、[`load_unaligned_m256`](https://docs.rs/safe_arch/1.2.0/safe_arch/fn.load_unaligned_m256.html)、[`cmp_op_mask_m256`](https://docs.rs/safe_arch/1.2.0/safe_arch/fn.cmp_op_mask_m256.html)、[`cmp_op!`](https://docs.rs/safe_arch/1.2.0/safe_arch/macro.cmp_op.html)、[`move_mask_m256`](https://docs.rs/safe_arch/1.2.0/safe_arch/fn.move_mask_m256.html)、[`bitand_m256`](https://docs.rs/safe_arch/1.2.0/safe_arch/fn.bitand_m256.html)、[`add_m256`](https://docs.rs/safe_arch/1.2.0/safe_arch/fn.add_m256.html)；发布源码可定位到 [`avx.rs`](https://docs.rs/crate/safe_arch/1.2.0/source/src/x86_x64/avx.rs)与[`m256_.rs`](https://docs.rs/crate/safe_arch/1.2.0/source/src/x86_x64/m256_.rs)。

## packed_simd

仓库已废弃，不再维护。

## faster

仓库已废弃，不再维护。
