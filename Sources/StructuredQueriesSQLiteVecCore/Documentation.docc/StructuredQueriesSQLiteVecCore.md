# ``StructuredQueriesSQLiteVecCore``

StructuredQueries helpers for [sqlite-vec](https://github.com/asg017/sqlite-vec).

## Overview

Provides ``Vec0`` tables, column helpers, and the ``Vec`` namespace, and exports
`StructuredQueriesVectorCore`. Load sqlite-vec via `SQLiteVecData` or your own driver. SQL comments
show generated SQL (`?` is a bound parameter).

### Create a table and search

Execute the `vec0` schema before querying:

```swift
import StructuredQueriesSQLite
import StructuredQueriesSQLiteVecCore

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
```

`match` requires a `vec0` vector column with matching encoding plus a `LIMIT` or `k` constraint,
and accepts bound values or computed expressions:

```swift
let query = Embedding
  .where { $0.embedding.match(Vec.normalize(vector)) }
  .limit(5)
// SELECT "Embeddings"."embedding", "Embeddings"."label"
// FROM "Embeddings"
// WHERE (("Embeddings"."embedding" MATCH vec_normalize(?)))
// LIMIT ?

let freeform = Embedding
  .where { Vec.match($0.embedding, to: Vec.normalize(vector)) }
  .limit(5)
// SELECT "Embeddings"."embedding", "Embeddings"."label"
// FROM "Embeddings"
// WHERE (("Embeddings"."embedding" MATCH vec_normalize(?)))
// LIMIT ?
```

### Distances and vector operations

```swift
let distances = Embedding.select {
  ($0.label, $0.embedding.distanceCosine(to: vector.normalize()))
}
// SELECT "Embeddings"."label", vec_distance_cosine("Embeddings"."embedding", vec_normalize(?))
// FROM "Embeddings"

let normalized = Vec.normalize(vector)
// vec_normalize(?)
let prefix = Embedding.columns.embedding.slice(0..<2) // Decodes as [Float]
// vec_slice("Embeddings"."embedding", 0, 2)
let fixedPrefix = Embedding.columns.embedding.slice(0..<2, as: EmbeddingVector<2>.self)
// vec_slice("Embeddings"."embedding", 0, 2)
let sliced = Vec.slice(vector, start: 0, end: 2)
// vec_slice(?, 0, 2)
```

Helpers accept bound values, computed expressions, and BLOB columns. Slices default to
variable-size results (`as:` selects a fixed, dimension-checked decoder).

- **Return types**: Float32 distances and cosine return `Double?`; Int8 L1 (cast to `REAL`), Int8
  L2, and Hamming return `Double`; `length` returns `Int`; iteration yields `VecEachOf<Float?>`
  (``VecEach``), `VecEachOf<Int8>`, or `VecEachOf<Bool>`.
- **Compatibility**: Comparisons require matching encodings; `as:` must match the output encoding.
  Float64 and Turso formats are unsupported.
- **Extension info**: `Vec.version()` (`vec_version()`) and `Vec.debug()` (`vec_debug()`) return
  the loaded sqlite-vec version and build/SIMD metadata as `String`.

| Operation | Float32 | Signed Int8 | Packed bits |
| --- | --- | --- | --- |
| `MATCH`, length, type, JSON, slice, iteration | Yes | Yes | Yes |
| L1, L2, cosine, addition, subtraction | Yes | Yes | — |
| Normalization | Yes | — | — |
| Hamming distance | — | — | Yes |
| Binary sign quantization | Yes | Yes | — |

### Iterate over elements

``VecEach`` exposes `rowid` and `value`, automatically attaching the hidden vector constraint in
standalone queries, joins, and correlated subqueries:

```swift
let elements = Vec.each(vector)
  .order { $0.rowid }
  .select { ($0.rowid, $0.value) }
// SELECT "vec_each"."rowid", "vec_each"."value"
// FROM "vec_each"
// WHERE ("vec_each"."vector" = ?)
// ORDER BY "vec_each"."rowid"

let joined = Embedding
  .join(Embedding.columns.embedding.vecEach()) { _, _ in true }
  .select { embedding, element in
    (embedding.label, element.rowid, element.value)
  }
// SELECT "Embeddings"."label", "vec_each"."rowid", "vec_each"."value"
// FROM "Embeddings"
// JOIN "vec_each" ON ?
// WHERE ("vec_each"."vector" = "Embeddings"."embedding")

let withNegativeElements = Embedding
  .where {
    $0.embedding.vecEach()
      .where { $0.value.lt(Float?(0)) }
      .exists()
  }
  .select(\.label)
// SELECT "Embeddings"."label"
// FROM "Embeddings"
// WHERE (EXISTS (SELECT "vec_each"."rowid", "vec_each"."value" FROM "vec_each" WHERE
//   ("vec_each"."vector" = "Embeddings"."embedding") AND (("vec_each"."value") < (?))))
```

### Float32 JSON and fixed dimensions

```swift
let vector = Vec.f32("[3, 0, 0]", as: EmbeddingVector<3>.self)
// vec_f32(?)
let normalized = Vec.normalize(vector)
// vec_normalize(vec_f32(?))
let result = Vec.add(normalized, Vec.f32("[0, 2, 0]"))
// vec_add(vec_normalize(vec_f32(?)), vec_f32(?))
```

Constructors, quantization, normalization, and arithmetic preserve known fixed dimensions (a fixed
operand determines the result count when paired with a variable one). Distances, arithmetic, and
`MATCH` reject mismatched fixed counts at compile time; variable inputs and slice bounds are
checked at runtime. `as:` only chooses the Swift decoder—it adds no SQL validation for nested
expressions or inserts.

### Signed Int8 vectors

Use `[Int8].Int8BytesRepresentation` (one signed byte per component); bound values emit
`vec_int8(?)` automatically:

```swift
// CREATE VIRTUAL TABLE Int8Embeddings USING vec0(embedding int8[3], label text);
@Table("Int8Embeddings")
struct Int8Embedding: Vec0 {
  @Column(as: [Int8].Int8BytesRepresentation.self)
  var embedding: [Int8]
  var label: String
}

let codes: [Int8].Int8BytesRepresentation = [-128, 0, 127]
let insert = Int8Embedding.insert {
  Int8Embedding(embedding: [-128, 0, 127], label: "example")
}
// INSERT INTO "Int8Embeddings" ("embedding", "label") VALUES (vec_int8(?), ?)

let query = Int8Embedding
  .where { $0.embedding.match(codes) }
  .order { $0.distance }
  .limit(5)
// SELECT "Int8Embeddings"."embedding", "Int8Embeddings"."label"
// FROM "Int8Embeddings"
// WHERE (("Int8Embeddings"."embedding" MATCH vec_int8(?)))
// ORDER BY "Int8Embeddings"."distance"
// LIMIT ?
```

`Vec.int8` tags signed bytes or parses integer JSON. `vec0` cannot update Int8 or binary vectors in
place ([sqlite-vec#53](https://github.com/asg017/sqlite-vec/issues/53))—delete and reinsert instead.

```swift
let floats: [Float].VectorBytesRepresentation = [-1, 0, 0.5, 2]
let codes = Vec.quantizeInt8(floats)
// vec_quantize_int8(?, 'unit')
let fixedCodes = Vec.quantizeInt8(
  floats,
  as: FixedEmbeddingVector<4, Int8>.Int8BytesRepresentation.self
)
// vec_quantize_int8(?, 'unit')
```

`quantizeInt8` maps `[-1, 1]` to `[-128, 127]`, clamping and truncating toward zero without
normalization, scale, or shift. Keep arithmetic results in Int8 range to avoid overflow.

### Binary vectors

`.PackedBitsRepresentation` on `[Bool]` and `BinaryEmbeddingVector<N>` requires counts and slice
bounds divisible by 8 (unlike shared `BinaryEmbeddingVector`). Use `init(validating:)` for untrusted
inputs—it throws `InvalidDimensionsError`, whereas nonthrowing APIs precondition alignment:

```swift
let components = [true, false, true, false, false, false, false, true]
let bits = try [Bool].PackedBitsRepresentation(validating: components)
let fixed = try BinaryEmbeddingVector<8>.PackedBitsRepresentation(
  validating: BinaryEmbeddingVector<8>(packedBytes: bits.vectorBytes)
)
```

```swift
// CREATE VIRTUAL TABLE BinaryEmbeddings USING vec0(embedding bit[8], label text);
@Table("BinaryEmbeddings")
struct BinaryEmbedding: Vec0 {
  @Column(as: [Bool].PackedBitsRepresentation.self)
  var embedding: [Bool]
  var label: String
}

let bits: [Bool].PackedBitsRepresentation = [true, false, true, false, false, false, false, true]
let insert = BinaryEmbedding.insert {
  BinaryEmbedding(embedding: [true, false, true, false, false, false, false, true], label: "example")
}
// INSERT INTO "BinaryEmbeddings" ("embedding", "label") VALUES (vec_bit(?), ?)

let query = BinaryEmbedding
  .where { $0.embedding.match(bits) }
  .order { $0.distance }
  .limit(5)
// SELECT "BinaryEmbeddings"."embedding", "BinaryEmbeddings"."label"
// FROM "BinaryEmbeddings"
// WHERE (("BinaryEmbeddings"."embedding" MATCH vec_bit(?)))
// ORDER BY "BinaryEmbeddings"."distance"
// LIMIT ?
```

Bound packed bits emit `vec_bit(?)`. `Vec.quantizeBinary` maps positive Float32/Int8 values to
`true`; `Vec.bit` tags raw bytes without quantizing. Note bit order: `Vec.each` iterates MSB-first,
while Swift indices and `Vec.toJSON` use LSB-first within each byte.

### Encoding capabilities and fixed-size types

- ``SQLiteVecVectorEncoding`` provides the `sqliteVecExpression` subtype hook (auto-tagging Int8
  and binary, passing Float32 through).
- ``SQLiteVecNumericEncoding`` enables L2, cosine, and arithmetic (L1 requires an exact leaf).
- Leaf protocols ``SQLiteVecFloat32Encoding``, ``SQLiteVecInt8Encoding``, and
  ``SQLiteVecBinaryEncoding`` (refining `BinaryVectorEncoding`) identify exact layouts.

```swift
func numericDistance<L: VectorBytesRepresentable, R: VectorBytesRepresentable>(
  _ left: some QueryExpression<L>, to right: some QueryExpression<R>
) -> some QueryExpression<Double?>
where L.Encoding: SQLiteVecNumericEncoding, L.Encoding == R.Encoding,
  L.Dimensions == R.Dimensions {
  Vec.distanceL2(left, to: right)
}
let left: [Int8].Int8BytesRepresentation = [3, 4, 0]
let right: [Int8].Int8BytesRepresentation = [0, 0, 0]
let distance = numericDistance(left, to: right)
// vec_distance_l2(vec_int8(?), vec_int8(?))
```

For fixed-size vectors (iOS 26, macOS 26, tvOS 26, watchOS 26, visionOS 26), `EmbeddingVector<N>`
binds Float32 directly; Int8 uses `FixedEmbeddingVector<N, Int8>.Int8BytesRepresentation`; binary
uses `BinaryEmbeddingVector<N>.PackedBitsRepresentation`.

### Missing vectors and undefined scores

Float32 distances and cosine return `nil` for undefined results, and SQL `NULL` sorts first in
ascending order. Filter with `.isNot(nil)` or pick a non-zero `.ifnull(...)` fallback:

```swift
let ranked = Embedding
  .where { $0.embedding.distanceCosine(to: vector).isNot(nil) }
  .order { $0.embedding.distanceCosine(to: vector) }
  .select { ($0.label, $0.embedding.distanceCosine(to: vector)) }
// SELECT "Embeddings"."label", vec_distance_cosine("Embeddings"."embedding", ?)
// FROM "Embeddings"
// WHERE ((vec_distance_cosine("Embeddings"."embedding", ?)) IS NOT (NULL))
// ORDER BY vec_distance_cosine("Embeddings"."embedding", ?)

let score = Vec.distanceCosine(vector, to: vector).ifnull(2)
// ifnull(vec_distance_cosine(?, ?), ?)
```

Use `whenPresent` for nullable vector inputs:

```swift
let candidate: [Float].VectorBytesRepresentation? = [0.1, 0.2, 0.3]
let normalized = candidate.whenPresent { Vec.normalize($0) }
// CASE WHEN (?) IS NULL THEN NULL ELSE vec_normalize(?) END
```

`vec0.distance` is also `nil` outside KNN; `k` returns `NULL` when selected. Float32 `vec_each`
yields `(Int, Float?)`—keep `nil` elements to preserve dimensions, or fetch the raw BLOB if `NaN`
bit patterns matter.

### See also

- [Shared vector documentation](https://swiftpackageindex.com/mhayes853/sqlite-vec-data/main/documentation/structuredqueriesvectorcore/)
- [sqlite-vec API reference](https://alexgarcia.xyz/sqlite-vec/api-reference.html)
- [Migration guide](https://github.com/mhayes853/sqlite-vec-data/blob/main/Sources/SQLiteVecData/Documentation.docc/VectorMigration.md)
