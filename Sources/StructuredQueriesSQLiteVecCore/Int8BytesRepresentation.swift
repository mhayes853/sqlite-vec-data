import StructuredQueriesCore

extension Array where Element == Int8 {
  /// Raw signed bytes for SQLiteVec Int8 columns, with one byte per component.
  ///
  /// Bound values render as `vec_int8(?)` so that SQLiteVec reads them as Int8 rather than Float32,
  /// including in record inserts. This format has no scale, shift, or type metadata and differs from
  /// Turso's `TursoQuantized8Vector`.
  ///
  /// ```swift
  /// @Table("documents")
  /// struct Document {
  ///   var id: Int
  ///   @Column(as: [Int8].Int8BytesRepresentation.self)
  ///   var embedding: [Int8]
  /// }
  ///
  /// let components: [Int8] = [1, -2, 3]
  /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
  ///   (1, components)
  /// }
  /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, vec_int8(?))
  /// ```
  public struct Int8BytesRepresentation:
    Hashable, Sendable, QueryBindable, VectorBytesRepresentable
  {
    public typealias Scalar = Int8
    public typealias Dimensions = Void
    public typealias Encoding = Self
    public typealias VectorBytesRepresentation = Self
    /// The logical vector value bound to or decoded from a query.
    ///
    /// ```swift
    /// let storedBytes: [UInt8] = [1, 0xfe, 3]
    /// let decoded = try [Int8].Int8BytesRepresentation(vectorBytes: storedBytes)
    /// let components = Array(decoded.queryOutput) // [1, -2, 3]
    /// ```
    public var queryOutput: [Int8]

    /// Wraps the logical vector value for blob storage and query binding.
    ///
    /// ```swift
    /// @Table("documents")
    /// struct Document {
    ///   var id: Int
    ///   @Column(as: [Int8].Int8BytesRepresentation.self)
    ///   var embedding: [Int8]
    /// }
    ///
    /// let vector = [Int8].Int8BytesRepresentation(queryOutput: [1, -2, 3])
    /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
    ///   (1, vector)
    /// }
    /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, vec_int8(?))
    /// ```
    public init(queryOutput: [Int8]) {
      self.queryOutput = queryOutput
    }

    /// The serialized blob, including any metadata required by this encoding.
    ///
    /// ```swift
    /// let vector = [Int8].Int8BytesRepresentation(queryOutput: [1, -2, 3])
    /// let vectorBytes = vector.vectorBytes
    /// // [0x01, 0xfe, 0x03]: signed codes serialized without metadata.
    /// ```
    public var vectorBytes: [UInt8] { self.queryOutput.withUnsafeBytes { [UInt8]($0) } }

    /// Decodes a vector blob, validating its encoding and dimensions.
    ///
    /// ```swift
    /// let storedBytes: [UInt8] = [1, 0xfe, 3]
    /// let decoded = try [Int8].Int8BytesRepresentation(vectorBytes: storedBytes)
    /// let components = Array(decoded.queryOutput) // [1, -2, 3]
    /// ```
    public init(vectorBytes: [UInt8]) throws {
      self.init(
        queryOutput: [Int8](capacity: vectorBytes.count) {
          $0.initializeInt8Codes(from: vectorBytes)
        }
      )
    }
  }
}

