> 日期：2026-12-01
> 来源：与 DSH 的问答 session（Firecracker 仓库 /home/suine/projects/firecracker；表内链接相对该仓库）
> 待整理：可并入 docs/virtualization/ 或 docs/rust-kunpeng/

| 编号 | 优化点 | 能否在 Firecracker 实现 | 落点 / 做法 | 关键约束 | 估计优化量（估，需实测） | 是否 Kunpeng/ARM 专属 | 红绿灯 |
|---|---|---|---|---|---|---|---|
| 8 | 启动预扩 fd 表（PR #47） | ✅ 已实现 | `resize_fdtable`（[main.rs:484](src/firecracker/src/main.rs#L484-L522)，调用点 [346](src/firecracker/src/main.rs#L346)） | jailer 默认 2048，对 32 vCPU 足够 | 0（已实现；避免 30~70ms 尾延迟） | 否（通用） | 🔴 都有效 |
| 6 | 中间态跳过落盘（PR #47） | ✅ 已实现 | `sync_snapshot_files` 开关（[snapshot.rs:49](src/vmm/src/vmm_config/snapshot.rs#L49-L52)，默认 true） | 快照无中间态持久化结构 | 0（已有开关） | 否（通用） | 🔴 都有效 |
| 1 | 缓存热元数据并去重（PR #47） | 🟢 可实现 | 启动时 cache 拓扑读两遍（[mod.rs:136](src/vmm/src/arch/aarch64/mod.rs#L136)、[fdt.rs:129](src/vmm/src/arch/aarch64/fdt.rs#L129-L131)）；解析一次后传给 `override_clidr` 与 `create_fdt` | 启动期无失效需求，只需去重 | 启动延迟 −0.5%~2%；sysfs 打开次数 −50% | 是（ARM 路径；x86 无 cache/CLIDR/FDT 路径） | 🟢 仅 ARM 有效 |
| 16 | LSE 替换 LL/SC 原子 | 🟢 可实现 | 构建未设 `-C target-feature`；可加 `+lse` 或依赖 outline-atomics | Kunpeng 920 支持 ARMv8.1 LSE，但会失去 ARMv8.0 兼容；静态 musl 下 std 默认行为未确认；热点主要是 Arc 计数与 metrics | 原子密集段 +1%~5%；单 VM 低并发可能 ≈0 | 是（ARMv8.1+ LSE；x86 原子模型不同） | 🟢 仅 ARM 有效 |
| 17 | prefetch 优化访存 | 🟢 可实现 | 无 `_prefetch`；候选点：virtio 描述符读取、net rx/tx、内核加载循环、快照恢复 memcpy | 收益不确定；错误预取可能负收益 | ±0~3% | 是（ARM 实现；x86 需改写为 `_mm_prefetch`） | 🟢 仅 ARM 有效 |
| 10 | NUMA 绑定 guest 内存 | 🟢 可实现 | 外部 jailer `--cgroup cpuset.mems=N`；内部 mmap 后 `mbind(MPOL_BIND)`（[memory.rs](src/vmm/src/vstate/memory.rs)） | 无 NUMA 代码；页面落点由首次触碰决定；hugetlb 分配同样受 mempolicy；恢复时需重新绑定 | 内存密集负载带宽 +5%~20%；启动延迟 ≈0 | 否（通用，Kunpeng 多 NUMA 收益更大） | 🟡 Kunpeng 效果好 |
| 11 | vCPU 与 worker 线程亲和 | 🟢 可实现 | [vcpu.rs:190](src/vmm/src/vstate/vcpu.rs#L190-L202) 线程启动时 `sched_setaffinity`；或外部 cgroup cpuset 绑整进程 | 无亲和代码；vCPU↔pCPU 需与 guest topology 对齐；worker/vhost 线程同样要绑；恢复后需重绑 | p99 抖动 −5%~15%；吞吐 +0~5% | 否（通用，Kunpeng 多 NUMA 收益更大） | 🟡 Kunpeng 效果好 |
| 3 | 探针与后置工作并发（PR #47） | 🟢 可实现 | 仅「内核加载 [builder.rs:220](src/vmm/src/builder.rs#L220)」与「设备构建 [builder.rs:244](src/vmm/src/builder.rs#L244)」可重叠 | vCPU→GIC、FDT→设备、vCPU→start 为硬顺序 | 启动延迟 −1%~5% | 否（通用） | 🔴 都有效 |
| 12 | 虚拟网卡（tap）池化 | 🟢 可实现 | 外部预建 tap，FC 通过 `host_dev_name` 附着：`open(/dev/net/tun)` + `TUNSETIFF`（[tap.rs:124](src/vmm/src/devices/virtio/net/tap.rs#L124-L147)） | 建 tap 需 CAP_NET_ADMIN；非特权 jailed 部署必须外部建；命名与生命周期由池管理 | 创建延迟 −1~5 ms/VM | 否（通用） | 🔴 都有效 |
| 13 | cgroup 预创建 | 🟢 可实现 | cgroup v2 且无 `--cgroup` 时，`--parent-cgroup` 直接加入预建 leaf（[env.rs:232](src/jailer/src/env.rs#L232-L245)） | 传了 `--cgroup` 就自建 leaf；limit 需预先写好；v1 无此路径 | 创建延迟 −0.5~2 ms/VM | 否（通用） | 🔴 都有效 |
| 15 | hugepage 预留与 memfd 复用 | 🟡 部分可实现 | hugepage 预留：外部 `nr_hugepages` 或 hugetlbfs（[memory.rs:44](src/vmm/src/vstate/memory.rs#L44)、[303](src/vmm/src/vstate/memory.rs#L303)）；memfd 复用无接口（[memory.rs:1398](src/vmm/src/vstate/memory.rs#L1398-L1413)） | memfd 复用需新增 API 与所有权语义 | 大页负载吞吐 +5%~15%；启动延迟 ≈0 | 否（通用，Kunpeng TLB 收益更大） | 🟡 Kunpeng 效果好 |
| 14 | chroot 骨架与二进制复用 | 🟡 部分可实现 | 目录骨架可预建（排除 binary、cache、midr）；二进制必须复制 | 拒绝 `nlink>1`（[env.rs:497](src/jailer/src/env.rs#L497-L523)）；cache/midr 用 `create_new`（[env.rs:145](src/jailer/src/env.rs#L145-L153)、[616](src/jailer/src/env.rs#L616)、[641](src/jailer/src/env.rs#L641)）会 EEXIST；reflink 为需安全评审的候选 | 创建延迟 −0.1~1 ms/VM；二进制复制 O(binary_size) 不可省 | 否（通用） | 🔴 都有效 |
| 2 | 结构体 DeepCopy 替代 JSON 往返（PR #47） | 🔴 不适用 | Firecracker 无全量序列化深拷贝；API 每请求一次小 payload `from_slice` | — | 0 | 否（通用，但不适用） | — 不适用 |
| 4 | proto.Clone 替代 JSON 脱敏（PR #47） | 🔴 不适用 | 无请求体脱敏日志 | — | 0 | 否（通用，但不适用） | — 不适用 |
| 5 | 复用主 vsock 连接（PR #47） | 🔴 不适用 | API 为服务端；vsock 是设备；UFFD/UDS 连接一次性 | — | 0 | 否（通用，但不适用） | — 不适用 |
| 7 | 直接读 cgroup stat 文件（PR #47） | 🔴 不适用 | cache 信息已直接读 sysfs，不经 libcontainer | — | 0 | 否（通用，但不适用） | — 不适用 |
| 9 | bbolt map freelist（PR #47） | 🔴 不适用 | 无事务型存储，无锁内线性扫描的同构热点 | — | 0 | 否（通用，但不适用） | — 不适用 |
| 18 | NEON SIMD | 🔴 不适用 | 无显式 SIMD；标准 memcpy 已由 libc 用 NEON 优化 | 仅 virtio-net checksum、vsock 小包拷贝等少量候选；Kunpeng 920 无 SVE；收益证据不足 | ≈0 | 是（NEON；x86 需 SSE/AVX 另写） | — 不适用 |
