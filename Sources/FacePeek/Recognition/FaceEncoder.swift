import CoreML
import Foundation

/// 128 numbers describing a face, scaled to length 1.
struct Embedding: Equatable, Sendable {
    let values: [Float]

    init(_ raw: [Float]) {
        let length = raw.reduce(0) { $0 + $1 * $1 }.squareRoot()
        values = length > 0 ? raw.map { $0 / length } : raw
    }

    /// Cosine similarity: 1 = same direction, around 0 = unrelated faces.
    func similarity(to other: Embedding) -> Double {
        Double(zip(values, other.values).reduce(Float(0)) { $0 + $1.0 * $1.1 })
    }

    static func average(_ items: [Embedding]) -> Embedding? {
        guard let first = items.first else { return nil }
        var sum = [Float](repeating: 0, count: first.values.count)
        for item in items { for i in sum.indices { sum[i] += item.values[i] } }
        return Embedding(sum)
    }
}

/// Runs the SFace model on a straightened 112x112 face.
final class FaceEncoder {
    enum EncoderError: Error { case modelMissing, badOutput }
    private let model: MLModel

    init(modelURL: URL) throws {
        let configuration = MLModelConfiguration()
        // Small enough for the CPU, which avoids keeping GPU memory around.
        configuration.computeUnits = .cpuOnly
        model = try MLModel(contentsOf: modelURL, configuration: configuration)
    }

    static func bundled() throws -> FaceEncoder {
        guard let url = Bundle.main.url(forResource: "SFace", withExtension: "mlmodelc") else { throw EncoderError.modelMissing }
        return try FaceEncoder(modelURL: url)
    }

    func embedding(for alignedFace: CVPixelBuffer) throws -> Embedding {
        let input = try MLDictionaryFeatureProvider(dictionary: ["face": MLFeatureValue(pixelBuffer: alignedFace)])
        guard let output = try model.prediction(from: input).featureValue(for: "embedding")?.multiArrayValue,
              output.count == 128 else { throw EncoderError.badOutput }
        return Embedding((0..<output.count).map { output[$0].floatValue })
    }
}