extension Array.Int8BytesRepresentation: ExpressibleByArrayLiteral {
  /// Creates a vector representation from an array literal.
  ///
  /// ```swift
  /// @Table("documents")
  /// struct Document {
  ///   var id: Int
  ///   @Column(as: [Int8].Int8BytesRepresentation.self)
  ///   var embedding: [Int8]
  /// }
  ///
  /// let vector: [Int8].Int8BytesRepresentation = [1, -2, 3]
  /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
  ///   (1, vector)
  /// }
  /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, vec_int8(?))
  /// ```
  public init(arrayLiteral elements: Int8...) {
    self.init(queryOutput: elements)
  }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension FixedEmbeddingVector where Scalar == Int8 {
  /// Raw signed bytes for SQLiteVec Int8 columns, validating fixed dimensions when decoding.
  ///
  /// ```swift
  /// @Table("documents")
  /// struct Document {
  ///   var id: Int
  ///   @Column(as: FixedEmbeddingVector<3, Int8>.Int8BytesRepresentation.self)
  ///   var embedding: FixedEmbeddingVector<3, Int8>
  /// }
  ///
  /// let components: FixedEmbeddingVector<3, Int8> = FixedEmbeddingVector<3, Int8>([1, -2, 3])
  /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
  ///   (1, components)
  /// }
  /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, vec_int8(?))
  /// ```
  public struct Int8BytesRepresentation:
    Hashable, Sendable, QueryBindable, VectorBytesRepresentable
  {
    public typealias Scalar = Int8
    public typealias Dimensions = VectorDimensions<count>
    public typealias Encoding = [Int8].Int8BytesRepresentation
    public typealias VectorBytesRepresentation = Self
    /// The logical vector value bound to or decoded from a query.
    ///
    /// ```swift
    /// let storedBytes: [UInt8] = [1, 0xfe, 3]
    /// let decoded = try FixedEmbeddingVector<3, Int8>.Int8BytesRepresentation(vectorBytes: storedBytes)
    /// let components = Array(decoded.queryOutput) // [1, -2, 3]
    /// ```
    public var queryOutput: FixedEmbeddingVector<count, Int8>

    /// Wraps the logical vector value for blob storage and query binding.
    ///
    /// ```swift
    /// @Table("documents")
    /// struct Document {
    ///   var id: Int
    ///   @Column(as: FixedEmbeddingVector<3, Int8>.Int8BytesRepresentation.self)
    ///   var embedding: FixedEmbeddingVector<3, Int8>
    /// }
    ///
    /// let vector = FixedEmbeddingVector<3, Int8>
    ///   .Int8BytesRepresentation(queryOutput: FixedEmbeddingVector<3, Int8>([1, -2, 3]))
    /// let insert = Document.insert { ($0.id, $0.embedding) } values: {
    ///   (1, vector)
    /// }
    /// // INSERT INTO "documents" ("id", "embedding") VALUES (?, vec_int8(?))
    /// ```
    public init(queryOutput: FixedEmbeddingVector<count, Int8>) {
      self.queryOutput = queryOutput
    }

    /// The serialized blob, including any metadata required by this encoding.
    ///
    /// ```swift
    /// let vector = FixedEmbeddingVector<3, Int8>
    ///   .Int8BytesRepresentation(queryOutput: FixedEmbeddingVector<3, Int8>([1, -2, 3]))
    /// let vectorBytes = vector.vectorBytes
    /// // [0x01, 0xfe, 0x03]: signed codes serialized without metadata.
    /// ```
    public var vectorBytes: [UInt8] {
      self.queryOutput.array.span.withUnsafeBytes { Array($0) }
    }

    /// Decodes a vector blob, validating its encoding and dimensions.
    ///
    /// ```swift
    /// let storedBytes: [UInt8] = [1, 0xfe, 3]
    /// let decoded = try FixedEmbeddingVector<3, Int8>.Int8BytesRepresentation(vectorBytes: storedBytes)
    /// let components = Array(decoded.queryOutput) // [1, -2, 3]
    /// ```
    public init(vectorBytes: [UInt8]) throws {
      guard vectorBytes.count == FixedEmbeddingVector<count, Int8>.count else {
        throw VectorDecodingError.dimensionMismatch(
          expected: FixedEmbeddingVector<count, Int8>.count,
          actual: vectorBytes.count
        )
      }
      if let codes = vectorBytes.withUnsafeBytes({ [count of Int8](copyingLayoutOf: $0) }) {
        self.init(queryOutput: FixedEmbeddingVector<count, Int8>(codes))
      } else {
        self.init(
          queryOutput: FixedEmbeddingVector<count, Int8>(initializingWith: {
            $0.initializeInt8Codes(from: vectorBytes)
          })
        )
      }
    }
  }
}

extension OutputSpan where Element == Int8 {
  fileprivate mutating func initializeInt8Codes(from bytes: [UInt8]) {
    // Each byte initializes exactly one signed code with the same bit pattern.
    self.withUnsafeMutableBufferPointer { buffer, initializedCount in
      UnsafeMutableRawBufferPointer(buffer).copyBytes(from: bytes)
      initializedCount = bytes.count
    }
  }
}

extension Array.Int8BytesRepresentation: SQLiteVecTaggedBinding {
  /// Binds the vector with SQLiteVec's Int8 subtype so vec0 columns accept it.
  ///
  /// ```swift
  /// let vector: [Int8].Int8BytesRepresentation = [1, -2, 3]
  /// let fragment = vector.queryFragment
  /// // vec_int8(?)
  /// ```
  public var queryFragment: QueryFragment { self.taggedQueryFragment }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension FixedEmbeddingVector.Int8BytesRepresentation: SQLiteVecTaggedBinding {
  /// Binds the vector with SQLiteVec's Int8 subtype so vec0 columns accept it.
  ///
  /// ```swift
  /// let vector = FixedEmbeddingVector<3, Int8>
  ///   .Int8BytesRepresentation(queryOutput: FixedEmbeddingVector<3, Int8>([1, -2, 3]))
  /// let fragment = vector.queryFragment
  /// // vec_int8(?)
  /// ```
  public var queryFragment: QueryFragment { self.taggedQueryFragment }
}
