/* RetroDriven, 2026-12-24. GPL-2.0-only.
 * Convert the full 4:3 RGB design to 320x240 LRFORM and pack big-endian
 * words. Repeat runs use bit 31 of the count, literals are unflagged. */
#include <png.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

enum { WIDTH=320, HEIGHT=240, WORDS=WIDTH*HEIGHT/2 };
static uint32_t frame[WORDS];

static unsigned min(unsigned a, unsigned b) { return a<b?a:b; }
static unsigned max(unsigned a, unsigned b) { return a>b?a:b; }

/* Integer area sampling avoids floating-point differences between builds. */
static uint32_t pixel(const png_image *pic, const uint8_t *rgb, unsigned x, unsigned y)
{
    unsigned w=pic->width, h=pic->height;
    unsigned x0=x*w, x1=x0+w, y0=y*h, y1=y0+h;
    uint64_t sum[3]={0,0,0}, scale=255ull*w*h;
    for (unsigned j=y0/HEIGHT; j*HEIGHT<y1; ++j) {
        unsigned dy=min((j+1)*HEIGHT,y1)-max(j*HEIGHT,y0);
        for (unsigned i=x0/WIDTH; i*WIDTH<x1; ++i) {
            unsigned dx=min((i+1)*WIDTH,x1)-max(i*WIDTH,x0);
            for (unsigned k=0;k<3;++k)
                sum[k]+=(uint64_t)dx*dy*rgb[3*(j*w+i)+k];
        }
    }
    uint32_t p=0;
    for (unsigned k=0;k<3;++k) p=(p<<5)|((31*sum[k]+scale/2)/scale);
    return p;
}

static void putword(FILE *f, uint32_t word)
{
    for (int s=24; s>=0; s-=8)
        if (fputc((word>>s)&255,f)==EOF) { perror("write");exit(1); }
}

static int repeat(unsigned i)
{
    return i+2<WORDS && frame[i]==frame[i+1] && frame[i]==frame[i+2];
}

int main(int argc,char **argv)
{
    png_image pic={0};
    pic.version=PNG_IMAGE_VERSION;
    if (argc!=3) { fprintf(stderr,"usage: packart in.png out.bin\n");return 1; }
    if (!png_image_begin_read_from_file(&pic,argv[1])) {
        fprintf(stderr,"%s\n",pic.message);return 1;
    }
    if (pic.width>8192 || pic.height>8192 || pic.width*3!=pic.height*4 ||
        (pic.format & PNG_FORMAT_FLAG_ALPHA)) {
        fprintf(stderr,"Expected an opaque 4:3 PNG up to 8192 pixels wide\n");return 1;
    }
    pic.format=PNG_FORMAT_RGB;
    uint8_t *rgb=malloc(PNG_IMAGE_SIZE(pic));
    if (!rgb || !png_image_finish_read(&pic,NULL,rgb,0,NULL)) {
        fprintf(stderr,"PNG decode failed: %s\n",pic.message);return 1;
    }
    for (unsigned y=0;y<HEIGHT;y+=2)
        for (unsigned x=0;x<WIDTH;++x)
            frame[(y/2)*WIDTH+x]=(pixel(&pic,rgb,x,y)<<16)|pixel(&pic,rgb,x,y+1);
    free(rgb);
    png_image_free(&pic);
    FILE *f=fopen(argv[2],"wb");
    if (!f) {perror(argv[2]);return 1;}
    for (unsigned i=0;i<WORDS;) {
        unsigned start=i;
        if (repeat(i)) {
            while (i<WORDS && frame[i]==frame[start]) ++i;
            putword(f,0x80000000u|(i-start));
            putword(f,frame[start]);
        } else {
            do {++i;} while (i<WORDS && !repeat(i));
            putword(f,i-start);
            for (;start<i;++start) putword(f,frame[start]);
        }
    }
    return fclose(f)!=0;
}
