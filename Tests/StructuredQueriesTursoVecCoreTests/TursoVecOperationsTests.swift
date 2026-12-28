import CustomDump
import StructuredQueriesSQLite
import StructuredQueriesSQLiteVecCore
import StructuredQueriesTursoVecCore
import Testing

// NB: Both vector modules are imported deliberately. Drivers such as SQLite Orbit export them
// together, so the namespace must resolve alongside SQLiteVec's expression methods.
@Suite
struct `TursoVecOperations tests` {
  @Test
  func `Selects And Orders By Distances To A Column`() {
    let vector: [Float].VectorBytesRepresentation = [0.2, 0.4, 0.6]
    let query =
      Document
      .where { $0.embedding.turso.distanceCosine(to: vector).isNot(nil) }
      .order { $0.embedding.turso.distanceCosine(to: vector).asc() }
      .limit(5)
      .select { ($0.content, $0.embedding.turso.distanceL2(to: TursoVec.vector32("[1,2,3]"))) }
    let prepared = query.query.prepare { "?\($0)" }
    expectNoDifference(
      prepared.sql,
      """
      SELECT "documents"."content", vector_distance_l2("documents"."embedding", vector32(?1))
      FROM "documents"
      WHERE ((vector_distance_cos("documents"."embedding", ?2)) IS NOT (NULL))
      ORDER BY vector_distance_cos("documents"."embedding", ?3) ASC
      LIMIT ?4
      """
    )
    expectNoDifference(
      prepared.bindings,
      [.text("[1,2,3]"), vector.queryBinding, vector.queryBinding, .int(5)]
    )
  }

  @Test
  func `Resolves Each Engine When Both Modules Are Imported`() {
    let vector: [Float].VectorBytesRepresentation = [1, 2, 3]
    let query = Document.select {
      (
        $0.embedding.distanceCosine(to: vector),
        $0.embedding.turso.distanceCosine(to: vector),
        $0.embedding.distanceL2(to: vector),
        $0.embedding.turso.distanceL2(to: vector)
      )
    }
    expectNoDifference(
      query.query.prepare { "?\($0)" }.sql,
      """
      SELECT vec_distance_cosine("documents"."embedding", ?1), vector_distance_cos("documents"."embedding", ?2), vec_distance_l2("documents"."embedding", ?3), vector_distance_l2("documents"."embedding", ?4)
      FROM "documents"
      """
    )
  }

  @Test
  func `Distances Match Their TursoVec Counterparts In Every Encoding`() throws {
    let float: [Float].VectorBytesRepresentation = [1, 2]
    let double: [Double].TursoFloat64BytesRepresentation = [1, 2]
    let quantized = try TursoQuantized8Vector(quantizing: [1, 2])
    let sparse = try TursoSparseFloat32Vector(compressing: [0, 2])
    let bits: [Bool].TursoBinaryBytesRepresentation = [true, false]
    expectNumericDistancesMatch(float)
    expectNumericDistancesMatch(double)
    expectNumericDistancesMatch(quantized)
    expectNumericDistancesMatch(sparse)
    expectSameSQL(bits.turso.distanceCosine(to: bits), TursoVec.distanceCosine(bits, to: bits))
    expectSameSQL(bits.turso.distanceDot(to: bits), TursoVec.distanceDot(bits, to: bits))
    expectSameSQL(bits.turso.distanceJaccard(to: bits), TursoVec.distanceJaccard(bits, to: bits))
    expectSameSQL(bits.turso.distanceHamming(to: bits), TursoVec.distanceHamming(bits, to: bits))
  }

  @Test
  func `Distances Preserve TursoVec Nullability`() throws {
    let float: [Float].VectorBytesRepresentation = [1, 2]
    let quantized = try TursoQuantized8Vector(quantizing: [1, 2])
    let bits: [Bool].TursoBinaryBytesRepresentation = [true, false]
    requireNullable(float.turso.distanceCosine(to: float))
    requireNullable(float.turso.distanceL2(to: float))
    requireNullable(float.turso.distanceDot(to: float))
    requireNullable(float.turso.distanceJaccard(to: float))
    requireNullable(quantized.turso.distanceL2(to: quantized))
    requireNullable(quantized.turso.distanceDot(to: quantized))
    requireNullable(bits.turso.distanceCosine(to: bits))
    requireNullable(bits.turso.distanceJaccard(to: bits))
    requireNonnullable(bits.turso.distanceDot(to: bits))
    requireNonnullable(bits.turso.distanceHamming(to: bits))
  }

