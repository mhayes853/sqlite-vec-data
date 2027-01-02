# ``SQLiteVecData``

SQLiteData integration for sqlite-vec vector search.

## Overview

Exports `SQLiteData` and `StructuredQueriesSQLiteVecCore` for loading sqlite-vec, creating `vec0`
tables, and running vector queries.

### Load the extension

Prepare every connection (including pool readers) with `prepareSQLiteVecExtension()`:

```swift
import SQLiteVecData

var configuration = Configuration()
configuration.prepareSQLiteVecExtension()
let database = try SQLiteData.defaultDatabase(configuration: configuration)
```

Alternatively, on non-Apple platforms, call ``registerSQLiteVecAutoExtension()`` once before
opening connections:

```swift
import SQLiteVecData

try registerSQLiteVecAutoExtension()
let database = try SQLiteData.defaultDatabase()
```

### Create a table and search

Run the `vec0` DDL in a migration, then query with `Vec0`:

```swift
// CREATE VIRTUAL TABLE Embeddings USING vec0(embedding float[3], label text);
@Table("Embeddings")
struct Embedding: Vec0 {
  @Column(as: [Float].VectorBytesRepresentation.self)
  var embedding: [Float]
  var label: String
}

let vector: [Float].VectorBytesRepresentation = [0.1, 0.2, 0.3]
let query = Embedding
  .where { $0.embedding.match(vector) }
  .order { $0.distance }
  .limit(5)
  .select { ($0.label, $0.distance) }
// SELECT "Embeddings"."label", "Embeddings"."distance"
// FROM "Embeddings"
// WHERE (("Embeddings"."embedding" MATCH ?))
// ORDER BY "Embeddings"."distance"
// LIMIT ?

let neighbors = try database.read { db in
  try query.fetchAll(db)
}
```

See the [sqlite-vec query guide](https://swiftpackageindex.com/mhayes853/sqlite-vec-data/main/documentation/structuredqueriessqliteveccore/)
for Float32, Int8, binary vectors, and scalar functions. Undefined distances decode as `nil`;
filter with `.isNot(nil)` or supply an `.ifnull(...)` fallback.

### Testing

Use `prepareSQLiteVecExtension()` on any platform:

```swift
import SQLiteVecData
import Testing

@Suite
struct `Vector tests` {
  private let database: DatabaseQueue

  init() throws {
    var configuration = Configuration()
    configuration.prepareSQLiteVecExtension()
    self.database = try DatabaseQueue(configuration: configuration)
  }

  @Test
  func `Creates A Vector Table`() throws {
    try self.database.write { db in
      try db.execute(sql: "CREATE VIRTUAL TABLE embeddings USING vec0(embedding float[3])")
    }
  }
}
```

`SQLiteVecDataTestSupport` provides `.sqliteVecAutoExtension`, which registers sqlite-vec
process-wide on non-Apple platforms (no-op on Apple, where connections still need
`prepareSQLiteVecExtension()`):

```swift
import SQLiteVecDataTestSupport

@Suite(.sqliteVecAutoExtension)
struct `Auto Extension Vector tests` {
  // ...
}
```

### Use CSQLiteVec directly

`CSQLiteVec` bundles the extension only. On non-Apple platforms, `sqlite3_vec_init` needs SQLite's
extension API table and returns `SQLITE_MISUSE` without one. Pass `sqlite3_vec_init` to
`sqlite3_auto_extension`, and SQLite supplies the table to each connection it opens.

Your app must link the SQLite library that opens its connections. If you use `SQLiteVecData` or
your driver already links SQLite, no extra linker setting is needed.

On Linux, install the SQLite development package (`libsqlite3-dev` on Debian or Ubuntu).
To use system SQLite, link `sqlite3` from your app's target in `Package.swift`.

```swift
.executableTarget(
  name: "VectorSearch",
  dependencies: [
    .product(name: "CSQLiteVec", package: "sqlite-vec-data")
  ],
  linkerSettings: [.linkedLibrary("sqlite3")]
)
```

If your app supplies a custom SQLite build, use that build instead of linking a second copy.

### See also

- [Turso Database queries](https://swiftpackageindex.com/mhayes853/sqlite-vec-data/main/documentation/structuredqueriestursoveccore/)
  (`StructuredQueriesTursoVecCore`)
- <doc:VectorMigration> for upgrading from 0.x
