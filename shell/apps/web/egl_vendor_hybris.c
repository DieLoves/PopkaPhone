// Поставщик EGL для libglvnd в процессе браузера стола: тот же libhybris (Adreno), но запрос дисплея без своего
// дисплея Wayland получает тот, что процесс уже открыл (docs/WEB.md, «Видеочип на spes»).
//
// Зачем. Qt WebEngine 6.10 даёт Chromium (ANGLE) дисплей EGL_DEFAULT_DISPLAY, а если у libglvnd есть Mesa —
// EGL_PLATFORM_SURFACELESS_MESA (GLOzoneQt::GetNativeDisplay: свой дисплей передаёт только на X11). libhybris
// после дисплея Qt (eglGetDisplay(wl_display) окна) на любой другой — EGL_DEFAULT_DISPLAY, Wayland без дисплея —
// отвечает EGL_NO_DISPLAY; отдаёт дисплей только на тот же wl_display. Итог: с Mesa ANGLE садится на llvmpipe
// (процессор, Chromium выключает видеочип: gpu_compositing disabled_software), без Mesa — падает
// («GLOzone not found»). Здесь запрос «Wayland без дисплея» (и eglGetDisplay(EGL_DEFAULT_DISPLAY)) уходит в libhybris
// с первым wl_display, который ему дали, — тем же EGLDisplay, что у Qt.
//
// Подключение — переменной __EGL_VENDOR_LIBRARY_FILENAMES (json рядом, только этому процессу): libglvnd грузит
// эту библиотеку как поставщика, она — libhybris.
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <glvnd/libeglabi.h>

#include <dlfcn.h>
#include <stdio.h>

static EGLDisplay (*realGetPlatformDisplay)(EGLenum, void *, const EGLAttrib *);
static void *firstWaylandDisplay;

static int isWayland(EGLenum platform)
{
    return platform == EGL_PLATFORM_WAYLAND_KHR || platform == EGL_PLATFORM_WAYLAND_EXT;
}

static EGLDisplay getPlatformDisplay(EGLenum platform, void *native, const EGLAttrib *attribs)
{
    if (native) {
        if (!firstWaylandDisplay && (isWayland(platform) || platform == EGL_NONE)) {
            const EGLDisplay dpy = realGetPlatformDisplay(platform, native, attribs);
            if (dpy != EGL_NO_DISPLAY)
                firstWaylandDisplay = native;
            return dpy;
        }
        return realGetPlatformDisplay(platform, native, attribs);
    }
    if (firstWaylandDisplay && (isWayland(platform) || platform == EGL_NONE))
        return realGetPlatformDisplay(platform, firstWaylandDisplay, attribs);
    return realGetPlatformDisplay(platform, native, attribs);
}

__attribute__((visibility("default"))) EGLBoolean __egl_Main(uint32_t version, const __EGLapiExports *exports,
                                                             __EGLvendorInfo *vendor, __EGLapiImports *imports)
{
    void *lib = dlopen("libEGL_libhybris.so.0", RTLD_LAZY);
    if (!lib) {
        fprintf(stderr, "naomi egl: нет libEGL_libhybris.so.0: %s\n", dlerror());
        return EGL_FALSE;
    }
    EGLBoolean (*realMain)(uint32_t, const __EGLapiExports *, __EGLvendorInfo *, __EGLapiImports *) =
        (EGLBoolean (*)(uint32_t, const __EGLapiExports *, __EGLvendorInfo *, __EGLapiImports *))dlsym(lib, "__egl_Main");
    if (!realMain || !realMain(version, exports, vendor, imports))
        return EGL_FALSE;
    realGetPlatformDisplay = imports->getPlatformDisplay;
    imports->getPlatformDisplay = getPlatformDisplay;
    return EGL_TRUE;
}
