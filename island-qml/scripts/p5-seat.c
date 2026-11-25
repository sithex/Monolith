// SPDX-License-Identifier: GPL-3.0-or-later
// P5 supplement to the P4 probe: modifier chords and selection drags.
#define _XOPEN_SOURCE 700
#include <linux/input-event-codes.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "fake-input-client.h"

static struct org_kde_kwin_fake_input *input;

static void global(void *unused, struct wl_registry *registry, uint32_t name,
                   const char *interface, uint32_t version) {
    (void)unused;
    if (!strcmp(interface, org_kde_kwin_fake_input_interface.name) && version >= 5)
        input = wl_registry_bind(registry, name, &org_kde_kwin_fake_input_interface, 5);
}

static void removed(void *unused, struct wl_registry *registry, uint32_t name) {
    (void)unused;
    (void)registry;
    (void)name;
}

static void move(const char *x, const char *y) {
    org_kde_kwin_fake_input_pointer_motion_absolute(input, wl_fixed_from_int(atoi(x)),
                                                   wl_fixed_from_int(atoi(y)));
}

static int private_socket(char path[PATH_MAX]) {
    const char *runtime = getenv("XDG_RUNTIME_DIR"), *display = getenv("WAYLAND_DISPLAY");
    char resolved[PATH_MAX];
    struct stat st;
    if (!runtime || !display || getenv("WAYLAND_SOCKET") ||
        strncmp(display, "p5-virtual-", 11) || strchr(display, '/') ||
        !realpath(runtime, resolved) || strncmp(resolved, "/run/", 5) == 0 ||
        strncmp(strrchr(resolved, '/') + 1, "p5-qml.", 7) ||
        stat(resolved, &st) < 0 || st.st_uid != geteuid() || (st.st_mode & 0777) != 0700)
        return 0;
    int n = snprintf(path, PATH_MAX, "%s/%s", resolved, display);
    return n > 0 && n < PATH_MAX && lstat(path, &st) == 0 && S_ISSOCK(st.st_mode) &&
           st.st_uid == geteuid();
}

int main(int argc, char **argv) {
    char socket[PATH_MAX];
    if (!private_socket(socket)) {
        fputs("p5-seat: refusing a non-fixture compositor\n", stderr);
        return 2;
    }
    struct wl_display *display = wl_display_connect(socket);
    if (!display) return 1;
    struct wl_registry *registry = wl_display_get_registry(display);
    const struct wl_registry_listener listener = {global, removed};
    wl_registry_add_listener(registry, &listener, NULL);
    if (wl_display_roundtrip(display) < 0 || !input) return 1;
    org_kde_kwin_fake_input_authenticate(input, "monolith-p5-seat", "private terminal gate");
    if (wl_display_roundtrip(display) < 0) return 1;
    const int sync_drag = argc == 6 && !strcmp(argv[1], "drag-sync");
    if (argc == 6 && (sync_drag || !strcmp(argv[1], "drag"))) {
        move(argv[2], argv[3]);
        if (wl_display_roundtrip(display) < 0) return 1;
        org_kde_kwin_fake_input_button(input, BTN_LEFT, 1);
        if (wl_display_roundtrip(display) < 0) return 1;
        // A compositor roundtrip does not mean Qt has handled the event.
        // In synchronized mode the gate acknowledges press and move via stdin.
        const int moved = !sync_drag || getchar() == 'm';
        if (moved) {
            move(argv[4], argv[5]);
            if (wl_display_roundtrip(display) < 0) return 1;
        }
        const int complete = moved && (!sync_drag || getchar() == 'r');
        org_kde_kwin_fake_input_button(input, BTN_LEFT, 0);
        if (!complete) {
            wl_display_roundtrip(display);
            return 1;
        }
    } else if ((argc == 4 || argc == 5) && !strcmp(argv[1], "chord")) {
        for (int i = 2; i < argc; ++i)
            org_kde_kwin_fake_input_keyboard_key(input, atoi(argv[i]), 1);
        for (int i = argc - 1; i >= 2; --i)
            org_kde_kwin_fake_input_keyboard_key(input, atoi(argv[i]), 0);
    } else {
        return 2;
    }
    if (wl_display_roundtrip(display) < 0) return 1;
    org_kde_kwin_fake_input_destroy(input);
    wl_registry_destroy(registry);
    wl_display_disconnect(display);
    return 0;
}