  @Test
  func `Nullable Columns Use The Namespace Inside WhenPresent`() {
    let vector: [Float].VectorBytesRepresentation = [1, 2]
    let column = SQLQueryExpression<[Float].VectorBytesRepresentation?>("embedding")
    let distance = column.whenPresent { $0.turso.distanceL2(to: vector) }
    requireNullable(distance)
    expectNoDifference(
      distance.queryFragment.prepare { "?\($0)" }.sql,
      "CASE WHEN (embedding) IS NULL THEN NULL ELSE vector_distance_l2(embedding, ?1) END"
    )
  }

  @Test
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Distances Accept Fixed And Runtime Sized Operands`() {
    let fixed = EmbeddingVector<2>([1, 2])
    let runtime: [Float].VectorBytesRepresentation = [3, 4]
    let fixedBits = BinaryEmbeddingVector<2>
      .TursoBinaryBytesRepresentation(
        queryOutput: BinaryEmbeddingVector<2>([true, false])
      )
    let runtimeBits: [Bool].TursoBinaryBytesRepresentation = [false, true]
    let distances = [
      fixed.turso.distanceCosine(to: fixed).queryFragment,
      fixed.turso.distanceCosine(to: runtime).queryFragment,
      runtime.turso.distanceCosine(to: fixed).queryFragment,
      fixed.turso.distanceL2(to: fixed).queryFragment,
      fixed.turso.distanceL2(to: runtime).queryFragment,
      runtime.turso.distanceL2(to: fixed).queryFragment,
      fixed.turso.distanceDot(to: fixed).queryFragment,
      fixed.turso.distanceDot(to: runtime).queryFragment,
      runtime.turso.distanceDot(to: fixed).queryFragment,
      fixed.turso.distanceJaccard(to: fixed).queryFragment,
      fixed.turso.distanceJaccard(to: runtime).queryFragment,
      runtime.turso.distanceJaccard(to: fixed).queryFragment,
      fixedBits.turso.distanceHamming(to: fixedBits).queryFragment,
      fixedBits.turso.distanceHamming(to: runtimeBits).queryFragment,
      runtimeBits.turso.distanceHamming(to: fixedBits).queryFragment
    ]
    expectNoDifference(
      distances.map { $0.prepare { "?\($0)" }.sql },
      [
        "vector_distance_cos", "vector_distance_l2", "vector_distance_dot",
        "vector_distance_jaccard", "vector_distance_cos"
      ]
      .flatMap { Array(repeating: "\($0)(?1, ?2)", count: 3) }
    )
    requireNonnullable(fixedBits.turso.distanceDot(to: fixedBits))
    requireNonnullable(fixedBits.turso.distanceDot(to: runtimeBits))
    requireNonnullable(runtimeBits.turso.distanceDot(to: fixedBits))
  }

  @Test
  func `Extracts And Slices Match Their TursoVec Counterparts`() throws {
    let float: [Float].VectorBytesRepresentation = [1, 2, 3]
    let double: [Double].TursoFloat64BytesRepresentation = [1, 2, 3]
    let quantized = try TursoQuantized8Vector(quantizing: [1, 2, 3])
    let sparse = try TursoSparseFloat32Vector(compressing: [0, 2, 0])
    let bits: [Bool].TursoBinaryBytesRepresentation = [true, false, true]
    expectSameSQL(float.turso.extract(), TursoVec.extract(float))
    expectSameSQL(double.turso.extract(), TursoVec.extract(double))
    expectSameSQL(quantized.turso.extract(), TursoVec.extract(quantized))
    expectSameSQL(sparse.turso.extract(), TursoVec.extract(sparse))
    expectSameSQL(bits.turso.extract(), TursoVec.extract(bits))
    expectSameSQL(float.turso.slice(from: 0, to: 2), TursoVec.slice(float, from: 0, to: 2))
    expectSameSQL(double.turso.slice(from: 0, to: 2), TursoVec.slice(double, from: 0, to: 2))
    expectSameSQL(sparse.turso.slice(from: 0, to: 2), TursoVec.slice(sparse, from: 0, to: 2))
  }

  @Test
  func `Slices Chain Into Extracts And Distances`() {
    let vector: [Float].VectorBytesRepresentation = [1, 2]
    let query = Document.select {
      (
        $0.embedding.turso.slice(from: 1, to: 3).turso.extract(),
        $0.embedding.turso.slice(from: 1, to: 3).turso.distanceDot(to: vector)
      )
    }
    let prepared = query.query.prepare { "?\($0)" }
    expectNoDifference(
      prepared.sql,
      """
      SELECT vector_extract(vector_slice("documents"."embedding", ?1, ?2)), vector_distance_dot(vector_slice("documents"."embedding", ?3, ?4), ?5)
      FROM "documents"
      """
    )
    expectNoDifference(
      prepared.bindings,
      [.int(1), .int(3), .int(1), .int(3), vector.queryBinding]
    )
  }

  @Test
  @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
  func `Slices Decode With Requested Fixed Dimensions`() throws {
    let float: [Float].VectorBytesRepresentation = [1, 2, 3]
    let double: [Double].TursoFloat64BytesRepresentation = [1, 2, 3]
    let sparse = try TursoSparseFloat32Vector(compressing: [0, 2, 0])
    let slices = [
      requireTwoDimensions(float.turso.slice(from: 0, to: 2, as: EmbeddingVector<2>.self)),
      requireTwoDimensions(
        double.turso.slice(
          from: 0,
          to: 2,
          as: EmbeddingVector64<2>.TursoFloat64BytesRepresentation.self
        )
      ),
      requireTwoDimensions(
        sparse.turso.slice(from: 0, to: 2, as: FixedTursoSparseFloat32Vector<2>.self)
      )
    ]
    expectNoDifference(
      slices.map { $0.prepare { "?\($0)" }.sql },
      Array(repeating: "vector_slice(?1, ?2, ?3)", count: 3)
    )
  }
}

@Table("documents")
private struct Document: Hashable, Sendable {
  var content: String
  @Column(as: [Float].VectorBytesRepresentation.self)
  var embedding: [Float]
}

private func expectNumericDistancesMatch<V: VectorBytesRepresentable & QueryBindable>(
  _ vector: V
) where V.QueryValue == V, V.Encoding: TursoNumericVectorEncoding {
  expectSameSQL(
    vector.turso.distanceCosine(to: vector),
    TursoVec.distanceCosine(vector, to: vector)
  )
  expectSameSQL(vector.turso.distanceL2(to: vector), TursoVec.distanceL2(vector, to: vector))
  expectSameSQL(vector.turso.distanceDot(to: vector), TursoVec.distanceDot(vector, to: vector))
  expectSameSQL(
    vector.turso.distanceJaccard(to: vector),
    TursoVec.distanceJaccard(vector, to: vector)
  )
}

private func expectSameSQL<Value>(
  _ expression: some QueryExpression<Value>,
  _ expected: some QueryExpression<Value>
) {
  let prepared = expression.queryFragment.prepare { "?\($0)" }
  let expectedPrepared = expected.queryFragment.prepare { "?\($0)" }
  expectNoDifference(prepared.sql, expectedPrepared.sql)
  expectNoDifference(prepared.bindings, expectedPrepared.bindings)
}

private func requireNullable(_ expression: some QueryExpression<Double?>) {}
private func requireNonnullable(_ expression: some QueryExpression<Double>) {}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
private func requireTwoDimensions<V: VectorBytesRepresentable>(
  _ expression: some QueryExpression<V>
) -> QueryFragment where V.Dimensions == VectorDimensions<2> {
  expression.queryFragment
}
