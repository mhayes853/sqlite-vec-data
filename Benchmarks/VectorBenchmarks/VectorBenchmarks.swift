import Benchmark
import StructuredQueriesSQLiteVecCore
import StructuredQueriesTursoVecCore
import StructuredQueriesVectorCore

let benchmarks: @Sendable () -> Void = {
  Benchmark.defaultConfiguration = Benchmark.Configuration(
    metrics: [.wallClock, .mallocCountTotal],
    scalingFactor: .kilo
  )

  do {
    try registerBenchmarks()
  } catch {
    preconditionFailure("Could not prepare vector benchmarks: \(error)")
  }
}

private func registerBenchmarks() throws {
  let values = (0..<1536).map { Float($0 % 257 - 128) / 128 }
  let bits = values.map { $0 > 0 }
  let codes = values.indices.map { Int8(truncatingIfNeeded: $0) }
  let sparseValues = values.indices.map { $0.isMultiple(of: 8) ? Float($0 + 1) : 0 }
  let sparse = try TursoSparseFloat32Vector(compressing: sparseValues)
  let duplicate = try TursoSparseFloat32Vector(vectorBytes: sparse.vectorBytes)

  try registerCodec("Float32", values)
  try registerCodec("Float64", values.map(Double.init))
  #if !(os(macOS) && arch(x86_64))
    try registerCodec("Float16", values.map(Float16.init))
  #endif
  try registerCodec("SQLiteVec Int8", [Int8].Int8BytesRepresentation(queryOutput: codes))
  try registerCodec("SQLiteVec binary", [Bool].PackedBitsRepresentation(queryOutput: bits))
  try registerCodec("Turso sparse", sparse)
  try registerCodec("Turso quantized", TursoQuantized8Vector(quantizing: values))
  // A final partial byte exercises Turso's padding and logical dimension metadata.
  try registerCodec(
    "Turso binary",
    [Bool].TursoBinaryBytesRepresentation(queryOutput: bits + [true])
  )

  Benchmark("Turso sparse compress") { benchmark in
    for _ in benchmark.scaledIterations {
      blackHole(try TursoSparseFloat32Vector(compressing: sparseValues))
    }
  }
  Benchmark("Turso sparse equality") { benchmark in
    for _ in benchmark.scaledIterations {
      blackHole(sparse == duplicate)
    }
  }
  Benchmark("Turso sparse hash") { benchmark in
    for _ in benchmark.scaledIterations {
      blackHole(sparse.hashValue)
    }
  }
  Benchmark("Turso quantize") { benchmark in
    for _ in benchmark.scaledIterations {
      blackHole(try TursoQuantized8Vector(quantizing: values))
    }
  }

  if #available(macOS 26, *) {
    let fixed = try EmbeddingVector<1536>(validating: values)
    let fixedCodes = try FixedEmbeddingVector<1536, Int8>(validating: codes)
    try registerCodec("Fixed Float32", fixed)
    try registerCodec(
      "Fixed SQLiteVec Int8",
      FixedEmbeddingVector<1536, Int8>.Int8BytesRepresentation(queryOutput: fixedCodes)
    )
    try registerCodec("Fixed Turso quantized", fixed.quantized8())
  }
}

private func registerCodec<Value: VectorBytesRepresentable>(_ name: String, _ vector: Value) throws
{
  let bytes = vector.vectorBytes
  let decoded = try Value(vectorBytes: bytes)
  precondition(decoded.vectorBytes == bytes, "\(name) failed to round-trip")

  Benchmark("\(name) encode") { benchmark in
    for _ in benchmark.scaledIterations {
      blackHole(vector.vectorBytes)
    }
  }
  Benchmark("\(name) decode") { benchmark in
    for _ in benchmark.scaledIterations {
      blackHole(try Value(vectorBytes: bytes))
    }
  }
}
