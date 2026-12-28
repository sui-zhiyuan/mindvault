# SGLang 架构与执行链路：从一次聊天请求理解推理服务

> 更新：2026-12-14  
> 版本基准：SGLang v1.0.0；补充截至访问日的官方文档与 main 分支资料。

## 版本与适用范围

- [用户确认前提] 面向尚不了解 SGLang 的读者，目标是快速建立整体架构、启动过程和请求执行过程的认知；中文说明，Rust 迁移仅占架构现状的一部分。
- [材料明确记载：S1、S2] v1.0.0 已发布，整合 v0.5 系列能力，并开始明确兼容与升级规则；**“版本到 1.0”不表示所有子系统都稳定或默认启用**。
- [材料明确记载：S1、S3、S5] 以下主链路以**自回归文本生成、默认 Python HTTP 前端、Prefill/Decode 同一引擎**为基线；Rust frontend、集群路由、PD 分离均单独标明，不能把各部署路径串成一条必经流水线。
- [材料明确记载：S1、S2] SGLang 还覆盖视觉语言模型和扩散模型；这里的“逐 token 生成”链路不应直接套到图像/视频扩散去噪流程。
- [待核实] 官方在线文档与 main 持续变化，并非 v1.0.0 的冻结快照；引用它们时明确标为“当前文档/main”。未锁定 main 的统一 commit，也未在本机运行 GPU 示例，不声称完成部署验证或性能实测。

标注口径：`[用户确认前提]` 是已给定的需求；`[材料明确记载：S编号]` 是可在末尾对应来源追溯的事实；`[目标或预估]` 是建议、示意或环境假设；`[待核实]` 是尚未验证的结论或具体环境结果。图中的方框是职责，不自动代表独立进程。

## 1. 一页速览

### SGLang 是什么

[材料明确记载：S1、S2] **SGLang 是把模型权重变成低延迟、高吞吐推理服务的开源框架，而不是一个模型。** 应用提供消息，SGLang 负责协议接入、输入处理、排队组批、调用模型、管理缓存和返回输出；用户不必在应用里手写逐 token 的推理循环。

[材料明确记载：S22] 早期 SGLang 同时包含编排复杂 LLM 程序的前端语言和推理运行时，RadixAttention 是其代表性机制。**历史上的“frontend language”是应用编排接口，不等于正在迁移的“Rust HTTP frontend”。** 接入 OpenAI 兼容 API 不要求先学习这套前端语言。

### 先记住四件事

| 认知 | 白话理解 | 事实依据 |
|---|---|---|
| Prefill 与 Decode 是两种工作 | 先读题，再逐步作答；前者处理输入，后者反复生成后续 token | [材料明确记载：S18、S4] |
| Scheduler 决定谁一起算 | 不是收到一个 HTTP 请求就立即独占 GPU；要按预算形成 batch | [材料明确记载：S3、S24] |
| KV Cache 留下已经算过的状态 | 后续生成复用注意力的 K/V，不必把历史全部重算 | [材料明确记载：S13、S22] |
| Radix Cache 找到可以共享的前缀 | 相同 token 前缀的 KV 可以跨请求复用，减少重复 Prefill | [材料明确记载：S13、S22] |

### 解决什么问题，靠什么设计

| 问题 | 核心设计 | 不应误解为 |
|---|---|---|
| 并发请求长短不同，GPU 容易空等 | continuous batching：在生成过程中持续调整批次成员 | 所有请求必须等最慢的请求生成完才换批；[材料明确记载：S3、S24] |
| 多轮对话、Agent、RAG 常重复长前缀 | RadixAttention / prefix cache：复用已经计算的前缀 KV | 缓存整段答案、按语义相似度直接复用；[材料明确记载：S13、S22] |
| 长输入占用一次前向太久 | chunked prefill：把未处理输入分块执行 | 砍掉长输入，或所有模型都默认同一块大小；[材料明确记载：S17、S21] |
| 频繁发射小 kernel 有 CPU 开销 | CUDA graph：捕获并重放适合的 GPU 工作图 | 缓存推理结果；[材料明确记载：S20] |
| 单 GPU 装不下或吞吐不够 | TP、DP、EP、PP 和 PD 分离，分别切张量、复制模型、切专家、切层、切阶段 | 多卡部署只有一种“并行”；[材料明确记载：S15—S18] |

[目标或预估] 最小心智模型可以压缩成一句话：**前端把消息变成 token，调度器把 token 请求变成批次，模型执行器把批次变成下一 token，输出端再把 token 变成文字；缓存让已经做过的工作不白做。**

## 2. 组件架构总览

### 2.1 组件图

[材料明确记载：S3—S9、S13] 下图按已存在的组件职责抽象；实线是基线路径，虚线是可选路径、控制信息或缓存扩展，不表示这些特性默认全部开启。

