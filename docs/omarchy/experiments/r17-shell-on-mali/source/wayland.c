// SPDX-License-Identifier: MIT
#define _GNU_SOURCE
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include <wayland-egl-backend.h>

typedef __eglMustCastToProperFunctionPointerType EglProc;
#define NEXT(name) ((__typeof__(&name))dlsym(RTLD_NEXT, #name))
#define DRIVER(type, name) ((type)NEXT(eglGetProcAddress)(#name))

static struct wl_display *display;
static struct wl_event_queue *queue;
static struct wl_shm *shm;
static uint32_t shm_format = WL_SHM_FORMAT_ARGB8888;

struct buffer {
    struct wl_buffer *proxy;
    uint32_t *pixels;
    size_t bytes;
    int busy;
};

struct window {
    struct window *next;
    struct wl_egl_window *native;
    EGLConfig config;
    EGLSurface pbuffer;
    int width, height;
    uint32_t *rgba;
    struct buffer buffers[3];
    struct buffer *previous;
    EGLContext readback_context;
    GLuint readback_fbo, readback_rbo;
    int readback_width, readback_height;
};
static struct window *windows;

static void fail(const char *stage)
{
    fprintf(stderr, "gpu: Mali Qt Wayland: %s\n", stage);
    _Exit(78);
}

static void format(void *unused, struct wl_shm *object, uint32_t value)
{
    if (value == WL_SHM_FORMAT_ABGR8888)
        shm_format = value;
}
static const struct wl_shm_listener shm_listener = {format};

static void global(void *unused, struct wl_registry *registry, uint32_t name,
                   const char *interface, uint32_t version)
{
    if (strcmp(interface, "wl_shm") == 0) {
        shm = wl_registry_bind(registry, name, &wl_shm_interface, 1);
        wl_shm_add_listener(shm, &shm_listener, NULL);
    }
}
static void global_remove(void *unused, struct wl_registry *registry, uint32_t name) {}
static const struct wl_registry_listener registry_listener = {global, global_remove};

static EGLDisplay wayland_display(void *native)
{
    if (display && display != native)
        fail("multiple Wayland displays");
    if (!display) {
        display = native;
        queue = wl_display_create_queue(display);
        struct wl_proxy *wrapper = wl_proxy_create_wrapper(display);
        wl_proxy_set_queue(wrapper, queue);
        struct wl_registry *registry = wl_display_get_registry((struct wl_display *)wrapper);
        wl_proxy_wrapper_destroy(wrapper);
        wl_registry_add_listener(registry, &registry_listener, NULL);
        if (wl_display_roundtrip_queue(display, queue) < 0 || !shm ||
            wl_display_roundtrip_queue(display, queue) < 0)
            fail("Wayland does not expose wl_shm");
        wl_registry_destroy(registry);
    }
    return DRIVER(PFNEGLGETDISPLAYPROC, eglGetDisplay)(EGL_DEFAULT_DISPLAY);
}

EGLDisplay eglGetPlatformDisplay(EGLenum platform, void *native, const EGLAttrib *attrs)
{
    return platform == EGL_PLATFORM_WAYLAND_KHR ? wayland_display(native) : EGL_NO_DISPLAY;
}

static EGLDisplay get_platform_display_ext(EGLenum platform, void *native, const EGLint *attrs)
{
    return eglGetPlatformDisplay(platform, native, NULL);
}

EGLDisplay eglGetDisplay(EGLNativeDisplayType native)
{
    return native ? wayland_display((void *)native)
                  : DRIVER(PFNEGLGETDISPLAYPROC, eglGetDisplay)(native);
}

const char *eglQueryString(EGLDisplay dpy, EGLint name)
{
    if (dpy == EGL_NO_DISPLAY && name == EGL_EXTENSIONS)
        return "EGL_EXT_client_extensions EGL_EXT_platform_base EGL_KHR_client_get_all_proc_addresses EGL_EXT_platform_wayland EGL_KHR_platform_wayland";
    return NEXT(eglQueryString)(dpy, name);
}

EGLBoolean eglChooseConfig(EGLDisplay dpy, const EGLint *attrs, EGLConfig *configs,
                           EGLint size, EGLint *count)
{
    EGLint translated[128];
    if (attrs) {
        size_t i = 0;
        for (; attrs[i] != EGL_NONE; i += 2) {
            if (i + 2 >= sizeof(translated) / sizeof(translated[0]))
                fail("too many EGL config attributes");
            translated[i] = attrs[i];
            translated[i + 1] = attrs[i + 1];
            if (attrs[i] == EGL_SURFACE_TYPE && (attrs[i + 1] & EGL_WINDOW_BIT))
                translated[i + 1] = EGL_PBUFFER_BIT;
            if (attrs[i] == EGL_RENDERABLE_TYPE && (attrs[i + 1] & EGL_OPENGL_BIT))
                translated[i + 1] = (attrs[i + 1] & ~EGL_OPENGL_BIT) | EGL_OPENGL_ES3_BIT;
        }
        translated[i] = EGL_NONE;
        attrs = translated;
    }
    EGLBoolean ok = DRIVER(PFNEGLCHOOSECONFIGPROC, eglChooseConfig)(dpy, attrs, configs, size, count);
    if (!ok || !*count) {
        fprintf(stderr, "choose ok=%u count=%d error=%x:", ok, *count, eglGetError());
        for (size_t i = 0; attrs && attrs[i] != EGL_NONE; i += 2)
            fprintf(stderr, " %x=%x", attrs[i], attrs[i+1]);
        fputc('\n', stderr);
    }
    return ok;
}

