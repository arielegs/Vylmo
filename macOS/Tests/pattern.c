// Limited range 10-bit YUV420, D65 neutral patches. Top quarter left to right:
// 10, 100, 400, 1000 cd/m². A moving ramp below them proves frame progression.
#include <math.h>
#include <stdio.h>
#include <stdint.h>
enum { W=3840,H=2160 };
static uint16_t y[H][W], chroma[W*H/2];
static uint16_t pq(double nits) {
    double l=pow(nits/10000.,2610./16384.);
    return lround(64+876*pow((3424./4096.+2413./128.*l)/(1+2392./128.*l),2523./32.));
}
int main(void) {
    uint16_t patches[]={pq(10),pq(100),pq(400),pq(1000)};
    for(int i=0;i<W*H/2;i++) chroma[i]=512;
    for(int j=0;j<H;j++) for(int i=0;i<W;i++)
        y[j][i]=j<540 ? patches[i/960] : pq(1+j*.012);
    uint16_t ramp[W];
    for(int i=0;i<W;i++) ramp[i]=pq(2+170.*i/W);
    for(int f=0;f<216;f++) {
        for(int j=780;j<1620;j++) for(int i=0;i<W;i++)
            y[j][i]=ramp[(i+f*19)%W];
        if(fwrite(y,1,sizeof y,stdout)!=sizeof y ||
           fwrite(chroma,1,sizeof chroma,stdout)!=sizeof chroma) return 1;
    }
}
