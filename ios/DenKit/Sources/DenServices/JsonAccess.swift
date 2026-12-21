// Ported from android/app/src/main/java/com/brionmario/den/data/JsonAccess.kt at 5570daf.
import Foundation

/**
 * Provider JSON as a plain value (kotlinx's JsonElement). JSON null reads as
 * absent through the readers below, as in the Kotlin `get`.
 */
public enum JSON: Sendable, Equatable {
    case object([String: JSON])
    case array([JSON])
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case null

    /** Parses [data]; throws for anything that isn't JSON. */
    public static func parse(_ data: Data) throws -> JSON {
        let any = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        return JSON(any)
    }

    public static func parse(_ text: String) throws -> JSON {
        try parse(Data(text.utf8))
    }

    init(_ any: Any) {
        switch any {
        case let d as [String: Any]:
            self = .object(d.mapValues(JSON.init))
        case let a as [Any]:
            self = .array(a.map(JSON.init))
        case let s as String:
            self = .string(s)
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                self = .bool(n.boolValue)
            } else if CFNumberIsFloatType(n) {
                // Written with a point or exponent: Kotlin's longOrNull reads it as absent too.
                self = .double(n.doubleValue)
            } else {
                self = .int(n.int64Value)
            }
        default:
            self = .null
        }
    }

    /** The value as JSON text, like JsonElement.toString(). Numbers and booleans as written. */
    public var literal: String {
        switch self {
        case .int(let v): return String(v)
        case .double(let v): return String(v)
        case .bool(let v): return v ? "true" : "false"
        case .null: return "null"
        case .string(let s):
            let data = (try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed])) ?? Data()
            return String(decoding: data, as: UTF8.self)
        case .object, .array:
            return "<json>"
        }
    }

    public subscript(key: String) -> JSON? {
        guard case .object(let d) = self, let v = d[key] else { return nil }
        if case .null = v { return nil }
        return v
    }
}

/** Small, null-safe readers for provider JSON. A wrong type reads as absent. */
public extension Optional where Wrapped == JSON {
    subscript(key: String) -> JSON? {
        self?[key]
    }

    func obj() -> [String: JSON]? {
        if case .object(let d)? = self { return d }
        return nil
    }

    func arr() -> [JSON]? {
        if case .array(let a)? = self { return a }
        return nil
    }

    func str() -> String? {
        if case .string(let s)? = self { return s }
        return nil
    }

    func text() -> String? {
        guard let s = str()?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /** A whole number written without a point; a string or a fraction reads as absent. */
    func long() -> Int? {
        if case .int(let v)? = self { return Int(v) }
        return nil
    }

    /** Any JSON number (Kotlin's `toString().toDoubleOrNull()` on a number). */
    func double() -> Double? {
        switch self {
        case .int(let v)?: return Double(v)
        case .double(let v)?: return v
        default: return nil
        }
    }

    func bool() -> Bool? {
        if case .bool(let v)? = self { return v }
        return nil
    }

    /** An ID that may be sent as a string or a number. */
    func idString() -> String? {
        text() ?? long().map(String.init)
    }

    func strings() -> [String] {
        arr()?.compactMap { Optional($0).text() } ?? []
    }

    /** A `director`-style field: a comma-separated string or an array. */
    func names() -> [String] {
        if let s = str() {
            return s.split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return strings()
    }

    /** True for JSON `true`, the Kotlin `toString() == "true"`. */
    var isTrue: Bool { bool() == true }
}

public extension JSON {
    func obj() -> [String: JSON]? { Optional(self).obj() }
    func arr() -> [JSON]? { Optional(self).arr() }
    func str() -> String? { Optional(self).str() }
    func text() -> String? { Optional(self).text() }
    func long() -> Int? { Optional(self).long() }
    func double() -> Double? { Optional(self).double() }
    func bool() -> Bool? { Optional(self).bool() }
    func idString() -> String? { Optional(self).idString() }
    func strings() -> [String] { Optional(self).strings() }
    func names() -> [String] { Optional(self).names() }
}

/**
 * An image URL with a host and no user info, always HTTPS: the app allows no
 * cleartext traffic, so a plain `http` link is asked for over HTTPS instead.
 */
public func imageUrl(_ value: String?) -> String? {
    guard let value, !value.trimmingCharacters(in: .whitespaces).isEmpty, value.count <= 4096 else { return nil }
    guard let url = URLComponents(string: value) else { return nil }
    let scheme = url.scheme?.lowercased()
    guard scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
    return scheme == "http" ? "https" + value.dropFirst(4) : value
}

/** A 40-character hex info hash. */
public func isInfoHash(_ text: String) -> Bool {
    text.utf8.count == 40 && text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 70) || ($0 >= 97 && $0 <= 102) }
}

/** `tt` and at least seven digits, the whole text (TitleRef.IMDB). */
public func isImdbId(_ text: String) -> Bool {
    let u = Array(text.utf8)
    guard u.count >= 9, u[0] == UInt8(ascii: "t"), u[1] == UInt8(ascii: "t") else { return false }
    return u[2...].allSatisfy { $0 >= 48 && $0 <= 57 }
}
