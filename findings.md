# 源码发现

| 范围 | v0.2.29 源码检查 | 此发行版 |
| --- | --- | --- |
| HIP / AQL | 官方 HIP 后端使用兼容层和架构专用调度，保有队列设置、缓存复用和同步逻辑 | 继承官方实现和 gfx1100 Code Object |
| MoE | `VerifyWindow` 可绑定全驻留 GPU 路由图，已有分层大小专家槽及缺失回退 | W7900 自动缓存可将原始热序补全，按实际空闲量选取槽；全驻留复用上游图 |
| GDN | `core/verify.cpp`、`kernels/cuda/verify_kernels.cu` 维护扫描、递归状态与窗口回滚，batch 专用模板较旧 Fork 有变化 | 继承上游状态和计算精度 |
| QSA | GPU 稀疏选块、分块注意力、合并和 LaneCell 分派已存在。上游 PR #540 的 4 值循环已经抽成内部体 | 移植 RDNA3 的 16 值加载，实验开关仅改变 INT8 decode 和普通批验证分派 |
| PLE | `kernels/ngram.cpp`、`core/verify.cpp`、`prefill/prefill.cpp` 有主机查表、预取和 raw IQ4_NL staging | 继承上游主机路径。旧 W7900 GPU PLE 的会话和 scratch 钩子未迁移 |
| KV 和工作区 | 引擎按会话所需上下文装载 KV 和 GDN，再为空闲显存自动选专家槽；含自有工作区的精确估计 | 默认 524288、INT8。W7900 单卡的预填充使用自有工作区和精确估计 |
| Draft、MTP | 有官方 DraftPolicy、DFlash2、MTP、LaneCell 以及 Serve 双 drafter 选择路径 | 保留上游假设和接口。旧 Fork 的单独 DF2 自适应开关未迁移 |
| 量化与权重格式 | 上游依模型元数据和 GGUF 块格式读权重；包含 native MoE、Wave32、WMMA | 移植 Router、Indexer 的 BF16 WMMA 投影作为实验路径，复用同一 BF16 权重 |
| 构建与 API | 官方根目录含 engine、terminal 和发布工具；`q4_lite` 同时是 GGUF 几何和独立容器程序的名称 | 单 gfx1100 的官方组件布局及配套 Terminal / Control |

## Qwen4 MTP

- v0.2.29 源码 tar 已含 `terminal/tools/mtp_qwen4_rt.py`。旧 Control 构建的 `--no-installer` 不会带该工具和本地转换依赖。源码根目录的兼容入口修复按旧 `tools/` 查找的 Notebook。
- `generate.cpp` 使用 `kCompiledGeometry` 绑定 drafter。q4_lite 的 MTP 取 256 个专家的 top-8、hidden 2048、FFN 512。验证前的 native 专家路径是 HIP 可编译的 `native_expert_grouped`，S2 专用批草稿路径已有 native 保护。
- 加载器原有专家 blob 容量检查，对 dense 张量主要查名称及 Q8_0 类型。本版在 W7900 加载前验证矩阵、向量、量化块、对齐和范围，避免把错误几何或截断文件传至 GPU。离线检查入口复用加载器的校验逻辑。
- `Verifier::commit(n_keep)` 保留接受前缀对应的 KV、索引和 GDN 状态。`MtpDrafter` 管理独立 drafter K/V。单请求 `--spec 2–8` 的容量以当前验证器行数为准，候选数量上界为 `--spec - 1`。
