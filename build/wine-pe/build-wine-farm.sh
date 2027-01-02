#!/bin/bash
# Rebuild Wine-owned PE binaries (arm64ec-windows, aarch64-windows, and
# vulkan/arm64ec-windows) from the pinned wine submodule and stage ONLY
# Wine-owned outputs into build/wine-pe/stage/ for CI caching.
#
# Preserves ownership boundaries:
#   - Does NOT touch DXMT PE DLLs (d3d11/d3d9/dxgi/winemetal/etc.)
#   - Does NOT touch FEX PE DLLs (xtajit64.dll / xtajit.dll)
#   - Does NOT touch arm64ec-windows/ntdll.dll (owned by build-ntdll.sh)
#   - Does NOT touch aarch64-windows/{ntdll,wow64,wow64win}.dll (owned by build/wine-wow64/build.sh)
#   - Does NOT touch madeira-d3d12 / dockhost / wineios.drv / custom DLLs
set -euo pipefail

R="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TC="$R/toolchains/llvm-mingw-20260421-ucrt-macos-universal/bin"
[ -d "$TC" ] || { echo "build-wine-farm.sh: llvm-mingw missing at $TC" >&2; exit 1; }

BREW_PREFIX="$(brew --prefix 2>/dev/null || echo /opt/homebrew)"
export PATH="$TC:$BREW_PREFIX/opt/bison/bin:$BREW_PREFIX/opt/flex/bin:$BREW_PREFIX/bin:$PATH"
unset IPHONEOS_DEPLOYMENT_TARGET
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export CC=/usr/bin/clang
export CXX=/usr/bin/clang++
export JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"

STAGE="$R/build/wine-pe/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE/arm64ec-windows" "$STAGE/aarch64-windows" "$STAGE/vulkan/arm64ec-windows"

echo "=== [wine-pe-farm] 1/4: ARM64EC Wine DLLs (excluding ntdll, DXMT, FEX, custom) ==="
arm64ec_mods=()
while IFS= read -r m; do
    [ -n "$m" ] || continue
    [ "$m" = ntdll ] && continue
    arm64ec_mods+=("$m")
done < <(python3 "$R/build/windows-runtime/targets.py" arm64ec list)

# Ensure media/DXVA builtins required by games are built from the same Wine pin
# even if not tracked in git yet.
for extra in dxva2 msmpeg2vdec mfplay msauddecmft; do
    case " ${arm64ec_mods[*]} " in
        *" $extra "*) ;;
        *) arm64ec_mods+=("$extra") ;;
    esac
done

echo "  ARM64EC Wine modules: ${#arm64ec_mods[@]}"
bash "$R/build/wine-pe/build-modules.sh" "${arm64ec_mods[@]}"

while IFS= read -r name; do
    [ -n "$name" ] || continue
    [ "$name" = ntdll.dll ] && continue
    if [ -f "$R/app/Madeira/arm64ec-windows/$name" ]; then
        cp -p "$R/app/Madeira/arm64ec-windows/$name" "$STAGE/arm64ec-windows/$name"
    fi
done < <(python3 "$R/build/windows-runtime/targets.py" arm64ec names)
for extra_dll in dxva2.dll msmpeg2vdec.dll mfplay.dll msauddecmft.dll; do
    if [ -f "$R/app/Madeira/arm64ec-windows/$extra_dll" ]; then
        cp -p "$R/app/Madeira/arm64ec-windows/$extra_dll" "$STAGE/arm64ec-windows/$extra_dll"
    fi
done

echo "=== [wine-pe-farm] 2/4: Vulkan isolated ARM64EC Wine DLLs ==="
DEST="$R/app/Madeira/vulkan/arm64ec-windows" UNDELAY=0 \
    bash "$R/build/wine-pe/build-modules.sh" winevulkan vulkan-1
for vk_dll in winevulkan.dll vulkan-1.dll; do
    if [ -f "$R/app/Madeira/vulkan/arm64ec-windows/$vk_dll" ]; then
        cp -p "$R/app/Madeira/vulkan/arm64ec-windows/$vk_dll" "$STAGE/vulkan/arm64ec-windows/$vk_dll"
    fi
done

echo "=== [wine-pe-farm] 3/4: AArch64 Wine modules (excluding ntdll/wow64/wow64win, DXMT, FEX, custom) ==="
python3 "$R/build/windows-runtime/targets.py" aarch64 install --skip-wow64-loader
while IFS= read -r name; do
    [ -n "$name" ] || continue
    if [ -f "$R/app/Madeira/aarch64-windows/$name" ]; then
        cp -p "$R/app/Madeira/aarch64-windows/$name" "$STAGE/aarch64-windows/$name"
    fi
done < <(python3 "$R/build/windows-runtime/targets.py" aarch64 names --skip-wow64-loader)

echo "=== [wine-pe-farm] 4/4: Transitive import closure & Wine 11.22 PE sanity checks ==="
python3 "$R/build/windows-runtime/targets.py" closure --stage "$STAGE"

python3 - "$STAGE" <<'PY'
import pathlib, struct, sys

stage = pathlib.Path(sys.argv[1])
for arch in ("arm64ec-windows", "aarch64-windows"):
    u32 = stage / arch / "user32.dll"
    assert u32.is_file() and u32.stat().st_size > 100_000, f"missing/invalid {u32}"

    bcrypt = stage / arch / "bcrypt.dll"
    assert bcrypt.is_file(), f"missing {bcrypt}"
    bdata = bcrypt.read_bytes()
    assert b"__wine_init_unix_call" not in bdata, (
        f"{bcrypt} still calls __wine_init_unix_call (pre-11.22 bcrypt.dll); "
        "Wine 11.22 bcrypt must be SymCrypt PE-only"
    )

    ogl = stage / arch / "opengl32.dll"
    assert ogl.is_file(), f"missing {ogl}"
    odata = ogl.read_bytes()
    pe = struct.unpack_from("<I", odata, 0x3C)[0]
    assert odata[pe:pe+4] == b"PE\0\0", f"{ogl}: bad PE signature"
    opt_magic = struct.unpack_from("<H", odata, pe + 24)[0]
    assert opt_magic == 0x20B, f"{ogl}: expected PE32+ (0x20b), got {opt_magic:#x}"
    image_base = struct.unpack_from("<Q", odata, pe + 24 + 24)[0]
    assert image_base >= 0x100000000, (
        f"{ogl}: ImageBase={image_base:#x} is below 4GB (pre-11.22 0x7a800000 bug)"
    )
    print(f"  [OK] {arch}: user32={u32.stat().st_size}B, bcrypt=PE-only, opengl32 ImageBase={image_base:#x}")
PY

arm_cnt="$(find "$STAGE/arm64ec-windows" -type f | wc -l | tr -d ' ')"
aa_cnt="$(find "$STAGE/aarch64-windows" -type f | wc -l | tr -d ' ')"
vk_cnt="$(find "$STAGE/vulkan/arm64ec-windows" -type f | wc -l | tr -d ' ')"
echo "=== [wine-pe-farm] DONE: staged arm64ec=$arm_cnt, aarch64=$aa_cnt, vulkan=$vk_cnt ==="
