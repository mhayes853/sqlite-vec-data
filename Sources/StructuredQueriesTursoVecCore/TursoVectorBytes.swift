// Turso stores sparse indices, dimensions, and Float32 bit patterns as little-endian words.
extension Array where Element == UInt8 {
  mutating func appendTursoWord(_ bits: UInt32) {
    self.append(UInt8(truncatingIfNeeded: bits))
    self.append(UInt8(truncatingIfNeeded: bits >> 8))
    self.append(UInt8(truncatingIfNeeded: bits >> 16))
    self.append(UInt8(truncatingIfNeeded: bits >> 24))
  }

  func tursoWord(at offset: Int) -> UInt32 {
    self.withUnsafeBytes {
      UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
    }
  }
}

extension Array where Element == UInt32 {
  init(tursoWords bytes: Span<UInt8>) {
    self.init(littleEndianWords: bytes) { $0 }
  }
}

extension Array where Element == Float {
  init(tursoWords bytes: Span<UInt8>) {
    self.init(littleEndianWords: bytes) { Float(bitPattern: $0) }
  }
}

extension Array {
  @inline(__always)
  fileprivate init(littleEndianWords bytes: Span<UInt8>, _ element: (UInt32) -> Element) {
    let count = bytes.count / MemoryLayout<UInt32>.size
    self.init(capacity: count) { output in
      output.withUnsafeMutableBufferPointer { elements, initializedCount in
        bytes.withUnsafeBytes { bytes in
          for index in 0..<count {
            let word = bytes.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)
            elements.initializeElement(at: index, to: element(UInt32(littleEndian: word)))
          }
        }
        initializedCount = count
      }
    }
  }
}
