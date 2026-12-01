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
static void message(WebKitUserContentManager *manager, WebKitJavascriptResult *result, GtkWidget *window) {
    (void)manager;
    char *data = jsc_value_to_string(webkit_javascript_result_get_js_value(result));
    if (g_str_equal(data, "ready")) {
        Display *d = GDK_DISPLAY_XDISPLAY(gtk_widget_get_display(window));
        int x, y;
        gdk_window_get_origin(gtk_widget_get_window(window), &x, &y);
        XTestFakeMotionEvent(d, -1, x + 100, y + 120, CurrentTime);
        XTestFakeButtonEvent(d, 5, True, CurrentTime);
        XTestFakeButtonEvent(d, 5, False, CurrentTime);
        XFlush(d);
    } else {
        puts(data);
        done = TRUE;
        gtk_main_quit();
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
