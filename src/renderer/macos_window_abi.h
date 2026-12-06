/* Binding header for AppKit / Objective-C runtime and CoreFoundation run-loop APIs
 * used by the macOS window shim (preload/semu_window.btrc). */
#include <CoreFoundation/CoreFoundation.h>
#include <objc/runtime.h>
#include <string.h>

typedef void (*SemuTimerCallback)(void* timer, void* info);

static inline void semu_objc_swizzle(void* method, void* replacementOut, void* previousOut) {
    IMP replacement = NULL;
    memcpy(&replacement, replacementOut, sizeof(replacement));
    IMP previous = method_setImplementation((Method)method, replacement);
    memcpy(previousOut, &previous, sizeof(previous));
}

static inline void semu_cf_schedule_timer(double delay, double interval, SemuTimerCallback callback) {
    CFRunLoopTimerRef timer = CFRunLoopTimerCreate(
        NULL,
        CFAbsoluteTimeGetCurrent() + delay,
        interval,
        0,
        0,
        (CFRunLoopTimerCallBack)callback,
        NULL);
    CFRunLoopAddTimer(CFRunLoopGetMain(), timer, kCFRunLoopCommonModes);
    CFRelease(timer);
}
