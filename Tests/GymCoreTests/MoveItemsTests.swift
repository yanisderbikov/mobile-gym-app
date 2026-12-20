import XCTest
@testable import GymCore
#if canImport(SwiftUI)
import SwiftUI
#endif

/// `Array.moveItems(fromOffsets:toOffset:)` drives drag-and-drop of workout and exercise cards.
/// It must behave exactly like SwiftUI's `move(fromOffsets:toOffset:)`, which `onMove` reports offsets for.
final class MoveItemsTests: XCTestCase {
    private let letters = ["a", "b", "c", "d", "e"]

    private func moved(_ array: [String], _ source: [Int], to destination: Int) -> [String] {
        var copy = array
        copy.moveItems(fromOffsets: IndexSet(source), toOffset: destination)
        return copy
    }

    /// Independent model: the moved items are inserted before the element that sat at `destination`.
    private func reference(_ array: [String], _ source: [Int], to destination: Int) -> [String] {
        let valid = Set(source.filter { array.indices.contains($0) })
        guard !valid.isEmpty else { return array }
        let clamped = min(max(destination, 0), array.count)
        var before: [String] = []
        var moving: [String] = []
        var after: [String] = []
        for (index, element) in array.enumerated() {
            if valid.contains(index) {
                moving.append(element)
            } else if index < clamped {
                before.append(element)
            } else {
                after.append(element)
            }
        }
        return before + moving + after
    }

    // MARK: - One item

    func testMovingOneItemDown() {
        XCTAssertEqual(moved(letters, [0], to: 2), ["b", "a", "c", "d", "e"])
        XCTAssertEqual(moved(letters, [0], to: 3), ["b", "c", "a", "d", "e"])
        XCTAssertEqual(moved(letters, [1], to: 4), ["a", "c", "d", "b", "e"])
        XCTAssertEqual(moved(letters, [0], to: 5), ["b", "c", "d", "e", "a"], "Dropped after the last card")
        XCTAssertEqual(moved(letters, [3], to: 5), ["a", "b", "c", "e", "d"])
    }

    func testMovingOneItemUp() {
        XCTAssertEqual(moved(letters, [3], to: 0), ["d", "a", "b", "c", "e"])
        XCTAssertEqual(moved(letters, [4], to: 1), ["a", "e", "b", "c", "d"])
        XCTAssertEqual(moved(letters, [2], to: 1), ["a", "c", "b", "d", "e"])
        XCTAssertEqual(moved(letters, [4], to: 0), ["e", "a", "b", "c", "d"])
    }

    func testDroppingAnItemOnItsOwnPlaceChangesNothing() {
        for index in letters.indices {
            XCTAssertEqual(moved(letters, [index], to: index), letters, "before itself, index \(index)")
            XCTAssertEqual(moved(letters, [index], to: index + 1), letters, "after itself, index \(index)")
        }
    }

    func testSwappingNeighbours() {
        XCTAssertEqual(moved(["a", "b"], [0], to: 2), ["b", "a"])
        XCTAssertEqual(moved(["a", "b"], [1], to: 0), ["b", "a"])
    }

    // MARK: - Several items

    func testMovingSeveralItemsKeepsTheirRelativeOrder() {
        XCTAssertEqual(moved(letters, [0, 2], to: 5), ["b", "d", "e", "a", "c"])
        XCTAssertEqual(moved(letters, [1, 3], to: 2), ["a", "b", "d", "c", "e"])
        XCTAssertEqual(moved(letters, [3, 4], to: 0), ["d", "e", "a", "b", "c"])
        XCTAssertEqual(moved(letters, [0, 4], to: 2), ["b", "a", "e", "c", "d"])
        XCTAssertEqual(moved(letters, [1, 2, 3], to: 0), ["b", "c", "d", "a", "e"])
        XCTAssertEqual(moved(letters, [0, 1], to: 4), ["c", "d", "a", "b", "e"])
    }

