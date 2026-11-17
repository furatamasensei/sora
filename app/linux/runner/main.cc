#include <gtk/gtk.h>

#include "my_application.h"

int main(int argc, char** argv) {
  // X11 (XWayland on a Wayland session): Wayland gives clients no way to stay above other windows or place
  // themselves, which the island (Sora's always-visible pill at the bottom of the screen) needs.
  gdk_set_allowed_backends("x11,*");
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
