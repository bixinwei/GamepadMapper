// SPDX-License-Identifier: MPL-2.0
#ifndef LEGACY_SURFACE_GEOMETRY_H
#define LEGACY_SURFACE_GEOMETRY_H
#include <stdbool.h>
#include <math.h>
typedef struct { double x,y,w,h; } LegacyRect;
enum { LEGACY_SURFACE_NORMAL=0, LEGACY_SURFACE_RIGHT=1, LEGACY_SURFACE_LEFT=2 };
static inline LegacyRect legacy_fit(double viewW,double viewH,double w,double h,int turn) {
    if(turn!=LEGACY_SURFACE_NORMAL){double t=w;w=h;h=t;}
    if(!(viewW>0&&viewH>0&&w>0&&h>0))return (LegacyRect){0,0,0,0};
    double scale=fmin(viewW/w,viewH/h);
    return (LegacyRect){(viewW-w*scale)/2,(viewH-h*scale)/2,w*scale,h*scale};
}
// Return -1 if a non-release touch is outside, 1 for direct guest normalized
// coordinates, 2 for content coordinates awaiting the normal guest transform.
static inline int legacy_inverse(LegacyRect r,double *x,double *y,int turn,bool release){
    if(!(r.w>0&&r.h>0))return 0;
    double u=(*x-r.x)/r.w,v=(*y-r.y)/r.h;
    if(!isfinite(u)||!isfinite(v))return -1;
    if(!release&&(u<0||u>1||v<0||v>1))return -1;
    u=fmin(1,fmax(0,u));v=fmin(1,fmax(0,v));
    if(turn==LEGACY_SURFACE_RIGHT){*x=1-v;*y=u;return 1;}
    if(turn==LEGACY_SURFACE_LEFT){*x=v;*y=1-u;return 1;}
    *x=u;*y=v;return 2;
}
#endif
