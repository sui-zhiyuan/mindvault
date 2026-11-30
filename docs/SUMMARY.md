# 目录

- [ARM / Kunpeng CPU 架构](arm-kunpeng/README.md)
  - [ARM SME 可扩展矩阵扩展](arm-kunpeng/arm-sme.md)
  - [矩阵 Tiling / Tailing / Tuning](arm-kunpeng/matrix-tiling-tune.md)
  - [Kunpeng 920B 硬件规格](arm-kunpeng/kunpeng-920b-specs.md)

- [Rust + ARM / Kunpeng 亲和](rust-kunpeng/README.md)
  - [鲲鹏 Rust 生态建设](rust-kunpeng/rust-kunpeng.md)
  - [Rust 上游社区活跃度（2026年7月）](rust-kunpeng/rust-july-2026-report.md)
  - [Rust 当前应用形式分析](rust-kunpeng/rust-application-patterns.md)
  - [Rust 社区主流 SIMD / 向量加速库分析](rust-kunpeng/rust-simd-libraries.md)
  - [Rust 编译器代码统计报告](rust-kunpeng/rust-loc-report.md)
  - [vLLM 与 SGLang：Rust 角色与 ARM 亲和性](rust-kunpeng/vllm_sglang_research.md)
  - [CubeSandbox Rust 技术栈分析](rust-kunpeng/cubesandbox-rust-analysis.md)
  - [AgentENV vs CubeSandbox 架构对比](rust-kunpeng/agentenv-cubesandbox-comparison.md)
  - [Daft Kunpeng 性能优化设计](rust-kunpeng/daft-kunpeng-perf-design-spec.md)
  - [Daft Kunpeng 总体设计需求分析](rust-kunpeng/daft-kunpeng-overall-design.md)
  - [Daft Kunpeng 设计描述：插件接入与 Lance 算子下推](rust-kunpeng/daft-kunpeng-design-descriptions.md)
  - [Pipeline UDF 算子清单](rust-kunpeng/daft-kunpeng-udf-inventory.md)
  - [Pipeline B：MinHash-LSH 模糊去重](rust-kunpeng/pipeline-b-minhash-lsh.md)
  - [Daft 项目最新动态](rust-kunpeng/daft-latest-developments.md)
  - [sched_ext 调度器全景分析](rust-kunpeng/scx-schedulers.md)
  - [Rust 生态 Kunpeng 亲和远期规划](rust-kunpeng/rust_kunpeng_planning_outline.md)

- [Triton-CPU + ARM 亲和](triton-cpu/README.md)
  - [Triton CPU 算子列表](triton-cpu/triton-cpu-ops.md)
  - [社区活跃度分析](triton-cpu/community-analysis.md)

- [工具与技巧](tools-and-tips/README.md)
  - [VS Code 使用技巧](tools-and-tips/vscode-tips.md)
  - [通用键盘快捷键映射](tools-and-tips/shortcut-mapping.md)
  - [AI Agent 向量知识库方案调研](tools-and-tips/agent-vector-kb.md)
  - [内存访问性能总结（Myth of RAM + cpumemory）](tools-and-tips/memory-access-summary.md)
  - [Linux top：内存列改造与输出解读](tools-and-tips/linux-top.md)
  - [dsh 在 pnpm 全局安装下启动失败](tools-and-tips/dsh-pnpm-global-store-startup-failure.md)
  - [JetBrains Bug 记录](tools-and-tips/jetbrains/README.md)
    - [PyCharm uv run → Ray 重建环境](tools-and-tips/jetbrains/pycharm-uv-run-ray-warning.md)
    - [PyCharm Workspace 子模块 No module](tools-and-tips/jetbrains/pycharm-workspace-submodule-no-module.md)

- [Ascend NPU 架构](ascend-npu/asc-devkit-arch-index.md)
  - [CANN 83RC1 在线文档索引](ascend-npu/hiascend-cann-83rc1-index.md)

- [安全 / 认证](security/README.md)
  - [Kerberos / GSSAPI 认证机制](security/kerberos-gssapi.md)

- [虚拟化](virtualization/README.md)
  - [硬件虚拟化：发展过程、多层方案与硬件能力依赖](virtualization/hardware-virtualization.md)
  - [虚拟化厂商、产品与沙箱全景](virtualization/vendors-and-sandboxes.md)

- [运维 / 集群协作](ops/README.md)
  - [高性能服务器多人 SSH 资源协作（numa-session）高层设计](ops/numa-ssh-multiuser-design.md)
  - [SSH Session / NUMA 占用协调工具设计（无守护进程变体）](ops/ssh-numa-slot-design.md)

- [探索性学习](learning/README.md)
  - [Transformer 架构学习路线](learning/transformer-learning-guide.md)
  - [de Bruijn 序列](learning/de-bruijn-sequence.md)
  - [类似 de Bruijn 序列的"专一"算法](learning/specialized-niche-algorithms.md)

- [LLM 与大模型](llm/README.md)
  - [Claude 模型档位：Fable / Opus / Sonnet / Haiku](llm/claude-model-tiers.md)

- [游戏设计](game-design/README.md)
  - [二战风格体素海战沙盒：技术分析与设计](game-design/ww2-naval-voxel-sandbox.md)
