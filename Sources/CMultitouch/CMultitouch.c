#include "CMultitouch.h"
#include <dlfcn.h>

#define MT_PATH "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

static CFArrayRef (*pCreateList)(void);
static void (*pRegister)(MTDeviceRef, MTFrameCallback);
static void (*pUnregister)(MTDeviceRef, MTFrameCallback);
static void (*pStart)(MTDeviceRef, int32_t);
static void (*pStop)(MTDeviceRef);
static int32_t (*pFamily)(MTDeviceRef, int32_t *);
static bool (*pBuiltIn)(MTDeviceRef);
static int32_t (*pDeviceID)(MTDeviceRef, uint64_t *);
static int32_t (*pDims)(MTDeviceRef, int32_t *, int32_t *);

bool mt_load(void) {
    static bool tried = false, ok = false;
    if (tried) return ok;
    tried = true;
    void *h = dlopen(MT_PATH, RTLD_NOW);
    if (!h) return false;
    pCreateList = dlsym(h, "MTDeviceCreateList");
    pRegister = dlsym(h, "MTRegisterContactFrameCallback");
    pUnregister = dlsym(h, "MTUnregisterContactFrameCallback");
    pStart = dlsym(h, "MTDeviceStart");
    pStop = dlsym(h, "MTDeviceStop");
    pFamily = dlsym(h, "MTDeviceGetFamilyID");
    pBuiltIn = dlsym(h, "MTDeviceIsBuiltIn");
    pDeviceID = dlsym(h, "MTDeviceGetDeviceID");
    pDims = dlsym(h, "MTDeviceGetSensorSurfaceDimensions");
    ok = pCreateList && pRegister && pUnregister && pStart && pStop && pFamily && pBuiltIn && pDeviceID && pDims;
    return ok;
}

CFArrayRef mt_copy_devices(void) { return mt_load() ? pCreateList() : NULL; }

int32_t mt_family(MTDeviceRef d) {
    int32_t family = 0;
    pFamily(d, &family);
    return family;
}

bool mt_is_builtin(MTDeviceRef d) { return pBuiltIn(d); }

uint64_t mt_device_id(MTDeviceRef d) {
    uint64_t id = 0;
    pDeviceID(d, &id);
    return id;
}

void mt_surface_mm(MTDeviceRef d, double *width, double *height) {
    int32_t w = 0, h = 0;
    pDims(d, &w, &h);  // hundredths of a millimetre
    *width = w / 100.0;
    *height = h / 100.0;
}

void mt_start(MTDeviceRef d, MTFrameCallback cb) {
    pRegister(d, cb);
    pStart(d, 0);
}

void mt_stop(MTDeviceRef d, MTFrameCallback cb) {
    pUnregister(d, cb);
    pStop(d);
}
