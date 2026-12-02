// A thin wrapper around Apple's private MultitouchSupport framework.
// It is loaded at run time with dlopen, so nothing links against it.
#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>
#include <stdint.h>

typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position, velocity; } MTVector;

// One finger, as MultitouchSupport reports it. Layout must stay 96 bytes.
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;      // 3 = make touch, 4 = touching
    int32_t fingerID;
    int32_t handID;
    MTVector normalized; // position 0...1 on the surface
    float size;
    int32_t zero1;
    float angle, majorAxis, minorAxis;
    MTVector absolute;
    int32_t zero2[2];
    float density;
} MTFinger;

_Static_assert(sizeof(MTFinger) == 96, "MTFinger must match MultitouchSupport's layout");

typedef void *MTDeviceRef;
typedef int (*MTFrameCallback)(MTDeviceRef device, MTFinger *fingers, int32_t count, double timestamp, int32_t frame);

/// Loads the framework. Returns false if it or any function is missing.
bool mt_load(void);
/// Every touch device: built-in trackpad, Magic Mouse, Magic Trackpad.
CFArrayRef mt_copy_devices(void) CF_RETURNS_RETAINED;
int32_t mt_family(MTDeviceRef device);
bool mt_is_builtin(MTDeviceRef device);
uint64_t mt_device_id(MTDeviceRef device);
/// Surface size in millimetres.
void mt_surface_mm(MTDeviceRef device, double *width, double *height);
void mt_start(MTDeviceRef device, MTFrameCallback callback);
void mt_stop(MTDeviceRef device, MTFrameCallback callback);
