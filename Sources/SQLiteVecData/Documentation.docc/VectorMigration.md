# Migrating from 0.x to 1.0

Update existing SQLiteVec clients for the shared vector core, stricter format checks, and Turso
support.

## Overview

| 0.x | 1.0 |
| --- | --- |
| Swift 6.1+ | Swift 6.3+ |
| `Database.loadSQLiteVecExtension()` works on Apple only | Also works on non-Apple under default `SQLiteVecStaticAPI` (throws `SQLITE_MISUSE` without it); `Configuration.prepareSQLiteVecExtension()` configures every connection |
| `NEON` default; `AVX` opt-in | Renamed `SQLiteVecNEON` and `SQLiteVecAVX`, both default (x86 runtime dispatch with scalar fallback) |
| sqlite-vec uses only the extension API table | Default `SQLiteVecStaticAPI` calls linked SQLite directly; disable if your SQLite build doesn't export those symbols |
| Vector types in `StructuredQueriesSQLiteVecCore` | Shared types in `StructuredQueriesVectorCore`, re-exported by SQLiteVec modules |
| Nominal `EmbeddingVector<N>` | Typealias for `FixedEmbeddingVector<N, Float>` |
| `EmbeddingVector<N>.VectorBytesRepresentation == Self` | Wrapper whose `queryOutput` is the vector (direct Float32 binding still works) |
| Custom `VectorBytesRepresentable` defines only representation | Also declares `Scalar`, `Encoding`, `vectorBytes`, and `init(vectorBytes:)` |
| Unconstrained extensions on Float32 vector types | Constrain `Scalar == Float` or `Element == Float` |
| Raw-memory Float32 equality | Scalar equality (`-0.0 == 0.0`, `NaN != NaN`) |
| Decoding ignores trailing incomplete bytes | Malformed lengths, tags, and fixed dimensions throw `VectorDecodingError` |
| Arbitrary vector representations in SQLiteVec helpers | Enforced via `Encoding` constraints |
| Binary functions return Float32 representations | Binary functions return packed-bit representations |
| `quantizeInt8(scale:)` passes unsupported numeric arg | `quantizeInt8()` emits `'unit'` and returns signed Int8 codes |
| `int8()` exposes Int8 bytes as Float32 | `Vec.int8` tags signed bytes or parses integer JSON into Int8 |
| Bound Int8/packed bits omit subtype, failing vec0 inserts | Bind as `vec_int8(?)` / `vec_bit(?)` automatically |
| Distances/vec0 `distance` return `Double`; `k` returns `Int` | Float32 L1/L2, cosine, and `distance` return `Double?`; `k` returns `Int?`; Int8 L1/L2 and Hamming stay `Double` |
| `length()` / `Vec.length` return `Double` | Return `Int` |
| `vecEach()` / `Vec.each` return `VecEach` (`Float`) | `VecEach` aliases `VecEachOf<Float?>`; Int8/bits return `VecEachOf<Int8>` / `VecEachOf<Bool>` |
| Slices preserve fixed vector type | Slices return variable-size results; pass `as:` for a fixed size |

### Imports and package products

- `SQLiteVecData` and `StructuredQueriesSQLiteVecCore` re-export shared Float32 APIs and
  `.PackedBitsRepresentation`—existing imports need no extra product.
- Use `StructuredQueriesVectorCore` for database-independent values (`BinaryEmbeddingVector` and
  `packedBytes` live here) and `StructuredQueriesTursoVecCore` for Rust-based Turso Database
  (excluding libSQL DiskANN and `vector_top_k`).
- Fixed types require iOS 26, macOS 26, tvOS 26, watchOS 26, or visionOS 26; variable-size
  strategies support earlier platforms.

### Existing Float32 values and tables

Existing Float32 declarations and little-endian BLOBs need no schema or data rewrite (sqlite-vec
reads native Float32, excluding big-endian BLOBs):

```swift
@Table("Embeddings")
struct Embedding: Vec0 {
  var embedding: EmbeddingVector<3>
}

let vector = EmbeddingVector<3>([0.1, 0.2, 0.3])
let query = Embedding
  .where { $0.embedding.match(vector) }
  .limit(5)
// SELECT "Embeddings"."embedding"
// FROM "Embeddings"
// WHERE (("Embeddings"."embedding" MATCH ?))
// LIMIT ?
```

