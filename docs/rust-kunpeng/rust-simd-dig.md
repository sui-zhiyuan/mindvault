# Rust Simd 相关仓库对比

| 方案 | 跨平台支持 | 可用性（stable / 向量指令支持）| 安全性 (unsafe 代码) | 依赖仓库数量 | 其他 |
| --- | --- | --- | --- | --- | --- |
| 新仓库（portal-simd） | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🟢SVE / 🟢SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：根据执行效率自动选择 NEON/SVE，AVX 指令支持待定 | 🟢 必须全 safe 实现 | 0（目前） | - |
| core::arch / std::arch | 🔴 需按平台分别编写 | 🟢NEON / 🟡SVE / 🟡SVE2<br>🟢SSE / 🟢AVX2 / 🟢AVX-512<br>备注：SVE/SVE2 需 nightly；AVX-512 自 Rust 1.89，FP16 自 1.94 | 🔴 必须 unsafe | 0 | - |
| std::simd | 🟢 一套代码覆盖 arm/x86 | 🔴 需要 nightly | 🟢 常用操作 safe | 0 | - |
| wide | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🔴SVE / 🔴SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：AVX2/AVX-512 需显式启用编译目标特性；无 SVE 后端 | 🟢 常用操作 safe | 2 | - |
| pulp | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🟡SVE / 🟡SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：SVE/SVE2 仅底层接口，无向量后端；AVX2 需 V3 组合，AVX-512 需 x86-v4 | 🟢 分派接口 safe | 8 | - |
| fearless_simd | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🔴SVE / 🔴SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：MSRV 1.89；AVX2 按 v3 特性组合，AVX-512 仅 Ice Lake level 指令；无 SVE 后端 | 🟢 调用无需 unsafe | 0 | - |
| multiversion | 🟢 一套代码覆盖 arm/x86 | - | 🟢 安全函数安全分派 | 1 | - |
| simdeez | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🔴SVE / 🔴SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：AVX2 运行时分派还需 FMA；AVX-512 需 F/BW/DQ 子集组合；无 SVE 后端 | 🟢 调用无需 unsafe | 2 | - |
| macerator | 🟢 一套代码覆盖 arm/x86 | 🟢NEON / 🔴SVE / 🔴SVE2<br>🟡SSE / 🟡AVX2 / 🟡AVX-512<br>备注：x86 仅 v2/v3/v4 特性组合；可选 x86 FP16/LoongArch 后端需 nightly；无 SVE 后端 | 🟢 分派接口 safe | 6 | - |
| safe_arch | 🔴 仅 x86 | 🔴NEON / 🔴SVE / 🔴SVE2<br>🟢SSE / 🟡AVX2 / 🟡AVX-512<br>备注：MSRV 1.89；AVX2/AVX-512 需显式启用编译目标特性；无 ARM 后端 | 🟢 调用无需 unsafe | 0 | - |
| packed_simd | 🟢 一套代码覆盖 arm/x86 | 🔴 需要 nightly | 🟢 常用操作 safe | 2 | 已归档 |
| faster | 🟢 一套代码覆盖 arm/x86 | 🔴 需要 nightly | 🟢 迭代接口 safe | 2 | 长期不活跃（2021-03 末次发版） |


## core::arch std::arch



## std::simd

## wide

## pulp

## fearless_simd

## multiversion

## simdeez

## macerator

## safe_arch

## packed_simd

## faster
