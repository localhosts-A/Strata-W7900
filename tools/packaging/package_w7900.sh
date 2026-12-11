#!/usr/bin/env bash
set -euo pipefail

src=$(cd "$(dirname "$0")/../.." && pwd)
: "${ROCM_PATH:?Set ROCM_PATH to the ROCm development SDK root}"
build=${BUILD_DIR:-"$src/build-w7900"}
out=${DIST_DIR:-"$src/dist"}
core=${ROCM_CORE_PATH:-"$ROCM_PATH"}
libs=${ROCM_LIBRARIES_PATH:-"$ROCM_PATH"}
version=0.1.77
source_id=3f72fa282604d2405e00a73c928c5076bc0c0df0
build_id="$source_id+w7900.mtp1"
umask 022

engine=$build/engine/strata
container=$build/q4lite/strata-q4-lite
cpu_reader=$build/vision/bv/bin/strata-vision
hip_reader=$build/vision/bh/bin/strata-vision-hip
for binary in "$engine" "$container" "$cpu_reader" "$hip_reader"; do
    [[ -x "$binary" ]] || { echo "Missing executable $binary" >&2; exit 1; }
done

mkdir -p "$out"
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/stage/licenses" "$scratch/engine" "$scratch/offload"
stage=$scratch/stage
packaging=$src/tools/packaging
export PYTHONDONTWRITEBYTECODE=1

search=()
for dir in "$libs/lib" "$core/lib" "$ROCM_PATH/lib" "$ROCM_PATH/lib/llvm/lib" \
    "$ROCM_PATH/lib/rocm_sysdeps/lib" "$core/lib/llvm/lib/$(uname -m)-unknown-linux-gnu"; do
    [[ ! -d "$dir" ]] || search+=(--search "$dir")
done
data=(--data-arch gfx1100)
for kind in rocblas hipblaslt; do
    dir="$libs/lib/$kind/library"
    [[ -d "$dir" ]] || dir="$ROCM_PATH/lib/$kind/library"
    [[ ! -d "$dir" ]] || data+=(--data "$dir=$kind/library")
done

set -x
python3 "$packaging/collect_libs.py" --binary "$engine" --out "$stage" "${search[@]}" "${data[@]}" \
  --also 'libamd_comgr.so*' --also 'libhiprtc*.so*'
cp "$stage/SYSTEM-LIBS.txt" "$scratch/main-system"
python3 "$packaging/collect_libs.py" --binary "$hip_reader" --out "$stage" "${search[@]}"
cp "$stage/SYSTEM-LIBS.txt" "$scratch/vision-system"
python3 "$packaging/collect_libs.py" --binary "$container" --out "$stage" "${search[@]}"
sort -u "$scratch/main-system" "$scratch/vision-system" "$stage/SYSTEM-LIBS.txt" -o "$stage/SYSTEM-LIBS.txt"

install -m 755 "$engine" "$container" "$cpu_reader" "$hip_reader" "$stage/"
install -m 644 "$src/LICENSE" "$src/README-W7900.md" "$src/MTP-W7900.md" "$src/w7900-runtime.json" "$stage/"
mkdir -p "$stage/configs/w7900"
install -m 644 "$src/configs/w7900/"*.json "$stage/configs/w7900/"
install -m 644 "$src/engine/third_party/strata-ggml/LICENSE" "$stage/licenses/strata-ggml.txt"
install -m 644 "$src/engine/third_party/strata-ggml/UPSTREAM.md" "$stage/licenses/strata-ggml-UPSTREAM.md"
install -m 644 "$src/engine/third_party/stb/LICENSE" "$stage/licenses/stb.txt"
for kpack in "$core/.kpack" "$libs/.kpack" "$ROCM_PATH/.kpack"; do
    if [[ -f "$kpack/blas_lib_gfx1100.kpack" ]]; then
        install -D -m 644 "$kpack/blas_lib_gfx1100.kpack" "$stage/kpack/blas_lib_gfx1100.kpack"
        break
    fi
done

