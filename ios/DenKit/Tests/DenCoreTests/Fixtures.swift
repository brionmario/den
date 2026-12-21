// Ported from android/.../test/.../core/Fixtures.kt at 5570daf.

import Compression
import Foundation
import XCTest
@testable import DenCore

/// A JSON value as the golden fixtures hold it. Numbers keep their text, so
/// u64 values survive; strings compare scalar for scalar.
indirect enum J: Equatable, CustomStringConvertible {
    case null
    case bool(Bool)
    case num(String)
    case str(String)
    case arr([J])
    case obj([(String, J)])

    static func == (a: J, b: J) -> Bool {
        switch (a, b) {
        case (.null, .null): return true
        case let (.bool(x), .bool(y)): return x == y
        case let (.num(x), .num(y)): return x == y
        case let (.str(x), .str(y)): return x.unicodeScalars.elementsEqual(y.unicodeScalars)
        case let (.arr(x), .arr(y)): return x == y
        case let (.obj(x), .obj(y)):
            // Order-insensitive, as kotlinx's JsonObject equality is.
            guard x.count == y.count else { return false }
            return x.allSatisfy { key, value in y.first(where: { $0.0 == key }).map { $0.1 == value } ?? false }
        default: return false
        }
    }

    var description: String {
        switch self {
        case .null: "null"
        case let .bool(b): "\(b)"
        case let .num(n): n
        case let .str(s): "\"" + s.unicodeScalars.map { c in
            c.value < 0x20 || c == "\"" || c == "\\" ? "\\u" + String(format: "%04x", c.value) : String(c)
        }.joined() + "\""
        case let .arr(a): "[" + a.map(\.description).joined(separator: ",") + "]"
        case let .obj(o): "{" + o.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",") + "}"
        }
    }

    // ---- reading ----

    subscript(key: String) -> J {
        if case let .obj(o) = self { return o.first(where: { $0.0 == key })?.1 ?? .null }
        return .null
    }

    var isNull: Bool { if case .null = self { true } else { false } }
    var str: String { if case let .str(s) = self { return s }; fatalError("not a string: \(self)") }
    var strOrNull: String? { isNull ? nil : str }
    var bool: Bool { if case let .bool(b) = self { return b }; fatalError("not a bool: \(self)") }
    var long: Int { if case let .num(n) = self { return Int(n)! }; fatalError("not a number: \(self)") }
    var longOrNull: Int? { isNull ? nil : long }
    /// A u32: `Int` in the Swift port.
    var uint: Int { long }
    var uintOrNull: Int? { isNull ? nil : uint }
    var ulong: UInt64 { if case let .num(n) = self { return UInt64(n)! }; fatalError("not a number: \(self)") }
    var ulongOrNull: UInt64? { isNull ? nil : ulong }
    var list: [J] { if case let .arr(a) = self { return a }; fatalError("not a list: \(self)") }

    var target: Target { Target(imdbId: self["imdbId"].str, season: self["season"].uintOrNull, episode: self["episode"].uintOrNull) }
    var episode: Episode { Episode(season: self["season"].uint, episode: self["episode"].uint) }
    var episodeOrNull: Episode? { isNull ? nil : episode }
    var seasons: [SeasonCount] { list.map { SeasonCount(season: $0["season"].uint, episodes: $0["episodes"].uint) } }
    var role: Role {
        switch str {
        case "Audio": .audio
        case "Subtitle": .subtitle
        default: fatalError("role \(str)")
        }
    }
    var track: Track {
        Track(
            id: self["id"].long, role: self["role"].role, title: self["title"].strOrNull, lang: self["lang"].strOrNull,
            codec: self["codec"].strOrNull, channels: self["channels"].uintOrNull, selected: self["selected"].bool,
            external: self["external"].bool, forced: self["forced"].bool, hearingImpaired: self["hearingImpaired"].bool,
            source: self["source"].strOrNull
        )
    }
    var subtitle: Subtitle {
        Subtitle(
            fileId: self["fileId"].ulong, language: self["language"].str, release: self["release"].str,
            fileName: self["fileName"].strOrNull, downloadCount: self["downloadCount"].ulong,
            hearingImpaired: self["hearingImpaired"].bool, foreignPartsOnly: self["foreignPartsOnly"].bool,
            aiTranslated: self["aiTranslated"].bool, machineTranslated: self["machineTranslated"].bool,
            fromTrusted: self["fromTrusted"].bool, moviehashMatch: self["moviehashMatch"].bool,
            format: self["format"].strOrNull
        )
    }
}

