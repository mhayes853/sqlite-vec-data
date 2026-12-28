import StructuredQueriesCore

extension QueryExpression
where
  QueryValue: VectorBytesRepresentable & QueryBindable,
  QueryValue.Encoding: TursoVectorEncoding
{
  /// Turso Database's vector functions for this expression.
  ///
  /// Each method generates the same SQL as its ``TursoVec`` counterpart. The namespace keeps Turso
  /// queries distinct from SQLiteVec's expression methods, which accept the same Float32 vectors,
  /// so both modules can be imported together.
  ///
  /// ```swift
  /// @Table("documents")
  /// struct Document {
  ///   var content: String
  ///   var embedding: EmbeddingVector<3>
  /// }
  ///
  /// let queryVector = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let neighbors = Document
  ///   .where { $0.embedding.turso.distanceCosine(to: queryVector).isNot(nil) }
  ///   .order { $0.embedding.turso.distanceCosine(to: queryVector) }
  ///   .limit(5)
  ///   .select(\.content)
  /// // SELECT "documents"."content"
  /// // FROM "documents"
  /// // WHERE ((vector_distance_cos("documents"."embedding", ?)) IS NOT (NULL))
  /// // ORDER BY vector_distance_cos("documents"."embedding", ?)
  /// // LIMIT ?
  /// ```
  public var turso: TursoVecOperations<Self> {
    TursoVecOperations(base: self)
  }
}

/// Turso Database vector functions applied to a vector expression.
///
/// Access these operations through the `turso` property of a column, bound vector, or computed
/// vector whose encoding conforms to ``TursoVectorEncoding``.
///
/// ```swift
/// let vector: [Float].VectorBytesRepresentation = [1, 2, 3]
/// let distance = vector.turso.distanceL2(to: TursoVec.vector32("[4,5,6]"))
/// // vector_distance_l2(?, vector32(?))
/// ```
public struct TursoVecOperations<Base: QueryExpression>
where
  Base.QueryValue: VectorBytesRepresentable & QueryBindable,
  Base.QueryValue.Encoding: TursoVectorEncoding
{
  let base: Base
}

extension TursoVecOperations: Sendable where Base: Sendable {}

// MARK: - Distances

extension TursoVecOperations {
  /// Returns cosine distance to a matching vector, or Hamming distance for binary vectors.
  ///
  /// Returns SQL NULL when the computation produces NaN. Use `whenPresent` for nullable inputs.
  ///
  /// ```swift
  /// let left = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let right = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let distance = left.turso.distanceCosine(to: right)
  /// // vector_distance_cos(?, ?)
  /// ```
  public func distanceCosine<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == V.Dimensions
  {
    TursoVec.distanceCosine(self.base, to: vector)
  }

  /// Allows a runtime-sized left operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
  /// let right = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let distance = left.turso.distanceCosine(to: right)
  /// // vector_distance_cos(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceCosine<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == Void
  {
    TursoVec.distanceCosine(self.base, to: vector)
  }

  /// Allows a runtime-sized right operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let right: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
  /// let distance = left.turso.distanceCosine(to: right)
  /// // vector_distance_cos(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceCosine<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    V.Dimensions == Void
  {
    TursoVec.distanceCosine(self.base, to: vector)
  }

  /// Returns Euclidean distance to a matching numeric vector.
  ///
  /// Returns SQL NULL when the computation produces NaN. Exclude undefined scores with `.isNot(nil)`, or rank
  /// them last with `.ifnull(Double.greatestFiniteMagnitude)`.
  ///
  /// ```swift
  /// let left = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let right = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let distance = left.turso.distanceL2(to: right)
  /// // vector_distance_l2(?, ?)
  /// ```
  public func distanceL2<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == V.Dimensions,
    Base.QueryValue.Encoding: TursoNumericVectorEncoding
  {
    TursoVec.distanceL2(self.base, to: vector)
  }

