import StructuredQueriesCore
import StructuredQueriesVectorCore

extension Array where Element == Bool {
  /// Turso binary storage, preserving exact dimensions through format metadata.
  ///
  /// ```swift
  /// @Table("documents")
  /// struct Document {
  ///   var id: Int
  ///   @Column(as: [Bool].TursoBinaryBytesRepresentation.self)
  ///   var embedding: [Bool]
  /// }
  ///
  /// let components: [Bool] = [true, false, true]
  /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
  ///   (1, components)
  /// }
  /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, ?)
  /// ```
  public struct TursoBinaryBytesRepresentation:
    Hashable, Sendable, QueryBindable, VectorBytesRepresentable
  {
    public typealias Scalar = Bool
    public typealias Dimensions = Void
    public typealias Encoding = [Bool].TursoBinaryBytesRepresentation
    public typealias VectorBytesRepresentation = Self
    /// The logical vector value bound to or decoded from a query.
    ///
    /// ```swift
    /// let storedBytes: [UInt8] = [0x05, 13, 3]
    /// let decoded = try [Bool].TursoBinaryBytesRepresentation(vectorBytes: storedBytes)
    /// let components = Array(decoded.queryOutput) // [true, false, true]
    /// ```
    public var queryOutput: [Bool]

    /// Wraps the logical vector value for blob storage and query binding.
    ///
    /// ```swift
    /// @Table("documents")
    /// struct Document {
    ///   var id: Int
    ///   @Column(as: [Bool].TursoBinaryBytesRepresentation.self)
    ///   var embedding: [Bool]
    /// }
    ///
    /// let vector = [Bool].TursoBinaryBytesRepresentation(queryOutput: [true, false, true])
    /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
    ///   (1, vector)
    /// }
    /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, ?)
    /// ```
    public init(queryOutput: [Bool]) {
      self.queryOutput = queryOutput
    }

    /// The serialized blob, including any metadata required by this encoding.
    ///
    /// ```swift
    /// let vector = [Bool].TursoBinaryBytesRepresentation(queryOutput: [true, false, true])
    /// let vectorBytes = vector.vectorBytes
    /// // [0x05, 13, 3]: packed bits, trailing-bit count, and type byte.
    /// ```
    public var vectorBytes: [UInt8] { encodeTursoBitsVector(self.queryOutput) }

    /// Decodes a vector blob, validating its encoding and dimensions.
    ///
    /// ```swift
    /// let storedBytes: [UInt8] = [0x05, 13, 3]
    /// let decoded = try [Bool].TursoBinaryBytesRepresentation(vectorBytes: storedBytes)
    /// let components = Array(decoded.queryOutput) // [true, false, true]
    /// ```
    public init(vectorBytes: [UInt8]) throws {
      try self.init(queryOutput: decodeTursoBitsVector(vectorBytes))
    }
  }
}

extension Array.TursoBinaryBytesRepresentation: ExpressibleByArrayLiteral {
  /// Creates a vector representation from an array literal.
  ///
  /// ```swift
  /// @Table("documents")
  /// struct Document {
  ///   var id: Int
  ///   @Column(as: [Bool].TursoBinaryBytesRepresentation.self)
  ///   var embedding: [Bool]
  /// }
  ///
  /// let vector: [Bool].TursoBinaryBytesRepresentation = [true, false, true]
  /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
  ///   (1, vector)
  /// }
  /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, ?)
  /// ```
  public init(arrayLiteral elements: Bool...) {
    self.init(queryOutput: elements)
  }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension BinaryEmbeddingVector {
  /// Turso binary storage, preserving exact dimensions through format metadata.
  ///
  /// ```swift
  /// @Table("documents")
  /// struct Document {
  ///   var id: Int
  ///   @Column(as: BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation.self)
  ///   var embedding: BinaryEmbeddingVector<3>
  /// }
  ///
  /// let components: BinaryEmbeddingVector<3> = BinaryEmbeddingVector<3>([true, false, true])
  /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
  ///   (1, components)
  /// }
  /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, ?)
  /// ```
  public struct TursoBinaryBytesRepresentation:
    Hashable, Sendable, QueryBindable, VectorBytesRepresentable
  {
    public typealias Scalar = Bool
    public typealias Dimensions = VectorDimensions<count>
    public typealias Encoding = [Bool].TursoBinaryBytesRepresentation
    public typealias VectorBytesRepresentation = Self
    /// The logical vector value bound to or decoded from a query.
    ///
    /// ```swift
    /// let storedBytes: [UInt8] = [0x05, 13, 3]
    /// let decoded = try BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(vectorBytes: storedBytes)
    /// let components = Array(decoded.queryOutput) // [true, false, true]
    /// ```
    public var queryOutput: BinaryEmbeddingVector<count>

    /// Wraps the logical vector value for blob storage and query binding.
    ///
    /// ```swift
    /// @Table("documents")
    /// struct Document {
    ///   var id: Int
    ///   @Column(as: BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation.self)
    ///   var embedding: BinaryEmbeddingVector<3>
    /// }
    ///
    /// let vector = BinaryEmbeddingVector<3>
    ///   .TursoBinaryBytesRepresentation(queryOutput: BinaryEmbeddingVector<3>([true, false, true]))
    /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
    ///   (1, vector)
    /// }
    /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, ?)
    /// ```
    public init(queryOutput: BinaryEmbeddingVector<count>) {
      self.queryOutput = queryOutput
    }

    /// The serialized blob, including any metadata required by this encoding.
    ///
    /// ```swift
    /// let vector = BinaryEmbeddingVector<3>
    ///   .TursoBinaryBytesRepresentation(queryOutput: BinaryEmbeddingVector<3>([true, false, true]))
    /// let vectorBytes = vector.vectorBytes
    /// // [0x05, 13, 3]: packed bits, trailing-bit count, and type byte.
    /// ```
    public var vectorBytes: [UInt8] {
      encodeTursoBitsPayload(
        self.queryOutput.packedBytes,
        dimensions: self.queryOutput.dimensions
      )
    }

    /// Decodes a vector blob, validating its encoding and dimensions.
    ///
    /// ```swift
    /// let storedBytes: [UInt8] = [0x05, 13, 3]
    /// let decoded = try BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(vectorBytes: storedBytes)
    /// let components = Array(decoded.queryOutput) // [true, false, true]
    /// ```
    public init(vectorBytes: [UInt8]) throws {
      let payload = try decodeTursoBitsPayload(vectorBytes)
      guard payload.dimensions == BinaryEmbeddingVector<count>.count else {
        throw VectorDecodingError.dimensionMismatch(
          expected: BinaryEmbeddingVector<count>.count,
          actual: payload.dimensions
        )
      }
      try self.init(queryOutput: BinaryEmbeddingVector<count>(packedBytes: Array(payload.bytes)))
    }
  }
}

