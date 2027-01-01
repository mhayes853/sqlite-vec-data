# SQLiteVecData

[![CI](https://github.com/mhayes853/sqlite-vec-data/actions/workflows/ci.yml/badge.svg)](https://github.com/mhayes853/sqlite-vec-data/actions/workflows/ci.yml)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fmhayes853%2Fsqlite-vec-data%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/mhayes853/sqlite-vec-data)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fmhayes853%2Fsqlite-vec-data%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/mhayes853/sqlite-vec-data)

Vector search in Swift with [SQLiteData](https://github.com/pointfreeco/sqlite-data),
[sqlite-vec](https://github.com/asg017/sqlite-vec), and
[Turso Database](https://docs.turso.tech/sql-reference/functions/vector).

## Installation

Requires Swift 6.3. Array-based APIs support iOS 16+, macOS 13+, tvOS 16+, watchOS 9+, and Linux.
Fixed-size vectors require iOS 26, macOS 26, tvOS 26, watchOS 26, or visionOS 26.

```swift
dependencies: [
  .package(url: "https://github.com/mhayes853/sqlite-vec-data", from: "1.0.0")
]
```

Upgrading from 0.x? See the
[migration guide](Sources/SQLiteVecData/Documentation.docc/VectorMigration.md).

| Product | Use it for |
| --- | --- |
| `SQLiteVecData` | sqlite-vec with SQLiteData (exports `SQLiteData` and `StructuredQueriesSQLiteVecCore`) |
| `StructuredQueriesSQLiteVecCore` | sqlite-vec query helpers for other drivers |
| `StructuredQueriesTursoVecCore` | Turso Database query helpers and vector types |
| `StructuredQueriesVectorCore` | Shared vector types and codecs (exported by both query modules) |
| `SQLiteVecDataTestSupport` | `.sqliteVecAutoExtension` suite trait |
| `CSQLiteVec` | Bundled sqlite-vec C extension. [Link SQLite in your app](Sources/SQLiteVecData/Documentation.docc/SQLiteVecData.md#link-sqlite-when-using-csqlitevec-directly). |

Standalone query modules also require `StructuredQueriesSQLite` from
[swift-structured-queries](https://github.com/pointfreeco/swift-structured-queries). A build tool
plugin patches and compiles sqlite-vec using `/bin/sh`, `git`, and `sha256sum` or `shasum` (Xcode
prompts to trust it on first build).

## sqlite-vec

Prepare each connection (including pool readers) with `prepareSQLiteVecExtension()`:

```swift
import SQLiteVecData

@Table("Embeddings")
struct Embedding: Vec0 {
  @Column(as: [Float].VectorBytesRepresentation.self)
  var embedding: [Float]
  var label: String
}

var configuration = Configuration()
configuration.prepareSQLiteVecExtension()
let database = try DatabaseQueue(configuration: configuration)

try database.write { db in
  try #sql(
    "CREATE VIRTUAL TABLE Embeddings USING vec0(embedding float[3], label text)",
    as: Void.self
  ).execute(db)
  try Embedding.insert { ($0.embedding, $0.label) } values: {
    ([Float].VectorBytesRepresentation(queryOutput: [0.1, 0.2, 0.3]), "First document")
  }.execute(db)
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
// [("First document", Optional(0.0))]
```

SQL comments show generated SQL (`?` is a bound parameter). This setup also works with
`SQLiteData.defaultDatabase(configuration:)` and in tests; on non-Apple platforms,
`registerSQLiteVecAutoExtension()` is a process-wide alternative
([SQLiteVecData docs](https://swiftpackageindex.com/mhayes853/sqlite-vec-data/main/documentation/sqlitevecdata/)).

### Vector functions

Column helpers and `Vec` accept bound values, computed expressions, and BLOB columns:

```swift
let distances = Embedding.select {
  ($0.label, $0.embedding.distanceCosine(to: vector.normalize()))
}
// SELECT "Embeddings"."label", vec_distance_cosine("Embeddings"."embedding", vec_normalize(?))
// FROM "Embeddings"

let prefix = Embedding.columns.embedding.slice(0..<2)
// vec_slice("Embeddings"."embedding", 0, 2)
let elements = Vec.each(vector).select { ($0.rowid, $0.value) }
// SELECT "vec_each"."rowid", "vec_each"."value"
// FROM "vec_each"
// WHERE ("vec_each"."vector" = ?)
```

Float32 and Int8 support L1, L2, cosine, and arithmetic; Float32 also normalizes; binary supports
Hamming distance. Operands must match in encoding and fixed dimension count.

### Undefined scores

Float32 distances, cosine, and `vec0.distance` return `Double?` (SQL `NULL` sorts first in
ascending order). Filter before ranking, and use `whenPresent` for nullable inputs:

```swift
let ranked = Embedding
  .where { $0.embedding.distanceCosine(to: vector).isNot(nil) }
  .order { $0.embedding.distanceCosine(to: vector) }
  .select { ($0.label, $0.embedding.distanceCosine(to: vector)) }
// SELECT "Embeddings"."label", vec_distance_cosine("Embeddings"."embedding", ?)
// FROM "Embeddings"
// WHERE ((vec_distance_cosine("Embeddings"."embedding", ?)) IS NOT (NULL))
// ORDER BY vec_distance_cosine("Embeddings"."embedding", ?)
```

### Int8 and binary vectors

```swift
// CREATE VIRTUAL TABLE Int8Embeddings USING vec0(embedding int8[3], label text);
@Table("Int8Embeddings")
struct Int8Embedding: Vec0 {
  @Column(as: [Int8].Int8BytesRepresentation.self)
  var embedding: [Int8]
  var label: String
}

let insert = Int8Embedding.insert {
  Int8Embedding(embedding: [-128, 0, 127], label: "example")
}
// INSERT INTO "Int8Embeddings" ("embedding", "label") VALUES (vec_int8(?), ?)

let quantized = Vec.quantizeInt8(vector)
// vec_quantize_int8(?, 'unit')
```

Binary columns use `[Bool].PackedBitsRepresentation` (byte-aligned counts, bound as `vec_bit(?)`).
`vec0` cannot update Int8 or binary vectors in place
([sqlite-vec#53](https://github.com/asg017/sqlite-vec/issues/53))—delete and reinsert instead.
See the [sqlite-vec guide](https://swiftpackageindex.com/mhayes853/sqlite-vec-data/main/documentation/structuredqueriessqliteveccore/).

## Turso

`StructuredQueriesTursoVecCore` generates native Turso vector SQL and bindings for a compatible
driver:

```swift
import StructuredQueriesSQLite
import StructuredQueriesTursoVecCore

// CREATE TABLE documents (
//   id INTEGER PRIMARY KEY, content TEXT NOT NULL, embedding F32_BLOB(4) NOT NULL
// );
@Table("documents")
struct Document {
  var id: Int
  var content: String
  @Column(as: [Float].VectorBytesRepresentation.self)
  var embedding: [Float]
}

let embedding = TursoVec.vector32("[0.1, 0.3, 0.5, 0.7]")
let insert = Document.insert { ($0.id, $0.content, $0.embedding) } values: {
  (1, "Introduction to databases", embedding)
}
// INSERT INTO "documents" ("id", "content", "embedding") VALUES (?, ?, vector32(?))

let vector: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6, 0.8]
let query = Document
  .where { $0.embedding.turso.distanceCosine(to: vector).isNot(nil) }
  .order { $0.embedding.turso.distanceCosine(to: vector).asc() }
  .limit(5)
  .select { ($0.content, $0.embedding.turso.extract()) }
// SELECT "documents"."content", vector_extract("documents"."embedding")
// FROM "documents"
// WHERE ((vector_distance_cos("documents"."embedding", ?)) IS NOT (NULL))
// ORDER BY vector_distance_cos("documents"."embedding", ?) ASC
// LIMIT ?

let prepared = query.query.prepare { "?\($0)" }
// Pass prepared.sql and prepared.bindings to your driver.
```

Turso does not enforce `F32_BLOB(4)`'s dimension count, distance ordering scans candidate rows
(narrow with `where`), and numeric distances return `Double?`. Every `.turso` method also has a
`TursoVec` function, such as `TursoVec.distanceCosine($0.embedding, to: vector)`.

| Constructor | Swift result |
| --- | --- |
| `TursoVec.vector32` / `vector` | `[Float].VectorBytesRepresentation` |
| `TursoVec.vector64` | `[Double].TursoFloat64BytesRepresentation` |
| `TursoVec.vector8` | `TursoQuantized8Vector` |
| `TursoVec.vector1bit` | `[Bool].TursoBinaryBytesRepresentation` |
| `TursoVec.vector32Sparse` | `TursoSparseFloat32Vector` |

See the [Turso guide](https://swiftpackageindex.com/mhayes853/sqlite-vec-data/main/documentation/structuredqueriestursoveccore/).

## Fixed-size vectors

`EmbeddingVector<N>`, `EmbeddingVector64<N>`, and `BinaryEmbeddingVector<N>` encode dimensions in
the type, checking them at compile time and during decoding:

```swift
let dense = EmbeddingVector<8>([1, -1, 0, 2, -3, 4, 0, 5])
let binary = BinaryEmbeddingVector<8>(quantizing: dense)
let candidate = try BinaryEmbeddingVector<8>(packedBytes: [0x85])
let distance = binary.hammingDistance(to: candidate) // 3 differing bits.
```

See the [shared vector docs](https://swiftpackageindex.com/mhayes853/sqlite-vec-data/main/documentation/structuredqueriesvectorcore/).

## Package traits

`SQLiteVecNEON` (64-bit ARM), `SQLiteVecAVX` (x86 runtime dispatch with scalar fallback), and
`SQLiteVecStaticAPI` are enabled by default. Disable `SQLiteVecStaticAPI` for custom SQLite builds
that require the extension API table, and use `registerSQLiteVecAutoExtension()` on non-Apple
platforms:

```swift
.package(
  url: "https://github.com/mhayes853/sqlite-vec-data",
  from: "1.0.0",
  traits: ["SQLiteVecNEON", "SQLiteVecAVX"]
)
```

`CSQLiteVec` bundles [sqlite-vec v0.1.9](https://github.com/asg017/sqlite-vec/tree/e9f598abfa0c06b328d8fe5da9c3760cce74be10);
see `Scripts/prepare-sqlite-vec.sh` for patching, updates, and AVX dispatch tests.

## Benchmarks

Run `swift package --package-path Benchmarks benchmark` to measure vector codecs.
See the [benchmark guide](Benchmarks/README.md) for reference results and baseline comparisons.

## License

[MIT](LICENSE)
