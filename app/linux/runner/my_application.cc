#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <gio/gio.h>
#include <glib/gstdio.h>

#include "flutter/generated_plugin_registrant.h"

// sora/screen: the xdg-desktop-portal Screenshot (GNOME asks the user once), re-encoded as a JPEG under 1.1 MB so its
// base64 stays inside the chat's 1.5 MB limit. Same result and messages as the host's Rust screenshot.
struct ScreenCapture {
  FlMethodCall* call;
  GDBusConnection* connection;
  guint subscription;
  guint timeout;
  gboolean done;
};

static void screen_capture_done(ScreenCapture* capture, FlValue* jpeg,
                                const gchar* error) {
  if (capture->done) return;
  capture->done = TRUE;
  if (error != nullptr) {
    fl_method_call_respond_error(capture->call, "capture", error, nullptr,
                                 nullptr);
  } else {
    fl_method_call_respond_success(capture->call, jpeg, nullptr);
  }
  if (capture->timeout != 0) g_source_remove(capture->timeout);
  if (capture->subscription != 0) {
    g_dbus_connection_signal_unsubscribe(capture->connection,
                                         capture->subscription);
  }
  if (capture->connection != nullptr) g_object_unref(capture->connection);
  g_object_unref(capture->call);
  g_free(capture);
}

static gboolean screen_capture_timeout(gpointer data) {
  ScreenCapture* capture = static_cast<ScreenCapture*>(data);
  capture->timeout = 0;
  screen_capture_done(capture, nullptr, "izin tangkapan layar tidak dijawab");
  return G_SOURCE_REMOVE;
}

// The portal's PNG -> JPEG, scaled down by 3/4 per round until it fits.
static void screen_capture_response(GDBusConnection* connection,
                                    const gchar* sender_name,
                                    const gchar* object_path,
                                    const gchar* interface_name,
                                    const gchar* signal_name,
                                    GVariant* parameters, gpointer data) {
  ScreenCapture* capture = static_cast<ScreenCapture*>(data);
  guint32 code = 2;
  GVariant* results = nullptr;
  g_variant_get(parameters, "(u@a{sv})", &code, &results);
  if (code != 0) {
    g_variant_unref(results);
    screen_capture_done(
        capture, nullptr,
        code == 1 ? "izin tangkapan layar ditolak" : "tangkapan layar gagal");
    return;
  }
  GVariant* uri_value =
      g_variant_lookup_value(results, "uri", G_VARIANT_TYPE_STRING);
  g_variant_unref(results);
  if (uri_value == nullptr) {
    screen_capture_done(capture, nullptr,
                        "portal tangkapan layar tidak memberi berkas");
    return;
  }
  gchar* path = g_filename_from_uri(g_variant_get_string(uri_value, nullptr),
                                    nullptr, nullptr);
  g_variant_unref(uri_value);
  if (path == nullptr) {
    screen_capture_done(capture, nullptr,
                        "portal tangkapan layar tidak memberi berkas");
    return;
  }
  GError* error = nullptr;
  GdkPixbuf* image = gdk_pixbuf_new_from_file(path, &error);
  // The portal's PNG is a full-screen image in /tmp: it must not stay on disk (also when the read failed).
  g_unlink(path);
  g_free(path);
  g_clear_error(&error);
  if (image == nullptr) {
    screen_capture_done(capture, nullptr,
                        "berkas tangkapan layar tidak terbaca");
    return;
  }
  while (true) {
    gchar* buffer = nullptr;
    gsize size = 0;
    gboolean saved = gdk_pixbuf_save_to_buffer(image, &buffer, &size, "jpeg",
                                               &error, "quality", "85",
                                               nullptr);
    if (!saved) {
      g_free(buffer);
      g_clear_error(&error);
      g_object_unref(image);
      screen_capture_done(capture, nullptr, "tangkapan layar gagal");
      return;
    }
    if (size <= 1100000 || gdk_pixbuf_get_width(image) <= 640) {
      FlValue* jpeg = fl_value_new_uint8_list(
          reinterpret_cast<const uint8_t*>(buffer), size);
      g_free(buffer);
      g_object_unref(image);
      screen_capture_done(capture, jpeg, nullptr);
      fl_value_unref(jpeg);
      return;
    }
    g_free(buffer);
    gint width = MAX(gdk_pixbuf_get_width(image) * 3 / 4, 1);
    gint height = MAX(gdk_pixbuf_get_height(image) * 3 / 4, 1);
    GdkPixbuf* smaller =
        gdk_pixbuf_scale_simple(image, width, height, GDK_INTERP_BILINEAR);
    g_object_unref(image);
    if (smaller == nullptr) {
      screen_capture_done(capture, nullptr, "tangkapan layar gagal");
      return;
    }
    image = smaller;
  }
}