  /// Allows a runtime-sized left operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
  /// let right = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let distance = left.turso.distanceL2(to: right)
  /// // vector_distance_l2(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceL2<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == Void,
    Base.QueryValue.Encoding: TursoNumericVectorEncoding
  {
    TursoVec.distanceL2(self.base, to: vector)
  }

  /// Allows a runtime-sized right operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let right: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
  /// let distance = left.turso.distanceL2(to: right)
  /// // vector_distance_l2(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceL2<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    V.Dimensions == Void,
    Base.QueryValue.Encoding: TursoNumericVectorEncoding
  {
    TursoVec.distanceL2(self.base, to: vector)
  }

  /// Returns the negative dot product with a matching vector.
  ///
  /// Returns SQL NULL when the computation produces NaN. Exclude undefined scores with `.isNot(nil)`, or rank
  /// them last with `.ifnull(Double.greatestFiniteMagnitude)`.
  ///
  /// ```swift
  /// let left = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let right = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let distance = left.turso.distanceDot(to: right)
  /// // vector_distance_dot(?, ?)
  /// ```
  public func distanceDot<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == V.Dimensions
  {
    TursoVec.distanceDot(self.base, to: vector)
  }

  /// Allows a runtime-sized left operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
  /// let right = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let distance = left.turso.distanceDot(to: right)
  /// // vector_distance_dot(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceDot<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == Void
  {
    TursoVec.distanceDot(self.base, to: vector)
  }

  /// Allows a runtime-sized right operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let right: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
  /// let distance = left.turso.distanceDot(to: right)
  /// // vector_distance_dot(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceDot<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    V.Dimensions == Void
  {
    TursoVec.distanceDot(self.base, to: vector)
  }

  /// Returns the nonnullable negative dot product with a matching binary vector.
  ///
  /// ```swift
  /// let left = BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(
  ///   queryOutput: BinaryEmbeddingVector<3>([true, false, true])
  /// )
  /// let right = BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(
  ///   queryOutput: BinaryEmbeddingVector<3>([true, false, true])
  /// )
  /// let distance = left.turso.distanceDot(to: right)
  /// // vector_distance_dot(?, ?)
  /// ```
  public func distanceDot<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == V.Dimensions,
    Base.QueryValue.Encoding: TursoBinaryEncoding
  {
    TursoVec.distanceDot(self.base, to: vector)
  }

  /// Allows a runtime-sized left operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left: [Bool].TursoBinaryBytesRepresentation = [true, false, true]
  /// let right = BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(
  ///   queryOutput: BinaryEmbeddingVector<3>([true, false, true])
  /// )
  /// let distance = left.turso.distanceDot(to: right)
  /// // vector_distance_dot(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceDot<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == Void,
    Base.QueryValue.Encoding: TursoBinaryEncoding
  {
    TursoVec.distanceDot(self.base, to: vector)
  }

  /// Allows a runtime-sized right operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left = BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(
  ///   queryOutput: BinaryEmbeddingVector<3>([true, false, true])
  /// )
  /// let right: [Bool].TursoBinaryBytesRepresentation = [true, false, true]
  /// let distance = left.turso.distanceDot(to: right)
  /// // vector_distance_dot(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceDot<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double>
  where
    V.Encoding == Base.QueryValue.Encoding,
    V.Dimensions == Void,
    Base.QueryValue.Encoding: TursoBinaryEncoding
  {
    TursoVec.distanceDot(self.base, to: vector)
  }

  /// Returns weighted numeric Jaccard distance or binary set Jaccard distance.
  ///
  /// Returns SQL NULL when the computation produces NaN. Use `whenPresent` for nullable inputs.
  ///
  /// ```swift
  /// let left = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let right = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let distance = left.turso.distanceJaccard(to: right)
  /// // vector_distance_jaccard(?, ?)
  /// ```
  public func distanceJaccard<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == V.Dimensions
  {
    TursoVec.distanceJaccard(self.base, to: vector)
  }

