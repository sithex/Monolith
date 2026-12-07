// SPDX-License-Identifier: GPL-3.0-or-later
// P13-C close-latency recorder (copied from scripts/p13s/p13s-lat.c, which is read-only) for a PRIVATE KWin only.
//
// One Wayland client that (1) keeps ONE persistent org_kde_kwin_fake_input seat for the whole run
// and (2) records the compositor's own output frames through zkde_screencast (PipeWire), so open and
// close are timed from the input event to the frames KWin actually composited, for any client
// (WebKitGTK or Qt) without instrumenting it. Every frame line carries the SPA header pts (KWin's
// frame timestamp) and the CLOCK_MONOTONIC receive time; every input line carries the CLOCK_MONOTONIC
// time right after the request was flushed to the compositor.
//
// stdin commands:  move X Y | press | release | key CODE | mark LABEL | quit
// stdout:          READY | ACK n t_ns cmd | FRAME seq pts_ns recv_ns tw th W wx H hy content hseq hflags ndiff | ERR ...
//   ndiff   = full-resolution count of pixels that moved (sum|dRGB| > 12) vs the previous logged frame (-1 for the first)
//   pts_ns  = spa_meta_header.pts as delivered (NOT assumed to be a presentation time: the harness checks it)
//   recv_ns = CLOCK_MONOTONIC when this process dequeued the buffer (always valid, an upper bound)
//   content = count of strong horizontal edges (island-to-island pixel pairs, |dRGB|>96) inside the content box:
//             terminal text / settings widgets give thousands, the bare shell and the backdrop give ~0
//   hseq/hflags = spa_meta_header seq / flags (KWin's frame counter, if it fills it in)
// If P13C_FULL=path is set every logged frame is also appended there as raw W*H*4 bytes (contact sheets only).
// Thumbnails (8x8 block means, RGB8) of every frame are appended to argv[1] (raw, w/8*h/8*3 bytes).
#define _GNU_SOURCE
#include <linux/input-event-codes.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include <pipewire/pipewire.h>
#include <spa/buffer/meta.h>
#include <spa/param/buffers.h>
#include <spa/param/video/format-utils.h>
#include <spa/pod/builder.h>
#include <wayland-client.h>

#include "fake-input-client.h"
#include "screencast-client.h"

static struct org_kde_kwin_fake_input *input;
static struct zkde_screencast_unstable_v1 *screencast;
static struct wl_output *output;
static uint32_t kwin_node = SPA_ID_INVALID;
static int region_w = 1280, region_h = 760;
// Measurement probes (region px): width along row meas_y through meas_cx; height down column meas_x.
static int meas_cx = 640, meas_y = 24, meas_x = 585;
static int box_x0 = 290, box_y0 = 60, box_x1 = 990, box_y1 = 600;   // content box (region px)
static FILE *thumbs, *fullf;
static uint8_t *prev;   // previous frame, packed w*4 (pw thread only)
static pthread_mutex_t out_lock = PTHREAD_MUTEX_INITIALIZER;

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;
}

static void say(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    pthread_mutex_lock(&out_lock);
    vprintf(fmt, ap);
    fflush(stdout);
    pthread_mutex_unlock(&out_lock);
    va_end(ap);
}

static void global(void *data, struct wl_registry *registry, uint32_t name, const char *interface,
                   uint32_t version) {
    (void)data;
    if (!strcmp(interface, org_kde_kwin_fake_input_interface.name) && version >= 4)
        input = wl_registry_bind(registry, name, &org_kde_kwin_fake_input_interface, 4);
    else if (!strcmp(interface, zkde_screencast_unstable_v1_interface.name) && version >= 3)
        screencast = wl_registry_bind(registry, name, &zkde_screencast_unstable_v1_interface, 4);
    else if (!strcmp(interface, wl_output_interface.name) && !output)
        output = wl_registry_bind(registry, name, &wl_output_interface, 1);
}
static void removed(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }

static void sc_closed(void *d, struct zkde_screencast_stream_unstable_v1 *s) {
    (void)d; (void)s; say("ERR stream closed\n");
}
static void sc_created(void *d, struct zkde_screencast_stream_unstable_v1 *s, uint32_t node) {
    (void)d; (void)s; kwin_node = node;
}
static void sc_failed(void *d, struct zkde_screencast_stream_unstable_v1 *s, const char *e) {
    (void)d; (void)s; say("ERR stream failed %s\n", e); exit(3);
}
static void sc_serial(void *d, struct zkde_screencast_stream_unstable_v1 *s, uint32_t a, uint32_t b) {
    (void)d; (void)s; (void)a; (void)b;
}

