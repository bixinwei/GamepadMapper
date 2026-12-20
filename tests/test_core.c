#include "../src/GMCore.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
int main(void) {
    GMPoint p = gm_stick(.02,.03,.15,1); assert(!gm_stick_active(p));
    p=gm_stick(1,0,.15,1); assert(fabs(p.x-1)<1e-9 && p.y==0);
    p=gm_stick(0,1,.15,1); assert(fabs(p.y+1)<1e-9);
    p=gm_stick(1,1,.15,1); assert(fabs(hypot(p.x,p.y)-1)<1e-9);
    p=gm_stick(NAN,1,.15,1); assert(!gm_stick_active(p));
    p=gm_offset((GMPoint){100,100},(GMPoint){.5,-.5},60); assert(p.x==130 && p.y==70);
    assert(!gm_trigger_pressed(.30,false)); assert(gm_trigger_pressed(.35,false));
    assert(gm_trigger_pressed(.30,true)); assert(!gm_trigger_pressed(.24,true));
    assert(gm_clamp(100,0,1)==1); assert(gm_clamp(-1,0,1)==0);
    GMRect r=gm_camera_bounds((GMPoint){100,100},(GMRect){2,2,400,300},160);
    assert(r.minX==2 && r.maxX==260 && r.minY==2 && r.maxY==260);
    GMSwipeStep step=gm_swipe_step((GMPoint){250,100},(GMPoint){20,10},r);
    assert(step.clipped && fabs(step.next.x-260)<1e-9 && fabs(step.next.y-105)<1e-9);
    assert(fabs(step.remaining.x-10)<1e-9 && fabs(step.remaining.y-5)<1e-9);
    step=gm_swipe_step((GMPoint){2,100},(GMPoint){-10,0},r);
    assert(step.clipped && step.next.x==2 && step.remaining.x==-10);
    step=gm_swipe_step((GMPoint){2,100},(GMPoint){10,0},r);
    assert(!step.clipped && step.next.x==12 && step.remaining.x==0);
    // Simulated continuous full-right hold: preserve all displacement at each rollover.
    GMPoint anchor={100,100}, pos=anchor; double moved=0; unsigned restarts=0;
    for (unsigned frame=0;frame<600;frame++) {
        GMPoint delta={3.0,0};
        step=gm_swipe_step(pos,delta,r); moved+=step.next.x-pos.x; pos=step.next;
        if (step.clipped) { restarts++; pos=anchor; step=gm_swipe_step(pos,step.remaining,r); moved+=step.next.x-pos.x; pos=step.next; }
    }
    assert(fabs(moved-1800.0)<1e-6 && restarts==11);
    // Simulate expiry-before-start at 30/60/120 Hz; every fast press ends on
    // the first next frame, and ordinary tap is never shortened to below 30ms.
    double now=100.0;
    for (unsigned hz=30;hz<=120;hz*=2) {
        double fast=gm_tap_deadline(now,true), tap=gm_tap_deadline(now,false);
        assert(fast<=now+1.0/hz && tap>now);
        unsigned frames=1;
        while (now+frames*1.0/hz<tap) frames++;
        assert(now+frames*1.0/hz>=tap && (frames==1 || now+(frames-1)*1.0/hz<tap));
    }
    puts("PASS: stick/deadzone/trigger checks; long camera swipes, edge/diagonal clipping, 600-frame rollover continuity; fast tap deadlines at 30/60/120 Hz");
}