  /// Allows a runtime-sized left operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
  /// let right = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let distance = left.turso.distanceJaccard(to: right)
  /// // vector_distance_jaccard(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceJaccard<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == Void
  {
    TursoVec.distanceJaccard(self.base, to: vector)
  }

  /// Allows a runtime-sized right operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left = EmbeddingVector<3>([0.2, 0.4, 0.6])
  /// let right: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
  /// let distance = left.turso.distanceJaccard(to: right)
  /// // vector_distance_jaccard(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceJaccard<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double?>
  where
    V.Encoding == Base.QueryValue.Encoding,
    V.Dimensions == Void
  {
    TursoVec.distanceJaccard(self.base, to: vector)
  }

  /// Counts differing binary components with Turso's `vector_distance_cos` specialization.
  ///
  /// ```swift
  /// let left = BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(
  ///   queryOutput: BinaryEmbeddingVector<3>([true, false, true])
  /// )
  /// let right = BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(
  ///   queryOutput: BinaryEmbeddingVector<3>([true, false, true])
  /// )
  /// let distance = left.turso.distanceHamming(to: right)
  /// // vector_distance_cos(?, ?)
  /// ```
  public func distanceHamming<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == V.Dimensions,
    Base.QueryValue.Encoding: TursoBinaryEncoding
  {
    TursoVec.distanceHamming(self.base, to: vector)
  }

  /// Allows a runtime-sized left operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left: [Bool].TursoBinaryBytesRepresentation = [true, false, true]
  /// let right = BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(
  ///   queryOutput: BinaryEmbeddingVector<3>([true, false, true])
  /// )
  /// let distance = left.turso.distanceHamming(to: right)
  /// // vector_distance_cos(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceHamming<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double>
  where
    V.Encoding == Base.QueryValue.Encoding,
    Base.QueryValue.Dimensions == Void,
    Base.QueryValue.Encoding: TursoBinaryEncoding
  {
    TursoVec.distanceHamming(self.base, to: vector)
  }

  /// Allows a runtime-sized right operand; the database checks matching dimensions.
  ///
  /// ```swift
  /// let left = BinaryEmbeddingVector<3>.TursoBinaryBytesRepresentation(
  ///   queryOutput: BinaryEmbeddingVector<3>([true, false, true])
  /// )
  /// let right: [Bool].TursoBinaryBytesRepresentation = [true, false, true]
  /// let distance = left.turso.distanceHamming(to: right)
  /// // vector_distance_cos(?, ?)
  /// ```
  @_disfavoredOverload
  public func distanceHamming<V: VectorBytesRepresentable & QueryBindable>(
    to vector: some QueryExpression<V>
  ) -> some QueryExpression<Double>
  where
    V.Encoding == Base.QueryValue.Encoding,
    V.Dimensions == Void,
    Base.QueryValue.Encoding: TursoBinaryEncoding
  {
    TursoVec.distanceHamming(self.base, to: vector)
  }
}

// MARK: - Utilities

extension TursoVecOperations {
  /// Extracts this vector as a JSON array string with `vector_extract`.
  ///
  /// ```swift
  /// let json = TursoVec.vector32("[1,2,3]").turso.extract()
  /// // vector_extract(vector32(?))
  /// ```
  public func extract() -> some QueryExpression<String> {
    TursoVec.extract(self.base)
  }

  /// Extracts dimensions from the zero-based start index through the exclusive end index.
  /// Returns a variable-size representation so the output dimension count can change.
  ///
  /// ```swift
  /// let prefix = TursoVec.vector32("[0.1,0.2,0.3]").turso.slice(from: 0, to: 2)
  /// // vector_slice(vector32(?), ?, ?)
  /// ```
  public func slice(
    from start: some QueryExpression<Int>,
    to end: some QueryExpression<Int>
  ) -> some QueryExpression<[Float].VectorBytesRepresentation>
  where Base.QueryValue.Encoding: TursoFloat32Encoding {
    TursoVec.slice(self.base, from: start, to: end)
  }

