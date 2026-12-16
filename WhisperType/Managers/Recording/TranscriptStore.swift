import Foundation

/// Only hard splits and older AAC recordings have overlapping audio.
final class TranscriptStore {
    private var blocks: [Int: (text: String, overlap: Bool)] = [:]
    private var breaks: Set<Int> = []

    func addTranscript(number: Int, transcript: String, overlap: Bool = false) {
        blocks[number] = (transcript.trimmingCharacters(in: .whitespacesAndNewlines), overlap)
    }

    func addParagraphAt(_ index: Int) { breaks.insert(index) }

    func getParagraphs() -> [String] {
        var paragraphs: [String] = []
        var current = ""
        for (index, block) in blocks.sorted(by: { $0.key < $1.key }) {
            if current.isEmpty {
                current = block.text
            } else if !block.text.isEmpty {
                if block.overlap {
                    // Bound the expensive fuzzy comparison to the seam.
                    // merge trims its inputs. Keep spaces on the outer edges
                    // of the comparison window with the untouched text.
                    let end = current.suffix(160).drop(while: \.isWhitespace)
                    var start = block.text.prefix(160)
                    while start.last?.isWhitespace == true { start = start.dropLast() }
                    current = current[..<end.startIndex]
                        + merge(leftString: String(end), rightString: String(start))
                        + block.text[start.endIndex...]
                } else {
                    current += " " + block.text
                }
            }
            if breaks.contains(index), !current.isEmpty {
                paragraphs.append(current)
                current = ""
            }
        }
        if !current.isEmpty { paragraphs.append(current) }
        return paragraphs.map { text in
            var result = text.prefix(1).uppercased() + text.dropFirst()
            if let last = result.last, !last.isPunctuation { result += "." }
            return result
        }
    }

    func getText() -> String { getParagraphs().joined(separator: "\n\n") }
}
