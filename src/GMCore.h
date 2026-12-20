#ifndef GM_CORE_H
#define GM_CORE_H
#include <stdbool.h>
#include <stddef.h>
typedef struct { double x, y; } GMPoint;
double gm_clamp(double value, double lo, double hi);
GMPoint gm_stick(double x, double y, double deadzone, double sensitivity);
GMPoint gm_offset(GMPoint center, GMPoint delta, double radius);
bool gm_trigger_pressed(double value, bool wasPressed);
bool gm_stick_active(GMPoint p);
#endif
