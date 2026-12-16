import XCTest
@testable import WhisperType

final class TranscriptStoreTests: XCTestCase {
    var store: TranscriptStore!
    
    override func setUp() {
        super.setUp()
        store = TranscriptStore()
    }
    
    override func tearDown() {
        store = nil
        super.tearDown()
    }

    func testOverlapPreservesSpacesAtBothEndsOfTheComparisonWindow() {
        let left = String(repeating: "a", count: 151)
        let right = String(repeating: "b", count: 151)
        store.addTranscript(number: 0, transcript: "Before \(left) overlap")
        store.addTranscript(number: 1, transcript: "overlap \(right) after", overlap: true)
        XCTAssertEqual(store.getText(), "Before \(left) overlap \(right) after.")
    }
    
    func testGetParagraphsWithManualParagraphs() {
        store.addTranscript(number: 0, transcript: "hello")
        store.addTranscript(number: 1, transcript: "world")
        store.addTranscript(number: 2, transcript: "this is")
        store.addTranscript(number: 3, transcript: "a new paragraph")
        
        store.addParagraphAt(1)
        
        // Get paragraphs
        let paragraphs = store.getParagraphs()
        
        XCTAssertEqual(paragraphs.count, 2)
        XCTAssertEqual(paragraphs[0], "Hello world.")
        XCTAssertEqual(paragraphs[1], "This is a new paragraph.")
    }
}
