import Foundation
import Testing
@testable import ChatCore

struct FirstLinesTests {
    private func lines(_ data: Data) throws -> [String]? {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect((FirstLines.picture(of: file) != nil) == (FirstLines.read(file) != nil))
        return FirstLines.read(file)
    }

    @Test func aLargeFileIsReadOnlyAtItsStart() throws {
        let lines = try #require(try lines(Data(String(repeating: "let coin = \"xu bạc\"\r\n", count: 50_000).utf8)))
        #expect(lines.count == 12 && lines.allSatisfy { $0 == "let coin = \"xu bạc\"" })
    }

    @Test func oneEndlessLineIsCut() throws {
        #expect(try lines(Data(String(repeating: "đ", count: 100_000).utf8))?.map(\.count) == [120])
    }

    @Test func whatIsNoTextHasNoPreview() throws { #expect(try lines(Data([0x50, 0x4B, 0, 0, 1])) == nil) }
}