Incomplete BLOBs and wrong fixed component counts now throw instead of partially decoding.

### Extensions and representation identities

Because `EmbeddingVector<N>` and `EmbeddingVector64<N>` alias `FixedEmbeddingVector`, constrain
Float32 extensions explicitly:

```swift
// Before: extension EmbeddingVector { ... }
extension FixedEmbeddingVector where Scalar == Float {
  func squaredNorm() -> Float {
    self.reduce(0) { $0 + $1 * $1 }
  }
}
let squaredNorm = EmbeddingVector<3>([1, 2, 3]).squaredNorm() // 14
```

```swift
extension Array.VectorBytesRepresentation where Element == Float {
  var squaredNorm: Float {
    self.queryOutput.reduce(0) { $0 + $1 * $1 }
  }
}
let embedding: [Float].VectorBytesRepresentation = [1, 2, 3]
let squaredNorm = embedding.squaredNorm // 14
```

`EmbeddingVector<N>.VectorBytesRepresentation` is now a wrapper (Float32 still binds directly;
Float64 and binary require explicit strategies):

```swift
let vector = EmbeddingVector<3>([1, 2, 3])
// Before: let binding: EmbeddingVector<3>.VectorBytesRepresentation = vector
let binding = EmbeddingVector<3>.VectorBytesRepresentation(queryOutput: vector)
```

### Turso framing and constructor constraints

Shared codecs store raw little-endian bytes without tags. For Turso Double columns, use
`.TursoFloat64BytesRepresentation` (distinct `Encoding` from raw Double so Turso doesn't read it as
Float32). For tagged Float32 blobs, use `.TursoFloat32BytesRepresentation`:

```swift
let values = EmbeddingVector64<3>([1, 2, 3])
let binding = EmbeddingVector64<3>.TursoFloat64BytesRepresentation(queryOutput: values)
let candidate: [Double].TursoFloat64BytesRepresentation = [3, 2, 1]
let distance = TursoVec.distanceL2(binding, to: candidate)
// vector_distance_l2(?, ?)
```

Turso constructors accept JSON or vectors with `Encoding: TursoVectorEncoding` (shared Float32 plus
Turso strategies; raw Double, Float16, and SQLiteVec Int8/packed bits are unsupported):

```swift
func vectorJSON<V: VectorBytesRepresentable & QueryBindable>(
  _ vector: some QueryExpression<V>
) -> some QueryExpression<String> where V.Encoding: TursoVectorEncoding {
  TursoVec.extract(vector)
}
let embedding: [Float].VectorBytesRepresentation = [0.1, 0.2, 0.3]
let json = vectorJSON(embedding)
// vector_extract(?)
```

### Custom vector conformances

`Encoding` identifies the byte layout (independent of dimensions); `VectorBytesRepresentation`
selects the query wrapper (preserving `Scalar`, `Encoding`, and `Dimensions`). Declare
`Dimensions = Void` on self-representing runtime types; validate counts on custom fixed types:

```swift
struct CustomVector: Hashable, Sendable, QueryBindable, VectorBytesRepresentable {
  typealias Scalar = Float
  typealias Dimensions = Void
  typealias Encoding = [Float].VectorBytesRepresentation
  typealias VectorBytesRepresentation = Self

  var queryOutput: [Float]

  init(queryOutput: [Float]) {
    self.queryOutput = queryOutput
  }

  var vectorBytes: [UInt8] { self.queryOutput.vectorBytes }

  init(vectorBytes: [UInt8]) throws {
    try self.init(queryOutput: [Float](vectorBytes: vectorBytes))
  }
}
let embedding = CustomVector(queryOutput: [0.1, 0.2, 0.3])
let queryVector: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
let distance = Vec.distanceL2(embedding, to: queryVector)
// vec_distance_l2(?, ?)
```

Custom `VectorScalar` conformers provide `BitPattern`, `bitPattern`, and `init(bitPattern:)`; put
database framing in integration strategies rather than overriding raw codecs.