// ---- PipeWire consumer -------------------------------------------------------------------------
static struct pw_thread_loop *loop;
static struct pw_core *core;
static struct pw_stream *stream;
static struct spa_hook stream_hook;
static struct spa_video_info_raw fmt;
static volatile int have_fmt, linked, paused, streaming;
static uint64_t seq;

static void on_core_error(void *d, uint32_t id, int s, int res, const char *message) {
    (void)d;
    say("ERR core id=%u seq=%d res=%d %s\n", id, s, res, message ? message : "");
    if (id != 0) linked = 0;   // link-factory refused (ports not there yet): retry
}
static const struct pw_core_events core_events = { PW_VERSION_CORE_EVENTS, .error = on_core_error };
static struct spa_hook core_hook;

static void link_nodes(void) {
    if (linked || !paused || kwin_node == SPA_ID_INVALID) return;
    uint32_t mine = pw_stream_get_node_id(stream);
    if (mine == SPA_ID_INVALID) return;
    say("LINK %u -> %u\n", kwin_node, mine);
    char out[16], in[16];
    snprintf(out, sizeof out, "%u", kwin_node);
    snprintf(in, sizeof in, "%u", mine);
    struct pw_properties *p = pw_properties_new(PW_KEY_LINK_OUTPUT_NODE, out, PW_KEY_LINK_INPUT_NODE, in,
                                                PW_KEY_OBJECT_LINGER, "false", NULL);
    pw_core_create_object(core, "link-factory", PW_TYPE_INTERFACE_Link, PW_VERSION_LINK, &p->dict, 0);
    pw_properties_free(p);
    linked = 1;
}

static void on_state(void *d, enum pw_stream_state old, enum pw_stream_state state, const char *err) {
    (void)d; (void)old;
    if (state == PW_STREAM_STATE_ERROR) say("ERR pw %s\n", err ? err : "?");
    if (state == PW_STREAM_STATE_PAUSED) { paused = 1; link_nodes(); }
    if (state == PW_STREAM_STATE_STREAMING) { streaming = 1; say("STREAMING\n"); }
}

static void on_param(void *d, uint32_t id, const struct spa_pod *param) {
    (void)d;
    if (!param || id != SPA_PARAM_Format) return;
    uint32_t mtype, msub;
    if (spa_format_parse(param, &mtype, &msub) < 0) return;
    if (spa_format_video_raw_parse(param, &fmt) < 0) return;
    have_fmt = 1;
    say("FORMAT %u %ux%u\n", fmt.format, fmt.size.width, fmt.size.height);
    uint8_t buf[1024];
    struct spa_pod_builder b = SPA_POD_BUILDER_INIT(buf, sizeof(buf));
    const struct spa_pod *params[2];
    int stride = (int)fmt.size.width * 4;
    params[0] = spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers,
        SPA_PARAM_BUFFERS_buffers, SPA_POD_CHOICE_RANGE_Int(8, 2, 32),
        SPA_PARAM_BUFFERS_blocks, SPA_POD_Int(1),
        SPA_PARAM_BUFFERS_size, SPA_POD_Int(stride * (int)fmt.size.height),
        SPA_PARAM_BUFFERS_stride, SPA_POD_Int(stride),
        SPA_PARAM_BUFFERS_dataType, SPA_POD_CHOICE_FLAGS_Int((1 << SPA_DATA_MemFd) | (1 << SPA_DATA_MemPtr)));
    params[1] = spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamMeta, SPA_PARAM_Meta,
        SPA_PARAM_META_type, SPA_POD_Id(SPA_META_Header),
        SPA_PARAM_META_size, SPA_POD_Int(sizeof(struct spa_meta_header)));
    pw_stream_update_params(stream, params, 2);
}

