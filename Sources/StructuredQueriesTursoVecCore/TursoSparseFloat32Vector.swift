import StructuredQueriesCore
import StructuredQueriesVectorCore

/// Turso's sparse float32 vector: nonzero values and indices, plus the full dimension count.
///
/// Use this format for mostly-zero embeddings, such as lexical or bag-of-words vectors.
/// Binding and decoding retain sparse components without allocating a dense array. Equality
/// and hashing compare dimensions, indices, and stored value bit patterns, including NaNs.
///
/// ```swift
/// let vector = try TursoSparseFloat32Vector(compressing: [0, 0, 1.5, 0, 0, 2.5])
/// let dense = vector.denseValues() // [0, 0, 1.5, 0, 0, 2.5]; omitted components become zero.
/// ```
public struct TursoSparseFloat32Vector: Hashable, Sendable, QueryBindable, VectorBytesRepresentable
{
  public typealias QueryOutput = Self
  public typealias Scalar = Float
  public typealias Dimensions = Void
  public typealias Encoding = TursoSparseFloat32Vector
  public typealias VectorBytesRepresentation = Self

  /// The number of logical vector components.
  ///
  /// ```swift
  /// let vector = try TursoSparseFloat32Vector(dimensions: 6, indices: [2, 5], values: [1.5, 2.5])
  /// let logicalCount = vector.dimensions // 6
  /// let storedCount = vector.values.count // 2: the other four components are omitted.
  /// ```
  public let dimensions: Int
  /// The ascending, zero-based positions of the stored sparse components.
  ///
  /// ```swift
  /// let vector = try TursoSparseFloat32Vector(dimensions: 6, indices: [2, 5], values: [1.5, 2.5])
  /// let nonzeroEntries = Array(zip(vector.indices, vector.values)) // [(2, 1.5), (5, 2.5)]
  /// ```
  public let indices: [UInt32]
  /// The stored sparse values, in the same order as `indices`.
  ///
  /// ```swift
  /// let vector = try TursoSparseFloat32Vector(dimensions: 6, indices: [2, 5], values: [1.5, 2.5])
  /// let nonzeroEntries = Array(zip(vector.indices, vector.values)) // [(2, 1.5), (5, 2.5)]
  /// ```
  public let values: [Float]

  /// Compresses a dense vector, omitting both positive and negative zeros.
  ///
  /// ```swift
  /// let vector = try TursoSparseFloat32Vector(compressing: [0, 0, 1.5, 0, 0, 2.5])
  /// let dense = vector.denseValues() // [0, 0, 1.5, 0, 0, 2.5]; omitted components become zero.
  /// ```
  public init(compressing values: [Float]) throws {
    try self.init(compressing: values.span)
  }

  init(compressing values: Span<Float>) throws {
    guard UInt32(exactly: values.count) != nil else {
      throw TursoVectorError(
        code: .invalidSparseComponents,
        reason: "Sparse dimensions must fit in UInt32."
      )
    }
    // The validated dimension bounds the count, so the compiler can vectorize this sum.
    var nonzeroCount = UInt32.zero
    for index in values.indices where !values[index].isZero {
      nonzeroCount &+= 1
    }
    self.dimensions = values.count
    self.indices = Array(capacity: Int(nonzeroCount)) { indices in
      guard nonzeroCount > 0 else { return }
      for index in values.indices where !values[index].isZero {
        indices.append(UInt32(index))
      }
    }
    self.values = self.indices.map { values[Int($0)] }
  }

  /// Creates a vector from sorted, unique, in-range indices and matching values.
  /// Explicit zeros and all float32 bit patterns are preserved.
  ///
  /// ```swift
  /// let vector = try TursoSparseFloat32Vector(dimensions: 6, indices: [2, 5], values: [1.5, 2.5])
  /// let dense = vector.denseValues() // [0, 0, 1.5, 0, 0, 2.5]; omitted components become zero.
  /// ```
  public init(dimensions: Int, indices: [UInt32], values: [Float]) throws {
    guard let dimensions32 = UInt32(exactly: dimensions), indices.count == values.count,
      indices.last.map({ $0 < dimensions32 }) ?? true, isStrictlyIncreasing(indices)
    else {
      throw TursoVectorError(
        code: .invalidSparseComponents,
        reason: """
          Sparse dimensions must fit in UInt32, indices and values must have matching lengths, \
          and indices must be strictly increasing and less than the dimension count.
          """
      )
    }
    self.dimensions = dimensions
    self.indices = indices
    self.values = values
  }

  /// Allocates a dense array, filling omitted dimensions with positive zero.
  ///
  /// ```swift
  /// let vector = try TursoSparseFloat32Vector(dimensions: 6, indices: [2, 5], values: [1.5, 2.5])
  /// let dense = vector.denseValues() // [0, 0, 1.5, 0, 0, 2.5]; omitted components become zero.
  /// ```
  public func denseValues() -> [Float] {
    var values = Array(repeating: Float.zero, count: self.dimensions)
    for (index, value) in zip(self.indices, self.values) {
      values[Int(index)] = value
    }
    return values
  }