EGLBoolean eglGetConfigAttrib(EGLDisplay dpy, EGLConfig config, EGLint key, EGLint *value)
{
    EGLBoolean ok = DRIVER(PFNEGLGETCONFIGATTRIBPROC, eglGetConfigAttrib)(dpy, config, key, value);
    if (ok && key == EGL_SURFACE_TYPE && (*value & EGL_PBUFFER_BIT))
        *value |= EGL_WINDOW_BIT;
    return ok;
}

EGLSurface eglCreatePbufferSurface(EGLDisplay dpy, EGLConfig config, const EGLint *attrs)
{
    return DRIVER(PFNEGLCREATEPBUFFERSURFACEPROC, eglCreatePbufferSurface)(dpy, config, attrs);
}

static struct window *find_window(EGLSurface surface)
{
    for (struct window *window = windows; window; window = window->next)
        if ((EGLSurface)window == surface)
            return window;
    return NULL;
}

static void destroy_buffers(struct window *window)
{
    for (size_t i = 0; i < 3; ++i) {
        struct buffer *buf = &window->buffers[i];
        if (buf->proxy) {
            wl_buffer_destroy(buf->proxy);
            munmap(buf->pixels, buf->bytes);
            *buf = (struct buffer){0};
        }
    }
    window->previous = NULL;
    free(window->rgba);
    window->rgba = NULL;
}

static void size_pbuffer(EGLDisplay dpy, struct window *window)
{
    int w = window->native->width;
    int h = window->native->height;
    if (w == window->width && h == window->height)
        return;
    const EGLint attrs[] = {EGL_WIDTH, w, EGL_HEIGHT, h, EGL_NONE};
    EGLSurface pbuffer = eglCreatePbufferSurface(dpy, window->config, attrs);
    if (pbuffer == EGL_NO_SURFACE)
        fail("creating the Mali pbuffer failed");
    if (window->pbuffer)
        DRIVER(PFNEGLDESTROYSURFACEPROC, eglDestroySurface)(dpy, window->pbuffer);
    destroy_buffers(window);
    window->pbuffer = pbuffer;
    window->width = w;
    window->height = h;
}

EGLSurface eglCreateWindowSurface(EGLDisplay dpy, EGLConfig config, EGLNativeWindowType native,
                                  const EGLint *attrs)
{
    struct wl_egl_window *egl_window = (struct wl_egl_window *)native;
    if (!egl_window || egl_window->version != WL_EGL_WINDOW_VERSION)
        fail("unexpected wl_egl_window ABI");
    struct window *window = calloc(1, sizeof(*window));
    if (!window)
        fail("allocating the Wayland window failed");
    window->native = egl_window;
    window->config = config;
    size_pbuffer(dpy, window);
    window->next = windows;
    windows = window;
    return (EGLSurface)window;
}

EGLSurface eglCreatePlatformWindowSurface(EGLDisplay dpy, EGLConfig config, void *native,
                                          const EGLAttrib *attrs)
{
    return eglCreateWindowSurface(dpy, config, (EGLNativeWindowType)native, NULL);
}

static EGLSurface native_surface(EGLSurface surface)
{
    struct window *window = find_window(surface);
    return window ? window->pbuffer : surface;
}

EGLBoolean eglDestroySurface(EGLDisplay dpy, EGLSurface surface)
{
    struct window **entry = &windows;
    while (*entry && (EGLSurface)*entry != surface)
        entry = &(*entry)->next;
    if (*entry) {
        struct window *window = *entry;
        *entry = window->next;
        surface = window->pbuffer;
        destroy_buffers(window);
        free(window);
    }
    return DRIVER(PFNEGLDESTROYSURFACEPROC, eglDestroySurface)(dpy, surface);
}

EGLBoolean eglMakeCurrent(EGLDisplay dpy, EGLSurface draw, EGLSurface read, EGLContext ctx)
{
    struct window *window = find_window(draw);
    if (window)
        size_pbuffer(dpy, window);
    return NEXT(eglMakeCurrent)(dpy, native_surface(draw), native_surface(read), ctx);
}

