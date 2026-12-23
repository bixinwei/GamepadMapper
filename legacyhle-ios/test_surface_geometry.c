// SPDX-License-Identifier: MPL-2.0
#include "legacy_surface_geometry.h"
#include <assert.h>
#include <stdio.h>
static bool near(double a,double b){return fabs(a-b)<1e-8;}
int main(void){
    // Portrait HD renderbuffer fitted into landscape phone viewport.
    LegacyRect p=legacy_fit(960,440,768,1024,LEGACY_SURFACE_LEFT);
    assert(near(p.w,440*4./3)&&near(p.h,440)&&near(2*p.x+p.w,960));
    LegacyRect n={p.x/960,p.y/440,p.w/960,p.h/440};
    // In both orientations the same visible coordinate reaches the guest
    // with complementary left/right transforms.
    double x=n.x+.25*n.w,y=n.y+.75*n.h;
    assert(legacy_inverse(n,&x,&y,LEGACY_SURFACE_RIGHT,false)==1&&near(x,.25)&&near(y,.25));
    x=n.x+.25*n.w;y=n.y+.75*n.h;
    assert(legacy_inverse(n,&x,&y,LEGACY_SURFACE_LEFT,false)==1&&near(x,.75)&&near(y,.75));
    x=0;y=.5;
    assert(legacy_inverse(n,&x,&y,LEGACY_SURFACE_RIGHT,false)==-1);
    assert(legacy_inverse(n,&x,&y,LEGACY_SURFACE_RIGHT,true)==1&&near(x,.5)&&near(y,0));
    x=n.x+.75*n.w;y=n.y+.25*n.h;
    assert(legacy_inverse(n,&x,&y,LEGACY_SURFACE_NORMAL,false)==2&&near(x,.75)&&near(y,.25));
    puts("PASS: HD aspect fit, inverse left/right orientation, black-bar rejection, release clamping");
}