```mermaid
flowchart TB
    Client["客户端 / SDK / Agent<br/>messages 或 prompt"]
    Router["可选：sgl-router（Rust）<br/>选择引擎、负载与前缀感知、PD 配对"]
    Client --> Router
    Client -->|也可直接访问单引擎| API
    Client -.->|选择 Rust frontend 时| RF
    Router --> API
    Router -.->|同样可连接 Rust 前端引擎| RF

    subgraph PY["默认 Python 前端路径"]
        API["API Server<br/>HTTP、校验、Chat 模板、响应封装"]
        TOK["TokenizerManager + Tokenizer<br/>输入预处理、文本转 token IDs、请求状态"]
        DET["DetokenizerManager<br/>输出 token IDs 增量转文字"]
        API --> TOK
        DET -->|文字与元信息| TOK
        TOK -->|异步输出| API
    end

    subgraph RUST["可选 Rust frontend：v1.0 实验性、默认关闭"]
        RF["sglang-server<br/>API / Tokenizer / Detokenizer / Egress"]
        PROC["sglang-processor<br/>支持模型的 Chat 渲染与多模态预处理"]
        RF --- PROC
    end

    subgraph ENGINE["SRT 后端：一个引擎可包含多个 rank"]
        SCH["Scheduler（Python）<br/>等待队列、缓存匹配、组批、完成与回收"]
        MW["Model Worker / TpModelWorker<br/>组织 ForwardBatch、调用 ModelRunner"]
        RUN["ModelRunner + 模型层<br/>Prefill / Decode 前向计算"]
        SAMPLE["采样<br/>logits → 下一 token ID"]
        RADIX["Radix / Unified Radix Cache<br/>前缀索引、锁、驱逐等元数据"]
        KV["设备 KV Cache Pool<br/>实际 K/V 张量与槽位映射"]
        KERNEL["Attention / GEMM / MoE 等 kernel<br/>C++ / CUDA / Triton / 厂商库"]
        COMM["分布式通信<br/>TP 集合通信 / EP 派发 / PP 点对点"]
        PEER["同引擎的其他 GPU / rank"]
        SCH --> MW --> RUN --> SAMPLE
        SAMPLE -->|token IDs 与结果| SCH
        SCH <--> RADIX
        RADIX -.->|索引到槽位，不存整份张量在树里| KV
        RUN <--> KV
        RUN --> KERNEL
        RUN <--> COMM
        COMM <--> PEER
    end

    TOK -->|Python 基线：ZMQ IPC| SCH
    SCH -->|输出 token IDs| DET
    RF -.->|嵌入 scheduler 进程的 Rust 线程 / 通道| SCH
    SCH -.->|Rust 输出通道| RF
    API -->|HTTP / SSE| Client
    RF -.->|HTTP / SSE| Client
    RADIX -.->|配置发布后：KV 事件元数据，不是 KV 张量| Router

    HOST["可选 HiCache L2<br/>实例私有的主机内存"]
    STORE["可选 HiCache L3<br/>存储后端；是否共享取决于配置"]
    KV -.->|分层备份与加载| HOST
    HOST -.-> STORE
```

1. [材料明确记载：S3、S8] 客户端可以直接访问一台模型服务，也可以先经过 sgl-router；Router 选择的是**引擎实例**，Scheduler 选择的是**该引擎下一轮计算的请求批次**。
2. [材料明确记载：S3、S4] 默认 Python 路径中，前端完成输入处理后把 token 请求交给 Scheduler，后者调用 Model Worker / ModelRunner，而不是把 HTTP JSON 直接交给 GPU。
3. [材料明确记载：S4、S25] 前向输出先形成 logits，再由采样得到 token ID，反分词负责把 ID 转成文字，两者不是同一项工作，也不各自必然占一个独立进程。
4. [材料明确记载：S7、S13] Radix Cache 是查找和维护可复用状态的索引机制，KV Pool 才保存计算所用的实际张量；HiCache 可以扩展存储层次，但不是每个请求都必须经过 CPU 和远端存储。
5. [材料明确记载：S1、S5] Rust frontend 是对 Python 前置接入/分词/反分词路径的替换方案，**并不替换仍然存在的 Python Scheduler 和模型执行框架**。

### 2.2 组件职责与边界

| 层次 / 组件 | 输入 → 输出 | 职责与边界 | 依据 |
|---|---|---|---|
| 客户端 / SDK | 用户消息 → HTTP 请求 | 选择模型、携带历史、设置生成参数；可以使用 OpenAI SDK 或 curl | [材料明确记载：S10、S11] |
| sgl-router | 一个请求 → 被选中的引擎或 PD 引擎对 | 结合负载、KV 前缀匹配或会话亲和进行路由；可选，不是模型层中的 MoE router | [材料明确记载：S8] |
| API Server | 外部协议 → 引擎请求；输出 → JSON/SSE | 默认 Python HTTP 实现在 FastAPI；处理路由、校验、鉴权与接口适配 | [材料明确记载：S6] |
| Chat 模板 / Renderer | `messages`、角色、工具描述 → 模型要求的提示表示 | 例如插入角色边界和生成起始标记；模板与模型匹配，不能只把消息内容拼接 | [材料明确记载：S10、S28] |
| TokenizerManager / Tokenizer | 提示文本 → token IDs | 分词、输入准备及请求生命周期管理；已经提供合法 IDs 的路径不必重复分词 | [材料明确记载：S3、S8] |
| Scheduler | token 请求队列 → ScheduleBatch | 结合缓存命中、KV 容量和调度预算决定下一轮工作；跟踪请求何时继续、完成或退出 | [材料明确记载：S3、S24] |
| Model Worker / ModelRunner | ScheduleBatch → ForwardBatch → 前向结果 | Worker 桥接调度和执行，Runner 执行模型；`ForwardBatch` 主要携带底层张量数据 | [材料明确记载：S4、S24] |
| Sampling | logits、采样/约束参数 → 下一 token IDs | 普通生成中在 Worker/Runner 路径调用；不是 HTTP 前端“猜下一个词” | [材料明确记载：S4] |
| DetokenizerManager | 输出 IDs → 增量字符串 | 维护增量解码状态、处理特殊 token 和停止串裁剪，再把结果交回前端 | [材料明确记载：S25] |
| KV Pool / 分配器 | token 位置与槽位 → K/V 张量读写 | 管实际内存容量、请求到槽位映射；模型权重与 KV 是不同的内存项目 | [材料明确记载：S4、S24、S13] |
| Radix / Unified Radix Cache | 请求前缀 → 可复用前缀与资源引用 | 管匹配、插入、锁定和驱逐；Unified Cache 还面对 Full、SWA、Mamba 等不同状态组件 | [材料明确记载：S7] |
| 分布式通信 | 张量/元信息 → 其他 rank 的一致执行 | NVIDIA 路径包括 NCCL/自定义 collective；EP 有派发/合并，PP 有阶段间 P2P | [材料明确记载：S16、S17、S29] |

### 2.3 默认 Python 进程布局与 Rust 替代布局

