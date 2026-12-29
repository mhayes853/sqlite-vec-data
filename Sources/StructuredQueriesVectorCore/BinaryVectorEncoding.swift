/// A binary vector byte layout, independent of a database's framing requirements.
///
/// Refine this protocol to promise a specific layout. Scalar identity alone does not make
/// two binary encodings interchangeable; query helpers also check encoding and dimensions.
///
/// ```swift
/// // Decode a cached payload using the binary format selected by the caller.
/// func decodeCachedBinary<E: BinaryVectorEncoding>(
///   _ payload: [UInt8], as encoding: E.Type
/// ) throws -> E {
///   try E(vectorBytes: payload)
/// }
/// ```
public protocol BinaryVectorEncoding: VectorBytesRepresentable where Scalar == Bool {}

extension Array where Element == UInt8 {
  /// Packs Booleans least-significant bit first, clearing unused bits in a partial final byte.
  package init(packing bits: Span<Bool>, reservingTrailingBytes trailing: Int = 0) {
    self = bits.withUnsafeBytes { bytes in
      Self(bitCount: bits.count, reservingTrailingBytes: trailing) { index in
        // Swift stores each Bool in one byte whose low bit is the value.
        bytes.loadUnaligned(fromByteOffset: index * 8, as: SIMD8<UInt8>.self) & 1
      } bit: {
        bits[$0]
      }
    }
  }

  /// Packs one bit per component, set when the component is greater than zero.
  init(packingPositive values: Span<Float>) {
    self = values.withUnsafeBytes { bytes in
      Self(bitCount: values.count) { index in
        let components = bytes.loadUnaligned(
          fromByteOffset: index * MemoryLayout<SIMD8<Float>>.size,
          as: SIMD8<Float>.self
        )
        let bits = SIMD8<UInt32>.zero.replacing(with: 1, where: components .> .zero)
        return SIMD8<UInt8>(truncatingIfNeeded: bits)
      } bit: {
        values[$0] > 0
      }
    }
  }

  @inline(__always)
  private init(
    bitCount: Int,
    reservingTrailingBytes trailing: Int = 0,
    block: (Int) -> SIMD8<UInt8>,
    bit: (Int) -> Bool
  ) {
    let fullBytes = bitCount / 8
    let remainder = bitCount % 8
    self.init(capacity: fullBytes + (remainder == 0 ? 0 : 1) + trailing) { output in
      output.withUnsafeMutableBufferPointer { buffer, initializedCount in
        for index in 0..<fullBytes {
          // The multiplier shifts lane i's low bit into bit i of the high byte, packing eight
          // components least-significant first.
          let word = UInt64(littleEndian: unsafeBitCast(block(index), to: UInt64.self))
          let byte = UInt8(truncatingIfNeeded: (word &* 0x0102_0408_1020_4080) >> 56)
          buffer.initializeElement(at: index, to: byte)
        }
        initializedCount = fullBytes
      }
      if remainder != 0 {
        output.append(
          (0..<remainder)
            .reduce(UInt8.zero) { $0 | (bit(fullBytes * 8 + $1) ? UInt8(1) << $1 : 0) }
        )
      }
    }
  }
}

extension Array where Element == Bool {
  /// Expands a least-significant-bit-first payload after the caller strips format metadata.
  package init(unpacking bytes: Span<UInt8>, dimensions: Int) {
    let fullBytes = dimensions / 8
    let remainder = dimensions % 8
    precondition(dimensions >= 0 && bytes.count == fullBytes + (remainder == 0 ? 0 : 1))

    self.init(capacity: dimensions) { output in
      output.withUnsafeMutableBufferPointer { buffer, initializedCount in
        // Swift stores each Bool in a byte. Write exactly eight 0 or 1 bytes per full
        // input byte and leave any partial byte for the scalar loop below.
        let storage = UnsafeMutableRawBufferPointer(buffer)
        let masks = SIMD8<UInt8>(1, 2, 4, 8, 16, 32, 64, 128)
        for index in 0..<fullBytes {
          let byte = SIMD8<UInt8>(repeating: bytes[index])
          let bits = SIMD8<UInt8>.zero.replacing(with: 1, where: (byte & masks) .!= .zero)
          storage.storeBytes(of: bits, toByteOffset: index * 8, as: SIMD8<UInt8>.self)
        }
        initializedCount = fullBytes * 8
      }
      for bit in 0..<remainder {
        output.append(bytes[fullBytes] & (1 << bit) != 0)
      }
    }
  }
}
