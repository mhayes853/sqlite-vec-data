// Usage: pass the path to a second copy of the linked SQLite library.
#include <sqlite3.h>

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int sqlite3_vec_init(sqlite3 *, char **, const struct sqlite3_api_routines *);

static void require(int condition, const char *message) {
  if (!condition) {
    fprintf(stderr, "Failed: %s\n", message);
    exit(1);
  }
}

int main(int argc, char **argv) {
  require(argc == 2, "expected the path to a second SQLite library");

  sqlite3 *first = NULL;
  sqlite3_open(":memory:", &first);
  require(sqlite3_vec_init(first, NULL, NULL) == SQLITE_MISUSE,
          "a missing API table is rejected");
  sqlite3_close(first);

  sqlite3_auto_extension((void (*)(void))sqlite3_vec_init);
  require(sqlite3_open(":memory:", &first) == SQLITE_OK,
          "SQLite's own API table is accepted");

  void *library = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL | RTLD_DEEPBIND);
  require(library != NULL, "the second library loads");
  int (*auto_extension)(void (*)(void)) =
      dlsym(library, "sqlite3_auto_extension");
  int (*open)(const char *, sqlite3 **) = dlsym(library, "sqlite3_open");
  const char *(*errmsg)(sqlite3 *) = dlsym(library, "sqlite3_errmsg");
  require((void *)open != (void *)sqlite3_open,
          "the second library is a separate copy");

  sqlite3 *second = NULL;
  auto_extension((void (*)(void))sqlite3_vec_init);
  require(open(":memory:", &second) == SQLITE_MISUSE,
          "a second SQLite library is rejected");
  require(strstr(errmsg(second), "another SQLite library") != NULL,
          "the error names the cause");

  require(sqlite3_exec(first,
                       "CREATE VIRTUAL TABLE vectors USING vec0(v float[3])",
                       NULL, NULL, NULL) == SQLITE_OK,
          "the first library keeps working");
  puts("API table checks passed");
  return 0;
}
