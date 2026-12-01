// A real X11 wheel notch, not a synthetic DOM WheelEvent (which never scrolls).
#include <X11/extensions/XTest.h>
#include <gdk/gdkx.h>
#include <webkit2/webkit2.h>
#include <stdio.h>

static gboolean fail_timeout(gpointer unused) {
    (void)unused;
    fprintf(stderr, "WebKit probe timed out\n");
    gtk_main_quit();
    return G_SOURCE_REMOVE;
}

static gboolean done;
static unsigned maximum;
static unsigned stage;
static gint64 hover_end;

static unsigned capture(GtkWidget *window, const char *label) {
    GdkPixbuf *pixels = gdk_pixbuf_get_from_window(gtk_widget_get_window(window), 0, 0, 600, 400);
    if (!pixels) return 0;
    const guchar *p = gdk_pixbuf_read_pixels(pixels);
    int stride = gdk_pixbuf_get_rowstride(pixels), channels = gdk_pixbuf_get_n_channels(pixels);
    unsigned widest = 0;
    for (int y = 0; y < 320; y++) {
        unsigned span = 0;
        for (int x = 380; x < 400; x++) {
            const guchar *a = p + y * stride + x * channels, *b = p + y * stride + 375 * channels;
            span += abs(a[0]-b[0]) + abs(a[1]-b[1]) + abs(a[2]-b[2]) > 3;
        }
        if (span > widest) widest = span;
    }
    const char *prefix = g_getenv("P15U_PROBE_PREFIX");
    if (label && prefix) {
        char *path = g_strdup_printf("%s-%s.png", prefix, label);
        gdk_pixbuf_save(pixels, path, "png", NULL, NULL);
        g_free(path);
        printf("thumb %s: %u px\n", label, widest);
    }
    g_object_unref(pixels);
    return widest;
}

static void move(GtkWidget *window, int dx, int dy) {
    Display *d = GDK_DISPLAY_XDISPLAY(gtk_widget_get_display(window));
    int x, y;
    gdk_window_get_origin(gtk_widget_get_window(window), &x, &y);
    XTestFakeMotionEvent(d, -1, x + dx, y + dy, CurrentTime);
    XFlush(d);
}

static gboolean track(GtkWidget *window, GdkFrameClock *clock, gpointer unused) {
    (void)unused;
    if (!g_getenv("P15U_PROBE_PREFIX")) return G_SOURCE_REMOVE;
    unsigned width = capture(window, NULL);
    if (!stage && width > maximum) {
        maximum = width;
        capture(window, "wheel");
    }
    if (stage == 1 && width > maximum) {
        capture(window, "hover");
        move(window, 500, 150);
        hover_end = gdk_frame_clock_get_frame_time(clock);
        stage = 2;
    } else if (stage == 2 && width == 0) {
        capture(window, "faded");
        printf("thumb fade after leave: %.1f ms\n", (gdk_frame_clock_get_frame_time(clock) - hover_end) / 1000.);
        done = TRUE;
        gtk_main_quit();
        return G_SOURCE_REMOVE;
    }
    return G_SOURCE_CONTINUE;
}

static void message(WebKitUserContentManager *manager, WebKitJavascriptResult *result, GtkWidget *window) {
    (void)manager;
    char *data = jsc_value_to_string(webkit_javascript_result_get_js_value(result));
    if (g_str_equal(data, "ready")) {
        Display *d = GDK_DISPLAY_XDISPLAY(gtk_widget_get_display(window));
        move(window, 100, 120);
        capture(window, "idle");
        gtk_widget_add_tick_callback(window, track, NULL, NULL);
        XTestFakeButtonEvent(d, 5, True, CurrentTime);
        XTestFakeButtonEvent(d, 5, False, CurrentTime);
        XFlush(d);
    } else {
        puts(data);
        if (g_getenv("P15U_PROBE_PREFIX")) {
            move(window, 397, 40);
            stage = 1;
        } else {
            done = TRUE;
            gtk_main_quit();
        }
    }
    g_free(data);
}

int main(int argc, char **argv) {
    gtk_init(&argc, &argv);
    if (argc < 2 || argc > 3) return 2;
    GtkWidget *window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_default_size(GTK_WINDOW(window), 600, argc == 3 ? atoi(argv[2]) : 400);
    WebKitUserContentManager *manager = webkit_user_content_manager_new();
    g_signal_connect(manager, "script-message-received::probe", G_CALLBACK(message), window);
    webkit_user_content_manager_register_script_message_handler(manager, "probe");
    GtkWidget *view = webkit_web_view_new_with_user_content_manager(manager);
    gtk_container_add(GTK_CONTAINER(window), view);
    gtk_widget_show_all(window);
    webkit_web_view_load_uri(WEBKIT_WEB_VIEW(view), argv[1]);
    g_timeout_add_seconds(10, fail_timeout, NULL);
    gtk_main();
    return done ? 0 : 1;
}
