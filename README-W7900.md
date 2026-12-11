# Strata-W7900 0.2.29

面向 Radeon PRO W7900 48 GB 单卡、Linux x86-64、Qwen4-35B-A3B UD-Q4_K_M GGUF。基于官方 Strata `v0.2.29`，内含引擎 **0.1.77** 和配套 Terminal / Control **0.2.29**。

## 安装

将引擎包和 Terminal / Control 包解压到各自目录。引擎包采用官方 `engine/<版本和平台>/` 组件目录。使 `strata`、ROCm 动态库和 BLAS 内核数据保持在归档对应的相对路径。用 Terminal 包的 `bin/strata` 或随源码提供的 `terminal/serve` 启动服务。为现有运行配置指定组件中的 `strata` 作为 `exe`，并沿用对应模型的 `args`。运行系统需要兼容的 AMDGPU/KFD 驱动及对 GPU 设备节点的访问，系统库要求见 BUILD_MANIFEST.json。

标准配置继续使用相同的 CLI 和服务接口。常用启动方式如下。

```bash
/path/to/strata-terminal/bin/strata --help
(cd terminal && python3 -m serve.server --help)
/path/to/engine/component/strata --version
/path/to/engine/component/strata --geometry
```

在 Notebook 或已有的 Qwen4 配置中继续传入模型准备步骤生成的路径。完整 GGUF 和拆分路径使用上游的 `--native`、`--native-dense-gguf`、`--ple-gguf` 选项，按实际模型文件填写。现有 profile、MTP、DFlash2 文件和参数由配套版本解析。若 Notebook 从源码启动，工作目录改为解压后的 `terminal/`。该目录含 `serve/`、`strata_control/`、`requirements.txt` 以及 `tools/` 下的模型准备工具。

## 512K 上下文和可选优化

配置若显式传入上下文或 KV 格式，将它们设为 `--max-context 524288 --kv int8`。省略这两个参数时，W7900 引擎也使用这些默认值。使用 `--max-context 262144` 可选择 256K。启动时先装载 trunk、会话和 drafter，再按 HIP 报告的可用显存为专家规划空间。专家空间不足时保留同一 KV 和权重精度，无法驻留的专家由上游缺失路径处理。512K 能否在实际部署中装入还取决于模型分片、其它进程、会话数量及 drafter 配置。

`w7900-runtime.json` 可由 Notebook 读取。它显式打开移植的 QSA V 分组加载和 BF16 WMMA 预填充。两个路径都只做过离线编译和静态检查。首次部署可省略该文件的环境变量，使用默认算子。分别将 `STRATA_W7900_QSA_VB` 或 `STRATA_W7900_PF_BF16W` 设为 `0` 可选择上游路径。`STRATA_W7900=0` 恢复引擎配置默认值。显式的算子环境变量各自控制对应算子。`--deterministic` 禁用两个新增算子。

## 推测解码

Qwen4-35B-A3B 原生 MTP 的离线转换、窗口深度和 DFlash2 切换说明见 [MTP-W7900.md](MTP-W7900.md)，Notebook 参数模板位于 `configs/w7900/`。

沿用官方 `--draft dflash2 --draft-model …` 或 `--draft mtp --mtp …` 参数。匹配且同时加载两个 drafter 的 Serve 配置可使用官方 `--draft auto`。使用 Terminal 0.2.29 的模型准备工具生成兼容的 drafter 文件。旧构建特有的 PLE 和 DF2 开关无需加入新 Notebook 环境。上游 PLE 提供原有主机缓存及 IO 路径，DFlash2/MTP 保留官方调度和接受逻辑。

本发行包做了离线编译、链接、ELF/GPU Code Object 检查和工具入口检查。W7900 实机推理、模型级精度和吞吐量未测。