EGLSurface eglGetCurrentSurface(EGLint side)
{
    EGLSurface native = NEXT(eglGetCurrentSurface)(side);
    for (struct window *window = windows; window; window = window->next)
        if (window->pbuffer == native)
            return (EGLSurface)window;
    return native;
}

EGLBoolean eglQuerySurface(EGLDisplay dpy, EGLSurface surface, EGLint key, EGLint *value)
{
    return DRIVER(PFNEGLQUERYSURFACEPROC, eglQuerySurface)(dpy, native_surface(surface), key, value);
}

EGLBoolean eglSwapInterval(EGLDisplay dpy, EGLint interval)
{
    return EGL_TRUE;
}

EGLenum eglQueryAPI(void)
{
    return DRIVER(PFNEGLQUERYAPIPROC, eglQueryAPI)();
}

static void release_buffer(void *data, struct wl_buffer *proxy)
{
    ((struct buffer *)data)->busy = 0;
}
static const struct wl_buffer_listener buffer_listener = {release_buffer};

static void allocate_buffer(struct buffer *buf, int width, int height)
{
    int stride = width * 4;
    buf->bytes = (size_t)stride * height;
    int fd = memfd_create("omdroid-mali-wayland", MFD_CLOEXEC);
    if (fd < 0 || ftruncate(fd, buf->bytes) < 0)
        fail("allocating the Wayland SHM file failed");
    buf->pixels = mmap(NULL, buf->bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (buf->pixels == MAP_FAILED)
        fail("mapping the Wayland SHM file failed");
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, buf->bytes);
    close(fd);
    buf->proxy = wl_shm_pool_create_buffer(pool, 0, width, height, stride, shm_format);
    wl_shm_pool_destroy(pool);
    wl_buffer_add_listener(buf->proxy, &buffer_listener, buf);
}

static struct buffer *acquire(struct window *window)
{
    wl_display_dispatch_queue_pending(display, queue);
    for (int attempt = 0; attempt < 2; ++attempt) {
        for (size_t i = 0; i < 3; ++i) {
            struct buffer *buf = &window->buffers[i];
            if (!buf->busy && buf != window->previous) {
                if (!buf->proxy)
                    allocate_buffer(buf, window->width, window->height);
                return buf;
            }
        }
        if (wl_display_roundtrip_queue(display, queue) < 0)
            break;
    }
    fail("all Wayland SHM buffers are still busy");
    return NULL;
}

