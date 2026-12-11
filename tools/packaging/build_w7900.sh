#!/usr/bin/env bash
set -euo pipefail

src=$(cd "$(dirname "$0")/../.." && pwd)
: "${ROCM_PATH:?Set ROCM_PATH to the ROCm development SDK root}"
out=${BUILD_DIR:-"$src/build-w7900"}
jobs=${JOBS:-4}

export HIP_PLATFORM=amd HIP_COMPILER=clang HIP_RUNTIME=rocclr HIP_PATH="$ROCM_PATH"
export PATH="$ROCM_PATH/bin:$ROCM_PATH/llvm/bin:$PATH"
prefix=$ROCM_PATH
[[ ! -d "$ROCM_PATH/lib/rocm_sysdeps" ]] || prefix+=";$ROCM_PATH/lib/rocm_sysdeps"
hip=(
    "-DCMAKE_HIP_COMPILER=$ROCM_PATH/llvm/bin/clang++"
    "-DCMAKE_HIP_COMPILER_ROCM_ROOT=$ROCM_PATH"
    "-DCMAKE_PREFIX_PATH=$prefix"
    "-DCMAKE_HIP_FLAGS=--rocm-path=$ROCM_PATH --rocm-device-lib-path=$ROCM_PATH/lib/llvm/amdgcn/bitcode"
)

set -x
cmake -S "$src/engine" -B "$out/engine" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_EXPORT_COMPILE_COMMANDS=ON -DSTRATA_PORTABLE=ON -DSTRATA_BUILD_TESTS=OFF \
  -DSTRATA_ENABLE_CUDA=OFF -DSTRATA_ENABLE_HIP=ON -DSTRATA_W7900=ON \
  -DSTRATA_GEOMETRY=q4_lite -DCMAKE_HIP_ARCHITECTURES=gfx1100 \
  -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON '-DCMAKE_INSTALL_RPATH=$ORIGIN' "${hip[@]}"
cmake --build "$out/engine" --target strata --parallel "$jobs" --verbose

# The official q4_lite component also includes the separate .strata container program.
cmake -S "$src/engine/src/q4lite" -B "$out/q4lite" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DQ4LITE_HIP=ON -DQ4LITE_HIP_ARCH=gfx1100 -DQ4LITE_VENDORED_ZSTD=ON \
  -DCMAKE_CXX_FLAGS=-DSTRATA_GGUF_MAIN_DISABLED=1 \
  -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON '-DCMAKE_INSTALL_RPATH=$ORIGIN' "${hip[@]}"
cmake --build "$out/q4lite" --target strata-q4-lite --parallel "$jobs" --verbose
