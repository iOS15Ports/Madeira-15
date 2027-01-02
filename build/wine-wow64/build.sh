#!/bin/bash
set -euo pipefail
R="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TC="$R/toolchains/llvm-mingw-20260421-ucrt-macos-universal/bin"
export PATH="$TC:$(brew --prefix)/opt/bison/bin:$(brew --prefix)/opt/flex/bin:$PATH"
unset IPHONEOS_DEPLOYMENT_TARGET
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
MAC_TARGET="$(uname -m)-apple-macos$(sw_vers -productVersion)"
export CC="$(xcrun --sdk macosx -f clang) -target $MAC_TARGET -isysroot $SDKROOT"
export CXX="$(xcrun --sdk macosx -f clang++) -target $MAC_TARGET -isysroot $SDKROOT"
B="$R/build/wine-wow64/output"
SOURCE="$R/build/wine-wow64/source"
python3 "$R/tools/ci/patch-wine-ntdll.py"
if ! grep -q "futex-ios" "$R/wine/dlls/ntdll/sync.c"; then
    echo "wine-wow64/build.sh: sync.c missing futex-ios patch" >&2
    exit 1
fi
python3 "$R/build/wine-wow64/prepare.py" "$R/wine" "$SOURCE"
mkdir -p "$B"
if [ ! -f "$B/config.status" ]; then
    (cd "$B" && "$SOURCE/configure" --enable-win64 --enable-archs=aarch64 --without-x --without-vulkan --disable-tests)
fi
make -C "$B" -j"${JOBS:-$(sysctl -n hw.ncpu)}" \
    dlls/ntdll/aarch64-windows/ntdll.dll \
    dlls/wow64/aarch64-windows/wow64.dll \
    dlls/wow64win/aarch64-windows/wow64win.dll
cp "$B/dlls/ntdll/aarch64-windows/ntdll.dll" "$R/app/Madeira/aarch64-windows/ntdll.dll"
"$TC/aarch64-w64-mingw32-strip" --strip-debug "$R/app/Madeira/aarch64-windows/ntdll.dll"
# wow64.dll / wow64win.dll embed the 32-bit syscall thunk tables
# (ALL_SYSCALLS32 / sdwhwin32), indexed by the guest ntdll's syscall id.
# Wine 11.22 inserted the NtAlpc* entries, shifting every later id
# (NtInitializeNlsFiles 0x9e -> 0xa4, which was NtLoadKeyEx in the old
# table). Shipping the committed pre-11.22 wow64.dll next to a rebuilt
# 11.22 i386 ntdll therefore dispatched locale_init's
# NtInitializeNlsFiles(ptr, lcid, size) into NtLoadKeyEx with the size
# pointer as flags and a zeroed OBJECT_ATTRIBUTES (ObjectName NULL),
# crashing in get_nt_and_unix_names on every 32-bit game. Rebuild both
# thunk-table DLLs from the pinned wine tree, every time, so the tables
# can never drift from the guest/host syscall numbering again.
for dll in wow64 wow64win; do
    cp "$B/dlls/$dll/aarch64-windows/$dll.dll" "$R/app/Madeira/aarch64-windows/$dll.dll"
    "$TC/aarch64-w64-mingw32-strip" --strip-debug "$R/app/Madeira/aarch64-windows/$dll.dll"
done
# Guard: the rebuilt wow64.dll must carry the 11.22 Alpc thunks. If this
# string is absent the table is the old numbering and 32-bit games will
# crash at locale_init exactly as above -- fail the build instead.
if ! grep -a -q "NtAlpcAcceptConnectPort" "$R/app/Madeira/aarch64-windows/wow64.dll"; then
    echo "wine-wow64/build.sh: wow64.dll has no NtAlpcAcceptConnectPort thunk;" >&2
    echo "  its syscall table predates Wine 11.22 and will misdispatch" >&2
    echo "  NtInitializeNlsFiles (0xa4) into NtLoadKeyEx. Refusing to ship it." >&2
    exit 1
fi
# Guard: wow64win.dll must carry Wine 11.22's sdwhwin32 win32u thunks
# (NtUserSetWindowFNID / NtUserGetPointerType moved from stubs to real
# win32u imports in Wine 11.22).
wow64win_imports="$("$TC/llvm-readobj" --coff-imports "$R/app/Madeira/aarch64-windows/wow64win.dll")"
for sym in NtUserSetWindowFNID NtUserGetPointerType; do
    if ! printf '%s\n' "$wow64win_imports" | grep -q "Symbol: $sym"; then
        echo "wine-wow64/build.sh: wow64win.dll does not import $sym from win32u.dll;" >&2
        echo "  its win32k thunk table predates Wine 11.22. Refusing to ship it." >&2
        exit 1
    fi
done
python3 "$R/tools/ci/verify-wow64.py" "$R/app/Madeira"
