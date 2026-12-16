/// A stream's tap buffers rarely end on a VAD frame boundary. Carry the
/// remaining samples into the next call, never across microphone restarts.
struct SampleChunker {
    private let chunkSize: Int
    private var remainder: [Float] = []

    init(chunkSize: Int) {
        precondition(chunkSize > 0)
        self.chunkSize = chunkSize
    }

    mutating func process(samples: [Float]) -> [[Float]] {
        remainder += samples
        let fullLength = remainder.count / chunkSize * chunkSize
        let frames = stride(from: 0, to: fullLength, by: chunkSize).map {
            Array(remainder[$0..<($0 + chunkSize)])
        }
        remainder.removeFirst(fullLength)
        return frames
    }
}