// ---- writing answers in the fixtures' shape ----

func j(_ value: String?) -> J { value.map(J.str) ?? .null }
func j(_ value: Bool) -> J { .bool(value) }
func j(_ value: Int?) -> J { value.map { .num(String($0)) } ?? .null }
func j(_ value: UInt64?) -> J { value.map { .num(String($0)) } ?? .null }
func j(_ value: [String]) -> J { .arr(value.map { .str($0) }) }
func j(_ value: [J]) -> J { .arr(value) }
func j(_ value: Episode?) -> J {
    guard let value else { return .null }
    return obj(("season", j(value.season)), ("episode", j(value.episode)))
}
func j(_ value: Subtitle) -> J {
    obj(
        ("fileId", j(value.fileId)), ("language", j(value.language)), ("release", j(value.release)),
        ("fileName", j(value.fileName)), ("downloadCount", j(value.downloadCount)),
        ("hearingImpaired", j(value.hearingImpaired)), ("foreignPartsOnly", j(value.foreignPartsOnly)),
        ("aiTranslated", j(value.aiTranslated)), ("machineTranslated", j(value.machineTranslated)),
        ("fromTrusted", j(value.fromTrusted)), ("moviehashMatch", j(value.moviehashMatch)),
        ("format", j(value.format))
    )
}
func obj(_ pairs: (String, J)...) -> J { .obj(pairs) }

/// Golden cases recorded from the original Rust rules (at 1206764) before it
/// was removed from the Android app: each case is an input and the answer Rust
/// gave. The Swift port must give the same answer for every one. The cases are
/// read from the Android test resources, not copied.
enum Fixtures {
    static let directory: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // DenCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // DenKit
        .deletingLastPathComponent() // ios
        .deletingLastPathComponent() // repository
        .appendingPathComponent("android/shared/src/test/resources/core")

    static func load(_ name: String) throws -> [J] {
        let url = directory.appendingPathComponent("\(name).json.gz")
        let bytes = try gunzip([UInt8](Data(contentsOf: url)))
        var parser = JSONParser(bytes: bytes)
        return try parser.parseDocument().list
    }

    /// Runs [answer] on every case and fails with the first few mismatches.
    static func check(_ name: String, file: StaticString = #filePath, line: UInt = #line, _ answer: (J) throws -> J) throws {
        let cases = try load(name)
        if cases.isEmpty { XCTFail("\(name): no cases", file: file, line: line) }
        var wrong = [String]()
        var count = 0
        for c in cases {
            let input = c["in"]
            let expected = c["out"]
            let actual: J
            do {
                actual = try answer(input)
            } catch let e as CoreException {
                actual = obj(("error", .str(e == .invalidImdbId ? "InvalidImdbId" : "InvalidInfoHash")))
            }
            if actual != expected {
                count += 1
                if wrong.count < 8 { wrong.append("in:  \(input)\nwant: \(expected)\ngot:  \(actual)") }
            }
        }
        if count > 0 {
            XCTFail("\(name): \(count) of \(cases.count) cases differ from Rust\n\n" + wrong.joined(separator: "\n\n"), file: file, line: line)
        }
    }

    struct FixtureError: Error { let message: String }

