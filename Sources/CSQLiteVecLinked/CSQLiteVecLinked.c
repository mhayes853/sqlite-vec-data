#ifndef SQLITE_CORE
#define SQLITE_CORE 1
#endif
#include <sqlite3ext.h>
#include <stddef.h>

#include "CSQLiteVecLinked.h"

int sqlite3_vec_init(sqlite3 *, char **, const sqlite3_api_routines *);

#ifndef __APPLE__
#define ROUTINE(name) .name = sqlite3_##name

// List every function sqlite-vec calls; CI checks for missing entries.
static const sqlite3_api_routines linked_routines = {
    ROUTINE(bind_int),
    ROUTINE(bind_int64),
    ROUTINE(bind_text),
    ROUTINE(bind_value),
    ROUTINE(bind_zeroblob),
    ROUTINE(bind_zeroblob64),
    ROUTINE(blob_bytes),
    ROUTINE(blob_close),
    ROUTINE(blob_open),
    ROUTINE(blob_read),
    ROUTINE(blob_reopen),
    ROUTINE(blob_write),
    ROUTINE(clear_bindings),
    ROUTINE(column_blob),
    ROUTINE(column_bytes),
    ROUTINE(column_int64),
    ROUTINE(column_text),
    ROUTINE(column_type),
    ROUTINE(column_value),
    ROUTINE(context_db_handle),
    ROUTINE(create_function_v2),
    ROUTINE(create_module_v2),
    ROUTINE(db_handle),
    ROUTINE(declare_vtab),
    ROUTINE(errmsg),
    ROUTINE(extended_errcode),
    ROUTINE(finalize),
    ROUTINE(free),
    ROUTINE(last_insert_rowid),
    ROUTINE(libversion),
    ROUTINE(libversion_number),
    ROUTINE(malloc),
    ROUTINE(mprintf),
    ROUTINE(prepare_v2),
    ROUTINE(realloc64),
    ROUTINE(reset),
    ROUTINE(result_blob),
    ROUTINE(result_double),
    ROUTINE(result_error),
    ROUTINE(result_error_code),
    ROUTINE(result_error_nomem),
    ROUTINE(result_int),
    ROUTINE(result_int64),
    ROUTINE(result_null),
    ROUTINE(result_pointer),
    ROUTINE(result_subtype),
    ROUTINE(result_text),
    ROUTINE(result_value),
    ROUTINE(step),
    ROUTINE(str_appendall),
    ROUTINE(str_appendchar),
    ROUTINE(str_appendf),
    ROUTINE(str_finish),
    ROUTINE(str_length),
    ROUTINE(str_new),
    ROUTINE(stricmp),
    ROUTINE(strnicmp),
    ROUTINE(user_data),
    ROUTINE(value_blob),
    ROUTINE(value_bytes),
    ROUTINE(value_double),
    ROUTINE(value_dup),
    ROUTINE(value_free),
    ROUTINE(value_int),
    ROUTINE(value_int64),
    ROUTINE(value_nochange),
    ROUTINE(value_pointer),
    ROUTINE(value_subtype),
    ROUTINE(value_text),
    ROUTINE(value_type),
    ROUTINE(vmprintf),
    ROUTINE(vtab_nochange),
#if SQLITE_VERSION_NUMBER >= 3038000
    ROUTINE(vtab_in),
    ROUTINE(vtab_in_first),
    ROUTINE(vtab_in_next),
#endif
};
#endif

int sqlite_vec_linked_init(struct sqlite3 *database, char **error,
                           const void *unused) {
  (void)unused;
#ifdef __APPLE__
  // Apple's SDK compiles sqlite-vec to call the linked SQLite directly.
  return sqlite3_vec_init(database, error, NULL);
#else
  return sqlite3_vec_init(database, error, &linked_routines);
#endif
}
