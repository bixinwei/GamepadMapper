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