static void on_process(void *d) {
    (void)d;
    struct pw_buffer *b, *last = NULL;
    while ((b = pw_stream_dequeue_buffer(stream))) {   // newest wins; earlier ones still logged
        if (last) pw_stream_queue_buffer(stream, last);
        last = b;
        uint64_t recv = now_ns();
        struct spa_buffer *buf = b->buffer;
        struct spa_meta_header *h = spa_buffer_find_meta_data(buf, SPA_META_Header, sizeof(*h));
        struct spa_data *dd = &buf->datas[0];
        if (!dd->data || !dd->chunk || dd->chunk->size == 0 || !have_fmt) continue;
        if (h && (h->flags & SPA_META_HEADER_FLAG_CORRUPTED)) continue;
        int w = (int)fmt.size.width, hh = (int)fmt.size.height;
        int stride = dd->chunk->stride ? dd->chunk->stride : w * 4;
        const uint8_t *px = (const uint8_t *)dd->data + dd->chunk->offset;
        int bgr = fmt.format == SPA_VIDEO_FORMAT_BGRx || fmt.format == SPA_VIDEO_FORMAT_BGRA;
        int tw = w / 8, th = hh / 8;
        uint8_t *t = malloc((size_t)tw * th * 3);
        for (int ty = 0; ty < th; ++ty)
            for (int tx = 0; tx < tw; ++tx) {
                unsigned r = 0, g = 0, bl = 0;
                for (int y = 0; y < 8; ++y) {
                    const uint8_t *row = px + (size_t)(ty * 8 + y) * stride + (size_t)tx * 32;
                    for (int x = 0; x < 8; ++x) {
                        const uint8_t *p = row + x * 4;
                        r += bgr ? p[2] : p[0]; g += p[1]; bl += bgr ? p[0] : p[2];
                    }
                }
                uint8_t *o = t + ((size_t)ty * tw + tx) * 3;
                o[0] = (uint8_t)(r / 64); o[1] = (uint8_t)(g / 64); o[2] = (uint8_t)(bl / 64);
            }
        // Full-resolution chroma-key extents: the backdrop and every shadow over it have R = B = 0.
#define ISL(x, y) ({ const uint8_t *q = px + (size_t)(y) * stride + (size_t)(x) * 4; \
                     (q[0] >= 4 || q[2] >= 4); })
        long content = 0;
        for (int y = box_y0; y < box_y1 && y < hh; y += 2)
            for (int x = box_x0; x + 1 < box_x1 && x + 1 < w; ++x) {
                if (!ISL(x, y) || !ISL(x + 1, y)) continue;
                const uint8_t *a = px + (size_t)y * stride + (size_t)x * 4, *c = a + 4;
                int d = abs(a[0] - c[0]) + abs(a[1] - c[1]) + abs(a[2] - c[2]);
                if (d > 96) ++content;
            }
        // Full-resolution change vs the previous logged frame: pixels whose RGB moved by more than 12 (sum).
        long ndiff = -1;
        if (!prev) prev = calloc((size_t)w * hh, 4);
        else {
            ndiff = 0;
            for (int y = 0; y < hh; ++y) {
                const uint8_t *a = px + (size_t)y * stride, *c = prev + (size_t)y * w * 4;
                for (int x = 0; x < w; ++x, a += 4, c += 4)
                    if (abs(a[0] - c[0]) + abs(a[1] - c[1]) + abs(a[2] - c[2]) > 12) ++ndiff;
            }
        }
        for (int y = 0; y < hh; ++y) memcpy(prev + (size_t)y * w * 4, px + (size_t)y * stride, (size_t)w * 4);
        int wl = -1, wr = -1, ht0 = -1, ht1 = -1;
        if (meas_y < hh && meas_cx < w && ISL(meas_cx, meas_y)) {
            wl = wr = meas_cx;
            while (wl > 0 && ISL(wl - 1, meas_y)) --wl;
            while (wr < w - 1 && ISL(wr + 1, meas_y)) ++wr;
        }
        if (meas_x < w) {
            int y = 0;
            while (y < hh && !ISL(meas_x, y)) ++y;
            if (y < hh) { ht0 = y; while (y < hh - 1 && ISL(meas_x, y + 1)) ++y; ht1 = y; }
        }
        pthread_mutex_lock(&out_lock);
        fwrite(t, 1, (size_t)tw * th * 3, thumbs);
        fflush(thumbs);
        if (fullf) {
            for (int y = 0; y < hh; ++y) fwrite(px + (size_t)y * stride, 1, (size_t)w * 4, fullf);
            fflush(fullf);
        }
        printf("FRAME %llu %lld %llu %d %d %d %d %d %d %ld %lld %lld %ld\n", (unsigned long long)seq++,
               h ? (long long)h->pts : -1LL, (unsigned long long)recv, tw, th,
               wl < 0 ? 0 : wr - wl + 1, wl, ht0 < 0 ? 0 : ht1 - ht0 + 1, ht0, content,
               h ? (long long)h->seq : -1LL, h ? (long long)h->flags : -1LL, ndiff);
        fflush(stdout);
        pthread_mutex_unlock(&out_lock);
        free(t);
    }
    if (last) pw_stream_queue_buffer(stream, last);
}

