// SPDX-License-Identifier: MIT
// libEGL.so for system-information probes (fastfetch) run under mali/run.sh.
//
// fastfetch reads the GPU name by dlopening libEGL.so, creating a pbuffer context and
// calling glGetString. Under run.sh the Mali bridge (libomdroid-mali.so) is already
// preloaded, but a dlopen by name would still load Mesa's libEGL and answer "llvmpipe".
// This library takes that name and maps the probe onto what the bridge offers: a
// surfaceless GLES 3 context on the vendor driver. Configs and pbuffer surfaces are
// stand-ins; nothing is ever drawn. Every driver call goes through the bridge's wrappers,
// which keep the driver's bionic TLS slots apart from glibc's.
#include <dlfcn.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef int32_t EGLint;
typedef unsigned int EGLBoolean;
typedef unsigned int EGLenum;
typedef void *EGLDisplay;
typedef void *EGLConfig;
typedef void *EGLSurface;
typedef void *EGLContext;
typedef void (*EglProc)(void);

#define EGL_FALSE 0
#define EGL_TRUE 1
#define EGL_NONE 0x3038
#define EGL_SUCCESS 0x3000
#define EGL_BAD_ACCESS 0x3002
#define EGL_OPENGL_ES_API 0x30A0
#define EGL_CONTEXT_CLIENT_VERSION 0x3098
#define EGL_PLATFORM_SURFACELESS_MESA 0x31DD
#define BRIDGE "/etc/phoshdroid/mali/libomdroid-mali.so"

// The one pbuffer and the one config this library hands out.
static char stand_in_surface, stand_in_config;
#define FAKE_SURFACE ((EGLSurface)&stand_in_surface)
#define FAKE_CONFIG ((EGLConfig)&stand_in_config)

static struct {
    int ready;
    EGLDisplay (*platform_display)(EGLenum, void *, const EGLint *);
    EGLBoolean (*initialize)(EGLDisplay, EGLint *, EGLint *);
    EGLBoolean (*terminate)(EGLDisplay);
    EGLBoolean (*bind_api)(EGLenum);
    EGLContext (*create_context)(EGLDisplay, EGLConfig, EGLContext, const EGLint *);
    EGLBoolean (*destroy_context)(EGLDisplay, EGLContext);
    EGLBoolean (*make_current)(EGLDisplay, EGLSurface, EGLSurface, EGLContext);
    EGLint (*get_error)(void);
    const char *(*query_string)(EGLDisplay, EGLint);
    EglProc (*get_proc)(const char *);
} bridge;

static int load(void)
{
    if (bridge.ready)
        return bridge.ready > 0;
    bridge.ready = -1;
    // Only the copy run.sh preloaded: loading the bridge here would start the driver
    // without the environment libhybris needs.
    void *handle = dlopen(BRIDGE, RTLD_NOW | RTLD_NOLOAD);
    if (!handle)
        return 0;
#define BIND(field, name) \
    if (!(*(void **)&bridge.field = dlsym(handle, name))) \
        return 0;
    BIND(initialize, "eglInitialize")
    BIND(terminate, "eglTerminate")
    BIND(bind_api, "eglBindAPI")
    BIND(create_context, "eglCreateContext")
    BIND(destroy_context, "eglDestroyContext")
    BIND(make_current, "eglMakeCurrent")
    BIND(get_error, "eglGetError")
    BIND(query_string, "eglQueryString")
    BIND(get_proc, "eglGetProcAddress")
#undef BIND
    *(void **)&bridge.platform_display = (void *)bridge.get_proc("eglGetPlatformDisplayEXT");
    if (!bridge.platform_display)
        return 0;
    bridge.ready = 1;
    return 1;
}

static EGLSurface real_surface(EGLSurface surface)
{
    return surface == FAKE_SURFACE ? NULL : surface;
}

EGLDisplay eglGetDisplay(void *native)
{
    (void)native;
    return load() ? bridge.platform_display(EGL_PLATFORM_SURFACELESS_MESA, NULL, NULL) : NULL;
}

EGLDisplay eglGetPlatformDisplay(EGLenum platform, void *native, const intptr_t *attributes)
{
    (void)platform, (void)native, (void)attributes;
    return eglGetDisplay(NULL);
}

EGLDisplay eglGetPlatformDisplayEXT(EGLenum platform, void *native, const EGLint *attributes)
{
    (void)platform, (void)native, (void)attributes;
    return eglGetDisplay(NULL);
}

EGLBoolean eglInitialize(EGLDisplay display, EGLint *major, EGLint *minor)
{
    return load() ? bridge.initialize(display, major, minor) : EGL_FALSE;
}

EGLBoolean eglTerminate(EGLDisplay display)
{
    return load() ? bridge.terminate(display) : EGL_FALSE;
}

// The vendor driver offers OpenGL ES only, so a request for desktop OpenGL gets ES as well.
EGLBoolean eglBindAPI(EGLenum api)
{
    (void)api;
    return load() ? bridge.bind_api(EGL_OPENGL_ES_API) : EGL_FALSE;
}

EGLBoolean eglGetConfigs(EGLDisplay display, EGLConfig *configs, EGLint size, EGLint *count)
{
    (void)display;
    if (configs && size > 0)
        configs[0] = FAKE_CONFIG;
    if (count)
        *count = 1;
    return EGL_TRUE;
}

EGLBoolean eglChooseConfig(EGLDisplay display, const EGLint *attributes, EGLConfig *configs,
                           EGLint size, EGLint *count)
{
    (void)attributes;
    return eglGetConfigs(display, configs, size, count);
}

EGLSurface eglCreatePbufferSurface(EGLDisplay display, EGLConfig config, const EGLint *attributes)
{
    (void)display, (void)config, (void)attributes;
    return FAKE_SURFACE;
}

EGLBoolean eglDestroySurface(EGLDisplay display, EGLSurface surface)
{
    (void)display, (void)surface;
    return EGL_TRUE;
}

EGLContext eglCreateContext(EGLDisplay display, EGLConfig config, EGLContext share,
                            const EGLint *attributes)
{
    (void)config, (void)attributes;
    if (!load())
        return NULL;
    const EGLint es3[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
    return bridge.create_context(display, NULL /* EGL_NO_CONFIG_KHR */, share, es3);
}

EGLBoolean eglDestroyContext(EGLDisplay display, EGLContext context)
{
    return load() ? bridge.destroy_context(display, context) : EGL_FALSE;
}

EGLBoolean eglMakeCurrent(EGLDisplay display, EGLSurface draw, EGLSurface read, EGLContext context)
{
    return load() ? bridge.make_current(display, real_surface(draw), real_surface(read), context)
                  : EGL_FALSE;
}

EGLint eglGetError(void)
{
    return load() ? bridge.get_error() : EGL_BAD_ACCESS;
}

const char *eglQueryString(EGLDisplay display, EGLint name)
{
    return load() ? bridge.query_string(display, name) : NULL;
}

// Only what a probe reads. Anything else would come back from the driver unwrapped and
// run with the caller's TLS words in the driver's slots, so it is not offered.
EglProc eglGetProcAddress(const char *name)
{
    if (!load() || !name)
        return NULL;
    if (strcmp(name, "glGetString") == 0 || strcmp(name, "glGetError") == 0)
        return bridge.get_proc(name);
    return NULL;
}
