import Foundation

/// Parsed 3D LUT data in the order Metal expects: red varies fastest, then
/// green, then blue. `.cube` files already use that order, so entries copy
/// straight into the texture layout without an index shuffle.
final class LUTTable: Sendable {
    let id = UUID()
    let size: Int
    let rgba: [Float]

    init(size: Int, entries: [Double]) {
        self.size = size
        var rgba = [Float](repeating: 1, count: size * size * size * 4)
        for blue in 0..<size {
            for green in 0..<size {
                for red in 0..<size {
                    let source = ((blue * size + green) * size + red) * 3
                    let destination = ((blue * size + green) * size + red) * 4
                    rgba[destination] = Float(entries[source])
                    rgba[destination + 1] = Float(entries[source + 1])
                    rgba[destination + 2] = Float(entries[source + 2])
                }
            }
        }
        self.rgba = rgba
    }
}

enum LUTError: Error, Equatable, CustomStringConvertible {
    case unreadable(String)
    case fileTooLarge
    case missingSize
    case invalidSize(Int)
    case sizeMismatch(expected: Int, actual: Int)
    case unsupportedDomain
    case malformedLine(Int)
    case invalidEntry(Int)
    case wrongEntryCount(expected: Int, actual: Int)

    var description: String {
        switch self {
        case let .unreadable(path):
            "cannot read LUT \(path)"
        case .fileTooLarge:
            "LUT file is too large"
        case .missingSize:
            "LUT_3D_SIZE is missing"
        case let .invalidSize(size):
            "LUT size \(size) is outside 2...64"
        case let .sizeMismatch(expected, actual):
            "LUT size is \(actual), expected \(expected)"
        case .unsupportedDomain:
            "only the 0...1 LUT domain is supported"
        case let .malformedLine(line):
            "malformed LUT line \(line)"
        case let .invalidEntry(index):
            "LUT entry \(index) is outside 0...1"
        case let .wrongEntryCount(expected, actual):
            "LUT has \(actual) values, expected \(expected)"
        }
    }
}

enum LUTLoader {
    /// A 64³ float LUT is about 4 MB on disk; anything much larger is not a
    /// practical grading table and is refused before parsing.
    static let maximumFileSize = 8 * 1024 * 1024

    static func load(path: String, expectedGridSize: Int) throws -> LUTTable {
        let url = URL(fileURLWithPath: path)
        guard
            let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
            let size = values.fileSize,
            size > 0
        else {
            throw LUTError.unreadable(path)
        }
        guard size <= maximumFileSize else {
            throw LUTError.fileTooLarge
        }
        guard
            let data = try? Data(contentsOf: url, options: .mappedIfSafe),
            data.count <= maximumFileSize,
            let text = String(data: data, encoding: .utf8)
        else {
            throw LUTError.unreadable(path)
        }
        return try parse(text, expectedGridSize: expectedGridSize)
    }

    static func parse(_ text: String, expectedGridSize: Int) throws -> LUTTable {
        var size: Int?
        var entries: [Double] = []
        entries.reserveCapacity(
            expectedGridSize * expectedGridSize * expectedGridSize * 3
        )
        var lineNumber = 0
        for rawLine in text.split(whereSeparator: \.isNewline) {
            lineNumber += 1
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("TITLE") {
                continue
            }
            if line.hasPrefix("LUT_3D_SIZE") {
                size = try parseSize(line, lineNumber: lineNumber)
                continue
            }
            if line.hasPrefix("DOMAIN_MIN") || line.hasPrefix("DOMAIN_MAX") {
                try validateDomain(line, lineNumber: lineNumber)
                continue
            }
            let values = try parseTriple(line, lineNumber: lineNumber)
            guard values.allSatisfy({ (0...1).contains($0) }) else {
                throw LUTError.invalidEntry(entries.count / 3)
            }
            entries.append(contentsOf: values)
        }

        guard let size else {
            throw LUTError.missingSize
        }
        guard size == expectedGridSize else {
            throw LUTError.sizeMismatch(expected: expectedGridSize, actual: size)
        }
        let expectedCount = size * size * size * 3
        guard entries.count == expectedCount else {
            throw LUTError.wrongEntryCount(
                expected: expectedCount,
                actual: entries.count
            )
        }
        return LUTTable(size: size, entries: entries)
    }

    private static func parseSize(
        _ line: String,
        lineNumber: Int
    ) throws -> Int {
        let parts = line.split(whereSeparator: \.isWhitespace)
        guard parts.count == 2, let size = Int(parts[1]) else {
            throw LUTError.malformedLine(lineNumber)
        }
        guard (2...64).contains(size) else {
            throw LUTError.invalidSize(size)
        }
        return size
    }

    private static func validateDomain(
        _ line: String,
        lineNumber: Int
    ) throws {
        // Drop the keyword itself; both DOMAIN_* keywords are 10 characters,
        // but finding the first space keeps this immune to future headers.
        let body = String(line.drop { !$0.isWhitespace })
        let values = try parseTriple(body, lineNumber: lineNumber)
        let expected: [Double] = line.hasPrefix("DOMAIN_MIN")
            ? [0, 0, 0]
            : [1, 1, 1]
        guard values == expected else {
            throw LUTError.unsupportedDomain
        }
    }

    private static func parseTriple(
        _ line: String,
        lineNumber: Int
    ) throws -> [Double] {
        let parts = line.split(whereSeparator: \.isWhitespace)
        guard parts.count == 3 else {
            throw LUTError.malformedLine(lineNumber)
        }
        let values = parts.compactMap { Double($0) }
        guard values.count == 3, values.allSatisfy(\.isFinite) else {
            throw LUTError.malformedLine(lineNumber)
        }
        return values
    }
}
