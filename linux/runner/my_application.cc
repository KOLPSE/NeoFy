#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

#include <dlfcn.h>
#include <cstring>

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* youtube_channel;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Guarda en disco las cookies de la ventana web. El plugin de WebView ya carga
// WebKitGTK; buscar aqui sus funciones evita enlazarlo tambien desde el runner.
static void guardar_cookies(const gchar* ruta) {
  using Contexto = void* (*)();
  using Gestor = void* (*)(void*);
  using Persistir = void (*)(void*, const gchar*, int);
  auto contexto = reinterpret_cast<Contexto>(
      dlsym(RTLD_DEFAULT, "webkit_web_context_get_default"));
  auto gestor = reinterpret_cast<Gestor>(
      dlsym(RTLD_DEFAULT, "webkit_web_context_get_cookie_manager"));
  auto persistir = reinterpret_cast<Persistir>(
      dlsym(RTLD_DEFAULT, "webkit_cookie_manager_set_persistent_storage"));
  if (contexto == nullptr || gestor == nullptr || persistir == nullptr) return;
  constexpr int kSqlite = 1;  // WEBKIT_COOKIE_PERSISTENT_STORAGE_SQLITE
  persistir(gestor(contexto()), ruta, kSqlite);
}

// El plugin de WebView no sabe ocultar ventanas en Linux.
static void mostrar_ventana(const gchar* titulo, gboolean visible) {
  g_autoptr(GList) ventanas = gtk_window_list_toplevels();
  for (GList* it = ventanas; it != nullptr; it = it->next) {
    GtkWindow* ventana = GTK_WINDOW(it->data);
    if (g_strcmp0(gtk_window_get_title(ventana), titulo) != 0) continue;
    if (visible) {
      gtk_window_present(ventana);
    } else {
      gtk_widget_hide(GTK_WIDGET(ventana));
    }
  }
}

static void youtube_method_cb(FlMethodChannel* channel, FlMethodCall* call,
                              gpointer user_data) {
  const gchar* metodo = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  const gchar* texto = fl_value_get_type(args) == FL_VALUE_TYPE_STRING
                           ? fl_value_get_string(args)
                           : "";
  if (strcmp(metodo, "guardarCookies") == 0) {
    guardar_cookies(texto);
  } else if (strcmp(metodo, "mostrar") == 0) {
    mostrar_ventana(texto, TRUE);
  } else if (strcmp(metodo, "ocultar") == 0) {
    mostrar_ventana(texto, FALSE);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  gtk_window_set_icon_name(window, "neofy");
  g_autofree gchar* exe_path = g_file_read_link("/proc/self/exe", nullptr);
  if (exe_path != nullptr) {
    g_autofree gchar* exe_dir = g_path_get_dirname(exe_path);
    g_autofree gchar* icon_path = g_build_filename(
        exe_dir, "data", "flutter_assets", "assets", "neofy.png", nullptr);
    if (g_file_test(icon_path, G_FILE_TEST_EXISTS)) {
      gtk_window_set_icon_from_file(window, icon_path, nullptr);
    }
  }

  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  }
  gtk_window_set_title(window, "NeoFy");

  gtk_window_set_default_size(window, 1000, 680);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_clear_object(&self->youtube_channel);
  self->youtube_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "neofy/youtube", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->youtube_channel, youtube_method_cb, nullptr, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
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

static void my_application_startup(GApplication* application) {

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

static void my_application_shutdown(GApplication* application) {

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->youtube_channel);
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
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
