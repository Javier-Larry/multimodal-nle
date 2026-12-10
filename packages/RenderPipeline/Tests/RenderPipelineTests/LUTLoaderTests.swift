import Foundation
import Testing
@testable import RenderPipeline

private struct CubeEntry {
    let red: Double
    let green: Double
    let blue: Double
}

private func cubeText(
    size: Int,
    transform: (Int, Int, Int) -> CubeEntry
) -> String {
    var lines = ["TITLE \"test\"", "# comment", "LUT_3D_SIZE \(size)"]
    for blue in 0..<size {
        for green in 0..<size {
            for red in 0..<size {
                let value = transform(red, green, blue)
                lines.append("\(value.red) \(value.green) \(value.blue)")
            }
        }
    }
    return lines.joined(separator: "\n")
}

@Suite("LUT loader")
struct LUTLoaderTests {
    @Test("an identity cube keeps red fastest in Metal order")
    func parsesIdentity() throws {
        let text = cubeText(size: 2) { red, green, blue in
            CubeEntry(
                red: Double(red),
                green: Double(green),
                blue: Double(blue)
            )
        }
        let table = try LUTLoader.parse(text, expectedGridSize: 2)

        #expect(table.size == 2)
        #expect(table.rgba.count == 2 * 2 * 2 * 4)
        // Metal samples x=red, y=green, z=blue, so a node's offset is
        // ((blue * size + green) * size + red).
        for blue in 0..<2 {
            for green in 0..<2 {
                for red in 0..<2 {
                    let offset = ((blue * 2 + green) * 2 + red) * 4
                    #expect(table.rgba[offset] == Float(red))
                    #expect(table.rgba[offset + 1] == Float(green))
                    #expect(table.rgba[offset + 2] == Float(blue))
                    #expect(table.rgba[offset + 3] == 1)
                }
            }
        }
    }

    @Test("headers and comments are ignored")
    func ignoresHeaders() throws {
        var lines = [
            "# created by a test",
            "TITLE \"identity\"",
            "LUT_3D_SIZE 2",
            "DOMAIN_MIN 0 0 0",
            "DOMAIN_MAX 1 1 1"
        ]
        for _ in 0..<8 {
            lines.append("0 0 0")
        }
        let table = try LUTLoader.parse(lines.joined(separator: "\n"), expectedGridSize: 2)
        #expect(table.rgba[0] == 0)
    }

    @Test("missing or invalid sizes are rejected")
    func rejectsBadSize() {
        #expect(throws: LUTError.missingSize) {
            _ = try LUTLoader.parse("0 0 0", expectedGridSize: 2)
        }
        #expect(throws: LUTError.invalidSize(1)) {
            _ = try LUTLoader.parse("LUT_3D_SIZE 1", expectedGridSize: 1)
        }
        #expect(throws: LUTError.invalidSize(65)) {
            _ = try LUTLoader.parse("LUT_3D_SIZE 65", expectedGridSize: 65)
        }
        #expect(throws: LUTError.malformedLine(1)) {
            _ = try LUTLoader.parse("LUT_3D_SIZE two", expectedGridSize: 2)
        }
        #expect(
            throws: LUTError.sizeMismatch(expected: 17, actual: 2)
        ) {
            _ = try LUTLoader.parse(
                cubeText(size: 2) { red, green, blue in
                    CubeEntry(
                        red: Double(red),
                        green: Double(green),
                        blue: Double(blue)
                    )
                },
                expectedGridSize: 17
            )
        }
    }

    @Test("only the 0...1 domains are accepted")
    func rejectsDomains() {
        #expect(throws: LUTError.unsupportedDomain) {
            _ = try LUTLoader.parse(
                "LUT_3D_SIZE 2\nDOMAIN_MIN -1 -1 -1",
                expectedGridSize: 2
            )
        }
        #expect(throws: LUTError.unsupportedDomain) {
            _ = try LUTLoader.parse(
                "LUT_3D_SIZE 2\nDOMAIN_MAX 2 2 2",
                expectedGridSize: 2
            )
        }
    }

    @Test("malformed rows and out-of-range values are rejected")
    func rejectsBadEntries() {
        #expect(throws: LUTError.malformedLine(2)) {
            _ = try LUTLoader.parse("LUT_3D_SIZE 2\n0 0", expectedGridSize: 2)
        }
        #expect(throws: LUTError.malformedLine(2)) {
            _ = try LUTLoader.parse("LUT_3D_SIZE 2\n0 0 nan", expectedGridSize: 2)
        }
        #expect(throws: LUTError.invalidEntry(0)) {
            _ = try LUTLoader.parse("LUT_3D_SIZE 2\n2 0 0", expectedGridSize: 2)
        }
        #expect(
            throws: LUTError.wrongEntryCount(expected: 24, actual: 3)
        ) {
            _ = try LUTLoader.parse("LUT_3D_SIZE 2\n0 0 0", expectedGridSize: 2)
        }
    }

    @Test("loading from disk enforces the file size cap")
    func loadsFromDisk() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lut-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let good = directory.appendingPathComponent("good.cube")
        try cubeText(size: 2) { red, green, blue in
            CubeEntry(
                red: Double(red),
                green: Double(green),
                blue: Double(blue)
            )
        }
        .write(to: good, atomically: true, encoding: .utf8)
        let table = try LUTLoader.load(path: good.path, expectedGridSize: 2)
        #expect(table.size == 2)

        let missing = directory.appendingPathComponent("missing.cube")
        #expect(throws: LUTError.unreadable(missing.path)) {
            _ = try LUTLoader.load(path: missing.path, expectedGridSize: 2)
        }

        let huge = directory.appendingPathComponent("huge.cube")
        let data = Data(count: LUTLoader.maximumFileSize + 1)
        try data.write(to: huge)
        #expect(throws: LUTError.fileTooLarge) {
            _ = try LUTLoader.load(path: huge.path, expectedGridSize: 2)
        }
    }
}
