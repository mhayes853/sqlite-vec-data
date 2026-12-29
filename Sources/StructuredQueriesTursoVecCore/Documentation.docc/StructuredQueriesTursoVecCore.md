# ``StructuredQueriesTursoVecCore``

StructuredQueries helpers for Turso Database's native vector functions.

## Overview

``TursoVec`` generates SQL and bindings for the
[Turso vector API](https://docs.turso.tech/sql-reference/functions/vector) on ordinary `@Table`
models, and exports `StructuredQueriesVectorCore`. Execute queries with a compatible Turso driver.
SQL comments show generated SQL (`?` is a bound parameter).

### Create a table and search

Create the table through your driver
([Turso table example](https://turso.tech/blog/a-complete-guide-to-database-per-agent-architecture)):

```sql
CREATE TABLE documents (
  id INTEGER PRIMARY KEY,
  content TEXT NOT NULL,
  embedding F32_BLOB(4) NOT NULL
);
```

`F32_BLOB(4)` (or `BLOB`) has
[BLOB affinity](https://github.com/tursodatabase/turso/blob/2487f62c372c99a21551a6450d4a10309c7dad2b/core/vdbe/affinity.rs#L186-L202).
Turso does not enforce the
[declared count](https://github.com/tursodatabase/turso-go/blob/ea06d135c592ae9a653ebf6ba5e069c8417c030c/turso_test.go#L354-L366),
so `EmbeddingVector<4>` (iOS 26, macOS 26, tvOS 26, watchOS 26, visionOS 26) validates dimensions
on decode; use `[Float].VectorBytesRepresentation` with `@Column(as:)` for variable sizes:

```swift
import StructuredQueriesSQLite
import StructuredQueriesTursoVecCore

@Table("documents")
struct Document {
  var id: Int
  var content: String
  var embedding: EmbeddingVector<4>
}

let embedding = TursoVec.vector32("[0.1, 0.3, 0.5, 0.7]", as: EmbeddingVector<4>.self)
// vector32(?)
let insert = Document.insert { ($0.id, $0.content, $0.embedding) } values: {
  (1, "Introduction to databases", embedding)
}
// INSERT INTO "documents" ("id", "content", "embedding") VALUES (?, ?, vector32(?))

let vector = EmbeddingVector<4>([0.2, 0.4, 0.6, 0.8])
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
// SELECT "documents"."content", vector_extract("documents"."embedding")
// FROM "documents"
// WHERE ((vector_distance_cos("documents"."embedding", ?1)) IS NOT (NULL))
// ORDER BY vector_distance_cos("documents"."embedding", ?2) ASC
// LIMIT ?3
// Pass prepared.sql and prepared.bindings to your driver.
```

Distance ordering scans candidate rows exactly—narrow them with `where`. Experimental sparse
indexing requires separate DDL.

### Expression methods

The `turso` property on vector columns, bound vectors, and computed vectors returns
``TursoVecOperations``, which offers the distance functions, `extract`, and `slice`. Each generates
the same SQL as its ``TursoVec`` counterpart:

```swift
let query = Document.select {
  (
    $0.embedding.turso.distanceL2(to: vector),
    $0.embedding.turso.slice(from: 0, to: 2).turso.extract()
  )
}
// SELECT vector_distance_l2("documents"."embedding", ?), vector_extract(vector_slice("documents"."embedding", ?, ?))
// FROM "documents"
```

Constructors and `concat` are only on ``TursoVec``. When `StructuredQueriesSQLiteVecCore` is also
imported, `$0.embedding.distanceL2(to:)` without the namespace generates sqlite-vec's
`vec_distance_l2`, which Turso does not provide.

### Formats and distances

Convert JSON strings with the constructor matching your column format:

| Helper | SQL function | Default result |
| --- | --- | --- |
| `vector32` / `vector` | `vector32` / `vector` | `[Float].VectorBytesRepresentation` |
| `vector64` | `vector64` | `[Double].TursoFloat64BytesRepresentation` |
| `vector8` | `vector8` | `TursoQuantized8Vector` |
| `vector1bit` | `vector1bit` | `[Bool].TursoBinaryBytesRepresentation` |
| `vector32Sparse` | `vector32_sparse` | `TursoSparseFloat32Vector` |

```swift
let distances = Document.select {
  $0.embedding.turso.distanceCosine(to: TursoVec.vector32("[0.2, 0.4, 0.6, 0.8]"))
}
// SELECT vector_distance_cos("documents"."embedding", vector32(?))
// FROM "documents"
```

`distanceCosine`, `distanceL2`, `distanceDot` (negative dot product), and `distanceJaccard`
(weighted for numeric, true-bit sets for binary) rank closer matches lower; binary L2 is
unavailable. Operands must share an encoding and any known fixed dimension count.

### Compatible constructor inputs

Constructors accept JSON strings or vectors whose `Encoding` conforms to ``TursoVectorEncoding``
(shared Float32 and Turso Float64, binary, quantized, and sparse); `extract` requires a compatible
vector. Raw Double, Float16, SQLiteVec Int8, and packed bits are unsupported.

```swift
let vector: [Float].VectorBytesRepresentation = [1, 2, 3]
let precise = TursoVec.vector64(vector)
// vector64(?)
let json = TursoVec.extract(precise)
// vector_extract(vector64(?))
```

### Floating-point BLOB strategies

`.TursoFloat64BytesRepresentation` adds and validates Turso's Float64 type byte (distinct encoding
from raw Double). `.TursoFloat32BytesRepresentation` also reads tagged Float32 blobs while writing
raw bytes and sharing Float32's encoding identity. Both support arrays, inline arrays, and fixed
vectors:

```swift
@Table("precise_documents")
struct PreciseDocument {
  @Column(as: EmbeddingVector64<3>.TursoFloat64BytesRepresentation.self)
  var embedding: EmbeddingVector64<3>
}

let raw = [Double].VectorBytesRepresentation(queryOutput: [1, 2, 3])
// raw.vectorBytes.count == 24; this is a raw payload, not a Turso vector.
let turso = [Double].TursoFloat64BytesRepresentation(queryOutput: [1, 2, 3])
// turso.vectorBytes.count == 25, including the Float64 type byte.
let query = PreciseDocument.select { TursoVec.distanceL2($0.embedding, to: turso) }
// SELECT vector_distance_l2("precise_documents"."embedding", ?)
// FROM "precise_documents"
```

### Quantized vectors

``TursoQuantized8Vector`` stores affine UInt8 `codes`, `scale`, and `shift`
(`Float(code) * scale + shift`; not FP8 or sqlite-vec Int8) and binds directly:

```swift
// CREATE TABLE compressed_documents (id INTEGER PRIMARY KEY, embedding BLOB NOT NULL);
@Table("compressed_documents")
struct QuantizedDocument {
  var id: Int
  var embedding: TursoQuantized8Vector
}

let compressed = try TursoQuantized8Vector(quantizing: [0, 127.5, 255])
// codes: [0, 128, 255], scale: 1, shift: 0
let values = compressed.decodedValues() // [0, 128, 255]
let supplied = try TursoQuantized8Vector(codes: [10, 20], scale: 2, shift: 1)
let insert = QuantizedDocument.insert { ($0.id, $0.embedding) } values: {
  (1, compressed)
}
// INSERT INTO "compressed_documents" ("id", "embedding") VALUES (?, ?)
```

`init(quantizing:)` applies min/max quantization; `init(codes:scale:shift:)` validates finite
components and nonnegative `scale`.

### Sparse vectors

``TursoSparseFloat32Vector`` stores logical dimensions, sorted unique indices, and Float32 values
(8 bytes per entry + 5 bytes overhead; creates no index):

```swift
// CREATE TABLE sparse_documents (id INTEGER PRIMARY KEY, embedding BLOB NOT NULL);
@Table("sparse_documents")
struct SparseDocument {
  var id: Int
  var embedding: TursoSparseFloat32Vector
}

let sparse = try TursoSparseFloat32Vector(compressing: [0, 0, 1.5, 0, 0, 2.5])
// dimensions: 6, indices: [2, 5], values: [1.5, 2.5]
let supplied = try TursoSparseFloat32Vector(dimensions: 6, indices: [2, 5], values: [1.5, 2.5])
let dense = sparse.denseValues() // [0, 0, 1.5, 0, 0, 2.5]
let query = SparseDocument.select { TursoVec.distanceJaccard($0.embedding, to: sparse) }
// SELECT vector_distance_jaccard("sparse_documents"."embedding", ?)
// FROM "sparse_documents"
```

`init(compressing:)` drops signed zeros; component initialization preserves explicit zeros and
IEEE bits.

### Binary vectors

`.TursoBinaryBytesRepresentation` on `[Bool]` and `BinaryEmbeddingVector<N>` adds padding and
format metadata to preserve exact bit counts (unlike SQLiteVec's `.PackedBitsRepresentation` or
raw `packedBytes`):

```swift
// CREATE TABLE binary_documents (id INTEGER PRIMARY KEY, embedding BLOB NOT NULL);
@Table("binary_documents")
struct BinaryDocument {
  var id: Int
  @Column(as: BinaryEmbeddingVector<9>.TursoBinaryBytesRepresentation.self)
  var embedding: BinaryEmbeddingVector<9>
}

let binary = BinaryEmbeddingVector<9>(quantizing: EmbeddingVector<9>([1, -1, 1, -1, -1, -1, -1, 1, 1]))
let binding = BinaryEmbeddingVector<9>.TursoBinaryBytesRepresentation(queryOutput: binary)
let query = BinaryDocument.select { TursoVec.distanceHamming($0.embedding, to: binding) }
// SELECT vector_distance_cos("binary_documents"."embedding", ?)
// FROM "binary_documents"
```

`distanceHamming` calls `vector_distance_cos` and returns `Double` (local `hammingDistance` returns
`Int`). Extraction and dot distance map `true` to `+1` and `false` to `-1`; Jaccard compares true
bits.

### Concatenate and slice

```swift
let joined = TursoVec.concat(TursoVec.vector32("[1, 2]"), TursoVec.vector32("[3, 4]"))
// vector_concat(vector32(?), vector32(?))
let sliced = TursoVec.slice(joined, from: 1, to: 3)
// vector_slice(vector_concat(vector32(?), vector32(?)), ?, ?)
```

`concat` accepts matching dense Float32/Float64; `slice` (`from` inclusive, `to` exclusive) also
accepts sparse Float32. Neither accepts quantized or binary. Concatenate sparse vectors through
dense Float32 because
[Turso's sparse concat](https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/concat.rs#L24)
does not shift the second operand's indices:

```swift
let left = TursoVec.vector32Sparse("[0, 1]")
// vector32_sparse(?)
let right = TursoVec.vector32Sparse("[2, 0]")
// vector32_sparse(?)
let joined = TursoVec.vector32Sparse(
  TursoVec.concat(TursoVec.vector32(left), TursoVec.vector32(right))
)
// vector32_sparse(vector_concat(vector32(vector32_sparse(?)), vector32(vector32_sparse(?))))
```

### Encoding capabilities

``TursoVectorEncoding`` branches into ``TursoNumericVectorEncoding`` (L2; leaves
``TursoFloat32Encoding``, ``TursoFloat64Encoding``, ``TursoQuantized8Encoding``,
``TursoSparseFloat32Encoding``) and ``TursoBinaryEncoding`` (refining `BinaryVectorEncoding`):

```swift
func numericDistance<L: VectorBytesRepresentable & QueryBindable,
  R: VectorBytesRepresentable & QueryBindable>(
  _ left: some QueryExpression<L>, to right: some QueryExpression<R>
) -> some QueryExpression<Double?>
where L.Encoding: TursoNumericVectorEncoding, L.Encoding == R.Encoding,
  L.Dimensions == R.Dimensions {
  TursoVec.distanceL2(left, to: right)
}
let left = EmbeddingVector<3>([3, 4, 0])
let right = EmbeddingVector<3>([0, 0, 0])
let distance = numericDistance(left, to: right)
// vector_distance_l2(?, ?)
```

### Fixed-size results and bytes

``FixedTursoQuantized8Vector`` and ``FixedTursoSparseFloat32Vector`` bind directly and check
dimensions in `init(validating:)` and decoding:

```swift
let supplied = try TursoQuantized8Vector(codes: [10, 20], scale: 2, shift: 1)
let inline = try FixedTursoQuantized8Vector<2>(validating: supplied)
let sparseComponents = try TursoSparseFloat32Vector(dimensions: 4, indices: [1, 3], values: [2, 5])
let sized = try FixedTursoSparseFloat32Vector<4>(validating: sparseComponents)

let quantized = try EmbeddingVector<3>([0, 127.5, 255]).quantized8()
let sparse = try EmbeddingVector<6>([0, 0, 1.5, 0, 0, 2.5]).sparseFloat32()

let converted = TursoVec.vector8("[1, 2, 3, 4]", as: FixedTursoQuantized8Vector<4>.self)
// vector8(?)
let sparseResult = TursoVec.vector32Sparse("[0, 1, 0, 2]", as: FixedTursoSparseFloat32Vector<4>.self)
// vector32_sparse(?)
let doubles = TursoVec.vector64("[1, 2, 3, 4]", as: EmbeddingVector64<4>.TursoFloat64BytesRepresentation.self)
// vector64(?)
let sliced = TursoVec.slice(TursoVec.vector32("[1, 2, 3, 4]"), from: 1, to: 3, as: EmbeddingVector<2>.self)
// vector_slice(vector32(?), ?, ?)

let suppliedValues = inline.decodedValues() // [21, 41]: scale and shift are preserved.
let sparseEntries = Array(zip(sized.indices, sized.values)) // [(1, 2), (3, 5)]
```

Constructors preserve fixed dimensions; `concat` and `slice` default to variable results (`as:`
decodes fixed counts without adding SQL validation for nested expressions or inserts). Values
expose `vectorBytes` and `init(vectorBytes:)` (encoded equality compares bits; dense equality uses
scalar semantics). Invalid components throw ``TursoVectorError`` (switch on `code` with a default;
`reason` is diagnostic); malformed bytes throw `VectorDecodingError`.

### Missing vectors and undefined scores

Numeric L2/dot (including Quantized8), cosine, and Jaccard return `Double?` (`NaN` becomes SQL
`NULL`, including from SQL quantization of finite inputs); binary dot/Hamming return `Double`.
Use `whenPresent` for nullable inputs:

```swift
let candidate: [Float].VectorBytesRepresentation? = [0.2, 0.4, 0.6, 0.8]
let score = candidate.whenPresent {
  TursoVec.distanceCosine(Document.columns.embedding, to: $0)
}
// CASE WHEN (?) IS NULL THEN NULL ELSE vector_distance_cos("documents"."embedding", ?) END
let fallback = score.ifnull(2)
// ifnull(CASE WHEN (?) IS NULL THEN NULL ELSE vector_distance_cos("documents"."embedding", ?) END, ?)
```

Ascending SQL order puts `NULL` first. Filter undefined scores with `.isNot(nil)` or sort with a
large fallback (never `0` for L2, which ranks as an exact match):

```swift
// CREATE TABLE compressed_documents (id INTEGER PRIMARY KEY, embedding BLOB NOT NULL);
@Table("compressed_documents")
struct CompressedDocument {
  var id: Int
  var embedding: TursoQuantized8Vector
}

let queryVector = try TursoQuantized8Vector(quantizing: [1, 2, 3])
let score = TursoVec.distanceL2(CompressedDocument.columns.embedding, to: queryVector)
let definedMatches = CompressedDocument
  .where { _ in score.isNot(nil) }
  .order { _ in score.asc() }
  .limit(5)
  .select { ($0.id, score) }

let matchesWithFallback = CompressedDocument
  .order { _ in score.ifnull(Double.greatestFiniteMagnitude).asc() }
  .limit(5)
  .select { ($0.id, score) }
```

Missing inputs and undefined scores both decode as `nil`; malformed bytes and dimension mismatches
still throw.

### See also

- [Shared vector documentation](https://swiftpackageindex.com/mhayes853/sqlite-vec-data/main/documentation/structuredqueriesvectorcore/)
- [Migration guide](https://github.com/mhayes853/sqlite-vec-data/blob/main/Sources/SQLiteVecData/Documentation.docc/VectorMigration.md)
