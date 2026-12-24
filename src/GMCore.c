#include "GMCore.h"
#include <math.h>
double gm_clamp(double v, double lo, double hi) {
    if (!isfinite(v)) return lo;
    return fmax(lo, fmin(hi, v));
}
GMRect gm_viewport_rect(GMRect win, GMRect n) {
    if (!isfinite(n.minX)||!isfinite(n.minY)||!isfinite(n.maxX)||!isfinite(n.maxY)
        ||n.minX<0||n.minY<0||n.maxX>1.000001||n.maxY>1.000001
        ||n.maxX-n.minX<0.1||n.maxY-n.minY<0.1) return win;
    double w=win.maxX-win.minX,h=win.maxY-win.minY;
    return (GMRect){win.minX+w*n.minX,win.minY+h*n.minY,
        win.minX+w*fmin(1,n.maxX),win.minY+h*fmin(1,n.maxY)};
}
GMPoint gm_stick(double x, double y, double d, double sensitivity) {
    if (!isfinite(x) || !isfinite(y)) return (GMPoint){0,0};
    d = gm_clamp(d, 0.0, 0.95);
    sensitivity = gm_clamp(sensitivity, 0.1, 3.0);
    double r = hypot(x, y);
    if (r <= d || r == 0) return (GMPoint){0,0};
    double scaled = gm_clamp((r - d) / (1.0 - d) * sensitivity, 0.0, 1.0);
    return (GMPoint){x / r * scaled, -y / r * scaled};
}
GMPoint gm_offset(GMPoint center, GMPoint delta, double radius) {
    radius = gm_clamp(radius, 0.0, 10000.0);
    return (GMPoint){center.x + delta.x * radius, center.y + delta.y * radius};
}
bool gm_trigger_pressed(double value, bool wasPressed) { return isfinite(value) && value >= (wasPressed ? 0.25 : 0.35); }
bool gm_stick_active(GMPoint p) { return hypot(p.x,p.y) > 0.001; }
GMStickSample gm_stick_sample(double x, double y, double d, double sensitivity, bool wasActive) {
    if (!isfinite(x) || !isfinite(y)) return (GMStickSample){{0,0},false};
    d=gm_clamp(d,0.0,0.95);
    double r=hypot(x,y);
    bool active=r>(wasActive?d*0.65:d);
    return (GMStickSample){gm_stick(x,y,d,sensitivity),active};
}
bool gm_stick_keepalive_due(double now, double lastMove) {
    return isfinite(now) && (lastMove<=0 || !isfinite(lastMove) || now<lastMove || now-lastMove>=0.075);
}


// Compute a long, rectangular camera region around the user-selected anchor.
// The window argument has already been inset to keep touches off the edge.
GMRect gm_camera_bounds(GMPoint anchor, GMRect window, double range) {
    range=gm_clamp(range,1.0,10000.0);
    return (GMRect){fmax(window.minX,anchor.x-range),fmax(window.minY,anchor.y-range),
                    fmin(window.maxX,anchor.x+range),fmin(window.maxY,anchor.y+range)};
}
bool gm_camera_should_handoff(GMPoint proposed, GMRect area) {
    double marginX=(area.maxX-area.minX)*.15;
    double marginY=(area.maxY-area.minY)*.15;
    return proposed.x<=area.minX+marginX || proposed.x>=area.maxX-marginX ||
           proposed.y<=area.minY+marginY || proposed.y>=area.maxY-marginY;
}
GMSwipeStep gm_swipe_step(GMPoint from, GMPoint delta, GMRect limits) {
    from.x=gm_clamp(from.x,limits.minX,limits.maxX);
    from.y=gm_clamp(from.y,limits.minY,limits.maxY);
    if (!isfinite(delta.x) || !isfinite(delta.y)) return (GMSwipeStep){from,{0,0},false};
    // Clip along the motion vector, preserving the angle and unused displacement.
    double t=1.0;
    if (delta.x>0) t=fmin(t,(limits.maxX-from.x)/delta.x);
    else if (delta.x<0) t=fmin(t,(limits.minX-from.x)/delta.x);
    if (delta.y>0) t=fmin(t,(limits.maxY-from.y)/delta.y);
    else if (delta.y<0) t=fmin(t,(limits.minY-from.y)/delta.y);
    t=gm_clamp(t,0,1);
    GMPoint next={gm_clamp(from.x+delta.x*t,limits.minX,limits.maxX),
                  gm_clamp(from.y+delta.y*t,limits.minY,limits.maxY)};
    return (GMSwipeStep){next,{delta.x*(1-t),delta.y*(1-t)},t<1.0-1e-9};
}

