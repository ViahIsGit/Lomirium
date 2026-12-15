/* SPDX-License-Identifier: GPL-2.0-or-later
 *
 * Mir GBM image validation compatibility shim for UBports ARM64 Mesa 24.0.9.
 * Adapted from kobewang126/Kernarium tools/rootfs/ubuntu-touch/gpu-compat/gpu_compat.cpp
 * (commit c86faa29ce00dda0aa63b7010b2c725fff12a32d, GPL-2.0-or-later) into
 * standalone C11 + pthread for cross-compilation with aarch64-linux-gnu-gcc.
 *
 * Verified against UBports 24.04-2.x arm64 Mesa:
 *   libgbm.so.1.0.0      sha256 bb2af01ce02c0b007f954f308c2ddd2ceb8b2d5746eda2a10ccd8960996f6756
 *   libEGL_mesa.so.0.0.0 sha256 50a68284279be49a203637fcd538d838294f83688efb4b5f134bc17610421e0c
 *
 * Self-guarding: only patches gbm_dri_device objects matching exact allocation
 * size (456 bytes) and callback layout (offset 368) with NULL validate slots.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <malloc.h>
#include <pthread.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

typedef void *(*mir_gbm_lookup_fn)(void *, void *, void *);

struct gbm_entry {
    void *device;
    void *display;
    mir_gbm_lookup_fn lookup;
};

static struct gbm_entry g_entries[32];
static unsigned g_entry_count = 0;
static pthread_mutex_t g_entries_mutex = PTHREAD_MUTEX_INITIALIZER;

static mir_gbm_lookup_fn lookup_for(void *display) {
    mir_gbm_lookup_fn fn = NULL;
    pthread_mutex_lock(&g_entries_mutex);
    for (unsigned i = 0; i < g_entry_count; ++i) {
        if (g_entries[i].display == display) {
            fn = g_entries[i].lookup;
            break;
        }
    }
    pthread_mutex_unlock(&g_entries_mutex);
    return fn;
}

static unsigned char validate_image(void *image, void *display) {
    mir_gbm_lookup_fn fn = lookup_for(display);
    return (fn != NULL && fn(NULL, image, display) != NULL) ? 1 : 0;
}

static void *validated_image(void *image, void *display) {
    mir_gbm_lookup_fn fn = lookup_for(display);
    return fn != NULL ? fn(NULL, image, display) : NULL;
}

static void repair_display(void *display) {
    pthread_mutex_lock(&g_entries_mutex);
    for (unsigned i = 0; i < g_entry_count; ++i) {
        struct gbm_entry *entry = &g_entries[i];
        if (entry->display != NULL || malloc_usable_size(entry->device) != 456) {
            continue;
        }
        unsigned char *address = (unsigned char *)entry->device + 368;
        void *fields[4];
        memcpy(fields, address, sizeof(fields));
        if (fields[3] != display || fields[0] == NULL || fields[1] != NULL || fields[2] != NULL) {
            continue;
        }
        entry->lookup = (mir_gbm_lookup_fn)fields[0];
        entry->display = display;
        fields[1] = (void *)&validate_image;
        fields[2] = (void *)&validated_image;
        memcpy(address, fields, sizeof(fields));
        fprintf(stderr, "Lomirium: enabled Mir EGL/GBM image validation compatibility\n");
    }
    pthread_mutex_unlock(&g_entries_mutex);
}

void *gbm_create_device(int fd) {
    static void *(*orig_gbm_create_device)(int) = NULL;
    if (!orig_gbm_create_device) {
        void *handle = dlopen("libgbm.so.1", RTLD_LAZY);
        if (handle) {
            orig_gbm_create_device = (void *(*)(int))dlsym(handle, "gbm_create_device");
        }
    }
    if (!orig_gbm_create_device) {
        return NULL;
    }
    void *device = orig_gbm_create_device(fd);
    if (device) {
        pthread_mutex_lock(&g_entries_mutex);
        int found = 0;
        for (unsigned i = 0; i < g_entry_count; ++i) {
            if (g_entries[i].device == device) {
                found = 1;
                break;
            }
        }
        if (!found && g_entry_count < 32) {
            g_entries[g_entry_count].device = device;
            g_entries[g_entry_count].display = NULL;
            g_entries[g_entry_count].lookup = NULL;
            g_entry_count++;
        }
        pthread_mutex_unlock(&g_entries_mutex);
    }
    return device;
}

unsigned eglInitialize(void *display, int *major, int *minor) {
    static unsigned (*orig_egl_initialize)(void *, int *, int *) = NULL;
    if (!orig_egl_initialize) {
        void *handle = dlopen("libEGL.so.1", RTLD_LAZY);
        if (handle) {
            orig_egl_initialize = (unsigned (*)(void *, int *, int *))dlsym(handle, "eglInitialize");
        }
    }
    if (!orig_egl_initialize) {
        return 0;
    }
    unsigned result = orig_egl_initialize(display, major, minor);
    if (result) {
        repair_display(display);
    }
    return result;
}

void gbm_device_destroy(void *device) {
    static void (*orig_gbm_device_destroy)(void *) = NULL;
    if (!orig_gbm_device_destroy) {
        void *handle = dlopen("libgbm.so.1", RTLD_LAZY);
        if (handle) {
            orig_gbm_device_destroy = (void (*)(void *))dlsym(handle, "gbm_device_destroy");
        }
    }
    pthread_mutex_lock(&g_entries_mutex);
    for (unsigned i = 0; i < g_entry_count; ++i) {
        if (g_entries[i].device == device) {
            g_entries[i] = g_entries[--g_entry_count];
            break;
        }
    }
    pthread_mutex_unlock(&g_entries_mutex);
    if (orig_gbm_device_destroy) {
        orig_gbm_device_destroy(device);
    }
}
