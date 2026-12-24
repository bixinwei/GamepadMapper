#include "../src/GMCore.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
int main(void) {
    // iPad HD viewport (4:3) inside a modern, wide landscape phone.
    GMRect wide={0,0,960,440};
    GMRect vp=gm_viewport_rect(wide,(GMRect){(960-440*4./3)/2/960,0,(960+440*4./3)/2/960,1});
    assert(fabs((vp.maxX-vp.minX)-440*4./3)<1e-7 && fabs(vp.minX+vp.maxX-960)<1e-7);
    GMRect tall=gm_viewport_rect((GMRect){10,20,450,980},(GMRect){0,.2,1,.8});
    assert(fabs(tall.minY-212)<1e-7 && fabs(tall.maxY-788)<1e-7);
    GMRect invalid=gm_viewport_rect(wide,(GMRect){0,0,0,1});
    assert(invalid.minX==wide.minX && invalid.maxX==wide.maxX);
    printf("PASS: letterboxed HD viewport, portrait viewport, invalid metadata fallback\n");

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
    puts("PASS: legacy trigger, stick hysteresis, touch repair, fast tap and camera geometry regressions");
    // New production input model: explicit calibration, inversion, floor, and frame-safe release.
    GMStickConfig lc={.inner=.12,.outer=.95,.sensitivity=1,.power=1,.smoothingMs=8,.minimum=.08,.vertical=1};
    GMStickConfig rc={.inner=.12,.outer=.95,.sensitivity=1,.power=1.6,.smoothingMs=10,.vertical=1};
    GMPoint corrected=gm_calibrate_axes(.08,-.05,.08,-.05);
    assert(hypot(corrected.x,corrected.y)<1e-12);
    corrected=gm_calibrate_axes(1,-1,.08,-.05);
    assert(corrected.x==1&&corrected.y==-1);
    GMStickFilter a={0},b={0};
    lc.centerX=.08; lc.centerY=-.05;
    for(int i=0;i<200;i++) {
        GMStickSample z=gm_stick_pro(&a,.08+(i%2?.02:-.02),-.05,lc,1./120);
        assert(!z.active && !gm_stick_active(z.vector));
    }
    lc.centerX=lc.centerY=0;
    l=gm_stick_pro(&a,.121,0,lc,1./120); assert(l.active&&l.vector.x>=.08);
    for(int i=0;i<600;i++) {
        l=gm_stick_pro(&a,i%2?.115:.125,0,lc,1./120);
        assert(l.active&&l.vector.x>0);
        if(i%2) assert(l.vector.x<.08);
    }
    for(int i=0;i<12;i++) l=gm_stick_pro(&a,.085,0,lc,1./120);
    assert(l.active&&l.vector.x>0&&l.vector.x<.01);
    l=gm_stick_pro(&a,0,0,lc,1./120); assert(!l.active&&l.vector.x==0);
    q=gm_stick_pro(&b,.121,0,rc,1./120); assert(q.active&&q.vector.x<.001);
    q=gm_stick_pro(&b,.110,0,rc,1./120); assert(q.active&&!gm_stick_active(q.vector));
    q=gm_stick_pro(&b,.5,0,rc,1./120); assert(q.vector.x>0&&q.vector.x<.5);
    q=gm_stick_pro(&b,-1,0,rc,1./120); assert(q.vector.x==-1);
    q=gm_stick_pro(&b,0,0,rc,1./120); assert(!q.active&&q.vector.x==0);
    rc.invertX=rc.invertY=true; q=gm_stick_pro(&b,1,1,rc,1./120);
    assert(q.vector.x<0&&q.vector.y>0&&fabs(hypot(q.vector.x,q.vector.y)-1)<1e-10);
    rc.invertX=rc.invertY=false;
    assert(!gm_stick_pro(&b,NAN,0,rc,1./60).active);
    // Free direction is preserved even if joystick marker is close to the edge.
    GMPoint clippedRay=gm_drag_target((GMPoint){95,50},(GMPoint){.8,.6},20,(GMRect){0,0,100,100});
    assert(fabs(clippedRay.x-100)<1e-9&&fabs(clippedRay.y-53.75)<1e-9);
    // Compatibility mode gives game one observed frame at initial center.
    assert(!gm_hold_ready(10,10,1)); assert(gm_hold_ready(11,10,1));
    assert(gm_hold_ready(10,10,0)); assert(!gm_hold_ready(9,10,1));
    assert(fabs(gm_frame_dt(.2,1./60)-1./60)<1e-10);
    assert(fabs(gm_frame_dt(1./120,1./120)-1./120)<1e-10);
    puts("PASS: calibrated neutral and asymmetric endpoints, LS stable low-amplitude hold, RS deadzone/no drift, independent inversion, immediate release/reversal, directional edge clipping, contact warmup and stall handling");

    // Identical cumulative aim motion at 30/60/120 Hz with no sub-point quantization.
    for(int hz=30;hz<=120;hz*=2) {
        GMPoint sum={0,0};
        for(int frame=0;frame<hz*60;frame++) {
            GMPoint d=gm_camera_delta((GMPoint){.003,-.07},40,1.25,1./hz);
            sum.x+=d.x;sum.y+=d.y;
        }
        assert(fabs(sum.x-28.8)<1e-7&&fabs(sum.y+840)<1e-7);
    }
    // Long-stroke mode more than doubles available travel for asymmetric marker positions.
    GMRect zone={2,2,398,298}; GMPoint home={300,150};
    unsigned counts[2]={0};
    for(int mode=0;mode<2;mode++) {
        GMPoint point=home; double sum=0;
        for(int frame=0;frame<120*180;frame++) {
            GMPoint requested=gm_camera_delta((GMPoint){1,0},60,1,1./120);
            GMCameraPlan plan=gm_camera_plan(point,home,requested,zone,mode,false);
            assert(plan.count&&fabs(plan.remaining.x)<1e-7);
            for(size_t j=0;j<plan.count;j++) {
                GMCameraSegment seg=plan.segments[j]; if(seg.restart) counts[mode]++;
                else assert(fabs(seg.start.x-point.x)<1e-8&&fabs(seg.start.y-point.y)<1e-8);
                assert(seg.end.x>=zone.minX&&seg.end.x<=zone.maxX&&seg.end.y>=zone.minY&&seg.end.y<=zone.maxY);
                sum+=seg.end.x-seg.start.x;point=seg.end;
            }
        }
        assert(fabs(sum-240*180)<1e-5);
    }
    assert(counts[1]*2<counts[0]);
    printf("PASS: 180s full-right hold, exact 43200pt travel; center=%u vs long=%u restarts\n",counts[0],counts[1]);
    GMCameraPlan paced=gm_camera_plan((GMPoint){397,150},home,(GMPoint){4,2},zone,false,true);
    assert(paced.rolloverNeeded&&paced.count==1&&!paced.segments[0].restart&&fabs(paced.remaining.x-3)<1e-7);
    // Deterministic randomized geometry through diagonals, repeated turns, and near corners.
    unsigned random=0x12345678; GMPoint cursor=home;
    for(unsigned i=0;i<500000;i++) {
        random=random*1664525u+1013904223u; double x=((double)(random&65535)/65535-.5)*28;
        random=random*1664525u+1013904223u; double y=((double)(random&65535)/65535-.5)*28;
        GMPoint d={x,y}, sum={0,0};
        GMCameraPlan plan=gm_camera_plan(cursor,home,d,zone,true,false);
        assert(plan.count<=GM_CAMERA_SEGMENTS&&!isnan(plan.remaining.x));
        for(size_t j=0;j<plan.count;j++) {
            GMCameraSegment g=plan.segments[j];
            assert(g.start.x>=zone.minX-1e-8&&g.start.x<=zone.maxX+1e-8&&g.start.y>=zone.minY-1e-8&&g.start.y<=zone.maxY+1e-8);
            assert(g.end.x>=zone.minX-1e-8&&g.end.x<=zone.maxX+1e-8&&g.end.y>=zone.minY-1e-8&&g.end.y<=zone.maxY+1e-8);
            if(!g.restart) assert(hypot(g.start.x-cursor.x,g.start.y-cursor.y)<1e-7);
            sum.x+=g.end.x-g.start.x;sum.y+=g.end.y-g.start.y;cursor=g.end;
        }
        assert(hypot(sum.x+plan.remaining.x-d.x,sum.y+plan.remaining.y-d.y)<1e-6);
        assert(hypot(plan.remaining.x,plan.remaining.y)<1e-6);
    }
    puts("PASS: 500000 randomized camera frames, bounded paths, preserved angle and exact displacement; paced rollover exposes remainder with no phantom motion");
}
