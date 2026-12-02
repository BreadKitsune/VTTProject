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
  // Telas com escala (125%, 150%, 200%...): o renderizador do Flutter no GTK
  // desenhava o quadro num tamanho diferente do da janela (pedaço da tela
  // preto ou cortado). Com escala 1 o quadro sempre bate com a janela; o app
  // tem a própria escala de interface nas configurações. GDK_SCALE=2 continua
  // funcionando para quem quiser forçar.
  if (g_getenv("GDK_SCALE") == nullptr) {
    g_setenv("GDK_SCALE", "1", TRUE);
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
