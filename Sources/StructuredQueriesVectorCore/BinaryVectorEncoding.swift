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
