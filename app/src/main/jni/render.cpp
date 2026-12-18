#include <jni.h>

#include <mpv/client.h>

#include "jni_utils.h"
#include "globals.h"

extern "C" {
    jni_func(void, attachSurface, jobject surface_);
    jni_func(void, detachSurface);
};

static jobject surface;

jni_func(void, attachSurface, jobject surface_) {
    surface = env->NewGlobalRef(surface_);
#ifdef MPV_DESKTOP
    // Desktop Surface carries the native child-window handle (HWND/X11 id)
    // in a `nativeHandle` long field, set by the host SurfaceView leaf.
    int64_t wid = 0;
    jclass cls = env->GetObjectClass(surface_);
    if (cls) {
        jfieldID fid = env->GetFieldID(cls, "nativeHandle", "J");
        if (fid) {
            wid = env->GetLongField(surface_, fid);
        } else {
            env->ExceptionClear();
        }
        env->DeleteLocalRef(cls);
    }
#else
    int64_t wid = (int64_t)(intptr_t) surface;
#endif
    mpv_set_option(g_mpv, "wid", MPV_FORMAT_INT64, (void*) &wid);
}

jni_func(void, detachSurface) {
    int64_t wid = 0;
    mpv_set_option(g_mpv, "wid", MPV_FORMAT_INT64, (void*) &wid);

    env->DeleteGlobalRef(surface);
    surface = NULL;
}