- [材料明确记载：S3、S6] **默认、单 tokenizer 的 Python HTTP 服务**：HTTP Server、Engine 与 TokenizerManager 在主进程；Scheduler 和 DetokenizerManager 使用子进程，前后端通过 ZMQ IPC 通信。多 tokenizer、多 rank 和多节点会改变进程数量，因此不能把“三个职责”固定理解为“所有部署都是三个进程”。
- [材料明确记载：S4] `TpModelWorker` 与 `ModelRunner` 是模型执行对象/职责层次，Worker 会构造 Runner 并调用其前向与采样；不要从名字再推导一个必然独立的“Model Worker 守护进程”。
- [材料明确记载：S5] **启用 Rust frontend 时**，API、TokenizerManager、Tokenizer、Detokenizer 等由嵌入 Scheduler 进程的 Rust 线程承担，通过通道与 Python 调度侧交接；不能继续用 Python 基线的“独立 Detokenizer 子进程 + ZMQ”解释这条替代路径。

### 2.4 网关、前端、模型中的 Router 不是同一个东西

- [材料明确记载：S8、S16] **sgl-router**决定请求去哪台模型引擎；**MoE Top-K Router**决定模型某一层的 token 使用哪些专家。前者是服务路由，后者是神经网络计算的一部分。
- [材料明确记载：S1、S2] v1.0.0 的 sgl-router 0.1.0 已取代并移除旧 `sgl-model-gateway`，但当时仍不支持旧网关的部分能力，包括 **TLS 终止和限流**；不能把旧网关功能清单全部复制给新 router。
- [材料明确记载：S8、S9] Router 不一定只是透明转发器：对支持且能保持语义一致的请求，可以做模板渲染、分词和 OpenAI 接口转换并向引擎发送 IDs；不适用的请求交给引擎自己的路径处理。此时“渲染/分词”的位置前移，而不是无条件做两遍。

## 3. 一次请求的执行时序

### 3.1 默认文本 Chat 请求时序图

[材料明确记载：S3、S4、S10、S13、S24、S25] 下图是未启用投机解码、未做 PD 分离的职责时序；为突出因果关系，把可重叠的 CPU/GPU 工作画成逻辑先后，不代表实际实现逐项阻塞执行。可选 Router 在此只表示入口转发；若它已经渲染并转发 IDs，前端对应步骤会被前移或跳过。

```mermaid
sequenceDiagram
    autonumber
    actor C as 客户端
    participant G as 可选 sgl-router
    participant A as API / Chat 处理
    participant T as TokenizerManager
    participant S as Scheduler
    participant K as Radix Cache / KV Pool
    participant W as Model Worker / GPU
    participant D as DetokenizerManager

    C->>G: POST /v1/chat/completions，stream=true
    G->>A: 选择引擎并转发（直连时省略 G）
    A->>A: 校验参数；用模型 Chat 模板渲染 messages
    A->>T: 标准化后的生成请求
    T->>T: 分词，得到 input_ids
    T->>S: token IDs、生成参数、请求标识
    S->>K: 匹配可复用前缀，检查 / 分配 KV 资源
    K-->>S: 命中长度、可用缓存引用与槽位
    S->>S: 入队并按预算形成 Prefill 批次

    loop 未命中的输入尚未处理完，可分为多个 chunk
        S->>W: Prefill / Extend：处理这一批输入 token
        W->>K: 写入对应位置的 KV；读取命中的前缀 KV
        alt 到达该请求的最后一个输入块
            W->>W: 最终位置的 logits → 首 token 采样
            W-->>S: 第一个输出 token ID 与结果
        else 输入还未处理完
            W-->>S: 本块完成，安排后续 chunk
        end
    end

    Note over S,W: 采样属于 Worker / Runner 路径，不是另一台采样服务器
    S->>D: 输出 token IDs 与结束状态
    D-->>T: 增量文字
    T-->>A: 本次可返回的输出
    A-->>G: SSE delta
    G-->>C: 首批文字，可早于整段生成结束

    loop 未到 EOS / stop / 长度上限 / 取消
        S->>S: 更新 Decode 批次；移除完成请求并接纳后续工作
        S->>W: Decode：处理上一输出 token
        W->>K: 读取历史 KV，追加本轮输入位置的 KV
        W->>W: 前向得到 logits，采样下一 token
        W-->>S: 下一 token ID 与结果
        S->>D: 输出 IDs / 元信息
        D-->>T: 增量文字
        T-->>A: 本次输出
        A-->>G: SSE delta
        G-->>C: 逐步返回文字
    end

    S->>K: 完成清理：保留可缓存状态，解除引用并回收不可保留资源
    S->>D: 最终状态
    D-->>T: 最终文字 / 元信息
    T-->>A: 完成通知
    A-->>G: 最终事件 / 结束标记
    G-->>C: 流结束
```

1. [材料明确记载：S10、S28] 模型吃的是 token IDs，而不是带角色的消息 JSON，所以 Chat 请求先经过模板渲染和分词；模板不仅是排版，也决定了模型看到的控制标记。
2. [材料明确记载：S13、S24] 调度侧先查找已经存在的前缀 KV，再为新计算安排资源；缓存命中减少的是重复输入计算，不会直接替请求生成答案。
3. [材料明确记载：S4、S18] 普通生成在最后一块 Prefill 后得到用于采样首 token 的 logits，之后 Decode 每轮处理上一输出 token 并预测下一个；首 token 不是必须再执行一次完整 Decode 才出现。
4. [材料明确记载：S4、S25] 输出 ID 经过增量反分词才成为可显示文字，前端可以边生成边返回，因此一个 SSE chunk 不应理解成必然正好一个 token 或一个汉字。
5. [材料明确记载：S3、S24、S25] 请求结束后要释放请求状态和资源引用，但可复用 KV 可以留在缓存；**“结束一个请求”不等于“立即清空其所有 KV”。**

### 3.2 请求处理的八步检查表

