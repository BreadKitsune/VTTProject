#include <gdk/gdk.h>

#include "my_application.h"

int main(int argc, char** argv) {
  // Prefere X11 (XWayland) e só usa Wayland puro quando não houver X11:
  // em alguns compositores Wayland (ex.: WSLg) o desenho saía só num canto
  // da janela e o resto ficava preto. Quem quiser forçar Wayland pode usar
  // GDK_BACKEND=wayland.
  if (g_getenv("GDK_BACKEND") == nullptr) {
    gdk_set_allowed_backends("x11,wayland,*");
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
