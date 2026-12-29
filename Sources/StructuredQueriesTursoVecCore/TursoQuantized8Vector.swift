import StructuredQueriesCore
import StructuredQueriesVectorCore

/// Turso's unsigned 8-bit affine quantization, preserving codes, scale, and shift.
///
/// This is neither IEEE FP8 nor SQLiteVec's signed int8 format. Each code reconstructs as
/// `Float(code) * scale + shift`. Quantization is lossy and happens only when explicitly requested.
/// Equality and hashing compare codes and the bit patterns of scale and shift.
///
/// ```swift
/// let vector = try TursoQuantized8Vector(quantizing: [0, 127.5, 255])
/// let reconstructed = vector.decodedValues() // [0, 128, 255]: the middle component loses 0.5.
/// ```
public struct TursoQuantized8Vector: Hashable, Sendable, QueryBindable, VectorBytesRepresentable {
  public typealias QueryOutput = Self
  public typealias Scalar = Float
  public typealias Dimensions = Void
  public typealias Encoding = TursoQuantized8Vector
  public typealias VectorBytesRepresentation = Self

  /// The unsigned byte codes used by affine quantization.
  ///
  /// ```swift
  /// let vector = try TursoQuantized8Vector(codes: [10, 20, 30], scale: 2, shift: 1)
  /// let reconstructed = vector.codes.map { Float($0) * vector.scale + vector.shift } // [21, 41, 61]
  /// ```
  public let codes: [UInt8]
  /// The multiplier applied to every code when reconstructing components.
  ///
  /// ```swift
  /// let vector = try TursoQuantized8Vector(codes: [10, 20, 30], scale: 2, shift: 1)
  /// let reconstructed = vector.codes.map { Float($0) * vector.scale + vector.shift } // [21, 41, 61]
  /// ```
  public let scale: Float
  /// The offset added after multiplying each code by `scale`.
  ///
  /// ```swift
  /// let vector = try TursoQuantized8Vector(codes: [10, 20, 30], scale: 2, shift: 1)
  /// let reconstructed = vector.codes.map { Float($0) * vector.scale + vector.shift } // [21, 41, 61]
  /// ```
  public let shift: Float

  /// The number of logical vector components.
  ///
  /// ```swift
  /// let vector = try TursoQuantized8Vector(quantizing: [0, 127.5, 255])
  /// let dimensions = vector.dimensions // 3 logical components
  /// let payloadBytes = vector.vectorBytes.count // 15 bytes, including padding and quantization parameters.
  /// ```
  public var dimensions: Int { self.codes.count }

  /// Quantizes finite values using Turso's min/max scale, shift, and rounding rule.
  ///
  /// ```swift
  /// let vector = try TursoQuantized8Vector(quantizing: [0, 127.5, 255])
  /// let reconstructed = vector.decodedValues() // [0, 128, 255]: quantization is lossy.
  /// ```
  public init(quantizing values: [Float]) throws {
    try self.init(quantizing: values.span)
  }

  init(quantizing values: Span<Float>) throws {
    let range = try QuantizationRange(values)
    self.codes = range.quantize(values)
    self.scale = range.scale
    self.shift = range.shift
  }

  /// Creates a vector from already quantized components without changing them.
  ///
  /// ```swift
  /// let vector = try TursoQuantized8Vector(codes: [10, 20, 30], scale: 2, shift: 1)
  /// let reconstructed = vector.decodedValues() // [21, 41, 61]; the supplied codes are preserved.
  /// ```
  public init(codes: [UInt8], scale: Float, shift: Float) throws {
    try validateQuantized8Vector(codes: codes.span, scale: scale, shift: shift)
    self.codes = codes
    self.scale = scale
    self.shift = shift
  }

  /// Reconstructs dense float32 values from the stored codes and parameters.
  ///
  /// ```swift
  /// let vector = try TursoQuantized8Vector(codes: [10, 20, 30], scale: 2, shift: 1)
  /// let reconstructed = vector.decodedValues() // [21, 41, 61]; allocates a dense Float array.
  /// ```
  public func decodedValues() -> [Float] {
    decodeQuantized8Codes(self.codes.span, scale: self.scale, shift: self.shift)
  }

  /// The serialized blob, including any metadata required by this encoding.
  ///
  /// ```swift
  /// let vector = try TursoQuantized8Vector(quantizing: [0, 127.5, 255])
  /// let payload = vector.vectorBytes
  /// let formatTag = payload.last // 4: Turso's affine UInt8 format, including scale and shift.
  /// ```
  public var vectorBytes: [UInt8] {
    encodeQuantized8Vector(codes: self.codes.span, scale: self.scale, shift: self.shift)
  }

