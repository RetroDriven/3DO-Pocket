/* RetroDriven, 2026-12-24. Rewired startup screen. GPL-2.0-only.
 * Decode directly from the boot ROM into 3DO interleaved-line VRAM.
 * The launch code calls this before the display list is enabled. */
#include "opera-boot.h"

void BannerLogo(void)
{
    u32 msys=MADAM_MSYS;
    u32 b0=1u << ((msys>>4)&6);
    u32 b1=1u << ((msys>>2)&6);
    u32 *fb=(u32 *)((((b0>>2)+(b1>>2))<<20)+0xC0000);
    const u32 *in=(const u32 *)0x03006000;
    const u32 *limit=(const u32 *)0x0301F000;
    u32 left=320*120;
    while (left && in<limit) {
        u32 tag=*in++;
        u32 n=tag & 0x7FFFFFFFUL;
        if (!n || n>left) return;
        left-=n;
        if (tag & 0x80000000UL) {
            u32 pair;
            if (in>=limit) return;
            pair=*in++;
            do { *fb++=pair; } while (--n);
        } else {
            if (n>(u32)(limit-in)) return;
            do { *fb++=*in++; } while (--n);
        }
    }
}
