import CustomDump
import Foundation
import StructuredQueriesSQLite
import StructuredQueriesSQLiteVecCore
import StructuredQueriesTursoVecCore
import Testing

@Suite
struct `Vector Representation tests` {
  @Test
  func `Retains Quantized Codes And Parameters When Rebinding`() throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
    // These parameters do not span codes 0...255: decoding must not requantize the values.
    let fixture: [UInt8] = [10, 20, 0, 0, 0, 0, 0, 64, 0, 0, 128, 63, 0, 2, 4]
    let vector = try TursoQuantized8Vector(vectorBytes: fixture)
    var decoder = BlobQueryDecoder(bytes: fixture)
    expectNoDifference(try decoder.decode(TursoQuantized8Vector.self), vector)
    expectNoDifference(vector.codes, [10, 20])
    expectNoDifference(vector.scale, 2)
    expectNoDifference(vector.shift, 1)
    expectNoDifference(vector.decodedValues(), [21, 41])
    expectNoDifference(vector.queryBinding, .blob(fixture))
  }

  @Test
  func `Keeps Large Sparse Vectors Sparse During Decoding And Binding`() throws {
    // https://docs.turso.tech/guides/vector-search#sparse-vectors
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
    let fixture: [UInt8] = [
      0, 0, 128, 63, 0, 0, 0, 64,
      0, 0, 0, 0, 255, 201, 154, 59,
      0, 202, 154, 59, 9
    ]
    var decoder = BlobQueryDecoder(bytes: fixture)
    let decoded = try decoder.decode(TursoSparseFloat32Vector.self)
    let vector = try #require(decoded)
    expectNoDifference(vector.dimensions, 1_000_000_000)
    expectNoDifference(vector.indices, [0, 999_999_999])
    expectNoDifference(vector.values, [1, 2])
    expectNoDifference(vector.queryBinding, .blob(fixture))
  }

  @Test
  func `Validates Quantization Before Binding`() throws {
    #expect {
      _ = try TursoQuantized8Vector(quantizing: [1, .nan])
    } throws: { error in
      (error as? TursoVectorError)
        .map {
          $0.code == .invalidQuantization && !$0.reason.isEmpty
        } ?? false
    }
    #expect {
      _ = try TursoQuantized8Vector(quantizing: [
        -.greatestFiniteMagnitude, .greatestFiniteMagnitude
      ])
    } throws: { error in
      (error as? TursoVectorError)?.code == .invalidQuantization
    }
    #expect {
      _ = try TursoQuantized8Vector(codes: [1], scale: -1, shift: 0)
    } throws: { error in
      (error as? TursoVectorError)?.code == .invalidQuantization
    }
    #expect {
      _ = try TursoQuantized8Vector(codes: [0], scale: 1, shift: .infinity)
    } throws: { error in
      (error as? TursoVectorError)?.code == .invalidQuantization
    }
    #expect {
      _ = try TursoQuantized8Vector(codes: [255], scale: .greatestFiniteMagnitude, shift: 0)
    } throws: { error in
      (error as? TursoVectorError)?.code == .invalidQuantization
    }
  }

  @Test(arguments: [
    (-1, [UInt32](), [Float]()),
    (Int(UInt32.max) + 1, [UInt32](), [Float]()),
    (2, [0], [Float]()),
    (2, [2], [Float(1)]),
    (2, [0, 0], [Float(1), 2]),
    (2, [1, 0], [Float(1), 2])
  ])
  func `Rejects Invalid Sparse Components`(dimensions: Int, indices: [UInt32], values: [Float]) {
    #expect {
      _ = try TursoSparseFloat32Vector(dimensions: dimensions, indices: indices, values: values)
    } throws: { error in
      (error as? TursoVectorError)?.code == .invalidSparseComponents
    }
  }

  @Test
  func `Compares Encoded Components By Bit Pattern`() throws {
    let nan = Float(bitPattern: 0x7f80_0123)
    let fixture: [UInt8] = [
      0, 0, 0, 128, 35, 1, 128, 127,
      0, 0, 0, 0, 2, 0, 0, 0,
      3, 0, 0, 0, 9
    ]
    let sparse = try TursoSparseFloat32Vector(vectorBytes: fixture)
    let same = try TursoSparseFloat32Vector(dimensions: 3, indices: [0, 2], values: [-0.0, nan])
    let differentZero = try TursoSparseFloat32Vector(
      dimensions: 3,
      indices: [0, 2],
      values: [0, nan]
    )
    expectNoDifference(sparse == same, true)
    expectNoDifference(sparse.hashValue, same.hashValue)
    expectNoDifference(sparse == differentZero, false)
    expectNoDifference(sparse.vectorBytes, fixture)
    expectNoDifference(sparse.denseValues().map(\.bitPattern), [0x8000_0000, 0, 0x7f80_0123])
    let quantized = try TursoQuantized8Vector(codes: [1], scale: 0, shift: -0.0)
    let sameQuantized = try TursoQuantized8Vector(codes: [1], scale: 0, shift: -0.0)
    expectNoDifference(quantized, sameQuantized)
    expectNoDifference(quantized.hashValue, sameQuantized.hashValue)
    expectNoDifference(
      quantized == (try TursoQuantized8Vector(codes: [1], scale: 0, shift: 0)),
      false
    )
    expectNoDifference(
      quantized == (try TursoQuantized8Vector(codes: [2], scale: 0, shift: -0.0)),
      false
    )
  }

  @Test
  func `Stores The Documented Sparse Values Indices And Dimensions`() throws {
    // https://docs.turso.tech/sql-reference/functions/vector#vector32-sparse
    // Layout: https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/vector_types.rs#L315
    // Serialization: https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs#L15
    let vector = try TursoSparseFloat32Vector(compressing: [0, 0, 1.5, 0, 0, 2.5])
    let fixture: [UInt8] = [
      0, 0, 192, 63, 0, 0, 32, 64,
      2, 0, 0, 0, 5, 0, 0, 0,
      6, 0, 0, 0, 9
    ]
    expectNoDifference(vector.queryBinding, .blob(fixture))
    var decoder = BlobQueryDecoder(bytes: fixture)
    expectNoDifference(try decoder.decode(TursoSparseFloat32Vector.self), vector)
  }

  @Test
  func `Keeps Sparse Indices And Values Paired Across Densities`() throws {
    for spacing in [1, 8, 1_536] {
      let indices = Array(stride(from: 0, through: 1_536, by: spacing))
      var dense = [Float](repeating: -0.0, count: 1_537)
      for index in indices { dense[index] = Float(index + 1) }

      let sparse = try TursoSparseFloat32Vector(compressing: dense)
      expectNoDifference(sparse.dimensions, dense.count)
      expectNoDifference(sparse.indices, indices.map(UInt32.init))
      expectNoDifference(sparse.values, indices.map { dense[$0] })
    }
  }

  @Test
  func `Preserves Sparse Dimensions When Every Value Is Zero`() throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs#L15
    let zero = try TursoSparseFloat32Vector(compressing: [0, -0.0, 0, 0])
    expectNoDifference(zero.queryBinding, .blob([4, 0, 0, 0, 9]))
    var decoder = BlobQueryDecoder(bytes: [4, 0, 0, 0, 9])
    expectNoDifference(
      try decoder.decode(TursoSparseFloat32Vector.self)?.denseValues().map(\.bitPattern),
      [UInt32](repeating: 0, count: 4)
    )
    let empty = try TursoSparseFloat32Vector(compressing: [Float]())
    expectNoDifference(empty.queryBinding, .blob([0, 0, 0, 0, 9]))
    var emptyDecoder = BlobQueryDecoder(bytes: [0, 0, 0, 0, 9])
    expectNoDifference(
      try emptyDecoder.decode(TursoSparseFloat32Vector.self)?.denseValues(),
      [Float]()
    )
  }

  @Test
  func `Decodes Maximum Sparse Dimensions Only When They Fit In Int`() throws {
    let bytes: [UInt8] = [0xff, 0xff, 0xff, 0xff, 9]
    if let dimensions = Int(exactly: UInt32.max) {
      let vector = try TursoSparseFloat32Vector(vectorBytes: bytes)
      expectNoDifference(vector.dimensions, dimensions)
      expectNoDifference(vector.vectorBytes, bytes)
    } else {
      #expect(
        throws: VectorDecodingError.invalidBytes(
          reason: "Sparse dimension count \(UInt32.max) does not fit in Int."
        )
      ) {
        _ = try TursoSparseFloat32Vector(vectorBytes: bytes)
      }
    }
  }

  @Test
  func `Preserves Nonzero Sparse IEEE Bit Patterns`() throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/convert.rs#L19
    let bits: [UInt32] = [0, 1, 0, 0x7f80_0123]
    let vector = try TursoSparseFloat32Vector(compressing: bits.map { Float(bitPattern: $0) })
    let fixture: [UInt8] = [
      1, 0, 0, 0, 35, 1, 128, 127,
      1, 0, 0, 0, 3, 0, 0, 0,
      4, 0, 0, 0, 9
    ]
    expectNoDifference(vector.queryBinding, .blob(fixture))
    var decoder = BlobQueryDecoder(bytes: fixture)
    expectNoDifference(
      try decoder.decode(TursoSparseFloat32Vector.self)?.denseValues().map(\.bitPattern),
      bits
    )
  }

  @Test(arguments: [
    ([9], Self.sparseHeaderReason(bytes: 1)),  // Truncated dimensions.
    ([0, 0, 0, 0, 1], Self.sparseHeaderReason(bytes: 5)),  // Wrong format tag.
    ([0, 0, 0, 0, 0, 9], Self.sparseHeaderReason(bytes: 6)),  // Incomplete value/index pair.
    ([0, 0, 128, 63, 3, 0, 0, 0, 3, 0, 0, 0, 9], Self.sparseComponentsReason),
    (
      [0, 0, 128, 63, 0, 0, 0, 64, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 9],
      Self.sparseComponentsReason
    ),
    (
      [0, 0, 128, 63, 0, 0, 0, 64, 2, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 9],
      Self.sparseComponentsReason
    )
  ])
  func `Rejects Malformed Sparse Lengths Tags And Indices`(_ fixture: [UInt8], reason: String) {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/vector_types.rs#L315
    // Validate the sorted, unique, in-range indices required by sparse operations.
    var decoder = BlobQueryDecoder(bytes: fixture)
    #expect(throws: VectorDecodingError.invalidBytes(reason: reason)) {
      _ = try TursoSparseFloat32Vector(decoder: &decoder)
    }
  }

  @Test
  func `Quantized Decoding Forwards The Validation Reason`() {
    // Turso stores an infinite scale for components near Float.greatestFiniteMagnitude.
    let fixture = [UInt8]([0, 0, 0, 0]) + Float.encodeVector([.infinity, 0]) + [0, 0, 4]
    #expect(
      throws: VectorDecodingError.invalidBytes(
        reason: """
          Invalid Turso Float8 quantization parameters: Scale must be finite and nonnegative; shift \
          and reconstructed values must be finite.
          """
      )
    ) {
      _ = try TursoQuantized8Vector(vectorBytes: fixture)
    }
  }

  private static let sparseComponentsReason = """
    Invalid Turso sparse Float32 components: Sparse dimensions must fit in UInt32, indices and \
    values must have matching lengths, and indices must be strictly increasing and less than the \
    dimension count.
    """

  private static func sparseHeaderReason(bytes: Int) -> String {
    "Expected a Turso sparse Float32 blob of 8n + 5 bytes ending in type byte 9, found \(bytes) bytes."
  }

  @Test
  func `Preserves Turso Floating Point Frames`() throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
    let floatBits: [UInt32] = [0x8000_0000, 1, 0x7f80_0000, 0x7f80_0123]
    let doubleBits: [UInt64] = [
      0x8000_0000_0000_0000, 1, 0x7ff0_0000_0000_0000, 0x7ff0_0000_0000_0123
    ]
    let floatBytes: [UInt8] = [0, 0, 0, 128, 1, 0, 0, 0, 0, 0, 128, 127, 35, 1, 128, 127]
    let doubleBytes: [UInt8] = [
      0, 0, 0, 0, 0, 0, 0, 128, 1, 0, 0, 0, 0, 0, 0, 0,
      0, 0, 0, 0, 0, 0, 240, 127, 35, 1, 0, 0, 0, 0, 240, 127, 2
    ]
    expectNoDifference(
      [Float].TursoFloat32BytesRepresentation(queryOutput: floatBits.map { Float(bitPattern: $0) })
        .queryBinding,
      .blob(floatBytes)
    )
    expectNoDifference(
      [Double]
        .TursoFloat64BytesRepresentation(queryOutput: doubleBits.map { Double(bitPattern: $0) })
        .queryBinding,
      .blob(doubleBytes)
    )
    expectNoDifference(
      try [Float].TursoFloat32BytesRepresentation(vectorBytes: floatBytes).queryOutput
        .map(\.bitPattern),
      floatBits
    )
    expectNoDifference(
      try [Double].TursoFloat64BytesRepresentation(vectorBytes: doubleBytes).queryOutput
        .map(\.bitPattern),
      doubleBits
    )
    // The same float32 payload also accepts Turso's optional format tag.
    var floatDecoder = BlobQueryDecoder(bytes: floatBytes + [1])
    var doubleDecoder = BlobQueryDecoder(bytes: doubleBytes)
    expectNoDifference(
      try floatDecoder.decode([Float].TursoFloat32BytesRepresentation.self)?.map(\.bitPattern),
      floatBits
    )
    expectNoDifference(
      try doubleDecoder.decode([Double].TursoFloat64BytesRepresentation.self)?.map(\.bitPattern),
      doubleBits
    )
  }

  @Test
  func `Quantization Preserves The First Minimum And Signed Zero`() throws {
    let vector = try TursoQuantized8Vector(quantizing: [255, -0.0, 0.0, 127.5])
    expectNoDifference(vector.codes, [255, 0, 0, 128])
    expectNoDifference(vector.shift.bitPattern, Float(-0.0).bitPattern)
    expectNoDifference(try TursoQuantized8Vector(vectorBytes: vector.vectorBytes), vector)
  }

  @Test(arguments: Array(0...33) + [1_536, 1_537])
  func `Quantization Matches The Scalar Definition At Every Length`(count: Int) throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/convert.rs
    var generator = SplitMix64(state: UInt64(count))
    // The subnormal range rounds its scale so coarsely that quotients exceed 255.
    for magnitude in [Float(1), 1e-3, 1e30, Float(bitPattern: 191)] {
      let values = (0..<count).map { _ in Float.random(in: -1...1, using: &generator) * magnitude }
      let shift = values.min() ?? 0
      let scale = ((values.max() ?? 0) - shift) / 255
      let codes = values.map { value in
        scale == 0
          ? UInt8.zero
          : UInt8(max(0, min(255, ((value - shift) / scale + 0.5).rounded(.towardZero))))
      }
      let vector = try TursoQuantized8Vector(quantizing: values)
      expectNoDifference(vector.codes, codes)
      expectNoDifference(vector.scale.bitPattern, scale.bitPattern)
      expectNoDifference(vector.shift.bitPattern, shift.bitPattern)
      expectNoDifference(
        vector.decodedValues().map(\.bitPattern),
        codes.map { (Float($0) * scale + shift).bitPattern }
      )
    }
  }

  @Test
  func `Quantization Rounds Values Next To Each Midpoint Like The Scalar Definition`() throws {
    let midpoints: [Float] = (0..<255).map { Float($0) + 0.5 }
    let neighbors = midpoints.flatMap { (value: Float) -> [Float] in
      [value.nextDown, value, value.nextUp]
    }
    let values = [Float(0), 255] + neighbors
    expectNoDifference(
      try TursoQuantized8Vector(quantizing: values).codes,
      values.map { UInt8(($0 + 0.5).rounded(.towardZero)) }
    )
  }

  @Test(arguments: 0..<17)
  func `Quantization Handles Signed Zeros And Nonfinite Values In Every Lane`(index: Int) throws {
    var zeros = [Float](repeating: 0, count: 17)
    zeros[index] = -0.0
    let vector = try TursoQuantized8Vector(quantizing: zeros)
    expectNoDifference(vector.codes, [UInt8](repeating: 0, count: 17))
    expectNoDifference(vector.scale.bitPattern, 0)
    expectNoDifference(vector.shift.bitPattern, zeros[0].bitPattern)

    for invalid in [Float.nan, .infinity, -.infinity] {
      var values = [Float](repeating: 1, count: 17)
      values[index] = invalid
      #expect(
        throws: TursoVectorError(
          code: .invalidQuantization,
          reason: "Quantization input values must be finite."
        )
      ) {
        _ = try TursoQuantized8Vector(quantizing: values)
      }
    }
  }

  @Test
  func `Validates Only Codes That Are Present When Large Codes Would Overflow`() throws {
    let scale = Float.greatestFiniteMagnitude / 100
    let vector = try TursoQuantized8Vector(codes: [0, 99], scale: scale, shift: 0)
    expectNoDifference(try TursoQuantized8Vector(vectorBytes: vector.vectorBytes), vector)
    #expect(throws: TursoVectorError.self) {
      _ = try TursoQuantized8Vector(codes: [0, 99, 200], scale: scale, shift: 0)
    }
  }

  @Test(arguments: 1..<18)
  func `Rejects An Out Of Order Sparse Index At Any Position`(position: Int) throws {
    let indices = (0..<18).map(UInt32.init)
    let values = [Float](repeating: 1, count: 18)
    var repeated = indices
    repeated[position] = repeated[position - 1]
    _ = try TursoSparseFloat32Vector(dimensions: 18, indices: indices, values: values)
    #expect(throws: TursoVectorError.self) {
      _ = try TursoSparseFloat32Vector(dimensions: 18, indices: repeated, values: values)
    }
  }

  @Test
  func `Quantizes Float8 With Scale Shift And Rounded Bytes`() throws {
    // https://docs.turso.tech/guides/vector-search#vector-types
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/convert.rs
    // For [0, 127.5, 255], scale = 1 and shift = 0; Turso rounds the midpoint to 128.
    let vector = try TursoQuantized8Vector(quantizing: [0, 127.5, 255])
    let fixture: [UInt8] = [0, 128, 255, 0, 0, 0, 128, 63, 0, 0, 0, 0, 0, 1, 4]
    expectNoDifference(vector.queryBinding, .blob(fixture))
    var decoder = BlobQueryDecoder(bytes: fixture)
    expectNoDifference(
      try decoder.decode(TursoQuantized8Vector.self)?.decodedValues(),
      [0, 128, 255]
    )
  }

  @Test(
    arguments: [
      ([Float](), [UInt8](repeating: 0, count: 10) + [4]),
      ([Float(2)], [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 64, 0, 3, 4]),
      ([Float(0), 255], [0, 255, 0, 0, 0, 0, 128, 63, 0, 0, 0, 0, 0, 2, 4]),
      ([Float(0), 85, 170, 255], [0, 85, 170, 255, 0, 0, 128, 63, 0, 0, 0, 0, 0, 0, 4]),
      ([Float(0), 1, 2, 3, 255], [0, 1, 2, 3, 255, 0, 0, 0, 0, 0, 128, 63, 0, 0, 0, 0, 0, 3, 4])
    ]
  )
  func `Handles Float8 Alignment And Constant Vectors`(values: [Float], fixture: [UInt8]) throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
    let vector = try TursoQuantized8Vector(quantizing: values)
    expectNoDifference(vector.queryBinding, .blob(fixture))
    var decoder = BlobQueryDecoder(bytes: fixture)
    expectNoDifference(try decoder.decode(TursoQuantized8Vector.self)?.decodedValues(), values)
  }

  @Test(
    arguments: [
      (0, [UInt8(0), 16, 3]), (1, [1, 15, 3]), (7, [127, 9, 3]), (8, [255, 8, 3]),
      (9, [255, 1, 0, 23, 3]), (15, [255, 127, 0, 17, 3]), (16, [255, 255, 0, 16, 3]),
      (17, [255, 255, 1, 15, 3]), (24, [255, 255, 255, 8, 3])
    ]
  )
  func `Preserves Turso Binary Dimensions Across Byte Boundaries`(count: Int, fixture: [UInt8])
    throws
  {
    // https://docs.turso.tech/guides/vector-search#vector-types
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
    let values = Array(repeating: true, count: count)
    expectNoDifference(
      [Bool].TursoBinaryBytesRepresentation(queryOutput: values).queryBinding,
      .blob(fixture)
    )
    var decoder = BlobQueryDecoder(bytes: fixture)
    expectNoDifference(try decoder.decode([Bool].TursoBinaryBytesRepresentation.self), values)
  }

  @Test
  func `Uses Least Significant Bit First In Both Binary Layouts`() throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/convert.rs
    // SQLiteVec raw binary layout: https://github.com/asg017/sqlite-vec/blob/v0.1.9/sqlite-vec.c
    let bits = [true, false, true, false, false, false, false, true]
    let packed = [Bool].PackedBitsRepresentation(queryOutput: bits)
    let turso = try [Bool].TursoBinaryBytesRepresentation(vectorBytes: [133, 1, 0, 23, 3])
    expectNoDifference(turso.queryOutput, bits + [true])
    expectNoDifference(packed.queryBinding, .blob([133]))
    expectNoDifference(turso.queryBinding, .blob([133, 1, 0, 23, 3]))
    var packedDecoder = BlobQueryDecoder(bytes: [133])
    expectNoDifference(try packedDecoder.decode([Bool].PackedBitsRepresentation.self), bits)

    // Exercise every packed byte and both sides of Turso's payload/padding boundaries.
    let everyByte = Array(UInt8.min...UInt8.max)
    let everyBit: [Bool] = everyByte.flatMap { byte -> [Bool] in
      (0..<8).map { bit in byte & (UInt8(1) << bit) != 0 }
    }
    expectNoDifference(try [Bool].PackedBitsRepresentation(vectorBytes: []).queryOutput, [Bool]())
    expectNoDifference(
      try [Bool].PackedBitsRepresentation(vectorBytes: everyByte).queryOutput,
      everyBit
    )
    expectNoDifference(
      [Bool].PackedBitsRepresentation(queryOutput: everyBit).vectorBytes,
      everyByte
    )
    for tailCount in 1...7 {
      let tail = (0..<tailCount).map { $0.isMultiple(of: 2) }
      let vector = [Bool].TursoBinaryBytesRepresentation(queryOutput: everyBit + tail)
      let mask = UInt8((1 << tailCount) - 1)
      let fixture = everyByte + [0x55 & mask, UInt8(16 - tailCount), 3]
      expectNoDifference(vector.vectorBytes, fixture)
      expectNoDifference(try [Bool].TursoBinaryBytesRepresentation(vectorBytes: fixture), vector)
    }
    for count in [0, 1, 7, 8, 9, 15, 16, 17, 1_536, 1_537, everyBit.count] {
      let components = Array(everyBit.prefix(count))
      let framed = [Bool].TursoBinaryBytesRepresentation(queryOutput: components).vectorBytes
      expectNoDifference(
        try [Bool].TursoBinaryBytesRepresentation(vectorBytes: framed).queryOutput,
        components
      )
    }
  }

  @Test(arguments: 1...7)
  func `Ignores Unused High Bits In The Last Turso Byte`(tailCount: Int) throws {
    let bytes: [UInt8] = [0x85, 0xff, 0, UInt8(24 - tailCount), 3]
    let decoded = try [Bool].TursoBinaryBytesRepresentation(vectorBytes: bytes)
    let bits = [true, false, true, false, false, false, false, true]
    expectNoDifference(decoded.queryOutput, bits + [Bool](repeating: true, count: tailCount))
  }

  @Test
  func `Rejects Malformed Floating Point Blobs`() throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
    #expect(throws: VectorDecodingError.self) {
      var decoder = BlobQueryDecoder(bytes: [0, 0])
      _ = try [Float].TursoFloat32BytesRepresentation(decoder: &decoder)
    }
    #expect(throws: VectorDecodingError.self) {
      var decoder = BlobQueryDecoder(bytes: [0, 0, 128, 63, 2])
      _ = try [Float].TursoFloat32BytesRepresentation(decoder: &decoder)
    }
    #expect(throws: VectorDecodingError.self) {
      var decoder = BlobQueryDecoder(bytes: [0, 0, 0, 0, 0, 0, 240, 63])
      _ = try [Double].TursoFloat64BytesRepresentation(decoder: &decoder)
    }
  }

  @Test(arguments: [
    [4],  // Truncated metadata.
    [UInt8](repeating: 0, count: 10) + [1],  // Wrong format tag.
    [0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 4],  // Padding exceeds three bytes.
    [0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 4],
    [0, 0, 0, 0, 0, 0, 128, 191, 0, 0, 0, 0, 0, 0, 4],
    [0, 0, 0, 0, 0, 0, 128, 127, 0, 0, 0, 0, 0, 0, 4]
  ])
  func `Rejects Malformed Float8 Metadata`(fixture: [UInt8]) {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
    #expect(throws: VectorDecodingError.self) {
      var decoder = BlobQueryDecoder(bytes: fixture)
      _ = try TursoQuantized8Vector(decoder: &decoder)
    }
  }

  @Test(arguments: [
    [3],  // Truncated metadata.
    [0, 0, 16, 3],  // Payload and metadata have the wrong alignment.
    [0, 7, 3],  // Too few omitted bits to account for the metadata byte.
    [0, 24, 3],  // Too many omitted bits for the allowed padding.
    [0, 17, 3],  // Valid padding range, but a negative logical dimension count.
    [0, 16, 4]  // Wrong format tag.
  ])
  func `Rejects Malformed Binary Metadata`(fixture: [UInt8]) {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
    #expect(throws: VectorDecodingError.self) {
      var decoder = BlobQueryDecoder(bytes: fixture)
      _ = try [Bool].TursoBinaryBytesRepresentation(decoder: &decoder)
    }
  }

  @Test
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Stores Quantized Codes Inline And Retains Their Parameters`() throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
    let fixture: [UInt8] = [10, 20, 0, 0, 0, 0, 0, 64, 0, 0, 128, 63, 0, 2, 4]
    var decoder = BlobQueryDecoder(bytes: fixture)
    let decoded = try decoder.decode(FixedTursoQuantized8Vector<2>.self)
    let vector = try #require(decoded)
    let codes: [2 of UInt8] = vector.codes
    expectNoDifference([codes[0], codes[1]], [10, 20])
    expectNoDifference(vector.decodedValues(), EmbeddingVector<2>([21, 41]))
    expectNoDifference(vector.queryBinding, .blob(fixture))
    let supplied = try TursoQuantized8Vector(codes: [10, 20], scale: 2, shift: 1)
    expectNoDifference(try FixedTursoQuantized8Vector<2>(validating: supplied), vector)
    #expect(throws: VectorDecodingError.dimensionMismatch(expected: 3, actual: 2)) {
      _ = try FixedTursoQuantized8Vector<3>(validating: supplied)
    }
    #expect(throws: VectorDecodingError.dimensionMismatch(expected: 3, actual: 2)) {
      _ = try FixedTursoQuantized8Vector<3>(decoder: &decoder)
    }
    #expect {
      _ = try FixedTursoQuantized8Vector<2>(codes: [10, 20], scale: -1, shift: 1)
    } throws: { error in
      (error as? TursoVectorError)?.code == .invalidQuantization
    }
    let rounded = try EmbeddingVector<3>([0, 127.5, 255]).quantized8()
    expectNoDifference(rounded.decodedValues(), EmbeddingVector<3>([0, 128, 255]))
  }

  @Test
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Keeps Sized Sparse Entry Counts Variable`() throws {
    // https://docs.turso.tech/guides/vector-search#sparse-vectors
    let empty = try FixedTursoSparseFloat32Vector<4>(indices: [], values: [])
    let sparse = try FixedTursoSparseFloat32Vector<4>(indices: [1, 3], values: [2, 4])
    expectNoDifference(empty.denseValues(), EmbeddingVector<4>(repeating: 0))
    expectNoDifference(sparse.denseValues(), EmbeddingVector<4>([0, 2, 0, 4]))
    expectNoDifference(
      sparse,
      try EmbeddingVector<4>([0, 2, 0, 4]).sparseFloat32()
    )
    // Preserve explicit signed zero and NaN payloads, without compressing dense values again.
    let supplied = try TursoSparseFloat32Vector(
      dimensions: 4,
      indices: [1, 3],
      values: [-0.0, Float(bitPattern: 0x7fc0_0042)]
    )
    let converted = try FixedTursoSparseFloat32Vector<4>(validating: supplied)
    expectNoDifference(converted.vectorBytes, supplied.vectorBytes)
    #expect(throws: VectorDecodingError.dimensionMismatch(expected: 3, actual: 4)) {
      _ = try FixedTursoSparseFloat32Vector<3>(validating: supplied)
    }
    let fixture: [UInt8] = [
      0, 0, 0, 64, 0, 0, 128, 64,
      1, 0, 0, 0, 3, 0, 0, 0,
      4, 0, 0, 0, 9
    ]
    var decoder = BlobQueryDecoder(bytes: fixture)
    expectNoDifference(sparse.queryBinding, .blob(fixture))
    expectNoDifference(try decoder.decode(FixedTursoSparseFloat32Vector<4>.self), sparse)
    #expect(throws: VectorDecodingError.dimensionMismatch(expected: 3, actual: 4)) {
      _ = try FixedTursoSparseFloat32Vector<3>(vectorBytes: fixture)
    }
    #expect {
      _ = try FixedTursoSparseFloat32Vector<4>(indices: [4], values: [1])
    } throws: { error in
      (error as? TursoVectorError)?.code == .invalidSparseComponents
    }
  }

  @Test
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Treats Signed Zeros As Equal And NaNs As Unequal`() {
    let floats = EmbeddingVector<2>([0, -0.0])
    let doubles = EmbeddingVector64<2>([0, -0.0])
    expectNoDifference(floats, EmbeddingVector<2>([0, 0]))
    expectNoDifference(doubles, EmbeddingVector64<2>([0, 0]))
    expectNoDifference(floats.hashValue, EmbeddingVector<2>([0, 0]).hashValue)
    expectNoDifference(doubles.hashValue, EmbeddingVector64<2>([0, 0]).hashValue)
    expectNoDifference(EmbeddingVector<1>([.nan]) == EmbeddingVector<1>([.nan]), false)
    expectNoDifference(EmbeddingVector64<1>([.nan]) == EmbeddingVector64<1>([.nan]), false)
  }

  @Test
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Decodes Tagged Float32 Into Fixed And Inline Values`() throws {
    // https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/vector_types.rs#L34
    let fixture: [UInt8] = [0, 0, 128, 63, 1]
    let fixed = try EmbeddingVector<1>.TursoFloat32BytesRepresentation(vectorBytes: fixture)
    let inline = try InlineArray<1, Float>.TursoFloat32BytesRepresentation(vectorBytes: fixture)
    expectNoDifference(fixed.queryOutput, EmbeddingVector<1>([1]))
    expectNoDifference(inline.queryOutput[0], 1)
    // Float32 is emitted without the optional tag, compatible with direct shared binding.
    expectNoDifference(fixed.queryBinding, .blob([0, 0, 128, 63]))
    expectNoDifference(inline.queryBinding, fixed.queryBinding)
    #expect(throws: VectorDecodingError.dimensionMismatch(expected: 2, actual: 1)) {
      _ = try EmbeddingVector<2>.TursoFloat32BytesRepresentation(vectorBytes: fixture)
    }
    #expect(throws: VectorDecodingError.dimensionMismatch(expected: 2, actual: 1)) {
      _ = try InlineArray<2, Float>.TursoFloat32BytesRepresentation(vectorBytes: fixture)
    }
  }

  @Test
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Decodes Fixed Float64 Bindings And Validates Dimensions`() throws {
    // https://docs.turso.tech/guides/vector-search#vector-types
    var doubleDecoder = BlobQueryDecoder(bytes: [0, 0, 0, 0, 0, 0, 240, 63, 2])
    expectNoDifference(
      try doubleDecoder.decode(EmbeddingVector64<1>.TursoFloat64BytesRepresentation.self),
      EmbeddingVector64<1>([1])
    )
    let inlineDouble = try [1 of Double]
      .TursoFloat64BytesRepresentation(
        vectorBytes: [0, 0, 0, 0, 0, 0, 240, 63, 2]
      )
    expectNoDifference(inlineDouble.queryBinding, .blob([0, 0, 0, 0, 0, 0, 240, 63, 2]))
    #expect(throws: VectorDecodingError.dimensionMismatch(expected: 2, actual: 1)) {
      _ = try EmbeddingVector64<2>.TursoFloat64BytesRepresentation(decoder: &doubleDecoder)
    }
    #expect(throws: VectorDecodingError.dimensionMismatch(expected: 2, actual: 1)) {
      _ = try [2 of Double].TursoFloat64BytesRepresentation(vectorBytes: inlineDouble.vectorBytes)
    }
  }
}

private struct SplitMix64: Hashable, Sendable, RandomNumberGenerator {
  var state: UInt64

  mutating func next() -> UInt64 {
    self.state &+= 0x9e37_79b9_7f4a_7c15
    var bits = self.state
    bits = (bits ^ (bits >> 30)) &* 0xbf58_476d_1ce4_e5b9
    bits = (bits ^ (bits >> 27)) &* 0x94d0_49bb_1331_11eb
    return bits ^ (bits >> 31)
  }
}

private struct BlobQueryDecoder: Hashable, Sendable, QueryDecoder {
  var bytes: [UInt8]?

  mutating func decode(_ columnType: [UInt8].Type) -> [UInt8]? { self.bytes }
  mutating func decode(_ columnType: Double.Type) throws -> Double? { throw UnexpectedColumnType() }
  mutating func decode(_ columnType: Int64.Type) throws -> Int64? { throw UnexpectedColumnType() }
  mutating func decode(_ columnType: UInt64.Type) throws -> UInt64? { throw UnexpectedColumnType() }
  mutating func decode(_ columnType: String.Type) throws -> String? { throw UnexpectedColumnType() }
  mutating func decode(_ columnType: Bool.Type) throws -> Bool? { throw UnexpectedColumnType() }
  mutating func decode(_ columnType: Int.Type) throws -> Int? { throw UnexpectedColumnType() }
  mutating func decode(_ columnType: Date.Type) throws -> Date? { throw UnexpectedColumnType() }
  mutating func decode(_ columnType: UUID.Type) throws -> UUID? { throw UnexpectedColumnType() }

  private struct UnexpectedColumnType: Error {}
}