  /// Compares the vector components for equality.
  ///
  /// ```swift
  /// let left = try TursoQuantized8Vector(codes: [0, 0, 0], scale: 1, shift: -0.0)
  /// let right = try TursoQuantized8Vector(codes: [0, 0, 0], scale: 1, shift: 0.0)
  /// let equal = left == right // false: encoded parameter bit patterns differ.
  /// ```
  public static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.codes == rhs.codes && lhs.scale.bitPattern == rhs.scale.bitPattern
      && lhs.shift.bitPattern == rhs.shift.bitPattern
  }

  /// Hashes the vector components.
  ///
  /// ```swift
  /// let generated = try TursoQuantized8Vector(quantizing: [0, 128, 255])
  /// let supplied = try TursoQuantized8Vector(codes: [0, 128, 255], scale: 1, shift: 0)
  /// let uniqueCount = Set([generated, supplied]).count // 1: identical encoded components.
  /// ```
  public func hash(into hasher: inout Hasher) {
    hasher.combine(self.codes.count)
    self.codes.withUnsafeBytes { hasher.combine(bytes: $0) }
    hasher.combine(self.scale.bitPattern)
    hasher.combine(self.shift.bitPattern)
  }

  /// Decodes a quantized blob, validating its metadata and parameters.
  ///
  /// ```swift
  /// // Three codes padded to four bytes, Float32 scale and shift, then format metadata.
  /// let storedBytes: [UInt8] = [10, 20, 30, 0] + Float.encodeVector([2, 1]) + [0, 1, 4]
  /// let vector = try TursoQuantized8Vector(vectorBytes: storedBytes)
  /// let reconstructed = vector.decodedValues() // [21, 41, 61]
  /// ```
  public init(vectorBytes bytes: [UInt8]) throws {
    let payload = try Quantized8Payload(bytes)
    self.codes = Array(bytes.prefix(payload.count))
    self.scale = payload.scale
    self.shift = payload.shift
  }
}

/// The validated metadata of a serialized vector whose codes are its first `count` bytes.
struct Quantized8Payload: Hashable, Sendable {
  let count: Int
  let scale: Float
  let shift: Float
}

extension Quantized8Payload {
  init(_ bytes: [UInt8]) throws {
    guard bytes.count >= 11, bytes.count % 4 == 3, bytes.last == 4 else {
      throw VectorDecodingError.invalidBytes(
        reason: """
          Expected a Turso Float8 blob of 4n + 3 bytes, at least 11, ending in type byte 4, found \
          \(bytes.count) bytes.
          """
      )
    }
    let alignedCount = bytes.count - 11
    let padding = Int(bytes[bytes.count - 2])
    guard padding <= 3, padding <= alignedCount else {
      throw VectorDecodingError.invalidBytes(reason: "Invalid Turso Float8 padding \(padding).")
    }
    self.init(
      count: alignedCount - padding,
      scale: Float(bitPattern: bytes.tursoWord(at: alignedCount)),
      shift: Float(bitPattern: bytes.tursoWord(at: alignedCount + 4))
    )
    do {
      try validateQuantized8Vector(
        codes: bytes.span.extracting(first: self.count),
        scale: self.scale,
        shift: self.shift
      )
    } catch {
      throw VectorDecodingError.invalidBytes(
        reason: "Invalid Turso Float8 quantization parameters: \(error)"
      )
    }
  }
}

private struct QuantizationRange: Hashable, Sendable {
  let scale: Float
  let shift: Float
}