| 步骤 | 主要负责方 | 实际发生的事 | 依据 |
|---|---|---|---|
| 1. 接入 | API / 可选 Router | 接收协议请求，执行相应校验和路由；非法请求不应进入正常计算链路 | [材料明确记载：S1、S6、S8] |
| 2. 渲染 | Chat 处理 / Renderer | 将 messages、角色和工具等转换为模型要求的提示表示 | [材料明确记载：S10、S28] |
| 3. 编码 | TokenizerManager / Tokenizer | 文本转 IDs；提供 IDs 的路径可以省去这一步的重复编码 | [材料明确记载：S3、S8] |
| 4. 等待与资源准备 | Scheduler + Cache | 匹配前缀，处理 KV 容量和请求预算，决定何时接纳 | [材料明确记载：S13、S24] |
| 5. Prefill | Worker / Runner | 计算未命中的输入部分，可以按 chunk 执行；使用命中前缀的 KV | [材料明确记载：S13、S17、S21] |
| 6. 首 token 与首包 | Worker → Detokenizer → API | logits 经采样得到 ID，增量解码并封装为响应事件 | [材料明确记载：S4、S10、S25] |
| 7. Decode 循环 | Scheduler + Worker | 调整批次成员；每轮读取历史 KV、处理新输入位置、采样下一 token | [材料明确记载：S3、S4、S24] |
| 8. 结束与回收 | Scheduler + 输出端 | 满足结束条件后终止流，清理状态，保留允许复用的缓存并回收其余资源 | [材料明确记载：S24、S25] |

### 3.3 一个前缀复用例子

[目标或预估] 假设 A、B 两次请求开头完全一样，均为“系统提示 + 同一篇长文”，末尾分别提问“总结观点”和“列出证据”。A 先完成共同前缀的计算并使缓存可复用；B 到达时若对应 KV 仍然有效且可用，就能复用共同前缀，只为未命中的后缀继续做 Prefill。

[材料明确记载：S13、S21] 匹配依赖 token 前缀及缓存的适用边界，不是“这两段话意思差不多”；页粒度、资源回收和缓存所在层级也影响可复用长度。**前缀命中不意味着 TTFT 为零，更不意味着后面的答案不用计算。**

## 4. 启动阶段与服务阶段

### 4.1 启动阶段：先建好一台可执行模型的服务

| 步骤 | 核心动作 | 为什么不能省略 | 依据 |
|---|---|---|---|
| 1. 解析配置 | 读取模型、设备、dtype、并行拓扑、缓存和服务参数；检查配置兼容性 | 不能默认忽略不支持的设置；v1.0 已将若干过去的警告改成报错 | [材料明确记载：S1、S3] |
| 2. 准备前后端与通信 | 创建相关进程/线程、IPC 和 rank 拓扑；需要时建立分布式通信组 | 前端、调度和各 GPU rank 必须知道如何交接 | [材料明确记载：S3、S5、S29] |
| 3. 载入模型和输入配置 | 创建 Worker/Runner、载入权重，初始化 tokenizer、模板及适用的 processor | 模型权重、tokenizer、模板必须配套 | [材料明确记载：S3、S4、S28] |
| 4. 准备缓存和执行后端 | 预算并分配 KV / 请求池，初始化相应缓存与 Attention 后端 | 没有可用 KV 容量就不能无限接入并发；后端有硬件与模型约束 | [材料明确记载：S4、S7、S21、S24] |
| 5. 编译、预热与图捕获 | 触发需要的 JIT，执行适用的 warmup 与 CUDA graph capture | 首次启动可能较慢，不能把“正在下载/编译”当作正常请求耗时 | [材料明确记载：S4、S6、S12、S20] |
| 6. 就绪与注册 | 完成启动检查，服务进入 ready；若使用 Router，还要注册并等待其 readiness | 端口能连接不等于模型已准备好；Router 还需知道有哪些引擎 | [材料明确记载：S5、S8、S11] |

[材料明确记载：S3—S6] 上表是生命周期中的依赖关系，**不是保证所有配置都遵循的逐行源码调用顺序**：模型下载、权重加载、池初始化、后端准备与 warmup 在不同后端和并行配置中可能有更细的安排。

### 4.2 服务阶段：复用已经启动的执行环境

- [材料明确记载：S3、S4] 一次请求通常复用已加载的权重、执行后端和缓存池，不是每问一个问题就启动一套模型或重新加载全部权重。
- [材料明确记载：S3、S24] 调度侧反复执行“接收请求 → 选择批次 → 执行 → 处理结果”的循环，并在循环中管理等待、运行和完成状态。
- [材料明确记载：S17、S19] 为降低 CPU/GPU 空等，存在重叠调度、异步通信等路径；因此概念时序图中的相邻步骤在物理时间上可以交叠。
- [目标或预估] 排障时先区分：启动卡住看下载、依赖、编译、显存和通信初始化；首包慢看输入处理、排队、缓存和 Prefill；生成中卡顿看 Decode、通信与输出链路。具体瓶颈必须测量，不能仅凭某组件使用 Python 就下结论。

## 5. 并行与部署路径

### 5.1 各种“并行”究竟切什么

| 方式 | 切分对象 | 请求怎样执行 | 主要代价 / 注意点 | 依据 |
|---|---|---|---|---|
| TP：Tensor Parallelism | 同一层的大张量计算与权重分片 | 同一个请求由多个 rank 协同完成 | 层间/层内需要集合通信；并非每张卡独立回答一次 | [材料明确记载：S15、S29] |
| DP：Data Parallelism | 整份模型的多个副本 | 不同副本处理不同请求或批次 | 每个副本有独立状态/缓存，路由要兼顾负载与缓存局部性 | [材料明确记载：S8、S15] |
| DPA：Attention DP | Attention 部分的数据并行组 | 不同组处理各自 token/请求，FFN 等部分采用相应并行布局 | 不等于复制整模型的普通 DP；经常与 MoE 的 EP 配合，但不要求一定启用 EP | [材料明确记载：S15] |
| EP：Expert Parallelism | MoE 的专家权重 | token 按专家选择被派发、计算再合并 | 常有 all-to-all；可用 DeepEP 等通信后端，实际支持依模型/拓扑/后端而定 | [材料明确记载：S16] |
| PP：Pipeline Parallelism | 模型的不同层/计算阶段 | 微批或输入 chunk 依次流经各阶段 | 阶段间 P2P、流水线气泡与阶段负载不均；可与 TP 等配合 | [材料明确记载：S17] |
| PD disaggregation | Prefill 和 Decode 两种推理阶段 | P 引擎处理输入，D 引擎继续生成，P 向 D 传送 KV | 多出 KV 传输和资源配对；不是把文字答案从 P 传到 D | [材料明确记载：S8、S18] |