static void screen_capture_called(GObject* source, GAsyncResult* result,
                                  gpointer data) {
  ScreenCapture* capture = static_cast<ScreenCapture*>(data);
  GError* error = nullptr;
  GVariant* reply =
      g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
  if (reply == nullptr) {
    gboolean no_portal =
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NAME_HAS_NO_OWNER);
    g_clear_error(&error);
    screen_capture_done(capture, nullptr,
                        no_portal ? "portal tangkapan layar tidak tersedia"
                                  : "tangkapan layar gagal");
    return;
  }
  g_variant_unref(reply);  // the Response signal carries the file
}

static void screen_capture_bus(GObject* source, GAsyncResult* result,
                               gpointer data) {
  ScreenCapture* capture = static_cast<ScreenCapture*>(data);
  GError* error = nullptr;
  GDBusConnection* connection = g_bus_get_finish(result, &error);
  g_clear_error(&error);
  if (connection == nullptr) {
    screen_capture_done(capture, nullptr,
                        "portal tangkapan layar tidak tersedia");
    return;
  }
  capture->connection = connection;
  // Subscribe before the call on the path the portal will use for this token, so an immediate Response is not lost.
  const gchar* unique = g_dbus_connection_get_unique_name(connection);
  gchar* sender = g_strdup(unique == nullptr ? "" : unique + 1);
  for (gchar* p = sender; *p != '\0'; p++) {
    if (*p == '.') *p = '_';
  }
  gchar* token = g_strdup_printf("sora_%u", g_random_int());
  gchar* request = g_strdup_printf(
      "/org/freedesktop/portal/desktop/request/%s/%s", sender, token);
  capture->subscription = g_dbus_connection_signal_subscribe(
      connection, "org.freedesktop.portal.Desktop",
      "org.freedesktop.portal.Request", "Response", request, nullptr,
      G_DBUS_SIGNAL_FLAGS_NONE, screen_capture_response, capture, nullptr);
  capture->timeout = g_timeout_add_seconds(30, screen_capture_timeout, capture);
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&options, "{sv}", "handle_token",
                        g_variant_new_string(token));
  g_variant_builder_add(&options, "{sv}", "interactive",
                        g_variant_new_boolean(FALSE));
  g_variant_builder_add(&options, "{sv}", "modal",
                        g_variant_new_boolean(TRUE));
  g_dbus_connection_call(connection, "org.freedesktop.portal.Desktop",
                         "/org/freedesktop/portal/desktop",
                         "org.freedesktop.portal.Screenshot", "Screenshot",
                         g_variant_new("(s@a{sv})", "",
                                       g_variant_builder_end(&options)),
                         G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, -1,
                         nullptr, screen_capture_called, capture);
  g_free(request);
  g_free(token);
  g_free(sender);
}

static void screen_method_call(FlMethodChannel* channel,
                               FlMethodCall* method_call, gpointer user_data) {
  if (g_strcmp0(fl_method_call_get_name(method_call), "capture") != 0) {
    fl_method_call_respond_not_implemented(method_call, nullptr);
    return;
  }
  ScreenCapture* capture = g_new0(ScreenCapture, 1);
  capture->call = FL_METHOD_CALL(g_object_ref(method_call));
  g_bus_get(G_BUS_TYPE_SESSION, nullptr, screen_capture_bus, capture);
}

static void screen_channel_register(FlView* view) {
  FlMethodCodec* codec = FL_METHOD_CODEC(fl_standard_method_codec_new());
  FlMethodChannel* channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "sora/screen",
      codec);
  fl_method_channel_set_method_call_handler(channel, screen_method_call,
                                            nullptr, nullptr);
  g_object_unref(codec);
}

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "Sora");

  // Transparent window: the app draws its own rounded frame (VirtualWindowFrame, 6 px corners); an opaque
  // window showed square black corners outside them.
  GdkScreen* screen = gtk_window_get_screen(window);
  GdkVisual* visual = gdk_screen_get_rgba_visual(screen);
  if (visual != nullptr) gtk_widget_set_visual(GTK_WIDGET(window), visual);
  gtk_widget_set_app_paintable(GTK_WIDGET(window), TRUE);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#00000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  screen_channel_register(view);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
