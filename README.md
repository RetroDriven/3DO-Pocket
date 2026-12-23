# 3DO for the Analogue Pocket

**Pocket Firmware **2.3 or newer**

Play single-track 3DO games on the Analogue Pocket or Dock. This port of [3DO for MiSTer](https://github.com/MiSTer-devel/3DO_MiSTer) supports ISO and BIN/CUE images, per-game saves and disc changes. Some games may run slowly or have video and audio issues. Please report any issues that you find.

## Quick start

1. Back up your saves. Extract the Zip file from the latest Release to the **root** of the microSD card. Merge the files/folders. You should see `Cores/RetroDriven.3DO/core.json` directly under the card root.
2. Rename your own **Panasonic FZ-1 BIOS** from `panafz1.bin` to **`cd_bios.rom`**. Place it in **`Assets/3do/common/`**. The BIOS is required to boot.
3. Put your game images in the same folder or in subfolders. For a BIN/CUE pair, keep both files together.
4. Safely eject the card and insert it into your Pocket. Open **openFPGA → 3DO**, select **RetroDriven.3DO** if prompted, then choose an ISO or CUE. The BIOS animation starts automatically.

The install ZIP contains the core and platform files. Supply your own BIOS and games. GitHub's **Code → Download ZIP** gives you the project source. Use the **Pocket install ZIP** for your card.

### Which BIOS should I use?

| Check | Tested BIOS |
| --- | --- |
| Model | Panasonic 3DO FZ-1, NTSC |
| Common filename | `panafz1.bin` |
| Required path on the card | `Assets/3do/common/cd_bios.rom` |
| Exact size | 1,048,576 bytes (1 MiB) |
| MD5 | `f47264dd47fe30f73ab3c010015c155b` |

The dump used for testing matches the [Panasonic FZ-1 entry in Libretro's BIOS reference](https://docs.libretro.com/library/opera/). Other revisions are unverified. Keep one copy at the path above. On Windows, enable **View → Show → File name extensions** before renaming to avoid `cd_bios.rom.bin`.

<details>
<summary>Verify the BIOS on Windows</summary>

Open PowerShell in the card's `Assets/3do/common` folder. Run these commands and compare the size and hash to the table. Uppercase and lowercase hash letters are equivalent.

```powershell
(Get-Item -LiteralPath .\cd_bios.rom).Length
(Get-FileHash -LiteralPath .\cd_bios.rom -Algorithm MD5).Hash
```

</details>

### Example card layout

```text
microSD/
├── Assets/3do/common/
│   ├── cd_bios.rom
│   ├── Game.iso
│   ├── Another Game.bin
│   ├── Another Game.cue
├── Cores/RetroDriven.3DO/
│   ├── bitstream.rbf_r
│   ├── core.json
│   └── … other core files
├── Platforms/3do.json
└── Saves/3do/common/
    └── Game.sav                 (created after saving and quitting)
```

## Game formats

| Format | What to select | Requirements |
| --- | --- | --- |
| ISO | `.iso` | One data track with 2,048-byte sectors. |
| BIN + CUE | `.cue` | One quoted BINARY file and one MODE1/2352 or MODE1/2048 track with INDEX 01. CUE size limit is 4,096 bytes. |

Only the CUE appears in the picker for a pair. Its FILE line must match the BIN filename exactly, including spaces and extension. Here is an example for a raw Mode 1 image with 2,352 bytes per sector.

```text
FILE "Game.bin" BINARY
  TRACK 01 MODE1/2352
    INDEX 01 00:00:00
```

Use the track type and index from your dump. Renaming a BIN to ISO does not convert its sectors. Multi-track images, separate CD audio tracks, Mode 2, CHD and compressed archives are unsupported.

## Controls

| Pocket | 3DO |
| --- | --- |
| D-pad | D-pad |
| A / B / X | A / B / C |
| L / R | L / R |
| Start | P (Pause) |
| Select | X |

**Pocket X sends 3DO C.** If a game asks you to press the 3DO X button, press **Select**.

## Core Settings

Open the Pocket menu during play. Close it after choosing a game, disc or reset action.

| Option | When to use it |
| --- | --- |
| **Load Game** | Start a different title with its own save. Quit first if you need to write your current save to the card. |
| **Load Disc** | Respond to an in-game disc prompt while keeping the original game's save. |
| **Screen Size** | Change the display during play. Your selection persists. |
| **Reset Game** | Restart the selected disc, including after a reset to the BIOS. |
| **Reset Core to BIOS** | Start the BIOS with the virtual tray empty. Use Load Game to select a title. |

### Screen Size

| Option | Handheld picture | Good for |
| --- | --- | --- |
| **Stretch to Fill** (default) | Fits the complete picture to the Pocket screen. Shapes may look taller. | Using the entire screen without cutting off content. |
| **Original 4:3** | Shows the complete picture at 4:3 with borders above and below. | Preserving proportions and all HUD elements. |
| **Crop to 4:3** | Removes the top and bottom edges, then displays the remaining picture at 4:3. | Letterboxed titles with black bars inside the game image. |
| **Crop + Stretch** | Removes the same edges and fills the handheld screen. | Reducing both in-game and handheld borders. |

Both crop modes remove 20 lines at the top and 22 at the bottom, leaving 198 of 240 lines. If text or scores disappear, choose a full-picture mode. The **Dock always uses 4:3**. Cropping still applies on the Dock.

## Saving progress

**Save inside the game, wait for it to finish, then choose Quit in the Pocket menu.** Quit writes the game's 32 KiB of NVRAM to the card. Reset keeps NVRAM in memory. Use Quit before powering off, removing the card or switching games when progress matters.

A game at `Assets/3do/common/Game.iso` uses `Saves/3do/common/Game.sav`. Keep game filenames and folders stable. Give unrelated titles different base names. Pocket sleep and save states are unsupported.

## Changing discs

1. Launch Disc 1 normally. At a disc prompt, open **Core Settings → Load Disc**.
2. Choose the requested ISO or CUE and close the menu. The virtual tray opens and closes automatically.
3. Allow the game to continue. Some games replay the startup logos. In *Supreme Warrior*, the logos and a short section of the intro appeared before the Disc 2 fight.
4. After saving, choose **Quit**. Launch the same starting file next time to keep using the same save. Opening Disc 2 through **Load Game** can create a separate save.

## Troubleshooting

| Symptom | First check |
| --- | --- |
| Black screen at startup | Check firmware, the exact BIOS path, size and MD5. Check that the ZIP was extracted to the card root. |
| BIOS plays but the game never starts | Check the image format and the quoted BIN filename. Quit, reopen the core and select the ISO or CUE again. |
| Game is missing from the picker | A BIN needs its matching CUE. Extract archives before copying them to the card. |
| Save appears empty | Check the original game name, folder and starting disc. Confirm that you used Quit after saving. |

<details>
<summary>Read the gray CD, RD, LBA, PC and CPU values</summary>

These read-only hexadecimal values help diagnose stalls. Photograph Core Settings, return to the game for ten seconds, then reopen the menu and take another photo before resetting.

| Value | Meaning |
| --- | --- |
| CD | Mount stage and loader error in the first two digits. After mounting, the low 19 bits give the sector count. |
| RD | Completed sectors since insertion in the last six digits. The high bit records a drive error. |
| LBA | Last logical sector requested. Zero can also mean no request yet. |
| PC | Sampled ARM instruction address. The same address can repeat in a wait loop. |
| CPU | Reset count in the first two digits and a wrapping execution counter in the last six. |

</details>

For bug reports, include the core and Pocket firmware versions, game title, region, format, steps to reproduce and what happens after a fresh launch. For slowdowns, mention where they start and whether audio also slows. Please leave BIOS files, game images and saves out of reports.

## Credits

Thanks to the [3DO for MiSTer contributors](https://github.com/MiSTer-devel/3DO_MiSTer), the [Analogue openFPGA framework](https://github.com/open-fpga/core-template) and Pocket testers. See [source origins and notices](NOTICES.md).