### Packed-bit validation and fixed dimensions

Validate untrusted binary inputs with `init(validating:)` (throws `InvalidDimensionsError`;
nonthrowing APIs precondition byte alignment):

```swift
let bits = try [Bool].PackedBitsRepresentation(validating: [Bool](repeating: true, count: 16))
let payload = bits.vectorBytes // [0xff, 0xff]; partial bytes throw instead of trapping.
```

`Dimensions` is `Void` for runtime-sized vectors or `VectorDimensions<N>` for fixed counts.
Two-vector operations reject unequal known counts at compile time. Forward `Dimensions` in generic
helpers:

```swift
func distance<L: VectorBytesRepresentable, R: VectorBytesRepresentable>(
  _ left: some QueryExpression<L>, to right: some QueryExpression<R>
) -> some QueryExpression<Double?>
where L.Encoding == [Float].VectorBytesRepresentation, L.Encoding == R.Encoding,
  L.Dimensions == R.Dimensions
{
  Vec.distanceL2(left, to: right)
}
let expression = distance(EmbeddingVector<3>([1, 0, 0]), to: EmbeddingVector<3>([0, 1, 0]))
// vec_distance_l2(?, ?)
```

```swift
func precise<let count: Int, V: VectorBytesRepresentable & QueryBindable>(
  _ embedding: some QueryExpression<V>
) -> some QueryExpression<EmbeddingVector64<count>.TursoFloat64BytesRepresentation>
where V.Encoding: TursoVectorEncoding, V.Dimensions == VectorDimensions<count> {
  TursoVec.vector64(embedding)
}
let converted = precise(EmbeddingVector<3>([0.1, 0.2, 0.3]))
// vector64(?)
```

`Vec.f32` now accepts JSON; `Vec.bit` and `.bit()` reject Float32 (use `quantizeBinary()` instead).
Pass a runtime-sized strategy to `as:` to erase fixed dimensions.

### Encoding constraints, capabilities, and slices

Constrain generic SQLiteVec helpers to a concrete encoding or capability protocol
(`SQLiteVecNumericEncoding`, `SQLiteVecFloat32Encoding`, `SQLiteVecInt8Encoding`,
`SQLiteVecBinaryEncoding`; Turso adds `TursoNumericVectorEncoding` and leaf encodings):

```swift
func float32Length<V: VectorBytesRepresentable>(
  _ vector: some QueryExpression<V>
) -> some QueryExpression<Int> where V.Encoding == [Float].VectorBytesRepresentation {
  Vec.length(vector)
}
let dimensions = float32Length(EmbeddingVector<3>([0.1, 0.2, 0.3]))
// vec_length(?)
```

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

Slices now return variable-size results by default; pass `as:` for a fixed count matching the slice
length:

```swift
let prefix = Embedding.columns.embedding.slice(0..<2)
// vec_slice("Embeddings"."embedding", 0, 2)
let fixedPrefix = Embedding.columns.embedding.slice(0..<2, as: EmbeddingVector<2>.self)
// vec_slice("Embeddings"."embedding", 0, 2)
```

Direct `SQLiteVecVectorEncoding` conformances must supply `sqliteVecExpression` (leaf protocols
provide defaults). `TursoVectorEncoding` now inherits `VectorBytesRepresentable`.

### Lengths, iteration, and binary results

- `length()` / `Vec.length` return `QueryExpression<Int>`.
- `vec_each` yields `VecEach` (`VecEachOf<Float?>`), `VecEachOf<Int8>`, or `VecEachOf<Bool>`.
- Int8 L1 uses `CAST(... AS REAL)`.
- Binary functions return `[Bool].PackedBitsRepresentation` (or a fixed binary strategy), bind as
  `vec_bit(?)`, require byte-aligned counts/slices, and differ from Turso's metadata-bearing binary
  format. Swift indexes bits LSB-first within a byte; `vec_each` iterates MSB-first.

```swift
let floats: [Float].VectorBytesRepresentation = [1, -1, 1, 0, -1, 1, 0, -1]
let bits = Vec.quantizeBinary(floats)
// vec_quantize_binary(?)
let fixedBits = Vec.quantizeBinary(
  floats,
  as: BinaryEmbeddingVector<8>.PackedBitsRepresentation.self
)
// vec_quantize_binary(?)
```