[材料明确记载：S15、S1] 当前文档区分 `--dp-size`（整模型副本）和 `--attn-dp-size`（Attention DP）；v1.0 已移除旧 `--dp-size N --enable-dp-attention` 配法，DPA 应使用 `--attn-dp-size N`。不要直接照搬旧版调参命令。

[材料明确记载：S15] 当前文档明确推荐生产 DP 使用 **sgl-router + 分别启动的 SGLang 服务副本**，而不是把原生 `--dp-size` 当作同等的生产级负载均衡方案。普通 DP 与 DPA 的配置组合也有约束，不能机械地把所有并行度相乘。

### 5.2 从小到大的部署选择

1. [目标或预估] **初学：单 GPU、单引擎、P/D 合并。** 先走通 API → tokenizer → scheduler → GPU → 输出，暂不启用 Rust frontend、HiCache、投机解码或 PD。
2. [目标或预估] **模型装不下：优先按硬件互联与模型配方考察 TP，必要时考察 PP/量化。** “增加 GPU”并不保证单请求延迟按比例下降。
3. [材料明确记载：S8、S15] **模型能装下但需更多吞吐：多副本 + sgl-router。** 前缀感知路由有助于把可复用上下文送往持有缓存的副本，而非每次随机打散。
4. [材料明确记载：S16、S18] **大型 MoE / 集群服务：考虑 DPA、EP、PP、PD 等组合。** PD 的资源优化空间来自 Prefill 与 Decode 特性不同，但同时增加通信和运维复杂度。

### 5.3 三类通信不要混淆

- [材料明确记载：S3、S5] **前端 ↔ Scheduler** 传请求与输出消息：Python 基线用 ZMQ IPC，Rust 替代路径通过嵌入式线程/通道交接。
- [材料明确记载：S16、S17、S29] **同一模型执行中的 rank ↔ rank** 传激活、分片结果或专家 token：使用集合通信、all-to-all、P2P 等，不由 HTTP Router 逐层调度。
- [材料明确记载：S8、S18] **PD 的 P 引擎 ↔ D 引擎** 传 KV：由 Mooncake、NIXL 等适用的传输后端完成；Router 做请求配对/派发，**不等于所有 KV 张量都要绕 Router 一跳**。

## 6. 最小运行示例

### 6.1 示例假设与边界

- [目标或预估] 模型选 `Qwen/Qwen3-0.6B`，仅演示短文本请求；硬件假设为 Linux x86_64 主机、单张空闲 NVIDIA A100 40GB、可下载公开模型、30000 端口可用。A100 40GB 是宽裕的学习环境假设，**不是该小模型的最低显存要求**。
- [材料明确记载：S2、S11、S12] v1.0 NVIDIA 路径需要 CUDA 13 兼容驱动；Docker 方式还需要 Docker Engine 和 NVIDIA Container Toolkit。使用官方镜像时无需另在宿主机安装 CUDA Toolkit；pip/uv 方式则需要完整 CUDA Toolkit、C/C++ 编译器和匹配的 Python 开发头文件。
- [材料明确记载：S11] 官方 Quickstart 本身就使用 `Qwen/Qwen3-0.6B` 作为可替换的示例模型。
- [待核实] 下列命令依据官方发布与 Quickstart 组合并固定镜像版本，尚未在上述具体硬件上执行；模型下载、驱动兼容性、实际显存占用和响应均需在目标机器验证。

### 6.2 安装并启动：推荐 Docker 路径

[材料明确记载：S2、S11、S12] 拉取镜像即取得 SGLang 及其容器依赖；这里将 Quickstart 中漂移的 `latest` 改为发布博客明确给出的 `v1.0.0`，且只把端口发布到本机回环接口，便于本地试用。

```bash
# 终端 1：安装（获取固定版本镜像）
docker pull lmsysorg/sglang:v1.0.0

# 启动单 GPU、默认 Python 前端的文本服务
# 容器内监听 0.0.0.0；宿主端口只发布到 127.0.0.1
docker run --rm --gpus '"device=0"' --ipc=host \
  -p 127.0.0.1:30000:30000 \
  lmsysorg/sglang:v1.0.0 \
  sglang serve Qwen/Qwen3-0.6B --host 0.0.0.0 --port 30000
```

[材料明确记载：S11、S12] 等待 `The server is fired up and ready to roll!`；首次运行可能下载权重、编译 kernel 并捕获 CUDA graph，不要在模型尚未 ready 时就把连接失败归因于推理错误。

### 6.3 发一次流式请求

[材料明确记载：S10、S11] Chat 接口自动应用模型模板；Qwen3 可通过 `chat_template_kwargs.enable_thinking=false` 关闭本例的思考模式，`stream=true` 请求流式输出。`curl -N` 只关闭客户端输出缓冲，不是打开 GPU 并行的参数。

```bash
# 终端 2：在同一主机请求
curl -N http://127.0.0.1:30000/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "Qwen/Qwen3-0.6B",
    "messages": [
      {"role": "user", "content": "请用一句话介绍北京。"}
    ],
    "temperature": 0,
    "max_tokens": 128,
    "stream": true,
    "chat_template_kwargs": {"enable_thinking": false}
  }'
```

[目标或预估] 预期看到连续的 `data:` 事件，文字位于增量响应中，最后流结束；具体措辞不作为正确性断言。把 `stream` 改为 `false` 可以观察完整 JSON 响应，它并不改变“模型内部仍逐步生成”的基本过程。

### 6.4 不用 Docker 时的安装替代