    /// Gzip (RFC 1952) with one member: the header, raw DEFLATE, then CRC and size.
    static func gunzip(_ data: [UInt8]) throws -> [UInt8] {
        guard data.count >= 18, data[0] == 0x1F, data[1] == 0x8B, data[2] == 8 else { throw FixtureError(message: "not gzip") }
        let flags = data[3]
        var at = 10
        if flags & 0x04 != 0 { at += 2 + Int(data[at]) | Int(data[at + 1]) << 8 }
        if flags & 0x08 != 0 { while data[at] != 0 { at += 1 }; at += 1 }
        if flags & 0x10 != 0 { while data[at] != 0 { at += 1 }; at += 1 }
        if flags & 0x02 != 0 { at += 2 }
        let n = data.count
        let size = Int(data[n - 4]) | Int(data[n - 3]) << 8 | Int(data[n - 2]) << 16 | Int(data[n - 1]) << 24
        var out = [UInt8](repeating: 0, count: size + 1)
        let deflated = Array(data[at..<(n - 8)])
        let written = out.withUnsafeMutableBufferPointer { dst in
            deflated.withUnsafeBufferPointer { src in
                compression_decode_buffer(dst.baseAddress!, dst.count, src.baseAddress!, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw FixtureError(message: "gzip: got \(written) bytes, expected \(size)") }
        return Array(out[0..<size])
    }
}

/// A small JSON reader that keeps numbers as text.
struct JSONParser {
    let bytes: [UInt8]
    var at = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    mutating func parseDocument() throws -> J {
        let value = try parseValue()
        skipSpace()
        guard at == bytes.count else { throw Fixtures.FixtureError(message: "trailing data at \(at)") }
        return value
    }

    private mutating func skipSpace() {
        while at < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[at]) { at += 1 }
    }

    private mutating func expect(_ literal: String) throws {
        for b in literal.utf8 {
            guard at < bytes.count, bytes[at] == b else { throw Fixtures.FixtureError(message: "expected \(literal) at \(at)") }
            at += 1
        }
    }

    private mutating func parseValue() throws -> J {
        skipSpace()
        guard at < bytes.count else { throw Fixtures.FixtureError(message: "end of input") }
        switch bytes[at] {
        case UInt8(ascii: "{"):
            at += 1
            var pairs = [(String, J)]()
            skipSpace()
            if bytes[at] == UInt8(ascii: "}") { at += 1; return .obj(pairs) }
            while true {
                skipSpace()
                let key = try parseString()
                skipSpace()
                try expect(":")
                pairs.append((key, try parseValue()))
                skipSpace()
                if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                try expect("}")
                return .obj(pairs)
            }
        case UInt8(ascii: "["):
            at += 1
            var items = [J]()
            skipSpace()
            if bytes[at] == UInt8(ascii: "]") { at += 1; return .arr(items) }
            while true {
                items.append(try parseValue())
                skipSpace()
                if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                try expect("]")
                return .arr(items)
            }
        case UInt8(ascii: "\""):
            return .str(try parseString())
        case UInt8(ascii: "t"):
            try expect("true")
            return .bool(true)
        case UInt8(ascii: "f"):
            try expect("false")
            return .bool(false)
        case UInt8(ascii: "n"):
            try expect("null")
            return .null
        default:
            let start = at
            while at < bytes.count, "-+.eE0123456789".utf8.contains(bytes[at]) { at += 1 }
            guard at > start else { throw Fixtures.FixtureError(message: "bad value at \(at)") }
            return .num(String(decoding: bytes[start..<at], as: UTF8.self))
        }
    }

    private mutating func hex4() throws -> UInt32 {
        guard at + 4 <= bytes.count, let v = UInt32(String(decoding: bytes[at..<(at + 4)], as: UTF8.self), radix: 16) else {
            throw Fixtures.FixtureError(message: "bad \\u escape at \(at)")
        }
        at += 4
        return v
    }

    private mutating func parseString() throws -> String {
        try expect("\"")
        var view = String.UnicodeScalarView()
        var run = [UInt8]()
        func flush() {
            if !run.isEmpty {
                view.append(contentsOf: String(decoding: run, as: UTF8.self).unicodeScalars)
                run.removeAll(keepingCapacity: true)
            }
        }
        while true {
            guard at < bytes.count else { throw Fixtures.FixtureError(message: "unterminated string") }
            let b = bytes[at]
            at += 1
            if b == UInt8(ascii: "\"") { break }
            if b != UInt8(ascii: "\\") {
                run.append(b)
                continue
            }
            flush()
            let e = bytes[at]
            at += 1
            switch e {
            case UInt8(ascii: "n"): view.append("\n")
            case UInt8(ascii: "t"): view.append("\t")
            case UInt8(ascii: "r"): view.append("\r")
            case UInt8(ascii: "b"): view.append("\u{8}")
            case UInt8(ascii: "f"): view.append("\u{C}")
            case UInt8(ascii: "u"):
                var v = try hex4()
                if (0xD800...0xDBFF).contains(v), at + 6 <= bytes.count, bytes[at] == UInt8(ascii: "\\"), bytes[at + 1] == UInt8(ascii: "u") {
                    at += 2
                    let low = try hex4()
                    v = 0x10000 + ((v - 0xD800) << 10) + (low - 0xDC00)
                }
                view.append(Unicode.Scalar(v) ?? "\u{FFFD}")
            default: view.append(Unicode.Scalar(e))
            }
        }
        flush()
        return String(view)
    }
}