extension QuantizationRange {
  init(_ values: Span<Float>) throws {
    let (minimum, maximum, isFinite) = values.withUnsafeBytes { bytes in
      let vectorCount = values.count / 8
      let seed = values.isEmpty ? Float.zero : values[0]
      var minimums = SIMD8<Float>(repeating: seed)
      var maximums = minimums
      // NaN never compares as less or greater, so it needs its own check. Infinities end up in
      // the minimum or maximum.
      var unordered = SIMD8<UInt32>.zero
      for index in 0..<vectorCount {
        let components = bytes.loadUnaligned(
          fromByteOffset: index * MemoryLayout<SIMD8<Float>>.size,
          as: SIMD8<Float>.self
        )
        minimums.replace(with: components, where: components .< minimums)
        maximums.replace(with: components, where: components .> maximums)
        unordered.replace(with: 1, where: components .!= components)
      }
      var minimum = minimums.min()
      var maximum = maximums.max()
      var isOrdered = unordered == .zero
      for index in (vectorCount * 8)..<values.count {
        let value = values[index]
        if value < minimum { minimum = value }
        if value > maximum { maximum = value }
        isOrdered = isOrdered && !value.isNaN
      }
      return (minimum, maximum, isOrdered && minimum.isFinite && maximum.isFinite)
    }
    guard isFinite else {
      throw TursoVectorError(
        code: .invalidQuantization,
        reason: "Quantization input values must be finite."
      )
    }
    // Turso keeps the first minimum it finds. Only the sign of a zero can tell equal values apart.
    let shift = minimum == 0 ? values.firstZero : minimum
    let scale = maximum > minimum ? (maximum - minimum) / 255 : 0
    guard scale.isFinite else {
      throw TursoVectorError(
        code: .invalidQuantization,
        reason: "The input range must produce a finite quantization scale."
      )
    }
    self.init(scale: scale, shift: shift)
  }

  func quantize(_ values: Span<Float>) -> [UInt8] {
    guard self.scale != 0 else { return [UInt8](repeating: 0, count: values.count) }
    return [UInt8](capacity: values.count) { output in
      output.withUnsafeMutableBufferPointer { codes, initializedCount in
        values.withUnsafeBufferPointer { values in
          for index in 0..<values.count {
            codes.initializeElement(at: index, to: self.code(for: values[index]))
          }
        }
        initializedCount = values.count
      }
    }
  }

  /// Rounds half up to the nearest code.
  ///
  /// Every step is branch-free arithmetic so that the compiler can vectorize the loop above, unlike
  /// `rounded(_:)`, which can call into the C library, and checked integer conversions.
  @inline(__always)
  private func code(for value: Float) -> UInt8 {
    // The shift is the minimum, so the quotient is never negative.
    let quotient = (value - self.shift) / self.scale + 0.5
    let limited = quotient < 255 ? quotient : 255
    // Adding 2^23 leaves the nearest integer in the low bits. Step down when that rounded up.
    let biased = limited + 0x1p23
    let nearest = UInt8(truncatingIfNeeded: biased.bitPattern)
    return biased - 0x1p23 > limited ? nearest &- 1 : nearest
  }
}

extension Span where Element == Float {
  fileprivate var firstZero: Float {
    self.indices.first { self[$0] == 0 }.map { self[$0] } ?? 0
  }
}

// Layout: https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/serialize.rs
// Conversion: https://github.com/tursodatabase/turso/blob/fc98dacd13a047feb7389f3abd67c4a4f0d0edc4/core/vector/operations/convert.rs
func encodeQuantized8Vector(codes: Span<UInt8>, scale: Float, shift: Float) -> [UInt8] {
  let padding = (4 - codes.count % 4) % 4
  var bytes = [UInt8]()
  bytes.reserveCapacity(codes.count + padding + 11)
  codes.withUnsafeBufferPointer { bytes.append(contentsOf: $0) }
  bytes.append(contentsOf: repeatElement(0, count: padding))
  bytes.appendTursoWord(scale.bitPattern)
  bytes.appendTursoWord(shift.bitPattern)
  bytes.append(0)
  bytes.append(UInt8(padding))
  bytes.append(4)
  return bytes
}

func decodeQuantized8Codes(_ codes: Span<UInt8>, scale: Float, shift: Float) -> [Float] {
  [Float](capacity: codes.count) { output in
    output.withUnsafeMutableBufferPointer { values, initializedCount in
      codes.withUnsafeBufferPointer { codes in
        for index in 0..<codes.count {
          values.initializeElement(at: index, to: Float(codes[index]) * scale + shift)
        }
      }
      initializedCount = codes.count
    }
  }
}

func validateQuantized8Vector(codes: Span<UInt8>, scale: Float, shift: Float) throws {
  // A nonnegative scale reconstructs values in code order, so the largest code decides whether
  // they are all finite. It only has to be found when the full code range would overflow.
  let isFinite = { (code: UInt8) in (Float(code) * scale + shift).isFinite }
  guard scale.isFinite, scale >= 0, shift.isFinite,
    isFinite(.max) || codes.indices.allSatisfy({ isFinite(codes[$0]) })
  else {
    throw TursoVectorError(
      code: .invalidQuantization,
      reason:
        "Scale must be finite and nonnegative; shift and reconstructed values must be finite."
    )
  }
}