[材料明确记载：S2、S11、S12] 在已具备 CUDA 13 工具链、兼容驱动和 C/C++ 编译器的机器上，可采用官方 uv 环境流程；下例严格固定 `1.0.0`，而官方升级命令 `"sglang==1.0.0.*"` 会包含该版本的 post 修复版。Docker 和 uv 两种方式二选一，不必重复安装。

```bash
uv venv --python 3.12 --managed-python
source .venv/bin/activate
uv pip install 'sglang==1.0.0'
sglang serve Qwen/Qwen3-0.6B --host 127.0.0.1 --port 30000
```

[待核实] 具体 pip wheel 与本机驱动、编译器及 Python 环境的兼容结果需实测；不要把“pip 安装成功”当作 kernel 能正常 JIT 并执行的证明。

## 7. 关键术语表

| 术语 | 初学者解释 | 它主要作用在哪里 / 注意事项 | 依据 |
|---|---|---|---|
| SRT | SGLang Runtime，运行时 | 承担调度、缓存与模型执行等，不等于仅有一个 HTTP server | [材料明确记载：S3] |
| Token / Tokenizer | 模型词表里的离散单位；Tokenizer 把文本编码成其 ID | 一个汉字或单词不保证等于一个 token | [材料明确记载：S10、S25] |
| Prefill / Extend | 处理输入中需要计算的部分，并建立/扩展对应状态 | 不一定重算整个 prompt；可以复用缓存并分 chunk | [材料明确记载：S13、S17、S21] |
| Decode | 使用已有状态，继续预测后续 token | 普通自回归路径每轮为每个活跃请求产生下一 token；投机路径可不同 | [材料明确记载：S4、S19] |
| Logits / Sampling | 模型对候选 token 的分数；按生成配置选择 token | 在普通 Worker/Runner 执行路径中完成，不由 Detokenizer 负责 | [材料明确记载：S4] |
| Detokenizer | 把 token IDs 增量解码成文字 | 需要维护上下文和边界状态，不是逐个 ID 无状态查字典 | [材料明确记载：S25] |
| KV Cache | Attention 的 Key/Value 中间状态 | 换空间来避免重复计算历史状态，不是模型权重或完整答案 | [材料明确记载：S13、S22] |
| Prefix cache | 复用已计算 token 前缀对应的状态 | 必须在兼容的模型与缓存语义下匹配；不以语义相似度代替精确前缀 | [材料明确记载：S13、S21] |
| RadixAttention / Radix Cache | 用基数树组织和复用前缀 KV 的机制 / 缓存实现 | 树保存索引、资源引用与管理信息；不是另一套语言模型 | [材料明确记载：S7、S13、S22] |
| Continuous batching | 生成过程中动态调整批次 | 已完成请求退出，其他工作持续被接纳，避免固定一批等到底 | [材料明确记载：S3、S24] |
| Chunked prefill | 把长输入的 Prefill 切成若干块 | 在延迟、吞吐、临时内存和调度公平之间权衡；不是截断上下文 | [材料明确记载：S17、S21] |
| CUDA graph | 把可捕获的 GPU 工作序列录制并重放 | 减少 kernel 发射开销，也需要图缓冲/捕获；不是缓存输出 token | [材料明确记载：S20] |
| Speculative decoding | 用草稿模型、MTP 或 n-gram 等提出多个候选，再由目标模型验证 | 不是不经验证直接使用“小模型的答案”；支持矩阵与收益依方法和负载而变 | [材料明确记载：S19] |
| PD disaggregation | Prefill 与 Decode 分别部署、配对并传送 KV | 换取分别调优/扩缩机会，同时付出额外传输与协调成本 | [材料明确记载：S8、S18] |
| HiCache | 层次化 KV 缓存：设备 L1、主机 L2、存储 L3 | L2 是实例私有；跨实例共享要依靠正确配置的 L3，不能把多台机器的 RAM 自动看作一个 L2 | [材料明确记载：S13] |
| HiSparse | 面向受支持的原生稀疏注意力模型，在 GPU 留热 KV、在主机留完整数据并按需换入 | 当前文档要求 PD，且在 Decode 端显式启用；不是把任意稠密模型无损变稀疏的通用开关 | [材料明确记载：S14] |
| TP / DP / EP / PP | 张量并行 / 数据并行 / 专家并行 / 流水线并行 | 各自切分的维度不同，见部署表；DPA 另指 Attention DP | [材料明确记载：S15—S17] |
| TTFT / ITL | 首 token 延迟 / 相邻输出 token 延迟 | 分别帮助观察首包等待和生成流畅度；不要将整段耗时只归因于 Decode | [材料明确记载：S17、S18] [目标或预估] 排障用法 |

## 8. 实现语言边界与 Rust 重构现状

### 8.1 哪种语言负责什么

| 部分 | 当前主要语言 / 实现形态 | 重要边界 | 依据 |
|---|---|---|---|
| 默认 HTTP 接入与请求管理 | Python；FastAPI 等服务栈 | 属于默认服务前端，不代表所有依赖库内部都用 Python | [材料明确记载：S3、S6] |
| Scheduler、Worker、模型定义和执行编排 | Python / PyTorch | 决定做哪些计算、怎样组批与调用后端；并非逐元素在 Python 里算矩阵 | [材料明确记载：S3、S4、S24] |
| sgl-router | Rust 独立服务/二进制 | 是已发布路由组件，不以启用实验 Rust frontend 为前提 | [材料明确记载：S1、S8] |
| Rust frontend / processor | Rust，通过扩展与 Python 后端集成 | 前者承担 HTTP 与请求管线；后者复用/封装相应渲染、tokenizer、parser 和多模态组件，覆盖依模型而定 | [材料明确记载：S5、S28] |
| Unified Radix TreeCore | Rust + PyO3，保留 Python 实现 | 树的匹配、插入、锁和驱逐等可走 Rust；缓存编排仍在 Python | [材料明确记载：S7] |
| 数值热路径 | C++/CUDA kernel、Triton、PyTorch 与适用的厂商算子库 | Attention、GEMM、MoE 等计算后端依硬件/模型选择；Rust 迁移不等于重写这些 GPU 算子 | [材料明确记载：S1、S4、S16、S21] |