EGLBoolean eglSwapBuffers(EGLDisplay dpy, EGLSurface surface)
{
    struct window *window = find_window(surface);
    if (!window)
        return DRIVER(PFNEGLSWAPBUFFERSPROC, eglSwapBuffers)(dpy, surface);

    struct buffer *buf = acquire(window);
    static PFNGLGETINTEGERVPROC get_integer;
    static PFNGLBLITFRAMEBUFFERPROC blit;
    static PFNGLISENABLEDPROC is_enabled;
    static PFNGLRENDERBUFFERSTORAGEPROC renderbuffer_storage;
    if (!get_integer) {
        get_integer = DRIVER(PFNGLGETINTEGERVPROC, glGetIntegerv);
        blit = DRIVER(PFNGLBLITFRAMEBUFFERPROC, glBlitFramebuffer);
        is_enabled = DRIVER(PFNGLISENABLEDPROC, glIsEnabled);
        renderbuffer_storage = DRIVER(PFNGLRENDERBUFFERSTORAGEPROC, glRenderbufferStorage);
    }
    GLint read_fbo, pack_buffer, row_length, skip_rows, skip_pixels;
    get_integer(GL_READ_FRAMEBUFFER_BINDING, &read_fbo);
    get_integer(GL_PIXEL_PACK_BUFFER_BINDING, &pack_buffer);
    get_integer(GL_PACK_ROW_LENGTH, &row_length);
    get_integer(GL_PACK_SKIP_ROWS, &skip_rows);
    get_integer(GL_PACK_SKIP_PIXELS, &skip_pixels);
    EGLContext ctx = eglGetCurrentContext();
    GLint draw_fbo;
    get_integer(GL_DRAW_FRAMEBUFFER_BINDING, &draw_fbo);
    if (ctx != window->readback_context) {
        window->readback_context = ctx;
        glGenFramebuffers(1, &window->readback_fbo);
        glGenRenderbuffers(1, &window->readback_rbo);
        window->readback_width = 0;
    }
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, window->readback_fbo);
    if (window->readback_width != window->width || window->readback_height != window->height) {
        GLint rbo;
        get_integer(GL_RENDERBUFFER_BINDING, &rbo);
        glBindRenderbuffer(GL_RENDERBUFFER, window->readback_rbo);
        renderbuffer_storage(GL_RENDERBUFFER, GL_RGBA8, window->width, window->height);
        glFramebufferRenderbuffer(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                                  GL_RENDERBUFFER, window->readback_rbo);
        glBindRenderbuffer(GL_RENDERBUFFER, rbo);
        if (glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
            fail("Mali readback framebuffer incomplete");
        window->readback_width = window->width;
        window->readback_height = window->height;
    }
    glBindFramebuffer(GL_READ_FRAMEBUFFER, 0);
    GLboolean scissor = is_enabled(GL_SCISSOR_TEST);
    if (scissor)
        glDisable(GL_SCISSOR_TEST);
    blit(0, 0, window->width, window->height, 0, window->height, window->width, 0,
         GL_COLOR_BUFFER_BIT, GL_NEAREST);
    if (scissor)
        glEnable(GL_SCISSOR_TEST);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, draw_fbo);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, window->readback_fbo);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    glPixelStorei(GL_PACK_ROW_LENGTH, 0);
    glPixelStorei(GL_PACK_SKIP_ROWS, 0);
    glPixelStorei(GL_PACK_SKIP_PIXELS, 0);
    GLint pack_alignment;
    get_integer(GL_PACK_ALIGNMENT, &pack_alignment);
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    glReadPixels(0, 0, window->width, window->height, GL_RGBA, GL_UNSIGNED_BYTE, buf->pixels);
    glPixelStorei(GL_PACK_ALIGNMENT, pack_alignment);
    glPixelStorei(GL_PACK_SKIP_PIXELS, skip_pixels);
    glPixelStorei(GL_PACK_SKIP_ROWS, skip_rows);
    glPixelStorei(GL_PACK_ROW_LENGTH, row_length);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, pack_buffer);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, read_fbo);
    int left = window->width, top = window->height, right = 0, bottom = 0;
    for (int y = 0; y < window->height; ++y) {
        uint32_t *dst = buf->pixels + (size_t)y * window->width;
        if (shm_format != WL_SHM_FORMAT_ABGR8888)
            for (int x = 0; x < window->width; ++x) {
                uint32_t rgba = dst[x];
                dst[x] = (rgba & 0xff00ff00) | ((rgba & 0xff) << 16) | ((rgba >> 16) & 0xff);
            }
        if (window->previous) {
            const uint32_t *before = window->previous->pixels + (size_t)y * window->width;
            if (memcmp(dst, before, window->width * sizeof(*dst)) != 0) {
                if (y < top)
                    top = y;
                bottom = y + 1;
                for (int x = 0; x < left; ++x) {
                    if (dst[x] != before[x]) {
                        left = x;
                        break;
                    }
                }
                for (int x = window->width; x > right; --x) {
                    if (dst[x - 1] != before[x - 1]) {
                        right = x;
                        break;
                    }
                }
            }
        }
    }
    if (!window->previous) {
        left = top = 0;
        right = window->width;
        bottom = window->height;
    }
    struct wl_egl_window *native = window->native;
    if (right > left && bottom > top) {
        wl_surface_attach(native->surface, buf->proxy, 0, 0);
        wl_surface_damage_buffer(native->surface, left, top, right - left, bottom - top);
        buf->busy = 1;
        window->previous = buf;
    }
    wl_surface_commit(native->surface);
    native->attached_width = window->width;
    native->attached_height = window->height;
    static int first = 1;
    if (first) {
        fprintf(stderr, "gpu: Mali Qt Wayland: presented %dx%d through wl_shm, renderer=%s\n",
                window->width, window->height, glGetString(GL_RENDERER));
        fprintf(stderr, "gpu: Mali Qt Wayland: SHM format=%#x\n", shm_format);
        first = 0;
    }
    return EGL_TRUE;
}

EglProc eglGetProcAddress(const char *name)
{
#define OVERRIDE(symbol) if (strcmp(name, #symbol) == 0) return (EglProc)symbol
    OVERRIDE(eglGetDisplay);
    OVERRIDE(eglGetPlatformDisplay);
    if (strcmp(name, "eglGetPlatformDisplayEXT") == 0)
        return (EglProc)get_platform_display_ext;
    OVERRIDE(eglQueryString);
    OVERRIDE(eglChooseConfig);
    OVERRIDE(eglGetConfigAttrib);
    OVERRIDE(eglCreateWindowSurface);
    OVERRIDE(eglCreatePlatformWindowSurface);
    OVERRIDE(eglCreatePbufferSurface);
    OVERRIDE(eglDestroySurface);
    OVERRIDE(eglMakeCurrent);
    OVERRIDE(eglGetCurrentSurface);
    OVERRIDE(eglQuerySurface);
    OVERRIDE(eglSwapBuffers);
    OVERRIDE(eglSwapInterval);
    OVERRIDE(eglQueryAPI);
#undef OVERRIDE
    return NEXT(eglGetProcAddress)(name);
}
