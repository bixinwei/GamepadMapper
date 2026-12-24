/* Portable, deterministic qualification of the same C math used by GMMapper.
 * No UIKit, physical controller, wall-clock frame timing or game verification. */
#include "../src/GMCore.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdint.h>

static double norm(GMPoint p) { return hypot(p.x,p.y); }
static GMPoint add(GMPoint a,GMPoint b) { return (GMPoint){a.x+b.x,a.y+b.y}; }
static GMPoint sub(GMPoint a,GMPoint b) { return (GMPoint){a.x-b.x,a.y-b.y}; }
static int in(GMPoint p,GMRect r) { return p.x>=r.minX-1e-6&&p.x<=r.maxX+1e-6&&p.y>=r.minY-1e-6&&p.y<=r.maxY+1e-6; }
static const GMStickConfig left={.inner=.12,.outer=.95,.sensitivity=1,.power=1,.smoothingMs=8,.minimum=.08,.vertical=1};
static const GMStickConfig right={.inner=.12,.outer=.95,.sensitivity=1,.power=1.6,.smoothingMs=10,.vertical=1};

static void budget_test(void) {
    GMPoint input={4,0},carry={0},sum={0};
    for(int i=0;i<5;i++) {
        GMCameraBudget b=gm_camera_budget(carry,input);
        GMPoint delivered=i==0?(GMPoint){0,0}:b.request;
        assert(norm(b.request)<=5+1e-9);
        sum=add(sum,delivered); carry=gm_camera_carry(b,delivered);
    }
    assert(norm(sub(sum,(GMPoint){20,0}))<1e-9&&norm(carry)<1e-9);
    for(int i=0;i<1000;i++) {
        GMCameraBudget b=gm_camera_budget(carry,input);carry=gm_camera_carry(b,(GMPoint){0,0});
        assert(norm(carry)<=12+1e-9);
    }
    GMCameraBudget b=gm_camera_budget(carry,(GMPoint){-4,0});
    assert(b.request.x==-4&&norm(b.deferred)==0); // reverse without stale positive motion
    b=gm_camera_budget(carry,(GMPoint){0,-4});assert(b.request.x==0&&b.request.y==-4);
    b=gm_camera_budget(carry,(GMPoint){0,0});assert(norm(gm_camera_carry(b,(GMPoint){0,0}))==0);
    b=gm_camera_budget((GMPoint){NAN,INFINITY},input);assert(b.request.x==4);
    puts("PASS: warmup/rollover debt: exact recovery, <=25% catch-up, <=3-frame carry, zero stale reversal/neutral motion");
}

static void filters(void) {
    GMStickFilter f={0},base={0},l={0},r={0};
    GMStickConfig unfiltered=right;unfiltered.smoothingMs=0;
    double before=0,after=0;
    for(unsigned i=0;i<24000;i++) {
        double y=i%2?.027:-.027;
        GMStickSample a=gm_stick_pro(&base,1,y,unfiltered,1./120);
        GMStickSample b=gm_stick_pro(&f,1,y,right,1./120);
        assert(b.active&&fabs(norm(b.vector)-1)<1e-10);
        if(i>10){ before+=a.vector.y*a.vector.y;after+=b.vector.y*b.vector.y; }
    }
    double improvement=1-sqrt(after/before);
    assert(improvement>=.35);
    GMStickSample s=gm_stick_pro(&f,-1,0,right,1./120);assert(s.vector.x==-1&&s.vector.y==0);
    s=gm_stick_pro(&f,0,0,right,1./120);assert(!s.active&&norm(s.vector)==0);
    // Right stick micro-aim isn't quantized by the old 0.001 stick threshold.
    s=gm_stick_pro(&f,.121,0,right,1./120);
    assert(s.active&&s.vector.x>1e-7&&s.vector.x<.001);
    assert(gm_camera_delta(s.vector,50,1,1./120).x>1e-7);
    // Ten simulated minutes at full LS while RS alternates small aim/flick/neutral.
    for(int i=0;i<120*600;i++) {
        double t=i/120.;double angle=t*.03;
        GMStickSample ls=gm_stick_pro(&l,cos(angle),sin(angle),left,1./120);
        double rx=(i%127<30)?0:(i%127<60?.13:((i%127<90)?1:-1));
        GMStickSample rs=gm_stick_pro(&r,rx,0,right,1./120);
        assert(ls.active&&norm(ls.vector)>.999-1e-8&&norm(ls.vector)<=1.00000001);
        if(rx==0)assert(!rs.active&&norm(rs.vector)==0);
        assert(norm(rs.vector)<=1.00000001);
    }
    printf("PASS: full-rim angular jitter RMS reduced %.1f%% in deterministic alternating noise; full-speed radius preserved; 600s concurrent LS/RS\n",improvement*100);
}

