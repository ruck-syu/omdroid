// SPDX-License-Identifier: MIT
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern void *android_dlopen(const char *, int);
extern void *android_dlsym(void *, const char *);
extern char *android_dlerror(void);

static const char *const symbols[] = {
#define GL_SYMBOL(name) #name,
#include "gl-symbols.h"
#undef GL_SYMBOL
};

static const char *const proc_symbols[] = {
#define PROC_SYMBOL(name) #name,
#include "proc-symbols.h"
#undef PROC_SYMBOL
};

#define COUNT(array) (sizeof(array) / sizeof((array)[0]))

typedef __eglMustCastToProperFunctionPointerType EglProc;

__attribute__((visibility("hidden")))
void *mali_dispatch[COUNT(symbols)];
__attribute__((visibility("hidden")))
void *mali_proc_dispatch[COUNT(proc_symbols)];
extern void *const mali_direct_wrappers[];
extern void *const mali_proc_wrappers[];

// Bionic code addresses its TLS slots relative to tpidr_el0. Slots 2-5 (application,
// OpenGL context, OpenGL dispatch table and stack guard) occupy tpidr_el0 + 16..47, the
// same words glibc gives the executable's thread-local block on AArch64. Hyprland keeps
// a thread_local popup list there, so the Mali driver writing its context slot corrupted
// it. Each thread keeps the driver's view of those words here and swaps it in for the
// duration of every driver call.
enum { BIONIC_SLOT_FIRST = 2, BIONIC_SLOT_COUNT = 4 };
static __thread uintptr_t driver_slots[BIONIC_SLOT_COUNT];
static __thread unsigned driver_depth;

static void swap_slots(void)
{
    uintptr_t *tp = (uintptr_t *)__builtin_thread_pointer();
    for (int i = 0; i < BIONIC_SLOT_COUNT; ++i) {
        const uintptr_t value = tp[BIONIC_SLOT_FIRST + i];
        tp[BIONIC_SLOT_FIRST + i] = driver_slots[i];
        driver_slots[i] = value;
    }
}

__attribute__((visibility("hidden"))) void omdroid_tls_enter(void)
{
    if (driver_depth++ == 0)
        swap_slots();
}

__attribute__((visibility("hidden"))) void omdroid_tls_leave(void)
{
    if (--driver_depth == 0)
        swap_slots();
}

static void *vendor;
static EglProc (*get_proc)(const char *);
static EGLDisplay (*get_display)(EGLNativeDisplayType);
static const char *(*query_string)(EGLDisplay, EGLint);

static void fail(const char *stage)
{
    fprintf(stderr, "gpu: Mali GLES bridge: %s\n", stage);
    _Exit(78);
}

static void *require_symbol(const char *name)
{
    omdroid_tls_enter();
    void *address = android_dlsym(vendor, name);
    if (!address && get_proc)
        address = (void *)get_proc(name);
    omdroid_tls_leave();
    if (!address) {
        fprintf(stderr, "gpu: Mali GLES bridge missing symbol %s\n", name);
        _Exit(78);
    }
    return address;
}

static void probe(void)
{
    omdroid_tls_enter();
    const EGLDisplay display = get_display(EGL_DEFAULT_DISPLAY);
    omdroid_tls_leave();
    if (display == EGL_NO_DISPLAY || !eglInitialize(display, NULL, NULL))
        fail("eglInitialize failed");
    if (!eglBindAPI(EGL_OPENGL_ES_API))
        fail("eglBindAPI failed");
    const EGLint attrs[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
    const EGLContext context = eglCreateContext(display, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, attrs);
    if (context == EGL_NO_CONTEXT || !eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context))
        fail("could not create a surfaceless GLES 3 context");
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    const char *extensions = (const char *)glGetString(GL_EXTENSIONS);
    if (!renderer || strncmp(renderer, "Mali-", 5) || !extensions ||
        !strstr(extensions, "GL_EXT_texture_format_BGRA8888"))
        fail("expected Mali GLES with BGRA texture support");
    fprintf(stderr, "gpu: Mali GLES preflight renderer=%s\n", renderer);
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(display, context);
    eglTerminate(display);
}

