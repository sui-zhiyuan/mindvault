> 日期：2026-12-14
> 来源：GitHub sgl-project/sglang issue / PR / release、官方博客、RFC 评论中的 Google Docs
> 待整理：SGLang Rust 重构进度分析（第一步：链接索引）

# SGLang Rust 重构：Roadmap / Plan 链接索引

仅记录链接与一句话说明，未整理分析内容。

## Roadmap 与发布计划

- [Development Roadmap (2026 Q2) #22949](https://github.com/sgl-project/sglang/issues/22949) — Q2 路线图；Rust migration 目标为逐步用 Rust 重写 scheduler、api server、prefix tree。
- [Development Roadmap (2026 Q4) #42473](https://github.com/sgl-project/sglang/issues/42473) — Q4 路线图；Rust migration 目标为完成 Rust frontend 兼容与性能验证、让 Rust prefix-tree 后端默认启用、继续 runtime 迁移。
- [SGLang 1.0 Release Tracker #50045](https://github.com/sgl-project/sglang/issues/50045) — 1.0 发布跟踪；含 Rust frontend server 的文档、未支持设置、CI 状态及 sgl-router 发布状态。
- [Release Roadmap（Google Slides）](https://docs.google.com/presentation/d/1Y71GY3DOzZwuAp2ytehW0rJ4uzOx276PMtgTORgD49c/edit) — RFC #23206 中引用的发布路线图幻灯片。

## RFC、架构与计划

- [[RFC] Sglang non-GPU process rust migration #23206](https://github.com/sgl-project/sglang/issues/23206) — Rust 非 GPU 进程迁移主 RFC；含 29 项工作清单、Phase 1 目标日期和架构设计。
- [Latest migration progress（Google Docs）](https://docs.google.com/document/d/1DtdHgPt0vOwMrmONPADy0kSpSi5FOoPfCYbCoM62peY/edit?tab=t.0) — RFC 评论中给出的 domain 与最新迁移进度文档。
- [Final Architecture Design Proposal（Google Slides）](https://docs.google.com/presentation/d/1_DJ_Fjq_tgMTmzWcmm5uacCi9RJGW_lwZGeXiecc6XY/edit) — RFC 评论中给出的最终架构设计提案。
- [[RFC] Native gRPC Server for SGLang in Rust #22558](https://github.com/sgl-project/sglang/issues/22558) — Rust 原生 gRPC 服务器 RFC；HTTP/gRPC 并存，含 5 阶段迁移计划。
- [[RFC] Complete migration to the shared api.v1 backend API #45816](https://github.com/sgl-project/sglang/issues/45816) — 将 sgl-processor、sgl-router 和 Rust server 统一到共享 api.v1.Generate 的迁移 RFC。
- [[RFC] SGLang renderer #40920](https://github.com/sgl-project/sglang/issues/40920) — SGLang renderer RFC，与 Rust chat rendering / sglang-processor 相关。
- [[Roadmap] Unified Hybrid Radix Cache Refactor #20415](https://github.com/sgl-project/sglang/issues/20415) — Unified Hybrid Radix Cache 重构路线图，Rust prefix-tree core 所在的上一级重构计划。
- [[Feature] Enhancing api.v1 gRPC control plane and operability #38075](https://github.com/sgl-project/sglang/issues/38075) — api.v1 gRPC 控制面与可运维性增强（open）。
- [[Feature] Complete sgl-router gateway loopback mode over sglang.api.v1 #55024](https://github.com/sgl-project/sglang/issues/55024) — sgl-router 经 sglang.api.v1 的 gateway loopback 模式（open）。

## 发布节点

- [SGLang v0.5.17](https://github.com/sgl-project/sglang/releases/tag/v0.5.17) — 首次支持 Rust frontend；release notes 含 Rust server 相关 PR 列表。
- [SGLang v0.5.21](https://github.com/sgl-project/sglang/releases/tag/v0.5.21) — Unified Radix Tree 的 Rust TreeCore 成为默认；release notes 含 Rust Server 进度。
- [SGLang v0.5.23](https://github.com/sgl-project/sglang/releases/tag/v0.5.23) — release notes 含较大篇幅 Rust Server 进展（endpoints、sglang-processor、gRPC 等）。
- [SGLang v1.0.0](https://github.com/sgl-project/sglang/releases/tag/v1.0.0) — Rust serving stack 以实验特性提供，sgl-router 0.1.0 取代 sgl-model-gateway，Rust frontend 接近覆盖全部 HTTP API。
- [Announcing SGLang v1.0](https://www.lmsys.org/blog/2026-12-04-sglang-v1/) — v1.0 官方博客；总结 sgl-router 与 Rust serving stack 状态。

## 关键 PR

- [#23360 Rust Migration Poc PR](https://github.com/sgl-project/sglang/pull/23360) — Rust 迁移 PoC。
- [#28688 Convert IPC dataclasses to msgspec.Struct with opt-in msgpack transport](https://github.com/sgl-project/sglang/pull/28688) — IPC 数据结构迁移及 msgpack 传输。
- [#29799 support rust sglang server](https://github.com/sgl-project/sglang/pull/29799) — 引入 Rust sglang server，替换 Python 前置路径。
- [#32014 create rust workspace](https://github.com/sgl-project/sglang/pull/32014) — 创建 Rust workspace。
- [#32256 init sglang rust server project](https://github.com/sgl-project/sglang/pull/32256) — 初始化 Rust server 项目。
- [#32872 add the rust server tokenizer, detokenizer, and egress modules](https://github.com/sgl-project/sglang/pull/32872) — 新增 tokenizer、detokenizer、egress 模块。
- [#35239 Rainj me/rust server refactor2](https://github.com/sgl-project/sglang/pull/35239) — Rust server 重构，后续多项 Rust 前端工作需基于此分支。
- [#39627 [Radix Cache] Sync Rust TreeCore and make it the default](https://github.com/sgl-project/sglang/pull/39627) — 同步 Rust TreeCore 并设为默认。
- [#46445 [Feat] KVShard: opt-in Rust tree backend with rotation-phase support](https://github.com/sgl-project/sglang/pull/46445) — KVShard 可选 Rust tree 后端。
- [#45449 [Feat] rust-server: Render, tokenize and serve chat through sglang-processor](https://github.com/sgl-project/sglang/pull/45449) — Rust server 的 chat 渲染、tokenize 与响应路径迁移到 sglang-processor。
- [#46291 [Feat] rust-server: multimodal (image) preprocessing through sglang-processor](https://github.com/sgl-project/sglang/pull/46291) — Rust server 通过 sglang-processor 做图像预处理。
- [#49735 [Feat] rust-server: Pause and continue generation, freeze_gc, ping and ready, and the frontend state](https://github.com/sgl-project/sglang/pull/49735) — Rust frontend 补齐 generation 控制与状态接口。
- [#50401 [Feat] rust-server: Serve HTTP/2 (h2c) beside HTTP/1.1 with --enable-http2](https://github.com/sgl-project/sglang/pull/50401) — Rust server 增加 HTTP/2 支持。
- [#50134 [Feat] rust: Add sglang-engine crate with typed config and process](https://github.com/sgl-project/sglang/pull/50134) — 新增离线 Engine API 对应的 sglang-engine crate。
- [#50076 [CI] sgl-router: Release the router image and PyPI wheel from router-v* tags](https://github.com/sgl-project/sglang/pull/50076) — sgl-router 的镜像与 PyPI wheel 发布流程。
- [#56737 [Feat] sglang-processor/sgl-router: Complete shared chat pipeline, regex verifier, and parity cleanup](https://github.com/sgl-project/sglang/pull/56737) — 共享 chat pipeline 与 parity cleanup（open）。
- [#52519 [Doc] rust-server: Document the experimental Rust frontend server and its unsupported settings](https://github.com/sgl-project/sglang/pull/52519) — Rust frontend 实验状态及不支持设置的文档（open）。

## 文档与持续跟踪

- [sgl-router REFERENCE](https://github.com/sgl-project/sglang/blob/main/sgl-router/REFERENCE.md) — sgl-router 行为参考，覆盖路由、服务发现与 KV 事件。
- [GitHub PR 搜索：rust-server](https://github.com/sgl-project/sglang/pulls?q=is%3Apr+rust-server) — 持续跟踪 rust-server 相关 PR。
- [GitHub issue 搜索：rust-server](https://github.com/sgl-project/sglang/issues?q=is%3Aissue+rust-server) — 持续跟踪 rust-server 相关 issue。