for lib in "$stage"/*.so "$stage"/*.so.*; do
    [[ ! -f "$lib" ]] || patchelf --set-rpath '$ORIGIN' "$lib"
done

python3 - "$stage/BUILD.json" "$version" "$build_id" <<'PY'
import json
import sys
from pathlib import Path

file, version, build_id = sys.argv[1:]
Path(file).write_text(json.dumps({
    "version": version, "source": build_id, "variant": "w7900", "archs": ["gfx1100"],
    "geometry": "q4_lite", "portable": True, "vision": "gpu", "vision_cpu": "strata-vision",
    "vision_gpu": "strata-vision-hip", "vision_archs": ["gfx1100"], "terminal": "0.2.29",
}, indent=2) + "\n")
PY

python3 "$packaging/stage_tuning.py" --stage "$stage" --archs gfx1100 --rocm "$ROCM_PATH"
python3 "$packaging/package_engine.py" --src "$stage" --backend hip --platform linux-x86_64 --version "$version" \
  --variant w7900 --arch gfx1100 --build-id "$build_id" --shape q4_lite --tree --out "$scratch/engine" \
  --notes "Strata v0.2.29, gfx1100, W7900 defaults: 524288 tokens and INT8 KV. Native q4_lite MTP runtime validation. Offline build."
component=$scratch/engine/$version-linux-x86_64-hip-w7900
python3 "$packaging/package_engine.py" --verify "$component"
python3 "$packaging/binary_deps.py" "$component"
python3 "$packaging/lib_notices.py" check "$component"

[[ $(env -u LD_LIBRARY_PATH "$component/strata" --geometry) == q4_lite ]]
families=$(env -u LD_LIBRARY_PATH "$component/strata" --families)
[[ " $families " == *" qwen4exp "* ]]
# Check the compiled Q4_K and mixed Q4_K/Q6_K expert branches without opening a model.
for quant in 12,12 12,14; do
    [[ $(env -u LD_LIBRARY_PATH "$component/strata" --expert-support "$quant,2048,512") == supported ]]
done
engine_version=$(env -u LD_LIBRARY_PATH "$component/strata" --version)
container_version=$(env -u LD_LIBRARY_PATH "$component/strata-q4-lite" --version)
printf '%s\n' "$engine_version" "$container_version"
[[ $engine_version == "strata $version" && $container_version == "strata-q4-lite $version" ]]
env -u LD_LIBRARY_PATH -u STRATA_W7900 "$component/strata" --help > "$scratch/w7900-help" 2>&1
rg 'VRAM; default int8|KV/state capacity \(default 524288\)' "$scratch/w7900-help"
rg -qF 'VRAM; default int8' "$scratch/w7900-help"
rg -qF -- '--check-mtp-rt DIR' "$scratch/w7900-help"
rg -qF 'KV/state capacity (default 524288)' "$scratch/w7900-help"
env -u LD_LIBRARY_PATH STRATA_W7900=0 "$component/strata" --help > "$scratch/upstream-help" 2>&1
rg -qF 'VRAM; default fp16' "$scratch/upstream-help"
rg -qF 'KV/state capacity (default 4096)' "$scratch/upstream-help"
strings "$component/strata" > "$scratch/engine-strings"
rg -x 'STRATA_W7900_(PF_BF16W|QSA_VB)' "$scratch/engine-strings"
rg -qx 'STRATA_W7900_PF_BF16W' "$scratch/engine-strings"
rg -qx 'STRATA_W7900_QSA_VB' "$scratch/engine-strings"
for name in strata strata-q4-lite strata-vision strata-vision-hip; do
    bin=$component/$name
    file "$bin"
    readelf -h -d "$bin"
    env -u LD_LIBRARY_PATH ldd -r "$bin" > "$scratch/$name.ldd"
    cat "$scratch/$name.ldd"
    if rg -q 'not found|undefined symbol' "$scratch/$name.ldd"; then exit 1; fi
    if [[ $name == strata-vision ]]; then continue; fi
    cp "$bin" "$scratch/offload/$name"
    (
        cd "$scratch/offload"
        "$ROCM_PATH/llvm/bin/llvm-objdump" --offloading "$name" > "$name.offload"
        cat "$name.offload"
        [[ $(rg -o 'gfx[0-9a-f]+' "$name.offload" | sort -u) == gfx1100 ]]
        shopt -s nullglob
        images=("$name".*--gfx1100)
        (("${#images[@]}" > 0))
        for image in "${images[@]}"; do
            readelf -h "$image" | tee "$image.header"
            rg -q 'Machine:.*AMD GPU' "$image.header"
            rg -q 'Flags:.*0x41, gfx1100' "$image.header"
        done
        printf 'GPU_CODE_OBJECTS %s %s %s\n' "$name" gfx1100 "${#images[@]}"
    )
done

archive=$out/strata-w7900-linux-x86_64-gfx1100.tar.gz
timestamp=${SOURCE_DATE_EPOCH:-$(date -u -d '2026-12-08' +%s)}
tar --sort=name --mtime="@$timestamp" --owner=0 --group=0 --numeric-owner \
    -C "$scratch" -cf - engine | gzip -n > "$archive.tmp"
gzip -t "$archive.tmp"
mv -f "$archive.tmp" "$archive"
