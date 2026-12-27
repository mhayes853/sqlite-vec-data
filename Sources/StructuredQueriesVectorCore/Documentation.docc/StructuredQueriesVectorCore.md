# ``StructuredQueriesVectorCore``

Shared vector values, byte representations, and codecs for StructuredQueries.

## Overview

Provides database-independent vector types, raw little-endian codecs, and `@Column(as:)`
strategies. Integration modules add database-specific formats and query helpers.

### Array representations

```swift
import StructuredQueriesSQLite
import StructuredQueriesVectorCore

// CREATE TABLE documents (id INTEGER PRIMARY KEY, embedding BLOB NOT NULL);
@Table("documents")
struct Document {
  var id: Int
  @Column(as: [Float].VectorBytesRepresentation.self)
  var embedding: [Float]
}

let vector: [Float].VectorBytesRepresentation = [0.1, 0.2, 0.3]
```

| Strategy | Byte format |
| --- | --- |
| `[Float].VectorBytesRepresentation` | Raw little-endian Float32 |
| `[Double].VectorBytesRepresentation` | Raw little-endian Float64 |
| `[Float16].VectorBytesRepresentation` | Raw little-endian binary16 |

Byte serialization does not imply database query support for every scalar type.

### Fixed-size vectors

``FixedEmbeddingVector`` stores inline scalars with random access, `Hashable`, and `Codable`
(requires iOS 26, macOS 26, tvOS 26, watchOS 26, or visionOS 26; `InlineArray` also provides
floating-point `VectorBytesRepresentation` strategies):

| Type | Scalar | Query representation |
| --- | --- | --- |
| `EmbeddingVector<N>` | `Float` | Direct binding or `.VectorBytesRepresentation` |
| `EmbeddingVector64<N>` | `Double` | `.VectorBytesRepresentation` |
| `FixedEmbeddingVector<N, Int8>` | `Int8` | Supplied by database integration |
| `BinaryEmbeddingVector<N>` | `Bool` | Supplied by database integration |

```swift
let vector = EmbeddingVector<4>([0.1, 0.2, 0.3, 0.4])
let doubles = EmbeddingVector64<4>([0.1, 0.2, 0.3, 0.4])
let binding = EmbeddingVector64<4>.VectorBytesRepresentation(queryOutput: doubles)
let byteCount = binding.vectorBytes.count // 32 raw bytes for four Float64 components.
```

Dense equality follows Swift scalar semantics: signed zeros compare equal and `NaN`s compare
unequal.

### Packed binary values

``BinaryEmbeddingVector`` packs `N` booleans into `ceil(N / 8)` bytes, LSB-first within each byte
(1,536 dimensions = 192 bytes), clearing unused trailing bits. `Codable` encodes `[Bool]`.

```swift
let dense = EmbeddingVector<8>([1, -1, 0, 2, -3, 4, 0, 5])
var binary = BinaryEmbeddingVector<8>(quantizing: dense)
binary[2] = true
let bytes = binary.packedBytes // [0xad]
let partial = BinaryEmbeddingVector<9>(repeating: true)
let restored = try BinaryEmbeddingVector<9>(packedBytes: [0xff, 0xff])
let normalizedBytes = restored.packedBytes // [0xff, 0x01]: unused high bits cleared.
let trueBits = binary.nonzeroBitCount // 5
let candidate = try BinaryEmbeddingVector<8>(packedBytes: [0x85])
let distance = binary.hammingDistance(to: candidate) // 2 differing bits.
```

Sign quantization maps `value > 0` to `true` (zeros, negatives, and `NaN` become `false`);
`hammingDistance(to:)` returns `Int`.

### Serialize vector bytes

```swift
// A Float32 payload retrieved from a vector cache.
let bytes: [UInt8] = [0, 0, 0x80, 0x3f, 0, 0, 0, 0, 0, 0, 0, 0]
let values = try [Float](vectorBytes: bytes) // [1, 0, 0]
let fixed = try EmbeddingVector<3>(vectorBytes: bytes)
let validated = try EmbeddingVector<3>(validating: values)
// A payload or array with a different component count throws.
```

`init(vectorBytes:)` validates byte length, encoding metadata, and fixed dimensions;
`init(validating:)` validates array counts. Failures throw ``VectorDecodingError``.

### Nullable query expressions

`whenPresent` guards nullable SQL inputs with `CASE ... IS NULL THEN NULL ELSE ... END`,
passing nonoptional expressions to the closure and avoiding nested optionals:

```swift
@Table("people")
struct Person {
  var firstName: String?
  var lastName: String?
}
let names = Person.select {
  $0.firstName.whenPresent($0.lastName) { first, last in
    first + " " + last
  }
}
// SELECT CASE WHEN ("people"."firstName") IS NULL OR ("people"."lastName") IS NULL THEN NULL ELSE (("people"."firstName") || (?)) || ("people"."lastName") END
// FROM "people"
```

Use `expr.whenPresent { ... }` for one nullable input and capture nonoptional operands directly.
Keep related operations in one closure to avoid duplicate guards. Encoding, dimension, and
decoding checks still apply.

### Codecs and encoding identity

- ``VectorScalar`` (`Float16`, `Float`, `Double`) exposes `BitPattern`, `bitPattern`, and
  `init(bitPattern:)` for raw little-endian IEEE serialization (`Float16` is unavailable on Intel
  macOS and Mac Catalyst).
- ``VectorBytesRepresentable`` separates `Encoding` (dimension-independent byte layout, shared by
  `EmbeddingVector<3>` and `[Float].VectorBytesRepresentation`), `VectorBytesRepresentation`
  (query wrapper preserving `Scalar`, `Encoding`, and `Dimensions`), and `Dimensions` (`Void` for
  runtime-sized values—declared explicitly on self-representing types—or ``VectorDimensions`` for
  fixed counts).
- ``BinaryVectorEncoding`` refines encodings with `Scalar == Bool`; incompatible binary layouts
  remain distinct.

```swift
let embedding: [Float] = [0.1, 0.2, 0.3]
let insert = Document.insert { ($0.id, $0.embedding) } values: {
  (1, embedding)
}
// INSERT INTO "documents" ("id", "embedding") VALUES (?, ?)
```

```swift
func dotProduct<L: Collection & VectorBytesRepresentable, R: Collection & VectorBytesRepresentable>(
  _ left: L, _ right: R
) -> Float where L.Element == Float, R.Element == Float, L.Dimensions == R.Dimensions {
  precondition(left.count == right.count)
  return zip(left, right).reduce(0) { $0 + $1.0 * $1.1 }
}
let score = dotProduct(EmbeddingVector<3>([1, 0, 0]), EmbeddingVector<3>([0.5, 1, 0])) // 0.5
```

See the [migration guide](https://github.com/mhayes853/sqlite-vec-data/blob/main/Sources/SQLiteVecData/Documentation.docc/VectorMigration.md).