__attribute__((constructor))
static void init(void)
{
    omdroid_tls_enter();
    vendor = android_dlopen("/vendor/lib64/egl/libGLES_mali.so", RTLD_NOW | RTLD_LOCAL);
    omdroid_tls_leave();
    if (!vendor) {
        const char *error = android_dlerror();
        fail(error ? error : "could not load the vendor GLES driver");
    }
    get_proc = require_symbol("eglGetProcAddress");
    get_display = require_symbol("eglGetDisplay");
    query_string = require_symbol("eglQueryString");
    for (size_t i = 0; i < COUNT(symbols); ++i)
        mali_dispatch[i] = require_symbol(symbols[i]);

    // Hyprland's client applications use the regular guest GL libraries.
    const char *previous_preload = getenv("OMDROID_MALI_PREVIOUS_PRELOAD");
    if (previous_preload && *previous_preload)
        setenv("LD_PRELOAD", previous_preload, 1);
    else
        unsetenv("LD_PRELOAD");
    unsetenv("OMDROID_MALI_PREVIOUS_PRELOAD");

    if (getenv("OMDROID_MALI_PROBE"))
        probe();
}

static EGLDisplay platform_display(EGLenum platform, void *display, const EGLint *attrs)
{
    EGLDisplay result = EGL_NO_DISPLAY;
    omdroid_tls_enter();
    if (platform == EGL_PLATFORM_SURFACELESS_MESA && display == EGL_DEFAULT_DISPLAY &&
        (!attrs || attrs[0] == EGL_NONE)) {
        result = get_display(EGL_DEFAULT_DISPLAY);
    } else {
        PFNEGLGETPLATFORMDISPLAYEXTPROC native_platform =
            (PFNEGLGETPLATFORMDISPLAYEXTPROC)get_proc("eglGetPlatformDisplayEXT");
        if (native_platform)
            result = native_platform(platform, display, attrs);
    }
    omdroid_tls_leave();
    return result;
}

const char *eglQueryString(EGLDisplay display, EGLint name)
{
    if (display == EGL_NO_DISPLAY && name == EGL_EXTENSIONS)
        return "EGL_EXT_client_extensions EGL_EXT_platform_base EGL_KHR_client_get_all_proc_addresses "
               "EGL_KHR_platform_android EGL_MESA_platform_surfaceless";
    omdroid_tls_enter();
    const char *result = query_string(display, name);
    omdroid_tls_leave();
    return result;
}

// Hyprland resolves these entry points eagerly. Its SHM route neither registers
// EGL debug callbacks nor exports a framebuffer as DMA-BUF. Keep these extensions
// out of the advertised list and return failure if a caller invokes them.
static EGLint unsupported_debug(EGLDEBUGPROCKHR callback, const EGLAttrib *attributes)
{
    return EGL_BAD_PARAMETER;
}

static EGLBoolean unsupported_export_query(EGLDisplay display, EGLImageKHR image, EGLint *fourcc,
                                           EGLint *planes, EGLuint64KHR *modifiers)
{
    return EGL_FALSE;
}

static EGLBoolean unsupported_export(EGLDisplay display, EGLImageKHR image, int *fds,
                                     EGLint *strides, EGLint *offsets)
{
    return EGL_FALSE;
}

EglProc eglGetProcAddress(const char *name)
{
    if (strcmp(name, "eglGetPlatformDisplayEXT") == 0)
        return (EglProc)platform_display;
    for (size_t i = 0; i < COUNT(symbols); ++i)
        if (strcmp(name, symbols[i]) == 0)
            return (EglProc)mali_direct_wrappers[i];
    omdroid_tls_enter();
    EglProc proc = get_proc(name);
    omdroid_tls_leave();
    for (size_t i = 0; proc && i < COUNT(proc_symbols); ++i) {
        if (strcmp(name, proc_symbols[i]) == 0) {
            mali_proc_dispatch[i] = (void *)proc;
            return (EglProc)mali_proc_wrappers[i];
        }
    }
    if (proc) {
        // Not wrapped: a call through it would run with Hyprland's TLS words in the driver's slots.
        fprintf(stderr, "gpu: Mali GLES bridge returns unwrapped %s\n", name);
        return proc;
    }
    if (strcmp(name, "eglDebugMessageControlKHR") == 0)
        return (EglProc)unsupported_debug;
    if (strcmp(name, "eglExportDMABUFImageQueryMESA") == 0)
        return (EglProc)unsupported_export_query;
    if (strcmp(name, "eglExportDMABUFImageMESA") == 0)
        return (EglProc)unsupported_export;
    return NULL;
}