GMSwipeStep gm_circle_swipe_step(GMPoint from, GMPoint delta, GMRect limits,
                                GMPoint center, double radius) {
    if (radius <= 0) return gm_swipe_step(from, delta, limits);
    from=gm_swipe_step(from,(GMPoint){0},limits).next;
    double x=from.x-center.x, y=from.y-center.y, length=hypot(x,y);
    if (length>radius) {
        from=(GMPoint){center.x+x*radius/length,center.y+y*radius/length};
        x=from.x-center.x; y=from.y-center.y;
    }
    double speed=hypot(delta.x,delta.y);
    if (!isfinite(speed)||speed==0) return (GMSwipeStep){from,{0,0},false};
    double ux=delta.x/speed, uy=delta.y/speed;
    double projection=x*ux+y*uy;
    double distance=sqrt(fmax(0,projection*projection+radius*radius-x*x-y*y))-projection;
    double fraction=gm_clamp(distance/speed,0,1);
    GMSwipeStep step=gm_swipe_step(from,(GMPoint){delta.x*fraction,delta.y*fraction},limits);
    step.remaining=(GMPoint){delta.x-(step.next.x-from.x),delta.y-(step.next.y-from.y)};
    step.clipped=hypot(step.remaining.x,step.remaining.y)>1e-7;
    return step;
}

double gm_tap_deadline(double now, bool fast) { return now + (fast ? 0.0 : 0.030); }

GMPoint gm_rotate180_point(GMPoint p, GMPoint center) { return (GMPoint){2.0*center.x-p.x,2.0*center.y-p.y}; }

GMPoint gm_touch_point(GMPoint p, GMRect window, bool rotate180) {
    if (!rotate180) return p;
    return gm_rotate180_point(p,(GMPoint){(window.minX+window.maxX)*0.5,(window.minY+window.maxY)*0.5});
}

bool gm_touch_repair_side(GMTouchSide configured, GMTouchSide current) {
    return configured>=GM_TOUCH_LEFT && configured<=GM_TOUCH_UNKNOWN && configured==current;
}

