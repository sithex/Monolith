// Private KWin fake-input seat for the fullscreen-edge gate. Reads "move X Y|press|release|quit" lines on stdin.
// Refuses anything but a socket inside a 0700 private runtime dir named fsedge.* with a monolith-fs-* display.
#define _XOPEN_SOURCE 700
#include <linux/input-event-codes.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "fake-input-client.h"

static struct org_kde_kwin_fake_input *input;
static void global(void *u, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    (void)u;
    if (!strcmp(iface, org_kde_kwin_fake_input_interface.name) && v >= 4)
        input = wl_registry_bind(r, name, &org_kde_kwin_fake_input_interface, 4);
}
static void removed(void *u, struct wl_registry *r, uint32_t n) { (void)u; (void)r; (void)n; }

static int private_socket(char path[PATH_MAX]) {
    const char *runtime = getenv("XDG_RUNTIME_DIR"), *display = getenv("WAYLAND_DISPLAY");
    char resolved[PATH_MAX];
    struct stat st;
    if (!runtime || !display || getenv("WAYLAND_SOCKET") || strncmp(display, "monolith-fs-", 12) ||
        strchr(display, '/') || !realpath(runtime, resolved) || strncmp(resolved, "/run/", 5) == 0 ||
        strncmp(resolved, "/tmp/fsedge.", 12) || stat(resolved, &st) < 0 ||
        st.st_uid != geteuid() || (st.st_mode & 0777) != 0700)
        return 0;
    int n = snprintf(path, PATH_MAX, "%s/%s", resolved, display);
    return n > 0 && n < PATH_MAX && lstat(path, &st) == 0 && S_ISSOCK(st.st_mode);
}

int main(void) {
    char sock[PATH_MAX];
    if (!private_socket(sock)) { fputs("seat: refusing a non-private compositor\n", stderr); return 2; }
    struct wl_display *d = wl_display_connect(sock);
    if (!d) return 1;
    struct wl_registry *reg = wl_display_get_registry(d);
    const struct wl_registry_listener l = {global, removed};
    wl_registry_add_listener(reg, &l, NULL);
    if (wl_display_roundtrip(d) < 0 || !input) { fputs("seat: no fake_input v4\n", stderr); return 1; }
    org_kde_kwin_fake_input_authenticate(input, "monolith-fs-seat", "fullscreen edge gate");
    if (wl_display_roundtrip(d) < 0) return 1;
    puts("SEAT_READY"); fflush(stdout);
    char line[256]; unsigned n = 0;
    while (fgets(line, sizeof line, stdin)) {
        int x, y;
        if (!strcmp(line, "quit\n")) break;
        if (sscanf(line, "move %d %d", &x, &y) == 2)
            org_kde_kwin_fake_input_pointer_motion_absolute(input, wl_fixed_from_int(x), wl_fixed_from_int(y));
        else if (!strcmp(line, "press\n")) org_kde_kwin_fake_input_button(input, BTN_LEFT, 1);
        else if (!strcmp(line, "release\n")) org_kde_kwin_fake_input_button(input, BTN_LEFT, 0);
        else return 1;
        if (wl_display_roundtrip(d) < 0) return 1;
        printf("SEAT_ACK %u\n", ++n); fflush(stdout);
    }
    return 0;
}