[材料明确记载：S21] Attention 后端会根据模型与硬件自动选择，且可以配置；不要把 FlashInfer、FA3、FlashMLA、Triton 全画成每次推理必须依次经过的组件。

### 8.2 三项 Rust 进展必须分别判断

| 对象 | v1.0.0 / 当前资料明确状态 | 不能由此推出什么 | 依据 |
|---|---|---|---|
| **sgl-router 0.1.0** | v1.0 同期首次独立版本发布，替换旧 gateway；Router 按自身版本线演进；单引擎使用仍可不部署 Router | 不是“实验 frontend 的另一个名字”，也不代表旧网关全部功能已平移 | [材料明确记载：S1、S2、S8] |
| **sglang-server：Rust frontend** | v1.0 **实验性、默认关闭**；发布说明称接近覆盖 Python HTTP API，尝试开关为 `SGLANG_RUST_SERVER=1` | “接近覆盖路由”不等于任意模型、参数、部署和离线 Engine 都等价兼容；更不等于 Scheduler 已全面 Rust 化 | [材料明确记载：S1、S3、S5] |
| **sglang-radix-tree：Rust prefix-tree core** | v1.0.0 对应说明写明是 Unified Radix Cache 的**默认树核心**，有集中式 Python fallback；这是部分底层实现已默认 Rust | 不是所有历史 RadixCache 变体都被重写，也不是 API frontend、HiCache I/O、整套模型运行时都用 Rust | [材料明确记载：S7] |

[材料明确记载：S7] Rust TreeCore 的 fallback 包括 session-aware 缓存、不支持的状态组件、自定义组件覆盖、非 Linux、非受支持设备/PyTorch 版本及扩展/工具链不可用等情况；**“默认 Rust”是有条件的默认**。受支持配置中的构建、导入、运行错误也不应被概括为“一律悄悄退回 Python”。

[材料明确记载：S3] v1.0.0 Engine 代码明确拒绝在离线 `sgl.Engine` API 中使用 `SGLANG_RUST_SERVER`，说明这个开关针对 HTTP 服务前置路径，不能随手加到所有使用 SGLang 的程序上。

### 8.3 计划、发布说明和代码快照不能混成一个“迁移完成度”

- [目标或预估] RFC #23206 的目标是迁移请求前半段，且明确将 model kernels、Attention backend、KV 内部实现等排除在该阶段范围外；其线程组、协议与日期是设计/计划，不能当作现版全部已经支持的承诺。来源：S23。
- [材料明确记载：S1、S5] v1.0 发布说明能确认 Rust frontend 的实验状态与总体覆盖方向；具体代码仍有模型门槛。例如同一版本的 Rust 包装层对非生成模型有拒绝检查，所以不能把“列出 embeddings 路由”写成“任意 embedding 模型可无条件切到 Rust frontend”。
- [材料明确记载：S26、S27] KV sharding 也有更新：旧提案 #46445 描述的是显式 opt-in Rust、Python 保持默认，但该 PR 已关闭，后续已合并 #53553 明确移除强制 Python 的 gate 并采用通用默认 Rust。只看旧标题会得出过时结论；#53553 是 main 演进证据，不能仅由其合并状态推断它已进入所有 v1.0.0 安装包。
- [材料明确记载：S8、S9] Router 同样存在版本差异：v1.0.0 对应说明中省略 `--chat-routing` 仍走 legacy，而访问日 main 的参考中 reorg 已是默认；gRPC 服务名/接口也在变化。因此这里不提供跨版本拼接的生产 Router 命令，不把 main 的所有行为都归给 `sgl-router==0.1.0`。
- [待核实] Rust 前端是否适合某个具体模型与部署组合，仍应固定 wheel/镜像或 commit，逐项测试模板/分词一致性、流式边界、终止/取消、工具调用、鉴权、PD 与性能；没有单一可靠百分比能代表“整个 SGLang 已迁移多少”。

## 9. 参考来源

### 版本、入门与请求接口

