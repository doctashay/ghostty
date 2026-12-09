#!/usr/bin/env bash
set -eu
: "${SDKROOT:?Set SDKROOT to the Leopard SDK directory}"
: "${PPC_CC:?Set PPC_CC to the PowerPC Darwin GCC executable}"
: "${PPC_CLANG:?Set PPC_CLANG to the G4 Darwin Clang compiler wrapper}"
: "${COMPILER_RT_SRC:?Set COMPILER_RT_SRC to the compiler-rt source directory}"
: "${PPC_BUILTINS:?Set PPC_BUILTINS to the G4 compiler-rt builtins archive}"
out=$(mkdir -p "${1:?Supply a build directory}" && cd "$1" && pwd)
cd "$(dirname "$0")/../.."
export TMPDIR="$out"
app="$out/Ghostty.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
"${ZIG:-zig}" build leopard-vt-ir -Dtarget=powerpc-macos.10.5 -Dsimd=false -Dleopard-codecs=true \
    -Doptimize=ReleaseSmall -p "$out/install"
"$PPC_CLANG" -Os -c "$out/install/leopard/terminal.ll" -o "$out/terminal.o"
"$PPC_CLANG" -Os -ffreestanding -fforce-enable-int128 -c \
    "$COMPILER_RT_SRC/lib/builtins/multi3.c" -o "$out/multi3.o"
flags=(-Os -mcpu=7400 -mmacosx-version-min=10.5 -isysroot "$SDKROOT")
for src in main.m alignment.c png.c; do
    "$PPC_CC" "${flags[@]}" -std=gnu99 -c "ports/leopard/$src" -o "$out/${src%.*}.o"
done
"$PPC_CC" "${flags[@]}" -Wl,-dead_strip "$out"/{main,alignment,terminal,multi3,png}.o \
    "$PPC_BUILTINS" -framework Cocoa -o "$app/MacOS/Ghostty"
cp ports/leopard/Info.plist "$app/"
cp ports/leopard/{Ghostty.icns,GhostMark.png} "$app/Resources/"