  // Layout: https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/vector_types.rs
  // Serialization: https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
  /// The serialized blob, including any metadata required by this encoding.
  ///
  /// ```swift
  /// let vector = try TursoSparseFloat32Vector(dimensions: 6, indices: [2, 5], values: [1.5, 2.5])
  /// let byteCount = vector.vectorBytes.count // 21: two entries plus dimensions and the type byte.
  /// ```
  public var vectorBytes: [UInt8] {
    var bytes = [UInt8]()
    bytes.reserveCapacity(self.values.count * 8 + 5)
    #if _endian(little)
      self.values.withUnsafeBytes { bytes.append(contentsOf: $0) }
      self.indices.withUnsafeBytes { bytes.append(contentsOf: $0) }
    #else
      for value in self.values { bytes.appendTursoWord(value.bitPattern) }
      for index in self.indices { bytes.appendTursoWord(index) }
    #endif
    bytes.appendTursoWord(UInt32(self.dimensions))
    bytes.append(9)
    return bytes
  }

  /// Decodes a sparse blob, validating its metadata, indices, and values.
  ///
  /// ```swift
  /// // Values, UInt32 indices, UInt32 logical dimensions, and sparse type byte.
  /// let storedBytes = Float.encodeVector([1.5, 2.5]) + [2, 0, 0, 0, 5, 0, 0, 0, 6, 0, 0, 0, 9]
  /// let vector = try TursoSparseFloat32Vector(vectorBytes: storedBytes)
  /// let entries = Array(zip(vector.indices, vector.values)) // [(2, 1.5), (5, 2.5)]
  /// ```
  public init(vectorBytes bytes: [UInt8]) throws {
    guard bytes.count >= 5, (bytes.count - 5).isMultiple(of: 8), bytes.last == 9 else {
      throw VectorDecodingError.invalidBytes(
        reason: """
          Expected a Turso sparse Float32 blob of 8n + 5 bytes ending in type byte 9, found \
          \(bytes.count) bytes.
          """
      )
    }
    let entries = (bytes.count - 5) / 8
    let dimensionWord = bytes.tursoWord(at: bytes.count - 5)
    guard let dimensions = Int(exactly: dimensionWord) else {
      throw VectorDecodingError.invalidBytes(
        reason: "Sparse dimension count \(dimensionWord) does not fit in Int."
      )
    }
    let words = bytes.span.extracting(first: entries * 8)
    let values = [Float](tursoWords: words.extracting(first: entries * 4))
    let indices = [UInt32](tursoWords: words.extracting(last: entries * 4))
    do {
      try self.init(dimensions: dimensions, indices: indices, values: values)
    } catch {
      throw VectorDecodingError.invalidBytes(
        reason: "Invalid Turso sparse Float32 components: \(error)"
      )
    }
  }

  /// Compares the vector components for equality.
  ///
  /// ```swift
  /// let compressed = try TursoSparseFloat32Vector(compressing: [0, 2, 0])
  /// let supplied = try TursoSparseFloat32Vector(dimensions: 3, indices: [1], values: [2])
  /// let equal = compressed == supplied // true: logical dimensions and stored entries match.
  /// ```
  public static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.dimensions == rhs.dimensions && lhs.indices == rhs.indices
      && lhs.values.hasSameBitPatterns(as: rhs.values)
  }

  /// Hashes the vector components.
  ///
  /// ```swift
  /// let compressed = try TursoSparseFloat32Vector(compressing: [0, 2, 0])
  /// let supplied = try TursoSparseFloat32Vector(dimensions: 3, indices: [1], values: [2])
  /// let uniqueCount = Set([compressed, supplied]).count // 1
  /// ```
  public func hash(into hasher: inout Hasher) {
    hasher.combine(self.dimensions)
    hasher.combine(self.indices.count)
    self.indices.withUnsafeBytes { hasher.combine(bytes: $0) }
    self.values.withUnsafeBytes { hasher.combine(bytes: $0) }
  }
}

private func isStrictlyIncreasing(_ indices: [UInt32]) -> Bool {
  // Checking every pair, rather than stopping at the first violation, lets the compiler vectorize.
  indices.withUnsafeBufferPointer { indices in
    guard indices.count > 1 else { return true }
    var violations = UInt32.zero
    for index in 1..<indices.count where indices[index - 1] >= indices[index] {
      violations |= 1
    }
    return violations == 0
  }
}

extension Array where Element == Float {
  fileprivate func hasSameBitPatterns(as other: Self) -> Bool {
    guard self.count == other.count else { return false }
    return self.withUnsafeBufferPointer { lhs in
      other.withUnsafeBufferPointer { rhs in
        // Accumulating every difference, rather than stopping at the first, lets the compiler
        // vectorize.
        var differences = UInt32.zero
        for index in 0..<lhs.count {
          differences |= lhs[index].bitPattern ^ rhs[index].bitPattern
        }
        return differences == 0
      }
    }
  }
}
