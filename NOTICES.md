# Source provenance

## 3DO for MiSTer

The console RTL under `mister/rtl/` comes from [MiSTer-devel/3DO_MiSTer at 2cf0583](https://github.com/MiSTer-devel/3DO_MiSTer/tree/2cf05834f4ad5eb1cea52d7c01157295c383d5ff). Pocket adaptations include ARM6 timing, memory arbitration, external VRAM, video, and disc handling. Files modified for Pocket through 2026-12-23 include the following.

- `3DO/CLIO.sv`, `3DO/CLIO_VIDEO.sv`, `3DO/P3DO.sv`
- `3DO/MADAM.sv`, `3DO/MADAM_CPUIF.sv`, `3DO/MADAM_PLAYER.sv`, `3DO/MADAM_SPORT.sv`
- `ARM6/ARM6_CORE.sv`, `3DO_CDROM.sv`, `sdram.sv`, `vram.sv`

The upstream [MiSTer top level](https://github.com/MiSTer-devel/3DO_MiSTer/blob/2cf05834f4ad5eb1cea52d7c01157295c383d5ff/3DO.sv) carries a [GPL version 2 or later](https://www.gnu.org/licenses/old-licenses/gpl-2.0.html) notice. This port uses its own Pocket top level. Upstream file notices remain in place. See the [GPL v2 text](LICENSES/GPL-2.0.txt).

## Analogue Pocket Framework and Intel components

The Pocket project is based on [open-fpga/core-template at da3a021](https://github.com/open-fpga/core-template/tree/da3a021b1eaf742604d86d8dc9b33a6666263e6a). The interface files in `boundary/apf/` include Analogue's software terms, the reference to the [Pocket EULA](https://www.analogue.link/pocket-eula), and Intel notices in the Quartus IP wrappers. The port adapts the project settings, top level, host command handler and constraints for 3DO.

## Pocket integration

RetroDriven adapted the console for the Pocket Cyclone V FPGA. Changes include the ARM and MADAM timing paths, external video memory, SDRAM read-ahead, buffered writes, display scaling, audio timing, media changes and watchdog reset handling. The Pocket integration connects the port to the framework, controller, file picker and per-game saves.

This is an independent port. These notes record component origins and do not grant a new project-wide license. The release excludes retail firmware and disc images.

## Opera Boot

The separate boot ROM is based on [Opera Boot, release 2026-11-30](https://github.com/trapexit/opera-boot/tree/f218d9f49ee47c261df8d015ec40c83ca5019766). RetroDriven replaced the startup artwork and adjusted the build on December 24, 2026. See the [source and rebuild instructions](opera-boot/README.md) and [GPL version 2](opera-boot/LICENSE). The install ZIP includes the matching source archive and license notice in `Cores/RetroDriven.3DO/`. The ROM runs independently of the FPGA configuration. It loads the operating system supplied by the disc.