static void trajectories(void) {
    // Actual content rectangles, including letterboxed 4:3 inside landscape phone.
    GMRect sizes[]={{2,2,438,954},{2,2,958,438},{188,2,772,438},{2,2,1022,766}};
    unsigned cases=0; uint64_t frames=0,rollovers=0; double worstLoss[3]={0},maxStep=0;
    const double dirs[8][2]={{1,0},{-1,0},{0,1},{0,-1},{.7071067811865476,.7071067811865476},{-.7071067811865476,.7071067811865476},{.7071067811865476,-.7071067811865476},{-.7071067811865476,-.7071067811865476}};
    for(unsigned z=0;z<sizeof sizes/sizeof sizes[0];z++) {
        GMRect v=sizes[z];double width=v.maxX-v.minX,height=v.maxY-v.minY,shortSide=fmin(width,height);
        GMPoint anchor={v.minX+width*.73,v.minY+height*.45};GMRect lim=gm_camera_bounds(anchor,v,shortSide*.55);
        for(int hz=30;hz<=120;hz*=2) for(unsigned direction=0;direction<8;direction++) for(int mode=0;mode<3;mode++) {
            // mode 0: immediate anchor; 1: immediate long strokes; 2: paced long strokes + warmup.
            GMPoint pos=anchor,carry={0},total={0},desired={0};int warm=1,pending=0;
            for(int i=0;i<hz*60;i++) {
                double dt=1.0/hz;
                GMPoint delta=gm_camera_delta((GMPoint){dirs[direction][0],dirs[direction][1]},shortSide*.115,1,dt);
                GMCameraBudget b=gm_camera_budget(carry,delta); GMPoint applied={0};desired=add(desired,delta);
                if(pending) {pos=gm_camera_seed(anchor,lim,delta,true);pending=0;warm=1;}
                if(warm) warm=0;
                else {
                    GMCameraPlan p=gm_camera_plan(pos,anchor,b.request,lim,mode!=0,mode==2);
                    for(size_t j=0;j<p.count;j++) {
                        GMCameraSegment seg=p.segments[j];assert(in(seg.start,lim)&&in(seg.end,lim));
                        if(seg.restart)rollovers++;else assert(norm(sub(seg.start,pos))<1e-6);
                        GMPoint moved=sub(seg.end,seg.start);applied=add(applied,moved);pos=seg.end;
                        assert(moved.x*delta.x+moved.y*delta.y>=-1e-7);
                    }
                    if(mode==2&&p.rolloverNeeded&&norm(p.remaining)>1e-7){pending=1;rollovers++;}
                }
                total=add(total,applied);carry=gm_camera_carry(b,applied);
                double ratio=norm(applied)/norm(delta);if(ratio>maxStep)maxStep=ratio;
                assert(ratio<=1.250001&&norm(carry)<=3*norm(delta)+1e-6);
                frames++;
            }
            double loss=norm(sub(desired,total))/norm(desired);if(loss>worstLoss[mode])worstLoss[mode]=loss;
            assert(loss<.003); // <=0.3% integrated aim distance error over a 60s hold
            if(mode!=2)assert(loss<1e-7);
            cases++;
        }
    }
    printf("PASS: %u camera cases, %llu frames, %llu rollovers; worst displacement error immediate %.5f%%, long %.5f%%, paced %.5f%%; peak delivered/input %.3f\n",cases,(unsigned long long)frames,(unsigned long long)rollovers,100*worstLoss[0],100*worstLoss[1],100*worstLoss[2],maxStep);
}
static void circular_camera(void) {
    GMPoint anchor={60,50}, position=anchor, total={0}, delta={4,3};
    GMRect visible={0,0,80,100};
    const double radius=26;
    unsigned rollovers=0;
    for(int i=0;i<2400;i++) {
        GMCameraPlan p=gm_circle_camera_plan(position,anchor,delta,visible,radius,false,false);
        for(size_t j=0;j<p.count;j++) {
            GMCameraSegment seg=p.segments[j];
            assert(in(seg.start,visible)&&in(seg.end,visible));
            assert(norm(sub(seg.start,anchor))<=radius+1e-6);
            assert(norm(sub(seg.end,anchor))<=radius+1e-6);
            if(seg.restart)rollovers++;
            total=add(total,sub(seg.end,seg.start));
            position=seg.end;
        }
    }
    assert(rollovers>0 && norm(sub(total,(GMPoint){9600,7200}))<1e-5);
    GMSwipeStep diagonal=gm_circle_swipe_step(anchor,(GMPoint){-60,-80},visible,anchor,radius);
    assert(fabs(norm(sub(diagonal.next,anchor))-radius)<1e-6 && diagonal.clipped);
    puts("PASS: circular camera boundary, viewport clipping and continuous rollover");
}
static void rectangular_handoff(void) {
    GMRect area={10,20,210,120};
    assert(!gm_camera_should_handoff((GMPoint){110,70},area));
    assert(!gm_camera_should_handoff((GMPoint){179.99,104.99},area));
    assert(gm_camera_should_handoff((GMPoint){180,70},area));
    assert(gm_camera_should_handoff((GMPoint){40,70},area));
    assert(gm_camera_should_handoff((GMPoint){110,35},area));
    assert(gm_camera_should_handoff((GMPoint){110,105},area));
    puts("PASS: rectangle handoff begins inside the outer 15% on all four sides");
}
int main(void){budget_test();filters();trajectories();circular_camera();rectangular_handoff();return 0;}
