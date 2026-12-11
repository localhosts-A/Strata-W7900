# Strata-W7900 优化记录

基线为 Strata 官方 `v0.2.29`。RDNA3 Fork 源码参考 `nicejunjie/Strata-rdna3` 的 `main` 提交 `5a2a4d30fcc0d6b32a9b3982a8e0b7393fe77860`。移植的算子来源分别为 `8da1a566fbeebe90972b108b2e7be52653a79ca8` 和 `e160bd28c060bbaae4f9ea35f8c714a6a5358dc2`。

| 项目和文件 | 原有实现 | W7900 修改与理论作用 | 状态与静态依据 |
| --- | --- | --- | --- |
| W7900 Profile。 `engine/CMakeLists.txt`、`engine/src/program/generate.cpp` | 官方默认 4096 tokens 和 FP16 KV，按 CLI 提供更长上下文和其它 KV 格式 | 默认 524288、INT8、自动专家槽。显式参数在默认值之后解析 | 默认开启。INT8 既有编码，保留全部会话位置 |
| 专家显存。 `engine/src/program/generate.cpp` | 已支持按排序分配异构量化槽、动态路由缓存及全驻留 GPU 图；上游的自有预填充缺省预算使用旧线性估价 | 按合法的 layer/expert 元数据补全排名，同一专家只占一个候选槽。以实测空闲显存、自有预填充缓冲区、对齐后的实际 blob 大小、引擎保留量和 late allocations 定容量。无缓存借用，避免归还槽及重复权重搬运 | 默认开启。启动日志报告槽数和预算。容量允许时，上游 `engine/src/core/verify.cpp` 的零 doorbell GPU 图会直接消费 GPU 端地址数据。容量不足时余下专家走上游回退，slot 分配失败保留上游收缩处理 |
| QSA V 访问。 `engine/src/kernels/cuda/qsa_decode_attn.cu` | PR #540 路径每组读取四个 V，随后按 token 顺序累积 | 借鉴 Fork，一组最多 16 个 V 以提高独立读数量。仅 INT8 的单步和普通批路径。保留显式 PR #540 禁用、LaneCell 优先级、测试分派、其它 KV 格式和其它 batch 路径 | `STRATA_W7900_QSA_VB=1` 才启用。每组 `c+16<=n_here`，任一负 row 切回四值或标量尾部。同一 PR #540 路径下 V 解码和 fold 顺序相同。与默认内核的整个分数和输出尚未做实机对照，扩大加载组可能增加 VGPR |
| Router / Indexer BF16。 `engine/src/prefill/{prefill.cpp,wmma_gemm.cu,wmma_gemm.h}` | 由通用 BF16 GEMM 分派 | 沿用 Fork 的单权重 WMMA 调用，限 Router / Indexer，K=2048、N=128/256/512，T≥64。权重和激活保持 BF16，输出累积 FP32 | `STRATA_W7900_PF_BF16W=1` 才启用。校验连续 stride、16 字节对齐、输入无拆分残差、权重非动态量化 scratch。填充行被钳位，尾部写入受 M/N 约束，ni=0 使第二组张量不可访问。FP32 归约顺序可能有舍入差异，影响临界路由或排序的程度需实机验证 |
| PLE、GDN、推测解码和 AQL | 采用 v0.2.29 的主机 PLE、GDN 状态更新、DraftPolicy、上游权重加载及 HIP 调度 | 沿用新版代码。旧 GPU 常驻 PLE 与旧实验 Draft 长度依赖旧版本状态布局；它们未随本次迁移 | 记录在 findings.md；新的 GPU 算子不替换官方默认路径 |

离线编译能够检查目标 ISA、模板、符号和数据边界。本项目没有 W7900 实机运行结果，理论作用没有换算为 tokens/s。

## 会话显存下界

按 `q4_lite` 的 40 个 trunk 层、每 4 层一个 QSA、2 个 KV head 和 256 head dimension 计算。INT8 K/V 一共 1,024 字节/位置/层，每 64 个值一个 FP16 scale 另占 32 字节。池化索引是每四个位置一个 FP32 × 128 的向量，RoPE 表在 QSA 层之间共享。以下为默认全 GPU KV、无额外 Loop 层、单主会话的静态预算。

| 区域 | 524288 tokens | 262144 tokens |
| --- | ---: | ---: |
| 十层 INT8 K/V 及 scales | 5,280 MiB | 2,640 MiB |
| 十层池化索引向量，按整块近似 | 640 MiB | 320 MiB |
| 共享 RoPE cos/sin 表 | 128 MiB | 64 MiB |
| 三十层 FP32 GDN 递归与 conv 历史 | 62.8 MiB | 62.8 MiB |

小计约 5.97 GiB / 3.01 GiB。启动时的会话预算也计入页表、索引尾部、scratch、对齐和会话的其它状态。权重、draft、预填充、额外会话和 ROCm 运行时另外占用显存。专家和 PLE 分片的实际权重大小由加载的文件决定，启动日志中的可用显存及预算是驻留分配依据。
