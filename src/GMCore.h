#ifndef GM_CORE_H
#define GM_CORE_H
#include <stdbool.h>
#include <stddef.h>
typedef struct { double x, y; } GMPoint;
typedef struct { double minX, minY, maxX, maxY; } GMRect;
typedef struct { GMPoint next, remaining; bool clipped; } GMSwipeStep;
GMRect gm_camera_bounds(GMPoint anchor, GMRect window, double range);
GMSwipeStep gm_swipe_step(GMPoint from, GMPoint delta, GMRect limits);
double gm_clamp(double value, double lo, double hi);
GMPoint gm_stick(double x, double y, double deadzone, double sensitivity);
GMPoint gm_offset(GMPoint center, GMPoint delta, double radius);
bool gm_trigger_pressed(double value, bool wasPressed);
bool gm_stick_active(GMPoint p);
typedef struct { GMPoint vector; bool active; } GMStickSample;
// Preserve a held joystick contact across small changes near the deadzone.
GMStickSample gm_stick_sample(double x, double y, double deadzone, double sensitivity, bool wasActive);
bool gm_stick_keepalive_due(double now, double lastMove);
// With expire-before-start ordering, a fast tap expires on the next tick.
double gm_tap_deadline(double now, bool fast);
// A half-turn maps a point around a center; applying twice is identity.
GMPoint gm_rotate180_point(GMPoint p, GMPoint center);
// Convert visual coordinates to the actual game touch coordinates.
GMPoint gm_touch_point(GMPoint p, GMRect window, bool rotate180);
// Only the explicitly selected landscape direction is repaired.
typedef enum { GM_TOUCH_OFF=0, GM_TOUCH_LEFT, GM_TOUCH_RIGHT, GM_TOUCH_UNKNOWN } GMTouchSide;
bool gm_touch_repair_side(GMTouchSide configured, GMTouchSide current);
// Per-stick radial input shaping and short, frame-rate-independent smoothing.
typedef struct { GMPoint vector; bool active; } GMStickFilter;
GMStickSample gm_stick_advanced(GMStickFilter *state, double x, double y,
    double inner, double outer, double sensitivity, double power, double smoothingMs, double dt);
// Integrate only the time spent actively firing beyond the user-selected delay.
typedef struct { bool active; double started; } GMRecoil;
double gm_recoil_delta(GMRecoil *state, bool firing, double now, double dt,
    double delayMs, double pointsPerSecond, bool reverse);
// Combine manual camera motion and compensation without starting a second contact.
GMPoint gm_camera_delta(GMPoint stick, double radius, double verticalScale, double dt, double recoilDelta);
#endif
