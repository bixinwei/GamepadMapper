#include "GMCore.h"
#include <math.h>
double gm_clamp(double v, double lo, double hi) {
    if (!isfinite(v)) return lo;
    return fmax(lo, fmin(hi, v));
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

double gm_tap_deadline(double now, bool fast) { return now + (fast ? 0.0 : 0.030); }

GMPoint gm_rotate180_point(GMPoint p, GMPoint center) { return (GMPoint){2.0*center.x-p.x,2.0*center.y-p.y}; }

GMPoint gm_touch_point(GMPoint p, GMRect window, bool rotate180) {
    if (!rotate180) return p;
    return gm_rotate180_point(p,(GMPoint){(window.minX+window.maxX)*0.5,(window.minY+window.maxY)*0.5});
}

bool gm_touch_repair_side(GMTouchSide configured, GMTouchSide current) {
    return configured>=GM_TOUCH_LEFT && configured<=GM_TOUCH_UNKNOWN && configured==current;
}
