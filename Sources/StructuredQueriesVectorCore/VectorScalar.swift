/// A floating-point scalar whose complete bit pattern can be serialized.
///
/// Float16, Float, and Double use raw little-endian payloads. Serialization preserves IEEE
/// bit patterns and does not add metadata or imply support for database vector operations.
/// `Float16` is IEEE binary16, not BF16. Framework tensor dtypes are not scalar conformances.
/// `Float16` conforms on every platform where the standard library provides it, which excludes
/// Intel macOS and Mac Catalyst.
///
/// ```swift
/// let values: [Float] = [1, -0.0]
/// let bytes = Float.encodeVector(values)
/// let restored = try Float.decodeVector(bytes)
/// let bits = restored.map(\.bitPattern) // [0x3f800000, 0x80000000], preserving signed zero.
/// ```
public protocol VectorScalar: BinaryFloatingPoint, Codable, Sendable {
  /// The unsigned integer containing this scalar's complete bit pattern.
  associatedtype BitPattern: FixedWidthInteger & UnsignedInteger

  /// This scalar's complete bit pattern, including its sign and any NaN payload.
  ///
  /// ```swift
  /// let scalar = Float(bitPattern: 0x7fc0_1234)
  /// let bits = scalar.bitPattern // 0x7fc01234: retains the NaN payload.
  /// ```
  var bitPattern: BitPattern { get }

  /// Creates a scalar without changing its bit pattern.
  ///
  /// ```swift
  /// let scalar = Float(bitPattern: 0x8000_0000)
  /// let isNegativeZero = scalar == 0 && scalar.sign == .minus // true
  /// ```
  init(bitPattern: BitPattern)
}

extension VectorScalar {
  /// Encodes complete scalar bit patterns in little-endian order.
  ///
  /// ```swift
  /// let bytes = Float16.encodeVector([1, -0.0])
  /// // [0x00, 0x3c, 0x00, 0x80]: two little-endian binary16 components.
  /// ```
  public static func encodeVector(_ values: [Self]) -> [UInt8] {
    Self.encodeVectorBuffer(values.span)
  }

  static func encodeVectorBuffer(_ values: Span<Self>) -> [UInt8] {
    if Self.hasNativeVectorLayout {
      return values.withUnsafeBufferPointer { Array(UnsafeRawBufferPointer($0)) }
    }
    let size = (Self.BitPattern.bitWidth + 7) / 8
    var bytes = [UInt8]()
    bytes.reserveCapacity(values.count * size)
    for index in values.indices {
      let bits = values[index].bitPattern
      for offset in 0..<size {
        bytes.append(UInt8(truncatingIfNeeded: bits >> (offset * 8)))
      }
    }
    return bytes
  }

  /// Decodes raw little-endian components, requiring a complete bit pattern for each value.
  ///
  /// ```swift
  /// let cachedBytes: [UInt8] = [0x00, 0x3c, 0x00, 0x80]
  /// let values = try Float16.decodeVector(cachedBytes)
  /// let bits = values.map(\.bitPattern) // [0x3c00, 0x8000]
  /// ```
  public static func decodeVector(_ bytes: [UInt8]) throws -> [Self] {
    let count = try Self.vectorElementCount(byteCount: bytes.count)
    return Array(capacity: count) { Self.decodeVector(bytes, into: &$0) }
  }

  static func vectorElementCount(byteCount: Int) throws -> Int {
    let size = (Self.BitPattern.bitWidth + 7) / 8
    guard byteCount.isMultiple(of: size) else {
      throw VectorDecodingError.invalidBytes(
        reason:
          "Expected a multiple of \(size) bytes for \(Self.self) components, found \(byteCount)."
      )
    }
    return byteCount / size
  }

  // Called with an empty buffer sized for the validated number of components.
  static func decodeVector(_ bytes: [UInt8], into output: inout OutputSpan<Self>) {
    if Self.hasNativeVectorLayout {
      // All bit patterns are valid for these scalars. Copying avoids alignment requirements
      // on the incoming byte buffer and initializes the entire destination in one pass.
      output.withUnsafeMutableBufferPointer { buffer, initializedCount in
        UnsafeMutableRawBufferPointer(buffer).copyBytes(from: bytes)
        initializedCount = bytes.count / MemoryLayout<Self>.stride
      }
      return
    }
    let size = (Self.BitPattern.bitWidth + 7) / 8
    for offset in stride(from: 0, to: bytes.count, by: size) {
      let bits = (0..<size)
        .reduce(Self.BitPattern.zero) {
          $0 | (Self.BitPattern(bytes[offset + $1]) << ($1 * 8))
        }
      output.append(Self(bitPattern: bits))
    }
  }

  private static var hasNativeVectorLayout: Bool {
    #if _endian(little)
      Self.self is any NativeVectorScalar.Type
    #else
      false
    #endif
  }
}

// Only these built-in IEEE types store exactly their bit pattern, without padding.
// Custom scalars always go through their bitPattern and init(bitPattern:) witnesses.
private protocol NativeVectorScalar: BitwiseCopyable {}

// NB: The standard library does not provide Float16 on Intel macOS or Mac Catalyst.
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
  extension Float16: VectorScalar, NativeVectorScalar {}
#endif
extension Float: VectorScalar, NativeVectorScalar {}
extension Double: VectorScalar, NativeVectorScalar {}
