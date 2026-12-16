/* SPDX-License-Identifier: GPL-2.0-or-later */
#define _GNU_SOURCE
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <fcntl.h>
#include <gbm.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <virtgpu_drm.h>
#include <xf86drm.h>

enum {
    probe_failed = 1,
    no_virgl = 2,
};

/* Match the KMS path that Mir will use. This doesn't take the DRM master
 * or change the display mode, so it can also run during graphics recovery. */
static int render(struct gbm_device *gbm)
{
    const EGLint attributes[] = {
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8,
        EGL_NONE,
    };
    const EGLint context_attributes[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
    int result = probe_failed;
    struct gbm_surface *window = NULL;
    EGLContext context = EGL_NO_CONTEXT;
    EGLSurface surface = EGL_NO_SURFACE;
    EGLDisplay display = eglGetPlatformDisplay(EGL_PLATFORM_GBM_KHR, gbm, NULL);
    if (display == EGL_NO_DISPLAY || !eglInitialize(display, NULL, NULL)) {
        fprintf(stderr, "EGL initialization failed (0x%x)\n", eglGetError());
        return result;
    }

    EGLConfig configs[128];
    EGLint count;
    if (!eglBindAPI(EGL_OPENGL_ES_API) ||
        !eglChooseConfig(display, attributes, configs, 128, &count)) {
        goto cleanup;
    }
    for (EGLint index = 0; index < count; ++index) {
        EGLint format;
        if (!eglGetConfigAttrib(display, configs[index], EGL_NATIVE_VISUAL_ID, &format) ||
            (format != GBM_FORMAT_XRGB8888 && format != GBM_FORMAT_ARGB8888)) {
            continue;
        }
        window = gbm_surface_create(gbm, 64, 64, (uint32_t)format,
                                    GBM_BO_USE_RENDERING | GBM_BO_USE_SCANOUT);
        if (!window) {
            continue;
        }
        surface = eglCreatePlatformWindowSurface(display, configs[index], window, NULL);
        if (surface != EGL_NO_SURFACE) {
            context = eglCreateContext(display, configs[index], EGL_NO_CONTEXT,
                                       context_attributes);
            break;
        }
        gbm_surface_destroy(window);
        window = NULL;
    }
    if (context == EGL_NO_CONTEXT || !eglMakeCurrent(display, surface, surface, context)) {
        goto cleanup;
    }
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    if (!renderer || !strcasestr(renderer, "virgl")) {
        fprintf(stderr, "Expected a VirGL GLES renderer, got %s\n", renderer ? renderer : "(none)");
        goto cleanup;
    }

    GLubyte pixel[4] = {0};
    glClearColor(1, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    glReadPixels(0, 0, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    if (glGetError() != GL_NO_ERROR || pixel[0] != 255 || pixel[1] || pixel[2] ||
        !eglSwapBuffers(display, surface)) {
        fprintf(stderr, "VirGL render or buffer swap failed\n");
        goto cleanup;
    }
    printf("%s\n", renderer);
    result = 0;

cleanup:
    if (result != 0) {
        fprintf(stderr, "GBM/GLES probe did not complete (EGL 0x%x)\n", eglGetError());
    }
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    if (context != EGL_NO_CONTEXT) {
        eglDestroyContext(display, context);
    }
    if (surface != EGL_NO_SURFACE) {
        eglDestroySurface(display, surface);
    }
    eglTerminate(display);
    if (window) {
        gbm_surface_destroy(window);
    }
    return result;
}

int main(int argc, char **argv)
{
    if (argc != 2) {
        fputs("Usage: lomirium-probe-virgl /dev/dri/cardN\n", stderr);
        return probe_failed;
    }
    const int fd = open(argv[1], O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        perror(argv[1]);
        return probe_failed;
    }
    uint64_t virgl = 0;
    struct drm_virtgpu_getparam query = {
        .param = VIRTGPU_PARAM_3D_FEATURES,
        .value = (uintptr_t)&virgl,
    };
    drmVersionPtr version = drmGetVersion(fd);
    int result = no_virgl;
    if (version && strcmp(version->name, "virtio_gpu") == 0 &&
        drmIoctl(fd, DRM_IOCTL_VIRTGPU_GETPARAM, &query) == 0 && virgl) {
        struct gbm_device *gbm = gbm_create_device(fd);
        result = gbm ? render(gbm) : probe_failed;
        if (gbm) {
            gbm_device_destroy(gbm);
        }
    } else {
        fprintf(stderr, "%s: no VirtIO GPU VirGL capability\n", argv[1]);
    }
    if (version) {
        drmFreeVersion(version);
    }
    close(fd);
    return result;
}
