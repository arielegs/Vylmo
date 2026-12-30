// Original 12-second looping test scene. Raw RGB goes directly to FFmpeg.
#include <stdio.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
enum { W = 1920, H = 1080, N = 360, horizon = 680 };
typedef struct { double r,g,b; } Color;
static Color mix(Color a,Color b,double t) {
    t=fmax(0,fmin(t,1));
    return (Color){a.r+t*(b.r-a.r), a.g+t*(b.g-a.g), a.b+t*(b.b-a.b)};
}
static Color sky[H], base[horizon][W];
static uint8_t frame[H][W][3];
static void put(int x,int y,Color c) {
    frame[y][x][0]=c.r; frame[y][x][1]=c.g; frame[y][x][2]=c.b;
}
static double noise(int x,int layer) {
    return sin(x*.007+layer)*30+cos(x*.016+layer)*14+sin(x*.037)*5+
           sin(x*.077+layer)*2+cos(x*.152)+.7*sin(x*.31);
}
int main(void) {
    Color peach={255,150,106}, gold={255,229,157}, indigo={25,34,90};
    Color ridge[]={{165,86,121},{106,67,116},{57,50,95},{25,32,70}};
    for(int y=0;y<horizon;y++) {
        double f=y/(double)horizon;
        sky[y]=f<.45 ? mix(indigo,(Color){193,95,148},f/.45)
                     : mix((Color){193,95,148},peach,(f-.45)/.45);
    }
    for(int x=0;x<W;x++) {
        for(int y=0;y<horizon;y++) {
            double r=hypot(x-1130,y-400);
            Color c=mix(sky[y],gold,.55*exp(-r/280));
            base[y][x]=mix(c,gold,144-r);
        }
        for(int i=0;i<4;i++) {
            double d=(x-1050.)/1000.;
            int top=535+65*i-235*fabs(d)+noise(x+170*i,i)+55*sin(x*.005+3*i);
            for (int y=top;y<horizon;y++) base[y][x]=ridge[i];
        }
    }
    for(int n=0;n<N;n++) {
        double t=2*M_PI*n/N;
        for(int y=0;y<horizon;y++) for(int x=0;x<W;x++) put(x,y,base[y][x]);
        for(int y=horizon;y<H;y++) {
            double h=(y-horizon)/400.;
            double ripple=sin(y*2.7+t*3)+cos(y*.5-t*2)+sin(y*1.35+t);
            int sy=fmin(horizon-1,horizon-1-h*560+ripple*(2+16*h));
            for(int x=0;x<W;x++) {
                double w=sin(.022*x+y*.74+2*t)+sin(.009*x-y*.12-t);
                int sx=fmin(W-1,fmax(0,x+w*(2+28*h)));
                Color c=mix(base[sy][sx],(Color){21,31,76},.4+.42*h+.055*ripple+.04*w);
                double glow=1-fabs(x-1130+65*w)/(90+230*h);
                put(x,y,mix(c,gold,glow*fmax(0,ripple+w*.6-.4)*(1.2-.8*h)));
            }
        }
        if(fwrite(frame,1,sizeof frame,stdout)!=sizeof frame) return 1;
    }
}