/// Turso's packed binary vector format, including padding and dimension metadata.
///
/// True corresponds to a positive component (represented by +1 when extracted), and false to
/// a nonpositive component (represented by -1). Unlike SQLiteVec's packed bits, this encoding
/// preserves dimension counts that are not multiples of eight.
private func encodeTursoBitsVector(_ elements: [Bool]) -> [UInt8] {
  let fullBytes = elements.count / 8
  // Leave room for a partial byte, padding, the trailing bit count, and the type tag.
  let payload = [UInt8](capacity: fullBytes + 4) { output in
    elements.withUnsafeBytes { bytes in
      for byte in 0..<fullBytes {
        // Swift stores each Bool in one byte. The multiplier shifts byte i's low bit
        // into bit i of the high byte, packing eight components least-significant first.
        let word = bytes.loadUnaligned(fromByteOffset: byte * 8, as: UInt64.self)
        let bits = UInt64(littleEndian: word) & 0x0101_0101_0101_0101
        output.append(UInt8((bits &* 0x0102_0408_1020_4080) >> 56))
      }
    }
    let remainder = elements.count % 8
    if remainder != 0 {
      let offset = fullBytes * 8
      let tail = (0..<remainder)
        .reduce(UInt8.zero) {
          $0 | (elements[offset + $1] ? UInt8(1) << $1 : 0)
        }
      output.append(tail)
    }
  }
  return encodeTursoBitsPayload(payload, dimensions: elements.count)
}

private func encodeTursoBitsPayload(_ payload: consuming [UInt8], dimensions: Int) -> [UInt8] {
  let padding = payload.count.isMultiple(of: 2) ? 1 : 0
  let trailingBits = (payload.count + padding + 1) * 8 - dimensions
  var bytes = payload
  bytes.reserveCapacity(bytes.count + padding + 2)
  if padding != 0 { bytes.append(0) }
  bytes.append(UInt8(trailingBits))
  bytes.append(3)
  return bytes
}

private func decodeTursoBitsVector(_ bytes: [UInt8]) throws -> [Bool] {
  let payload = try decodeTursoBitsPayload(bytes)
  return [Bool](capacity: payload.dimensions) { output in
    let fullBytes = payload.dimensions / 8
    for byte in payload.bytes.prefix(fullBytes) {
      for bit in 0..<8 { output.append(byte & (1 << bit) != 0) }
    }
    for bit in 0..<(payload.dimensions % 8) {
      output.append(payload.bytes[fullBytes] & (1 << bit) != 0)
    }
  }
}

private func decodeTursoBitsPayload(_ bytes: [UInt8]) throws -> (
  bytes: ArraySlice<UInt8>, dimensions: Int
) {
  guard bytes.count >= 3, bytes.count % 2 == 1, bytes.last == 3 else {
    throw VectorDecodingError.invalidBytes(
      reason:
        "Expected an odd-length Turso 1-bit blob ending in type byte 3, found \(bytes.count) bytes."
    )
  }
  let trailingBits = Int(bytes[bytes.count - 2])
  // The metadata byte contributes eight omitted bits; padding contributes at most eight more.
  guard (8...23).contains(trailingBits) else {
    throw VectorDecodingError.invalidBytes(
      reason: "Turso 1-bit trailing bit count \(trailingBits) is outside 8...23."
    )
  }
  let dimensions = (bytes.count - 1) * 8 - trailingBits
  guard dimensions >= 0 else {
    throw VectorDecodingError.invalidBytes(reason: "Turso 1-bit blob has negative dimensions.")
  }
  return (bytes.prefix(dimensions / 8 + (dimensions.isMultiple(of: 8) ? 0 : 1)), dimensions)
}
