import CustomDump
import StructuredQueriesVectorCore
import Testing

@Suite
struct `VectorScalar tests` {
  @Test
  func `Empty Vectors Round Trip Without Components`() throws {
    expectNoDifference(Float.encodeVector([]), [UInt8]())
    expectNoDifference(try Double.decodeVector([]), [Double]())
  }

  @Test
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Fixed Vectors Preserve Every Bit And Validate Length Before Decoding`() throws {
    let bytes: [UInt8] = [0, 0, 0, 128, 35, 1, 128, 127]
    let vector = try EmbeddingVector<2>(vectorBytes: bytes)
    expectNoDifference(vector.map(\.bitPattern), [0x8000_0000, 0x7f80_0123])
    expectNoDifference(vector.vectorBytes, bytes)
    expectNoDifference(try InlineArray<0, Float>(vectorBytes: []).vectorBytes, [UInt8]())
    #expect(throws: VectorDecodingError.dimensionMismatch(expected: 1, actual: 2)) {
      try EmbeddingVector<1>(vectorBytes: bytes)
    }
    #expect(
      throws: VectorDecodingError.invalidBytes(
        reason: "Expected a multiple of 4 bytes for Float components, found 9."
      )
    ) {
      try EmbeddingVector<1>(vectorBytes: bytes + [0])
    }
  }

  @Test(arguments: 0..<35)
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Fixed Equality Detects A Difference In Any Component`(index: Int) throws {
    let values = (0..<35).map(Float.init)
    var changed = values
    changed[index] = -1
    let vector = try EmbeddingVector<35>(validating: values)
    let copy = try EmbeddingVector<35>(vectorBytes: vector.vectorBytes)
    expectNoDifference(copy == vector, true)
    expectNoDifference(copy.hashValue, vector.hashValue)
    expectNoDifference(try EmbeddingVector<35>(validating: changed) == vector, false)

    var unordered = vector
    unordered[index] = .nan
    let sameUnordered = unordered
    expectNoDifference(unordered == sameUnordered, false)
  }

  @Test
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Fixed Vectors Retain Copied Reference Backed Elements`() throws {
    // Strings need a real copy of each element, not only its bytes.
    var words = (0..<3).map { "a string too long for inline storage \($0)" }
    let vector = try FixedEmbeddingVector<3, String>(validating: words)
    words.removeAll()
    expectNoDifference(vector[2], "a string too long for inline storage 2")
    expectNoDifference(Array(try FixedEmbeddingVector<0, String>(validating: [])), [String]())
  }

  @Test
  func `Preserves IEEE Bits In Raw Payloads`() throws {
    // Independent little-endian fixtures include signed zero, subnormals, infinities, and NaNs.
    let floatBits: [UInt32] = [0x8000_0000, 1, 0x7f80_0000, 0x7f80_0123]
    let doubleBits: [UInt64] = [
      0x8000_0000_0000_0000, 1, 0x7ff0_0000_0000_0000, 0x7ff0_0000_0000_0123
    ]
    let floatBytes: [UInt8] = [0, 0, 0, 128, 1, 0, 0, 0, 0, 0, 128, 127, 35, 1, 128, 127]
    let doubleBytes: [UInt8] = [
      0, 0, 0, 0, 0, 0, 0, 128, 1, 0, 0, 0, 0, 0, 0, 0,
      0, 0, 0, 0, 0, 0, 240, 127, 35, 1, 0, 0, 0, 0, 240, 127
    ]
    expectNoDifference(
      [Float].VectorBytesRepresentation(queryOutput: floatBits.map { Float(bitPattern: $0) })
        .queryBinding,
      .blob(floatBytes)
    )
    expectNoDifference(
      [Double].VectorBytesRepresentation(queryOutput: doubleBits.map { Double(bitPattern: $0) })
        .queryBinding,
      .blob(doubleBytes)
    )
    expectNoDifference(try [Float](vectorBytes: floatBytes).map(\.bitPattern), floatBits)
    expectNoDifference(try [Double](vectorBytes: doubleBytes).map(\.bitPattern), doubleBits)
  }

  @Test
  func `Rejects Incomplete Raw Components`() {
    #expect(
      throws: VectorDecodingError.invalidBytes(
        reason: "Expected a multiple of 4 bytes for Float components, found 3."
      )
    ) {
      try Float.decodeVector([0, 0, 0])
    }
    #expect(
      throws: VectorDecodingError.invalidBytes(
        reason: "Expected a multiple of 8 bytes for Double components, found 7."
      )
    ) {
      try Double.decodeVector([UInt8](repeating: 0, count: 7))
    }
  }

  #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    @Test
    func `Preserves IEEE Bits In Raw Float16 Payloads`() throws {
      let halfBits: [UInt16] = [0x8000, 1, 0x7c00, 0x7c01]
      let halfBytes: [UInt8] = [0, 128, 1, 0, 0, 124, 1, 124]
      expectNoDifference(
        [Float16].VectorBytesRepresentation(queryOutput: halfBits.map { Float16(bitPattern: $0) })
          .queryBinding,
        .blob(halfBytes)
      )
      expectNoDifference(try [Float16](vectorBytes: halfBytes).map(\.bitPattern), halfBits)
    }

    @Test
    func `Rejects Incomplete Raw Float16 Components`() {
      #expect(
        throws: VectorDecodingError.invalidBytes(
          reason: "Expected a multiple of 2 bytes for Float16 components, found 1."
        )
      ) {
        try Float16.decodeVector([0])
      }
    }
  #endif
}