static const struct pw_stream_events stream_events = {
    PW_VERSION_STREAM_EVENTS, .state_changed = on_state, .param_changed = on_param, .process = on_process,
};

static int private_socket(void) {
    const char *runtime = getenv("XDG_RUNTIME_DIR"), *display = getenv("WAYLAND_DISPLAY");
    char resolved[PATH_MAX];
    char socket_path[PATH_MAX];
    struct stat st;
    if (!runtime || !display || getenv("WAYLAND_SOCKET") ||
        (strncmp(display, "p13h-", 5) && strncmp(display, "p13c-", 5) && strncmp(display, "p14s-", 5)) ||
        strchr(display, '/') || !realpath(runtime, resolved) || !strncmp(resolved, "/run/", 5) ||
        (!strstr(resolved, "/p13h-") && !strstr(resolved, "/p13c-") && !strstr(resolved, "/p14s-")) ||
        stat(resolved, &st) || st.st_uid != geteuid() || (st.st_mode & 0777) != 0700)
        return 0;
    int n = snprintf(socket_path, sizeof(socket_path), "%s/%s", resolved, display);
    return n > 0 && (size_t)n < sizeof(socket_path) && !lstat(socket_path, &st) && S_ISSOCK(st.st_mode) && st.st_uid == geteuid();
}

static int inject(char *line) {
    char *ctx;
    const char *a = strtok_r(line, " \n", &ctx);
    if (!a) return 0;
    if (!strcmp(a, "mark")) return 1;
    unsigned v[2] = {0, 0};
    int n = 0;
    for (const char *arg; n < 2 && (arg = strtok_r(NULL, " \n", &ctx));) v[n++] = (unsigned)strtoul(arg, NULL, 10);
    if (!strcmp(a, "move") && n == 2)
        org_kde_kwin_fake_input_pointer_motion_absolute(input, wl_fixed_from_int((int)v[0]), wl_fixed_from_int((int)v[1]));
    else if (!strcmp(a, "press")) org_kde_kwin_fake_input_button(input, BTN_LEFT, 1);
    else if (!strcmp(a, "release")) org_kde_kwin_fake_input_button(input, BTN_LEFT, 0);
    else if (!strcmp(a, "key") && n == 1) {
        org_kde_kwin_fake_input_keyboard_key(input, v[0], 1);
        org_kde_kwin_fake_input_keyboard_key(input, v[0], 0);
    } else return 0;
    return 1;
}

