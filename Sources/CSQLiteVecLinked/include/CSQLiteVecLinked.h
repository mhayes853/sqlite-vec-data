#ifndef CSQLITE_VEC_LINKED_H
#define CSQLITE_VEC_LINKED_H

struct sqlite3;

// Initializes sqlite-vec with the linked SQLite's functions. The last parameter
// is ignored; it lets this function serve as a SQLite auto extension.
int sqlite_vec_linked_init(struct sqlite3 *database, char **error,
                           const void *unused);

#endif