### Int8 quantization and storage

Remove `scale:` from `quantizeInt8`—it now emits `'unit'`, mapping `[-1, 1]` to signed
`[-128, 127]` without normalization, scale, or shift. Replace numeric `.int8()` conversions with
`.quantizeInt8()` (`Vec.int8` only tags signed bytes or parses integer JSON):

```swift
// Before: Vec.quantizeInt8(Embedding.columns.embedding, scale: 1.0)
let codes = Vec.quantizeInt8(Embedding.columns.embedding)
// vec_quantize_int8("Embeddings"."embedding", 'unit')
// Before: Embedding.select { $0.embedding.quantizeInt8(scale: 1.0) }
let query = Embedding.select { $0.embedding.quantizeInt8() }
// SELECT vec_quantize_int8("Embeddings"."embedding", 'unit')
// FROM "Embeddings"
```

Store signed codes with `[Int8].Int8BytesRepresentation` (or
`FixedEmbeddingVector<N, Int8>.Int8BytesRepresentation`); bound values emit `vec_int8(?)`
automatically:

```swift
@Table("Int8Embeddings")
struct Int8Embedding: Vec0 {
  @Column(as: [Int8].Int8BytesRepresentation.self)
  var embedding: [Int8]
  var label: String
}

// CREATE VIRTUAL TABLE Int8Embeddings USING vec0(embedding int8[3], label text);
let codes: [Int8].Int8BytesRepresentation = [-128, 0, 127]
let insert = Int8Embedding.insert {
  Int8Embedding(embedding: [-128, 0, 127], label: "example")
}
// INSERT INTO "Int8Embeddings" ("embedding", "label") VALUES (vec_int8(?), ?)
let neighbors = Int8Embedding
  .where { $0.embedding.match(codes) }
  .limit(5)
// SELECT "Int8Embeddings"."embedding", "Int8Embeddings"."label"
// FROM "Int8Embeddings"
// WHERE (("Int8Embeddings"."embedding" MATCH vec_int8(?)))
// LIMIT ?
```

`vec0` cannot update Int8 or binary vectors in place
([sqlite-vec#53](https://github.com/asg017/sqlite-vec/issues/53))—delete and reinsert instead.
SQLiteVec signed Int8 differs from Turso affine UInt8; migrate via Float32 or JSON, not raw bytes.

### Equality, errors, and nullable scores

- **Equality**: Float32 equality and hashing use scalar semantics (`-0.0 == 0.0`, `NaN != NaN`);
  compare `vectorBytes` for bit identity.
- **Errors**: `VectorDecodingError` is nonexhaustive (include `@unknown default`), throwing
  `.invalidBytes(reason:)` or `.dimensionMismatch(expected:actual:)`. Match cases rather than the
  diagnostic `reason` string.
- **Nullable results**: Float32 distances, cosine/Jaccard, Turso numeric L2/dot (including
  Quantized8), and `vec0.distance` return `Double?`; `k` returns `Int?`; Float32 iteration yields
  `VecEachOf<Float?>`. SQLiteVec Int8 L1/L2 and binary dot/Hamming stay `Double`. Filter with
  `.isNot(nil)` or pick a non-zero `.ifnull(...)` fallback (ascending SQL puts `NULL` first).
- **Nullable inputs**: Wrap optional columns in `Optional` strategies and use `whenPresent` (or
  `left.whenPresent(right) { ... }`). SQL `NULL` decodes as `nil`, corrupt BLOBs still throw, and
  `NaN` inside a vector stays a component (though SQL scalar extraction may expose it as `NULL`):

```swift
@Table("optional_documents")
struct OptionalDocument {
  @Column(as: [Float].VectorBytesRepresentation?.self)
  var embedding: [Float]?
}
let lengths = OptionalDocument.select { $0.embedding.whenPresent { Vec.length($0) } }
// SELECT CASE WHEN ("optional_documents"."embedding") IS NULL THEN NULL ELSE vec_length("optional_documents"."embedding") END
// FROM "optional_documents"
```
