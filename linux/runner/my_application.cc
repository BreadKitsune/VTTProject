#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Diagnóstico (HUB_DEBUG_METRICS=1): tamanhos da janela GTK, da área do
// Flutter, escala e monitores.
static void diag_size_cb(GtkWidget* widget, GdkRectangle* alloc, gpointer name) {
  GdkWindow* gw = gtk_widget_get_window(widget);
  GtkWidget* top = gtk_widget_get_toplevel(widget);
  gint tw = 0, th = 0;
  if (GTK_IS_WINDOW(top)) gtk_window_get_size(GTK_WINDOW(top), &tw, &th);
  GdkDisplay* display = gtk_widget_get_display(widget);
  g_print("HUB native [%s]: alloc=%dx%d+%d+%d scale=%d gdkwin=%dx%d toplevel=%dx%d display=%s\n",
          (const char*)name, alloc->width, alloc->height, alloc->x, alloc->y,
          gtk_widget_get_scale_factor(widget), gw ? gdk_window_get_width(gw) : -1,
          gw ? gdk_window_get_height(gw) : -1, tw, th, G_OBJECT_TYPE_NAME(display));
  if (gw != nullptr) {
    GdkMonitor* m = gdk_display_get_monitor_at_window(display, gw);
    if (m != nullptr) {
      GdkRectangle g;
      gdk_monitor_get_geometry(m, &g);
      g_print("HUB native [%s]: monitor=%dx%d+%d+%d monitorScale=%d monitors=%d\n", (const char*)name,
              g.width, g.height, g.x, g.y, gdk_monitor_get_scale_factor(m), gdk_display_get_n_monitors(display));
    }
  }
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);
  // Ícone do app (o mesmo do Windows e do Android), dentro do pacote.
  {
    g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
    if (exe != nullptr) {
      g_autofree gchar* dir = g_path_get_dirname(exe);
      g_autofree gchar* icon = g_build_filename(dir, "data", "flutter_assets", "assets", "icon", "app_icon.png", nullptr);
      gtk_window_set_icon_from_file(window, icon, nullptr);
    }
  }

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "hub_augusto_vtt");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  // O renderizador Impeller (OpenGL) no Linux não acompanha o redimensionamento
  // da janela em alguns drivers: o quadro ficava preso no tamanho inicial, no
  // canto inferior esquerdo, com o resto da tela preto. O Skia não tem isso.
  fl_dart_project_set_enable_impeller(project, FALSE);
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  if (g_strcmp0(g_getenv("HUB_DEBUG_METRICS"), "1") == 0) {
    g_signal_connect(view, "size-allocate", G_CALLBACK(diag_size_cb), (gpointer) "FlView");
    g_signal_connect(window, "size-allocate", G_CALLBACK(diag_size_cb), (gpointer) "GtkWindow");
  }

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
