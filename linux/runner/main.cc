#include "my_application.h"

int main(int argc, char** argv) {
  gboolean non_unique = FALSE;
  for (int i = 1; i < argc; ++i) {
    if (g_strcmp0(argv[i], "--pili-video") == 0 ||
        g_str_has_prefix(argv[i], "--pili-video=")) {
      non_unique = TRUE;
      break;
    }
  }
  g_autoptr(MyApplication) app = my_application_new(non_unique);
  return g_application_run(G_APPLICATION(app), argc, argv);
}