    func testMovingABlockOntoItselfChangesNothing() {
        XCTAssertEqual(moved(letters, [0, 1, 2], to: 2), letters)
        XCTAssertEqual(moved(letters, [1, 2], to: 1), letters)
        XCTAssertEqual(moved(letters, [1, 2], to: 3), letters)
        XCTAssertEqual(moved(letters, [0, 1, 2, 3, 4], to: 0), letters)
        XCTAssertEqual(moved(letters, [0, 1, 2, 3, 4], to: 5), letters)
        XCTAssertEqual(moved(letters, [0, 1, 2, 3, 4], to: 3), letters)
    }

    // MARK: - Out-of-range input

    func testOutOfRangeSourceOffsetsAreIgnored() {
        XCTAssertEqual(moved(letters, [7], to: 0), letters)
        XCTAssertEqual(moved(letters, [5], to: 0), letters, "count is not a valid source offset")
        XCTAssertEqual(moved(letters, [1, 9], to: 0), ["b", "a", "c", "d", "e"], "The valid offset still moves")
        XCTAssertEqual(moved(letters, [], to: 3), letters)
    }

    func testOutOfRangeDestinationIsClamped() {
        XCTAssertEqual(moved(letters, [0], to: 99), ["b", "c", "d", "e", "a"])
        XCTAssertEqual(moved(letters, [2], to: -3), ["c", "a", "b", "d", "e"])
        XCTAssertEqual(moved(letters, [1, 3], to: Int.max), ["a", "c", "e", "b", "d"])
        XCTAssertEqual(moved(letters, [1, 3], to: Int.min), ["b", "d", "a", "c", "e"])
    }

    func testEmptyAndSingleElementArrays() {
        XCTAssertEqual(moved([], [0], to: 0), [])
        XCTAssertEqual(moved([], [], to: 5), [])
        XCTAssertEqual(moved(["a"], [0], to: 0), ["a"])
        XCTAssertEqual(moved(["a"], [0], to: 1), ["a"])
        XCTAssertEqual(moved(["a"], [0], to: 10), ["a"])
        XCTAssertEqual(moved(["a"], [3], to: 0), ["a"])
    }

    // MARK: - Every case of small arrays

    func testEveryMoveOfSmallArraysMatchesTheModel() {
        for count in 0...5 {
            let array = Array(letters.prefix(count))
            // Every subset of offsets (plus one out-of-range offset) to every destination around the array.
            for mask in 0..<(1 << (count + 1)) {
                let source = (0...count).filter { mask & (1 << $0) != 0 }
                for destination in -1...(count + 1) {
                    let result = moved(array, source, to: destination)
                    XCTAssertEqual(result, reference(array, source, to: destination), "\(array) move \(source) to \(destination)")
                    XCTAssertEqual(result.sorted(), array.sorted(), "Nothing is lost or duplicated: \(array) move \(source) to \(destination)")
                }
            }
        }
    }

    func testItemsWithEqualValuesMoveByPosition() {
        var sets = [spec(50, 10), spec(50, 10), spec(60, 8)]
        sets.moveItems(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(sets, [spec(60, 8), spec(50, 10), spec(50, 10)])
    }

    #if canImport(SwiftUI)
    /// `onMove` hands over the offsets SwiftUI computed, so the Foundation-only copy must give the same result
    /// as the original for every valid input.
    func testMatchesSwiftUIMoveForEveryValidInput() {
        for count in 1...5 {
            let array = Array(letters.prefix(count))
            for mask in 1..<(1 << count) {
                let source = (0..<count).filter { mask & (1 << $0) != 0 }
                for destination in 0...count {
                    var expected = array
                    expected.move(fromOffsets: IndexSet(source), toOffset: destination)
                    XCTAssertEqual(moved(array, source, to: destination), expected, "\(array) move \(source) to \(destination)")
                }
            }
        }
    }
    #endif
}