  /// Extracts dimensions from the zero-based start index through the exclusive end index.
  /// Decodes with the requested matching representation, including fixed-dimension validation.
  ///
  /// ```swift
  /// let vector = TursoVec.vector32("[0.1,0.2,0.3]")
  /// let prefix = vector.turso.slice(from: 0, to: 2, as: EmbeddingVector<2>.self)
  /// // vector_slice(vector32(?), ?, ?)
  /// ```
  public func slice<T: VectorBytesRepresentable & QueryBindable>(
    from start: some QueryExpression<Int>,
    to end: some QueryExpression<Int>,
    as result: T.Type
  ) -> some QueryExpression<T>
  where Base.QueryValue.Encoding: TursoFloat32Encoding, T.Encoding == Base.QueryValue.Encoding {
    TursoVec.slice(self.base, from: start, to: end, as: result)
  }

  /// Extracts dimensions from the zero-based start index through the exclusive end index.
  /// Returns a variable-size representation so the output dimension count can change.
  ///
  /// ```swift
  /// let prefix = TursoVec.vector64("[0.1,0.2,0.3]").turso.slice(from: 0, to: 2)
  /// // vector_slice(vector64(?), ?, ?)
  /// ```
  public func slice(
    from start: some QueryExpression<Int>,
    to end: some QueryExpression<Int>
  ) -> some QueryExpression<[Double].TursoFloat64BytesRepresentation>
  where Base.QueryValue.Encoding: TursoFloat64Encoding {
    TursoVec.slice(self.base, from: start, to: end)
  }

  /// Extracts dimensions from the zero-based start index through the exclusive end index.
  /// Decodes with the requested matching representation, including fixed-dimension validation.
  ///
  /// ```swift
  /// let vector = TursoVec.vector64("[0.1,0.2,0.3]")
  /// let prefix = vector.turso.slice(
  ///   from: 0,
  ///   to: 2,
  ///   as: EmbeddingVector64<2>.TursoFloat64BytesRepresentation.self
  /// )
  /// // vector_slice(vector64(?), ?, ?)
  /// ```
  public func slice<T: VectorBytesRepresentable & QueryBindable>(
    from start: some QueryExpression<Int>,
    to end: some QueryExpression<Int>,
    as result: T.Type
  ) -> some QueryExpression<T>
  where Base.QueryValue.Encoding: TursoFloat64Encoding, T.Encoding == Base.QueryValue.Encoding {
    TursoVec.slice(self.base, from: start, to: end, as: result)
  }

  /// Extracts dimensions from the zero-based start index through the exclusive end index.
  /// Returns a variable-size representation so the output dimension count can change.
  ///
  /// ```swift
  /// let prefix = TursoVec.vector32Sparse("[0.1,0.2,0.3]").turso.slice(from: 0, to: 2)
  /// // vector_slice(vector32_sparse(?), ?, ?)
  /// ```
  public func slice(
    from start: some QueryExpression<Int>,
    to end: some QueryExpression<Int>
  ) -> some QueryExpression<TursoSparseFloat32Vector>
  where Base.QueryValue.Encoding: TursoSparseFloat32Encoding {
    TursoVec.slice(self.base, from: start, to: end)
  }

  /// Extracts dimensions from the zero-based start index through the exclusive end index.
  /// Decodes with the requested matching representation, including fixed-dimension validation.
  ///
  /// ```swift
  /// let vector = TursoVec.vector32Sparse("[0.1,0.2,0.3]")
  /// let prefix = vector.turso.slice(from: 0, to: 2, as: FixedTursoSparseFloat32Vector<2>.self)
  /// // vector_slice(vector32_sparse(?), ?, ?)
  /// ```
  public func slice<T: VectorBytesRepresentable & QueryBindable>(
    from start: some QueryExpression<Int>,
    to end: some QueryExpression<Int>,
    as result: T.Type
  ) -> some QueryExpression<T>
  where Base.QueryValue.Encoding: TursoSparseFloat32Encoding, T.Encoding == Base.QueryValue.Encoding
  {
    TursoVec.slice(self.base, from: start, to: end, as: result)
  }
}
