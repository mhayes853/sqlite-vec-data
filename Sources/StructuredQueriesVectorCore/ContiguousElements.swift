// The bodies of generic types that only know their dimension count at runtime cannot be
// specialized ahead of time. These helpers are generic over the element alone, so the library can
// ship optimized versions for the scalars that vectors actually use.

@specialized(where Element == Float)
@specialized(where Element == Double)
@specialized(where Element == Int8)
@specialized(where Element == UInt8)
package func spansAreEqual<Element: Equatable>(_ lhs: Span<Element>, _ rhs: Span<Element>) -> Bool {
  guard lhs.count == rhs.count else { return false }
  return lhs.withUnsafeBufferPointer { lhs in
    rhs.withUnsafeBufferPointer { rhs in
      // Different vectors almost always differ early. Past that, one pass without early exits
      // lets the compiler use vector instructions.
      guard (0..<min(8, lhs.count)).allSatisfy({ lhs[$0] == rhs[$0] }) else { return false }
      var mismatches = UInt32.zero
      for index in 0..<lhs.count {
        mismatches |= lhs[index] == rhs[index] ? 0 : 1
      }
      return mismatches == 0
    }
  }
}

@specialized(where Element == Float)
@specialized(where Element == Double)
@specialized(where Element == Int8)
@specialized(where Element == UInt8)
package func hashSpan<Element: Hashable>(_ elements: Span<Element>, into hasher: inout Hasher) {
  hasher.combine(elements.count)
  for index in elements.indices {
    hasher.combine(elements[index])
  }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension InlineArray {
  /// Copies an array of exactly `count` elements.
  package init(copying elements: [Element]) {
    precondition(elements.count == Self.count, "Element count must match the inline array")
    if let copy = elements.withUnsafeBytes({ Self(copyingLayoutOf: $0) }) {
      self = copy
    } else {
      self.init { elements[$0] }
    }
  }

  /// Copies memory that already holds `count` contiguous elements in one operation.
  ///
  /// The standard library initializers move elements one at a time when the count is only known at
  /// runtime. An inline array has the same layout as contiguous elements, so it can be loaded
  /// whole. Returns `nil` when the memory is empty or misaligned, or its size does not match.
  package init?(copyingLayoutOf bytes: UnsafeRawBufferPointer) {
    guard let address = bytes.baseAddress, Self.count > 0,
      bytes.count == MemoryLayout<Self>.size,
      Int(bitPattern: address).isMultiple(of: MemoryLayout<Self>.alignment)
    else { return nil }
    self = address.load(as: Self.self)
  }
}