- **S1** — [SGLang v1.0.0 发布说明](<https://github.com/sgl-project/sglang/releases/tag/v1.0.0>)：版本变更、Rust 实验状态、sgl-router 替换、移除的参数和安装说明。访问：2026-12-14。
- **S2** — [官方博客：Announcing SGLang v1.0](<https://www.lmsys.org/blog/2026-12-04-sglang-v1/>)：v1.x 兼容口径、CUDA 13 环境、Router 功能缺口、Rust frontend 默认关闭。发布：2026-12-04；访问：2026-12-14。
- **S10** — [OpenAI APIs — Completions](<https://docs.sglang.io/docs/basic_usage/openai_api_completions.md>)：Chat 模板、采样参数、Qwen3 thinking 与流式 API。当前在线文档；访问：2026-12-14。
- **S11** — [Quickstart](<https://docs.sglang.io/docs/get-started/quickstart.md>)：安装启动、`sglang serve`、示例模型、就绪日志及 curl。当前在线文档；访问：2026-12-14。
- **S12** — [Installation](<https://docs.sglang.io/docs/get-started/install>)：驱动、Toolkit、编译器、Python 头文件与 Docker 前提。当前在线文档；访问：2026-12-14。
- **S22** — [SGLang: Efficient Execution of Structured Language Model Programs](<https://arxiv.org/abs/2312.07104>)：前端语言/运行时的历史定位及 RadixAttention 原理；不作为 2026 版本功能清单。访问：2026-12-14。

### v1.0.0 组件源码与说明

- **S3** — [Engine 实现](<https://github.com/sgl-project/sglang/blob/v1.0.0/python/sglang/srt/entrypoints/engine.py>)：TokenizerManager、Scheduler、DetokenizerManager 的职责、Python 进程/IPC 基线，以及 Rust 开关与离线 API 边界。访问：2026-12-14。
- **S4** — [TpModelWorker 实现](<https://github.com/sgl-project/sglang/blob/v1.0.0/python/sglang/srt/managers/tp_worker.py>)：Runner 构造、内存池、后端/图初始化、前向与采样。访问：2026-12-14。
- **S5** — [嵌入式 Rust server 包装层](<https://github.com/sgl-project/sglang/blob/v1.0.0/python/sglang/srt/rust_server/server.py>)：Rust 前端在 Scheduler 进程中的线程布局、通道、模型门槛及输出路径。访问：2026-12-14。
- **S6** — [HTTP server 实现](<https://github.com/sgl-project/sglang/blob/v1.0.0/python/sglang/srt/entrypoints/http_server.py>)：FastAPI、接口适配、启动、warmup 和 Python/Rust 路径切换。访问：2026-12-14。
- **S7** — [sglang-radix-tree 说明](<https://github.com/sgl-project/sglang/blob/v1.0.0/rust/sglang-radix-tree/README.md>)：默认 Rust TreeCore、PyO3、Python 编排及 fallback 边界。访问：2026-12-14。
- **S8** — [sgl-router 说明，v1.0.0 仓库快照](<https://github.com/sgl-project/sglang/blob/v1.0.0/sgl-router/README.md>)：Router 作用、PD、KV 事件、独立版本线，以及该快照的 legacy/reorg 行为。访问：2026-12-14。
- **S24** — [请求与批次结构](<https://github.com/sgl-project/sglang/blob/v1.0.0/python/sglang/srt/managers/schedule_batch.py>)：ScheduleBatch → ForwardBatch、请求状态与 KV 资源。访问：2026-12-14。
- **S25** — [DetokenizerManager 实现](<https://github.com/sgl-project/sglang/blob/v1.0.0/python/sglang/srt/managers/detokenizer_manager.py>)：增量反分词、状态回收、停止串处理与 ZMQ 返回通道。访问：2026-12-14。
- **S28** — [sglang-processor 说明](<https://github.com/sgl-project/sglang/blob/v1.0.0/rust/sglang-processor/README.md>)：渲染、分词、解析、多模态功能及模型语义对齐边界。访问：2026-12-14。
- **S29** — [分布式通信组实现](<https://github.com/sgl-project/sglang/blob/v1.0.0/python/sglang/srt/distributed/parallel_state.py>)：rank、通信组、collective 和设备通信后端。访问：2026-12-14。

### 缓存、并行与性能机制

- **S13** — [HiCache System Design and Optimization](<https://docs.sglang.io/docs/advanced_features/hicache_design.md>)：RadixAttention、分层缓存、私有 L2 与可配置共享的 L3。当前在线文档；访问：2026-12-14。
- **S14** — [HiSparse: Hierarchical Sparse Attention](<https://docs.sglang.io/docs/advanced_features/hisparse_guide.md>)：热 KV 缓冲、主机完整 KV、支持模型与 Decode/PD 前提。当前在线文档；访问：2026-12-14。
- **S15** — [DP, DPA and sgl-router](<https://docs.sglang.io/docs/advanced_features/dp_dpa_router_guide.md>)：DP/DPA 区分、参数及生产多副本路径。当前在线文档；访问：2026-12-14。
- **S16** — [Expert Parallelism](<https://docs.sglang.io/docs/advanced_features/expert_parallelism.md>)：MoE 专家切分、派发/合并、DeepEP 与计算后端。当前在线文档；访问：2026-12-14。
- **S17** — [Pipeline Parallelism for Long Context](<https://docs.sglang.io/docs/advanced_features/pipeline_parallelism.md>)：PP、chunked prefill、异步 P2P 和重叠执行。当前在线文档；访问：2026-12-14。
- **S18** — [PD Disaggregation](<https://docs.sglang.io/docs/advanced_features/pd_disaggregation.md>)：阶段区别、KV 传输、Router 集成与首 token 行为。当前在线文档；访问：2026-12-14。
- **S19** — [Speculative Decoding](<https://docs.sglang.io/docs/advanced_features/speculative_decoding.md>)：草稿、验证、MTP、n-gram 与方法约束。当前在线文档；访问：2026-12-14。
- **S20** — [Breakable CUDA Graph](<https://docs.sglang.io/docs/advanced_features/breakable_cuda_graph.md>)：CUDA graph 的捕获/重放、kernel 发射开销与图分段。当前在线文档；访问：2026-12-14。
- **S21** — [Attention Backend](<https://docs.sglang.io/docs/advanced_features/attention_backend.md>)：模型/硬件后端选择、前缀页粒度及 Prefill/Decode 支持边界。当前在线文档；访问：2026-12-14。

### Rust 演进与 main 差异

- **S9** — [sgl-router 行为参考，main](<https://github.com/sgl-project/sglang/blob/main/sgl-router/REFERENCE.md>)：访问日的路由、输入处理、PD 与 gRPC 行为；不是 0.1.0 的冻结文档。访问：2026-12-14。
- **S23** — [RFC #23206：非 GPU 进程的 Rust 迁移](<https://github.com/sgl-project/sglang/issues/23206>)：请求前半段的设计目标、范围与阶段计划；不能把检查表或目标日期直接当已发布能力。访问：2026-12-14。
- **S26** — [PR #53553：Rust TreeCore 支持 KV cache sharding](<https://github.com/sgl-project/sglang/pull/53553>)：已合并，移除 sharding 强制 Python 的默认逻辑；用于说明 main 演进，不自动证明所有发行包均已包含。访问：2026-12-14。
- **S27** — [PR #46445：较早的 KVShard Rust opt-in 提案](<https://github.com/sgl-project/sglang/pull/46445>)：已关闭，讨论指向后续 #53553；用于识别旧结论，不能单独作为当前默认行为依据。访问：2026-12-14。

[待核实] 运行示例未做实机验证，Mermaid 图未在独立渲染器中实际渲染；图表达的是有来源支撑的职责关系，不是完整 UML、固定线程计数或所有部署模式的逐行调用栈。
[目标或预估] 最短阅读路线：先掌握“Prefill / Decode / KV / Scheduler”四个概念，再跟一次时序图；能解释清楚首 token 从哪里来、缓存复用什么、Router 与 Scheduler 分别选择什么，就具备继续阅读源码的基础。
