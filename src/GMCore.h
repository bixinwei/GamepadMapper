#ifndef GM_CORE_H
#define GM_CORE_H
#include <stdbool.h>
#include <stddef.h>
typedef struct { double x, y; } GMPoint;
typedef struct { double minX, minY, maxX, maxY; } GMRect;
typedef struct { GMPoint next, remaining; bool clipped; } GMSwipeStep;
// Convert normalized content bounds to window coordinates; invalid geometry falls back.
GMRect gm_viewport_rect(GMRect window, GMRect normalized);
GMRect gm_camera_bounds(GMPoint anchor, GMRect window, double range);
bool gm_camera_should_handoff(GMPoint proposed, GMRect area);
GMSwipeStep gm_swipe_step(GMPoint from, GMPoint delta, GMRect limits);
GMSwipeStep gm_circle_swipe_step(GMPoint from, GMPoint delta, GMRect limits,
                                GMPoint center, double radius);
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
// Independent normalized stick configuration, calibrated center and optional LS travel floor.
typedef struct {
    double inner, outer, sensitivity, power, smoothingMs;
    double centerX, centerY, minimum, vertical;
    bool invertX, invertY;
} GMStickConfig;
GMPoint gm_calibrate_axes(double x,double y,double centerX,double centerY);
GMStickSample gm_stick_pro(GMStickFilter *state,double x,double y,GMStickConfig cfg,double dt);
GMPoint gm_drag_target(GMPoint center,GMPoint vector,double radius,GMRect limits);
double gm_frame_dt(double elapsed,double nominal);
GMPoint gm_camera_delta(GMPoint stick,double radius,double verticalScale,double dt);
// Carry only a small, aligned amount of motion across contact warmup and
// rollover. Never replay a stale turn, or move after the stick is neutral.
typedef struct { GMPoint input, request, deferred; } GMCameraBudget;
GMCameraBudget gm_camera_budget(GMPoint carry,GMPoint input);
GMPoint gm_camera_carry(GMCameraBudget budget,GMPoint applied);
// Plan a camera path in window coordinates. Each segment is a real straight drag.
// A restart indicates End -> Began at start before delivering the next segment.
#define GM_CAMERA_SEGMENTS 8
typedef struct { GMPoint start, end; bool restart; } GMCameraSegment;
typedef struct {
    GMCameraSegment segments[GM_CAMERA_SEGMENTS];
    size_t count;
    GMPoint remaining;
    bool rolloverNeeded;
} GMCameraPlan;
GMPoint gm_camera_seed(GMPoint anchor,GMRect limits,GMPoint delta,bool longStroke);
GMCameraPlan gm_camera_plan(GMPoint from,GMPoint anchor,GMPoint delta,GMRect limits,
                           bool longStroke,bool paced);
GMPoint gm_circle_camera_seed(GMPoint anchor, GMRect limits, double radius, GMPoint delta, bool longStroke);
GMCameraPlan gm_circle_camera_plan(GMPoint from, GMPoint anchor, GMPoint delta, GMRect limits,
                                   double radius, bool longStroke, bool paced);
bool gm_hold_ready(unsigned long long frame,unsigned long long began,unsigned settleFrames);
#endif