int main(int argc, char **argv) {
    if (argc < 2) { fputs("usage: bench-rec --seat-only | THUMBS [W H [CX Y X [BX0 BY0 BX1 BY1]]]\n", stderr); return 2; }
    int seat_only = !strcmp(argv[1], "--seat-only");
    if (!seat_only) {
        if (argc >= 4) { region_w = atoi(argv[2]); region_h = atoi(argv[3]); }
        if (argc >= 7) { meas_cx = atoi(argv[4]); meas_y = atoi(argv[5]); meas_x = atoi(argv[6]); }
        if (argc >= 11) { box_x0 = atoi(argv[7]); box_y0 = atoi(argv[8]); box_x1 = atoi(argv[9]); box_y1 = atoi(argv[10]); }
        if (getenv("P13C_FULL")) fullf = fopen(getenv("P13C_FULL"), "wb");
    }
    if (!private_socket()) { fputs("bench-rec: refusing a non-private compositor\n", stderr); return 2; }
    if (!seat_only) {
        thumbs = fopen(argv[1], "wb");
        if (!thumbs) return 1;
    }
    struct wl_display *display = wl_display_connect(NULL);
    if (!display) return 1;
    struct wl_registry *registry = wl_display_get_registry(display);
    const struct wl_registry_listener rl = {global, removed};
    wl_registry_add_listener(registry, &rl, NULL);
    wl_display_roundtrip(display);
    if (!input || (!seat_only && (!screencast || !output))) {
        say("ERR globals input=%p sc=%p out=%p\n", (void*)input, (void*)screencast, (void*)output);
        return 1;
    }
    org_kde_kwin_fake_input_authenticate(input, "monolith-p13h", "private latency harness");
    wl_display_roundtrip(display);

    if (seat_only) {
        say("READY\n");
    } else {
        struct zkde_screencast_stream_unstable_v1 *s =
            zkde_screencast_unstable_v1_stream_region(screencast, 0, 0, (uint32_t)region_w, (uint32_t)region_h,
                                                      wl_fixed_from_int(1), 1);
        const struct zkde_screencast_stream_unstable_v1_listener sl = {sc_closed, sc_created, sc_failed, sc_serial};
        zkde_screencast_stream_unstable_v1_add_listener(s, &sl, NULL);
        for (int i = 0; i < 500 && kwin_node == SPA_ID_INVALID; ++i) {
            wl_display_roundtrip(display);
            if (kwin_node == SPA_ID_INVALID) usleep(10000);
        }
        if (kwin_node == SPA_ID_INVALID) { say("ERR no node\n"); return 1; }

        pw_init(&argc, &argv);
        loop = pw_thread_loop_new("p13c-rec", NULL);
        struct pw_context *context = pw_context_new(pw_thread_loop_get_loop(loop), NULL, 0);
        pw_thread_loop_lock(loop);
        pw_thread_loop_start(loop);
        core = pw_context_connect(context, NULL, 0);
        if (!core) { say("ERR pw connect\n"); return 1; }
        pw_core_add_listener(core, &core_hook, &core_events, NULL);
        stream = pw_stream_new(core, "p13c-rec", pw_properties_new(PW_KEY_MEDIA_TYPE, "Video",
                               PW_KEY_MEDIA_CATEGORY, "Capture", PW_KEY_MEDIA_ROLE, "Screen", NULL));
        pw_stream_add_listener(stream, &stream_hook, &stream_events, NULL);
        uint8_t pbuf[1024];
        struct spa_pod_builder b = SPA_POD_BUILDER_INIT(pbuf, sizeof(pbuf));
        const struct spa_pod *params[1];
        params[0] = spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat,
            SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video),
            SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
            SPA_FORMAT_VIDEO_format, SPA_POD_CHOICE_ENUM_Id(5, SPA_VIDEO_FORMAT_BGRx, SPA_VIDEO_FORMAT_BGRx,
                                                            SPA_VIDEO_FORMAT_BGRA, SPA_VIDEO_FORMAT_RGBx, SPA_VIDEO_FORMAT_RGBA),
            SPA_FORMAT_VIDEO_size, SPA_POD_CHOICE_RANGE_Rectangle(&SPA_RECTANGLE(region_w, region_h),
                                                                  &SPA_RECTANGLE(1, 1), &SPA_RECTANGLE(8192, 8192)),
            SPA_FORMAT_VIDEO_framerate, SPA_POD_CHOICE_RANGE_Fraction(&SPA_FRACTION(0, 1), &SPA_FRACTION(0, 1),
                                                                      &SPA_FRACTION(1000, 1)));
        pw_stream_connect(stream, PW_DIRECTION_INPUT, PW_ID_ANY, PW_STREAM_FLAG_MAP_BUFFERS, params, 1);
        pw_thread_loop_unlock(loop);
        for (int i = 0; i < 400 && !streaming; ++i) {
            usleep(25000);
            pw_thread_loop_lock(loop);
            link_nodes();
            pw_thread_loop_unlock(loop);
        }
        say(streaming ? "READY\n" : "ERR not streaming\n");
    }

    char line[512];
    unsigned n = 0;
    struct pollfd fds[2] = {{0, POLLIN, 0}, {wl_display_get_fd(display), POLLIN, 0}};
    for (;;) {
        wl_display_flush(display);
        if (poll(fds, 2, 1000) < 0) break;
        if (fds[1].revents & POLLIN) { if (wl_display_dispatch(display) < 0) break; }
        if (!(fds[0].revents & (POLLIN | POLLHUP))) continue;
        if (!fgets(line, sizeof line, stdin) || !strcmp(line, "quit\n")) break;
        char copy[512];
        snprintf(copy, sizeof copy, "%s", line);
        if (!inject(copy)) { say("ERR bad %s", line); continue; }
        wl_display_flush(display);
        uint64_t t = now_ns();
        wl_display_roundtrip(display);
        line[strcspn(line, "\n")] = 0;
        say("ACK %u %llu %s\n", ++n, (unsigned long long)t, line);
    }
    if (!seat_only) {
        pw_thread_loop_lock(loop);
        pw_stream_destroy(stream);
        pw_thread_loop_unlock(loop);
        pw_thread_loop_stop(loop);
        fclose(thumbs);
        if (fullf) fclose(fullf);
    }
    return 0;
}
