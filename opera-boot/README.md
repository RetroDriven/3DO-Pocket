# Opera Boot for RetroDriven.3DO

Based on [trapexit/opera-boot](https://github.com/trapexit/opera-boot/tree/f218d9f49ee47c261df8d015ec40c83ca5019766), release 2026-11-30.
Copyright 2026 Opera Boot contributors and RetroDriven. GPL-2.0-only. Distributed without warranty. See LICENSE.

On 2026-12-24 RetroDriven replaced the launch screen with the Rewired design. The "3DO Pocket" heading and the RetroDriven, Opera Boot and openFPGA credit line are part of the source artwork in `src/rewired.png`. This illustration was generated with OpenAI image generation for the project. It depicts a stylized console. This is an independent port.

The updated Makefile uses `tools/packart.c` to convert the entire opaque 4:3 PNG to 320×240 RGB555, pair adjacent lines in 3DO LRFORM order and encode runs of repeated 32-bit words. The modified `tools/mkrom.c` bounds the packed artwork between offsets 0x6000 and 0x1EFFF. The new `src/banner.c` reads the words into VRAM before scanout begins. The launch comment identifies the Rewired banner. No change to the disc loader is needed. The upstream artwork, retail BIOS and console operating system are absent. The game disc supplies its own operating system.

The matching sources ship as OperaBoot-source.zip beside the core. The ROM is a separate program loaded at runtime. The FPGA build does not link it into the bitstream.

## Rebuild

Use a Linux filesystem, a native C compiler, libpng development headers and library (libpng-dev on Ubuntu), Python 3, make, and the [3DO DevKit](https://github.com/trapexit/3do-devkit/tree/54c277b1f2eb7b50961c56ea39a23b85075af305) with its ARM SDT tools. The Linux ARM compiler utilities are 32-bit x86 executables requiring compatible runtime libraries. From this directory in Bash run

    source /path/to/3do-devkit/activate-env
    make
    sha256sum build/opera-boot.bin

The resulting big-endian 131072-byte file is installed as Assets/3do/common/opera_boot.rom. It should have SHA-256 36ea2c72422c817388c165559a59568dada2a8acd1de1aad4faa46f8fd328f5d. To use the result for a local package, copy it to opera_boot.rom in this source directory. If you change the ROM, review the sources, update the digest and source list in scripts/package.py in the core project and check your boot path before distributing.
