# Strata-W7900 0.2.29 构建

官方标签 `v0.2.29`，提交 `3f72fa282604d2405e00a73c928c5076bc0c0df0`。这个标签的引擎版本为 **0.1.77**，Terminal / Control 的产品版本为 **0.2.29**。`strata-w7900.patch` 的基线是这个标签。RDNA3 Fork 的参考提交列在 OPTIMIZATIONS.md。

## 依赖

- Linux x86-64，C/C++ 编译器支持 C++20。这次使用 Debian 13、GCC 14.2、glibc 2.41。
- TheRock ROCm `7.10.0a20251120`，`gfx110X-dgpu` 软件包及开发文件。具体 LLVM/HIP 版本见 BUILD_MANIFEST.json。
- Python 3.12、GNU tar/gzip、binutils、patchelf 0.19.3。CMake 4.4.3 和 Ninja 1.13.2 由 `terminal/requirements-build.txt` 固定。
- 官网标签的 GGML、GGUF Python 代码、stb 和构建所需头文件已经随源码归档。Terminal 打包按官方脚本的 Python 固定版本和 Linux x86-64 依赖锁安装。

源码包可直接解压使用。若从官方源码构建，先切换至 `v0.2.29`，再应用补丁。

```bash
uv venv --python 3.12 .build-venv
uv pip install --python .build-venv/bin/python -r terminal/requirements-build.txt patchelf==0.19.3
uv pip install --python .build-venv/bin/python \
  --index-url https://rocm.nightlies.amd.com/v2/gfx110X-dgpu/ \
  'rocm[libraries,devel]==7.10.0a20251120'
export PATH="$PWD/.build-venv/bin:$PATH"
export ROCM_PATH="$(rocm-sdk path --root)"
export BUILD_DIR="$PWD/build-w7900"
export JOBS=4
set -o pipefail
bash tools/packaging/build_w7900.sh 2>&1 | tee engine-build.log
```

主程序为 `strata`。用官方 CMake 工程的 HIP 后端、Release、`STRATA_PORTABLE=ON`、`STRATA_GEOMETRY=q4_lite`、`STRATA_W7900=ON` 和 `CMAKE_HIP_ARCHITECTURES=gfx1100`，从而生成 `--offload-arch=gfx1100`。保留上游算术和 ISA 配置。CMake 4.4.3 的 IPO 探测支持 CXX 并报告 HIP 不支持，因此本次使用常规链接。该目标处理目标 GGUF；同一脚本还构建上游独立的 `strata-q4-lite` 程序，供原有 `.strata` 容器配置使用。

```bash
VARIANT=w7900 ARCHS=gfx1100 VISION_ONLY=1 HP="$ROCM_PATH" \
  OUT="$BUILD_DIR/vision" JOBS="$JOBS" bash tools/packaging/build_hip_linux.sh
export DIST_DIR="$PWD/dist/mtp1"
bash tools/packaging/package_w7900.sh
python3 tools/packaging/package_terminal.py --out "$DIST_DIR" --target linux-x86_64 \
  --version 0.2.29 --commit 3f72fa282604d2405e00a73c928c5076bc0c0df0
mv "$DIST_DIR/strata-terminal-0.2.29-linux-x86_64.tar.gz" "$DIST_DIR/strata-control-linux-x86_64.tar.gz"
```

`package_w7900.sh` 使用官方组件打包器。分开安装的 ROCm 可通过 `ROCM_CORE_PATH` 和 `ROCM_LIBRARIES_PATH` 提供额外搜索目录。部署相关的系统库最低符号版本、HIP Code Object 和归档清单见 BUILD_MANIFEST.json。生成的 `build.log` 记录完整命令、重试、编译、链接和归档检查。

MTP 更新版的 Control 包保留官方 installer 工具集合，以包含 `mtp_qwen4_rt.py`、`qwen4_mtp_rt.py`、`qwen4_split_gguf.py`、`iq_pack.py` 及其递归本地依赖。编译后的 `strata --check-mtp-rt DIR` 可离线检查 q4_lite 运行时。
