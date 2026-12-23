# Ghostty for PowerPC Macs

This fork runs [Ghostty’s terminal core](https://github.com/ghostty-org/ghostty) on Mac OS X 10.5 Leopard. A native Objective-C frontend opens a login shell, draws text with AppKit and displays Kitty graphics with Core Graphics.

[Leopard source](../ports/leopard/) · [G4 build script](../ports/leopard/build-g4.sh) · [Earlier 1.3.0 branch](https://github.com/doctashay/ghostty/tree/leopard/1.3.0) · [Upstream README](../README.md)

![Ghostty 1.3.0 on a Power Mac G5 Quad showing Mac OS X 10.5.8, the PowerPC architecture and terminal self-test output](ghostty-leopard.png)

*Ghostty 1.3.0, PPC64 build running on a Power Mac G5 Quad with Leopard 10.5.8.*

## Which version should I use?

| Version | Status |
| --- | --- |
| `leopard/1.4.0` | Development source. The included build script targets 32-bit PowerPC G4 (7400). |
| `leopard/1.3.0` | Earlier port. The G4 and PPC64 builds both passed the terminal self-test on a G5 Quad running 10.5.8. |

There is no prebuilt Leopard download in this fork’s GitHub Releases. The upstream macOS downloads target newer Macs.

## How the port works

- [Cocoa frontend](../ports/leopard/main.m) opens a pseudo-terminal with `forkpty`, handles keyboard and mouse input, and draws the terminal in a single window. It sets `TERM=vt100` and uses `$SHELL`, falling back to `/bin/bash`.
- [Zig bridge](../ports/leopard/terminal.zig) feeds shell output into Ghostty’s VT parser and exposes text, colors, cursor position and image placements to Cocoa.
- [Kitty graphics](../ports/leopard/codecs.zig) uses Zig for zlib decompression and [Core Graphics for PNG decoding](../ports/leopard/png.c).
- [Runtime compatibility](../ports/leopard/alignment.c) supplies memory alignment and locking functions missing from Leopard.

## Build the G4 app

Start from the repository root on a cross-compilation host. The [build manifest](../build.zig.zon) specifies Zig 0.17.0 as the minimum. The build also needs a Leopard SDK and a PowerPC Darwin toolchain. Supply these environment variables before running the script.

| Variable | Set it to |
| --- | --- |
| `SDKROOT` | Mac OS X 10.5 SDK directory |
| `PPC_CC` | PowerPC Darwin GCC executable with Objective-C support |
| `PPC_CLANG` | Clang wrapper targeting PowerPC G4 Darwin |
| `COMPILER_RT_SRC` | compiler-rt source directory containing `lib/builtins/multi3.c` |
| `PPC_BUILTINS` | G4 compiler-rt builtins archive |
| `ZIG` | Optional path to Zig. Defaults to `zig` on your PATH. |

```sh
bash ports/leopard/build-g4.sh "$PWD/out-g4"
```

Zig emits LLVM IR for the terminal core. Clang compiles the IR, then GCC links it with the Cocoa frontend. Copy `out-g4/Ghostty.app` to your Leopard Mac.

## Check the build

On the Mac, run the following from the folder containing the app.

```sh
./Ghostty.app/Contents/MacOS/Ghostty --self-test && open Ghostty.app
```

The 1.4.0 self-test checks terminal escape sequences and Kitty image insertion and deletion. It prints `XY!` during the text check. The command opens the app only if the entire test exits successfully.