GMStickSample gm_stick_advanced(GMStickFilter *state, double x, double y,
    double inner, double outer, double sensitivity, double power, double smoothingMs, double dt) {
    GMStickFilter prior=*state;
    if (!isfinite(x) || !isfinite(y)) {
        *state=(GMStickFilter){{0,0},false}; return (GMStickSample){{0,0},false};
    }
    inner=gm_clamp(inner,0,.5); outer=gm_clamp(outer,inner+.05,1);
    double r=hypot(x,y);
    bool active=isfinite(r) && r>(prior.active?inner*.65:inner);
    if(!active || r<=inner) {
        // Immediate stop/neutral; preserve a held contact in the hysteresis band.
        *state=(GMStickFilter){{0,0},active}; return (GMStickSample){{0,0},active};
    }
    double m=pow(gm_clamp((r-inner)/(outer-inner),0,1),gm_clamp(power,.5,3));
    m=gm_clamp(m*gm_clamp(sensitivity,.3,2.5),0,1);
    GMPoint target={x/r*m,-y/r*m};
    // A fresh press or a deliberate large/reversed motion should not be delayed.
    double diff=hypot(target.x-prior.vector.x,target.y-prior.vector.y);
    double dot=target.x*prior.vector.x+target.y*prior.vector.y;
    double tau=gm_clamp(smoothingMs,0,45)/1000;
    if (prior.active && tau>0 && diff<.42 && dot>0) {
        tau*=1-gm_clamp(diff/.42,0,.85);
        double alpha=-expm1(-gm_clamp(dt,0,.05)/tau);
        target=(GMPoint){prior.vector.x+(target.x-prior.vector.x)*alpha,
                         prior.vector.y+(target.y-prior.vector.y)*alpha};
    }
    *state=(GMStickFilter){target,true};
    return (GMStickSample){target,true};
}
// Piecewise calibration preserves the physical endpoints even on an asymmetric stick.
GMPoint gm_calibrate_axes(double x,double y,double cx,double cy) {
    if (!isfinite(x)||!isfinite(y)) return (GMPoint){0,0};
    cx=gm_clamp(cx,-.25,.25); cy=gm_clamp(cy,-.25,.25);
    x=gm_clamp(x,-1,1)-cx; y=gm_clamp(y,-1,1)-cy;
    return (GMPoint){gm_clamp(x/(x>=0?1-cx:1+cx),-1,1),
                     gm_clamp(y/(y>=0?1-cy:1+cy),-1,1)};
}
GMStickSample gm_stick_pro(GMStickFilter *state,double x,double y,GMStickConfig c,double dt) {
    if (!isfinite(x)||!isfinite(y)) {
        *state=(GMStickFilter){0}; return (GMStickSample){0};
    }
    GMPoint raw=gm_calibrate_axes(x,y,c.centerX,c.centerY);
    double r=hypot(raw.x,raw.y);
    double inner=gm_clamp(c.inner,.0,.5), outer=gm_clamp(c.outer,inner+.05,1);
    bool active=r>(state->active?inner*.70:inner) && r>1e-9;
    if (!active) { *state=(GMStickFilter){0}; return (GMStickSample){0}; }
    // LS may retain a small travel floor while hysteresis keeps the contact alive.
    // RS uses zero floor by default; it cannot drift inside its deadzone.
    double m=pow(gm_clamp((r-inner)/(outer-inner),0,1),gm_clamp(c.power,.5,3));
    m=gm_clamp(m*gm_clamp(c.sensitivity,.3,2.5),0,1);
    double floor=gm_clamp(c.minimum,0,.5);
    if(floor>0) {
        // Fade the minimum travel to zero as the already-active stick
        // approaches its release threshold. Start still clears the game deadzone.
        double release=inner*.70;
        double retained=inner>0 ? gm_clamp((r-release)/(inner-release),0,1) : 1;
        m=floor*retained+(1-floor)*m;
    }
    GMPoint target={raw.x/r*m*(c.invertX?-1:1),-raw.y/r*m*(c.invertY?-1:1)};
    // Elliptical sensitivity, still clipped to a unit circle for virtual joystick mode.
    target.y*=gm_clamp(c.vertical,.4,2);
    double len=hypot(target.x,target.y);
    if(len>1) { target.x/=len; target.y/=len; }
    GMPoint prior=state->vector;
    double diff=hypot(target.x-prior.x,target.y-prior.y), dot=target.x*prior.x+target.y*prior.y;
    double tau=gm_clamp(c.smoothingMs,0,45)/1000;
    // At the physical rim, retain full speed but smooth small angular noise.
    // A fresh full-speed push, large flick, reversal or release stays immediate.
    double targetLen=hypot(target.x,target.y), priorLen=hypot(prior.x,prior.y);
    bool rim=targetLen>=.999 && priorLen>=.90;
    if (state->active && tau>0 && diff<.30 && dot>0 && (m<.999||rim) &&
        targetLen>1e-7) {
        tau*=1-gm_clamp(diff/.30,0,.85);
        double alpha=-expm1(-gm_clamp(dt,0,.05)/tau);
        target=(GMPoint){prior.x+(target.x-prior.x)*alpha,prior.y+(target.y-prior.y)*alpha};
        if(rim) {
            double blended=hypot(target.x,target.y);
            if(blended>1e-7) { target.x*=targetLen/blended; target.y*=targetLen/blended; }
        }
    }
    *state=(GMStickFilter){target,true};
    return (GMStickSample){target,true};
}
GMPoint gm_drag_target(GMPoint center,GMPoint vector,double radius,GMRect limits) {
    GMPoint delta={vector.x*radius,vector.y*radius};
    return gm_swipe_step(center,delta,limits).next; // clip along the ray, not each axis
}
double gm_frame_dt(double elapsed,double nominal) {
    nominal=(!isfinite(nominal)||nominal<=0)?1./60:gm_clamp(nominal,1./240,1./24);
    if (!isfinite(elapsed)||elapsed<=0||elapsed>.10) return nominal;
    return gm_clamp(elapsed,0,.05);
}
GMPoint gm_camera_delta(GMPoint stick,double radius,double verticalScale,double dt) {
    double scale=gm_clamp(radius,0,10000)*4*gm_clamp(dt,0,.05);
    return (GMPoint){stick.x*scale,stick.y*scale*gm_clamp(verticalScale,.4,2.0)};
}
GMCameraBudget gm_camera_budget(GMPoint carry,GMPoint input) {
    GMCameraBudget b={0};
    double speed=hypot(input.x,input.y), old=hypot(carry.x,carry.y);
    if(!isfinite(speed)||speed<=1e-7) return b;
    b.input=b.request=input;
    GMPoint unit={input.x/speed,input.y/speed};
    double projected=carry.x*unit.x+carry.y*unit.y;
    // A sharp change of intent must never replay yesterday's camera direction.
    if(!isfinite(old)||old<=1e-7||projected<old*.80) return b;
    projected=gm_clamp(projected,0,3*speed);
    double repay=fmin(projected,.25*speed);
    b.request=(GMPoint){input.x+unit.x*repay,input.y+unit.y*repay};
    b.deferred=(GMPoint){unit.x*(projected-repay),unit.y*(projected-repay)};
    return b;
}
GMPoint gm_camera_carry(GMCameraBudget b,GMPoint applied) {
    double speed=hypot(b.input.x,b.input.y);
    if(!isfinite(speed)||speed<=1e-7) return (GMPoint){0,0};
    GMPoint unit={b.input.x/speed,b.input.y/speed};
    double missing=(b.request.x+b.deferred.x-applied.x)*unit.x+
                   (b.request.y+b.deferred.y-applied.y)*unit.y;
    missing=gm_clamp(missing,0,3*speed);
    return (GMPoint){unit.x*missing,unit.y*missing};
}
GMPoint gm_circle_camera_seed(GMPoint anchor,GMRect limits,double radius,GMPoint delta,bool longStroke) {
    anchor=gm_swipe_step(anchor,(GMPoint){0,0},limits).next;
    if (!longStroke || !isfinite(delta.x)||!isfinite(delta.y)) return anchor;
    double mag=hypot(delta.x,delta.y);
    if (mag<1e-9) return anchor;
    GMPoint unit={delta.x/mag,delta.y/mag};
    // Project backwards along the real swipe direction. Use a small margin from the edge.
    double back=2*hypot(limits.maxX-limits.minX,limits.maxY-limits.minY);
    GMPoint edge=gm_circle_swipe_step(anchor,(GMPoint){-unit.x*back,-unit.y*back},limits,anchor,radius).next;
    double dist=hypot(edge.x-anchor.x,edge.y-anchor.y);
    double inset=fmin(3,dist*.10);
    return gm_circle_swipe_step(edge,(GMPoint){unit.x*inset,unit.y*inset},limits,anchor,radius).next;
}
GMPoint gm_camera_seed(GMPoint anchor,GMRect limits,GMPoint delta,bool longStroke) {
    return gm_circle_camera_seed(anchor,limits,0,delta,longStroke);
}
GMCameraPlan gm_circle_camera_plan(GMPoint from,GMPoint anchor,GMPoint delta,GMRect limits,
                                  double radius,bool longStroke,bool paced) {
    GMCameraPlan p={0}; p.remaining=delta;
    if(!isfinite(delta.x)||!isfinite(delta.y)||!isfinite(from.x)||!isfinite(from.y)||
       !isfinite(anchor.x)||!isfinite(anchor.y)||limits.maxX<=limits.minX||limits.maxY<=limits.minY) {
        p.remaining=(GMPoint){0,0}; return p;
    }
    bool restart=false;
    anchor=gm_swipe_step(anchor,(GMPoint){0},limits).next;
    from=gm_circle_swipe_step(from,(GMPoint){0},limits,anchor,radius).next;
    while (p.count<GM_CAMERA_SEGMENTS && hypot(p.remaining.x,p.remaining.y)>1e-7) {
        GMSwipeStep step=gm_circle_swipe_step(from,p.remaining,limits,anchor,radius);
        // Keep an initial zero-length segment only when the boundary requires an explicit restart.
        if (hypot(step.next.x-from.x,step.next.y-from.y)>1e-7 || (!p.count&&step.clipped))
            p.segments[p.count++]=(GMCameraSegment){from,step.next,restart};
        p.remaining=step.remaining;
        if(!step.clipped || hypot(p.remaining.x,p.remaining.y)<=1e-7) { p.remaining=(GMPoint){0,0}; break; }
        p.rolloverNeeded=true;
        if(paced) break; // let a frame-based game observe End before a future Began
        GMPoint seed=gm_circle_camera_seed(anchor,limits,radius,p.remaining,longStroke);
        GMSwipeStep probe=gm_circle_swipe_step(seed,p.remaining,limits,anchor,radius);
        if (hypot(probe.next.x-seed.x,probe.next.y-seed.y)<=1e-7) break;
        from=seed; restart=true;
    }
    return p;
}
GMCameraPlan gm_camera_plan(GMPoint from,GMPoint anchor,GMPoint delta,GMRect limits,bool longStroke,bool paced) {
    return gm_circle_camera_plan(from,anchor,delta,limits,0,longStroke,paced);
}
bool gm_hold_ready(unsigned long long frame,unsigned long long began,unsigned settleFrames) {
    return frame>=began && frame-began>=settleFrames;
}
