#include "../src/GMCore.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
int main(void) {
    // Start at the configured deadzone; release at 65% of it, without drift.
    GMStickSample sample=gm_stick_sample(.14,0,.15,1,false);
    assert(!sample.active);
    sample=gm_stick_sample(.18,0,.15,1,false); assert(sample.active && sample.vector.x>0);
    for (int frame=0;frame<100;frame++) {
        sample=gm_stick_sample(frame%2?.149:.151,0,.15,1,sample.active);
        assert(sample.active);
    }
    sample=gm_stick_sample(.10,0,.15,1,true); assert(sample.active && sample.vector.x==0);
    sample=gm_stick_sample(.09,0,.15,1,true); assert(!sample.active);
    assert(!gm_stick_sample(0,0,.15,1,true).active);
    assert(!gm_stick_sample(NAN,0,.15,1,true).active);
    assert(!gm_stick_sample(0,0,0,1,true).active);
    sample=gm_stick_sample(1,1,.15,1,false);
    assert(sample.active && fabs(hypot(sample.vector.x,sample.vector.y)-1)<1e-9);
    assert(gm_stick_keepalive_due(1,0));
    assert(!gm_stick_keepalive_due(1.05,1));
    assert(gm_stick_keepalive_due(1.08,1));
    assert(gm_stick_keepalive_due(1,2));
    for (int hz=30;hz<=120;hz*=2) {
        double last=1;
        int refreshes=0;
        for (int i=1;i<=hz*10;i++) {
            double now=1+(double)i/hz;
            if (gm_stick_keepalive_due(now,last)) {
                assert(now-last<=.075+1.0/hz+1e-9); last=now; refreshes++;
            }
        }
        assert(refreshes>=99 && refreshes<=134);
    }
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
    // A mapping is edited and persisted in visual space, never in dispatch space.
    GMRect screen={0,0,800,360};
    GMPoint visual={100,70}, unchanged=gm_touch_point(visual,screen,false);
    assert(unchanged.x==100 && unchanged.y==70);
    GMPoint dispatch=gm_touch_point(visual,screen,true);
    assert(dispatch.x==700 && dispatch.y==290);
    GMPoint restored=gm_touch_point(dispatch,screen,true);
    assert(restored.x==visual.x && restored.y==visual.y);
    // Reversed x and y around actual bounds, including non-zero origin.
    GMRect offsetScreen={10,20,810,380};
    dispatch=gm_touch_point((GMPoint){110,90},offsetScreen,true);
    assert(dispatch.x==710 && dispatch.y==310);
    // Both endpoints of every stick swipe are inverted, not just the anchor.
    GMPoint right=gm_offset(visual,(GMPoint){1,0},25);
    GMPoint up=gm_offset(visual,(GMPoint){0,-1},25);
    dispatch=gm_touch_point(visual,screen,true);
    GMPoint dr=gm_touch_point(right,screen,true), du=gm_touch_point(up,screen,true);
    assert(dr.x==dispatch.x-25 && dr.y==dispatch.y);
    assert(du.x==dispatch.x && du.y==dispatch.y+25);
    // The same transformation applies to clipped endpoints and renewed contacts.
    GMRect swipeLimits=gm_camera_bounds(visual,(GMRect){2,2,798,358},100);
    step=gm_swipe_step((GMPoint){190,70},(GMPoint){20,0},swipeLimits);
    GMPoint clipped=gm_touch_point(step.next,screen,true);
    assert(step.clipped && clipped.x==600 && clipped.y==290);
    GMPoint continued=gm_offset(visual,step.remaining,1);
    GMPoint reseeded=gm_touch_point(continued,screen,true);
    assert(reseeded.x==690 && reseeded.y==290);
    assert(gm_touch_repair_side(GM_TOUCH_LEFT,GM_TOUCH_LEFT));
    assert(!gm_touch_repair_side(GM_TOUCH_LEFT,GM_TOUCH_RIGHT));
    assert(!gm_touch_repair_side(GM_TOUCH_RIGHT,GM_TOUCH_LEFT));
    assert(gm_touch_repair_side(GM_TOUCH_RIGHT,GM_TOUCH_RIGHT));
    assert(!gm_touch_repair_side(GM_TOUCH_OFF,GM_TOUCH_OFF));
    assert(!gm_touch_repair_side(GM_TOUCH_OFF,GM_TOUCH_LEFT));
    assert(!gm_touch_repair_side(GM_TOUCH_UNKNOWN,GM_TOUCH_LEFT));
    assert(!gm_touch_repair_side(GM_TOUCH_LEFT,GM_TOUCH_UNKNOWN));
    assert(gm_touch_repair_side(GM_TOUCH_UNKNOWN,GM_TOUCH_UNKNOWN));
    // Separate profiles, radial curve, saturation, and immediate neutral.
    GMStickFilter left={0}, rightFilter={0};
    GMStickSample l=gm_stick_advanced(&left,.5,0,.15,.97,1,1,12,1./60);
    GMStickSample q=gm_stick_advanced(&rightFilter,.5,0,.15,.97,1,1.45,12,1./60);
    assert(l.active && q.active && q.vector.x<l.vector.x);
    q=gm_stick_advanced(&rightFilter,.98,0,.15,.97,1,1.45,12,1./60);
    assert(fabs(q.vector.x-1)<1e-9);
    q=gm_stick_advanced(&rightFilter,-1,0,.15,.97,1,1.45,45,1./120);
    assert(q.vector.x==-1); // deliberate reversal is never delayed
    q=gm_stick_advanced(&rightFilter,0,0,.15,.97,1,1.45,45,1./120);
    assert(!q.active && q.vector.x==0 && q.vector.y==0);
    q=gm_stick_advanced(&rightFilter,.18,0,.15,.97,1,1,12,1./120);assert(q.active);
    q=gm_stick_advanced(&rightFilter,.12,0,.15,.97,1,1,12,1./120);assert(q.active && q.vector.x==0);
    q=gm_stick_advanced(&rightFilter,.05,0,.15,.97,1,1,12,1./120);assert(!q.active);
    q=gm_stick_advanced(&rightFilter,1,1,.15,.97,1,1.45,12,1./120);
    assert(fabs(hypot(q.vector.x,q.vector.y)-1)<1e-9);
    q=gm_stick_advanced(&rightFilter,NAN,0,.15,.97,1,1,12,1./120); assert(!q.active && q.vector.x==0);
    // Small input jitter is damped at high refresh, while a large move and release remain immediate.
    GMStickFilter noisy={0}, direct={0};
    gm_stick_advanced(&noisy,.5,0,.1,1,1,1,45,1./120);
    gm_stick_advanced(&direct,.5,0,.1,1,1,1,0,1./120);
    q=gm_stick_advanced(&noisy,.52,0,.1,1,1,1,45,1./120);
    l=gm_stick_advanced(&direct,.52,0,.1,1,1,1,0,1./120);
    assert(q.vector.x<l.vector.x && q.vector.x>(.5-.1)/.9);
    q=gm_stick_advanced(&noisy,1,0,.1,1,1,1,45,1./120);assert(q.vector.x==1);
    q=gm_stick_advanced(&noisy,0,0,.1,1,1,1,45,1./120);assert(!q.active && q.vector.x==0);
    // Integrated time after the start delay is independent of display cadence.
    for(int hz=30;hz<=120;hz*=2) {
        GMRecoil rc={0}; double t=2, sum=0, dt=1.0/hz;
        assert(gm_recoil_delta(&rc,true,t,dt,150,42,false)==0);
        for(int i=1;i<=hz*3;i++) {
            double dy=gm_recoil_delta(&rc,true,t+i*dt,dt,150,42,false);
            sum+=dy;
            if(i*dt<=.15) assert(dy<1e-9);
            assert(dy<=42*dt+1e-9);
        }
        assert(fabs(sum-42*2.85)<1e-6);
        assert(gm_recoil_delta(&rc,false,t+3+dt,dt,150,42,false)==0 && !rc.active);
        assert(gm_recoil_delta(&rc,true,t+4,dt,150,42,false)==0);
        assert(gm_recoil_delta(&rc,false,t+4+dt,dt,150,42,false)==0);
        // Manual aim continues when compensation stops, and horizontal input is unaffected.
        GMPoint both=gm_camera_delta((GMPoint){.6,-.5},50,1.2,dt,3),
                manual=gm_camera_delta((GMPoint){.6,-.5},50,1.2,dt,0);
        assert(fabs(both.x-manual.x)<1e-9 && fabs(both.y-manual.y-3)<1e-9);
        // A reversed compensation applies in the opposite direction.
        assert(gm_recoil_delta(&rc,true,t+5,dt,0,42,true)==0);
        assert(gm_recoil_delta(&rc,true,t+5+dt,dt,0,42,true)<0);
    }
    puts("PASS: advanced stick shaping, independent curves, deadzone hysteresis, adaptive jitter suppression and immediate release; 30/60/120 Hz compensation time integration, fire stop/restart, directional mix and reverse");
    puts("PASS: left-stick hysteresis, stable hold refresh at 30/60/120 Hz; stick/deadzone/trigger checks; long camera swipes, edge/diagonal clipping, 600-frame rollover continuity; fast tap deadlines at 30/60/120 Hz; touch correction geometry, current/previous deltas, per-landscape-side gating and default off");
}
