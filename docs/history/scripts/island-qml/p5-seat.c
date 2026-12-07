// SPDX-License-Identifier: GPL-3.0-or-later
// P5 private seat driver. Keep the fake device alive across the entire gate:
// KWin drops pointer/touch capabilities on disconnect and a new client can
// send clicks before Qt has rebound its wl_pointer.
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

static void key(unsigned int code, int down) {
    org_kde_kwin_fake_input_keyboard_key(input, code, down);
}

static int inject(char *line) {
    char *context;
    const char *action = strtok_r(line, " \n", &context);
    if (!action) return 0;
    unsigned int args[64];
    size_t count = 0;
    for (const char *arg; (arg = strtok_r(NULL, " ;\n", &context)); ) {
        char *end;
        unsigned long value = strtoul(arg, &end, 10);
        if (*end || value > 4096 || count == sizeof(args) / sizeof(*args)) return 0;
        args[count++] = (unsigned int)value;
    }
    if (!strcmp(action, "move") && count == 2) {
        org_kde_kwin_fake_input_pointer_motion_absolute(input, wl_fixed_from_int(args[0]),
                                                       wl_fixed_from_int(args[1]));
    } else if (!strcmp(action, "press") && count == 0) {
        org_kde_kwin_fake_input_button(input, BTN_LEFT, 1);
    } else if (!strcmp(action, "release") && count == 0) {
        org_kde_kwin_fake_input_button(input, BTN_LEFT, 0);
    } else if (!strcmp(action, "keys") && count) {
        for (size_t i = 0; i < count; ++i) {
            key(args[i], 1);
            key(args[i], 0);
        }
    } else if (!strcmp(action, "chord") && count) {
        for (size_t i = 0; i < count; ++i) key(args[i], 1);
        while (count) key(args[--count], 0);
    } else {
        return 0;
    }
    return 1;
}

int main(void) {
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

    puts("P5_SEAT_ACK 0");
    fflush(stdout);
    char line[512];
    unsigned int sequence = 0;
    while (fgets(line, sizeof(line), stdin)) {
        if (!strcmp(line, "quit\n")) break;
        if (!strchr(line, '\n') || !inject(line) || wl_display_roundtrip(display) < 0)
            return 1;
        printf("P5_SEAT_ACK %u\n", ++sequence);
        fflush(stdout);
    }
    org_kde_kwin_fake_input_destroy(input);
    wl_registry_destroy(registry);
    wl_display_disconnect(display);
    return 0;
}
