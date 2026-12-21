// Ported from android/.../core/ReleaseText.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

/// Text as Unicode scalars. The rules work per scalar, as Rust's `char` does;
/// Swift's `String` works per grapheme and compares by canonical equivalence,
/// which would change answers (`"\r\n"` is one `Character`, `"dd\u{301}"` does
/// not start with `"dd"`).
typealias Scalars = [Unicode.Scalar]

extension String {
    var scalars: Scalars { Array(unicodeScalars) }
}

extension Array where Element == Unicode.Scalar {
    var string: String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: self)
        return String(view)
    }

    /// Scalar-for-scalar equality, not canonical equivalence.
    func equals(_ other: String) -> Bool { elementsEqual(other.unicodeScalars) }

    func hasPrefix(_ prefix: String) -> Bool { starts(with: prefix.unicodeScalars) }

    func hasSuffix(_ suffix: String) -> Bool {
        let s = suffix.scalars
        return s.count <= count && self[(count - s.count)...].elementsEqual(s)
    }

    /// The first index at or after [from] where [needle] starts.
    func indexOf(_ needle: Scalars, from: Int = 0) -> Int? {
        if needle.isEmpty { return from <= count ? from : nil }
        guard needle.count <= count else { return nil }
        var i = Swift.max(from, 0)
        while i + needle.count <= count {
            if self[i] == needle[0] && self[i..<(i + needle.count)].elementsEqual(needle) { return i }
            i += 1
        }
        return nil
    }

    func indexOf(_ needle: String, from: Int = 0) -> Int? { indexOf(needle.scalars, from: from) }

    func has(_ needle: String) -> Bool { indexOf(needle) != nil }

    func firstIndex(ofScalar c: Unicode.Scalar, from: Int = 0) -> Int? {
        var i = from
        while i < count {
            if self[i] == c { return i }
            i += 1
        }
        return nil
    }

    func lastIndex(ofScalar c: Unicode.Scalar) -> Int? { lastIndex(of: c) }

    func slice(_ from: Int, _ to: Int? = nil) -> Scalars { Array(self[from..<(to ?? count)]) }

    /// Every occurrence of [old] replaced with [new], left to right.
    func replacing(_ old: String, with new: String) -> Scalars {
        let o = old.scalars
        let n = new.scalars
        var out = Scalars()
        out.reserveCapacity(count)
        var i = 0
        while i < count {
            if let at = indexOf(o, from: i) {
                out.append(contentsOf: self[i..<at])
                out.append(contentsOf: n)
                i = at + o.count
            } else {
                out.append(contentsOf: self[i...])
                break
            }
        }
        return out
    }

    /// Kotlin's `split(vararg delimiters)`: every piece, empty ones included.
    func splitKeepingEmpty(_ isDelimiter: (Unicode.Scalar) -> Bool) -> [Scalars] {
        var pieces = [Scalars]()
        var start = 0
        for (i, c) in enumerated() where isDelimiter(c) {
            pieces.append(slice(start, i))
            start = i + 1
        }
        pieces.append(slice(start))
        return pieces
    }

    var isAsciiDigits: Bool { !isEmpty && allSatisfy { $0.isAsciiDigit } }
}

extension Unicode.Scalar {
    var isAsciiDigit: Bool { value >= 0x30 && value <= 0x39 }
    var isAsciiLetter: Bool { (value >= 0x41 && value <= 0x5A) || (value >= 0x61 && value <= 0x7A) }
    var isAsciiHexDigit: Bool { isAsciiDigit || (value >= 0x41 && value <= 0x46) || (value >= 0x61 && value <= 0x66) }
}

/// Rust `str` and `char` behaviour that the release and file rules depend on:
/// Unicode-aware alphanumerics and whitespace by scalar, `lines()` that splits
/// only on `\n`, unsigned parsing of ASCII digits only, and scalar string order.
enum ReleaseText {
    /// `char::is_alphanumeric`: the Unicode Alphabetic property or a number category (Nd, Nl, No).
    static func isAlphanumeric(_ c: Unicode.Scalar) -> Bool {
        if c.value < 0x80 { return c.isAsciiDigit || c.isAsciiLetter }
        if c.properties.isAlphabetic { return true }
        switch c.properties.generalCategory {
        case .decimalNumber, .letterNumber, .otherNumber: return true
        default: return false
        }
    }

    /// `char::is_whitespace`: the Unicode White_Space property.
    static func isWhitespace(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x09...0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: return true
        default: return false
        }
    }

    static func trim(_ s: Scalars) -> Scalars { trimEnd(trimStart(s, isWhitespace), isWhitespace) }

    static func trimStart(_ s: Scalars, _ predicate: (Unicode.Scalar) -> Bool) -> Scalars {
        var start = 0
        while start < s.count && predicate(s[start]) { start += 1 }
        return s.slice(start)
    }

    static func trimEnd(_ s: Scalars, _ predicate: (Unicode.Scalar) -> Bool = isWhitespace) -> Scalars {
        var end = s.count
        while end > 0 && predicate(s[end - 1]) { end -= 1 }
        return s.slice(0, end)
    }

    static func endsWithWhitespace(_ s: Scalars) -> Bool { s.last.map(isWhitespace) ?? false }

    /// `str::to_lowercase`: the full mapping per scalar, with Rust's final-sigma rule for `Σ`.
    static func lowercase(_ s: Scalars) -> Scalars {
        var out = Scalars()
        out.reserveCapacity(s.count)
        for (i, c) in s.enumerated() {
            if c.value < 0x80 {
                out.append(c.value >= 0x41 && c.value <= 0x5A ? Unicode.Scalar(c.value + 32)! : c)
            } else if c == "Σ" {
                out.append(isWordFinalSigma(s, i) ? "ς" : "σ")
            } else {
                out.append(contentsOf: c.properties.lowercaseMapping.unicodeScalars)
            }
        }
        return out
    }

    // Rust's `map_uppercase_sigma`: a cased letter before (skipping case-ignorable
    // ones) and none after.
    private static func isWordFinalSigma(_ s: Scalars, _ at: Int) -> Bool {
        var i = at
        var before = false
        while i > 0 {
            i -= 1
            let c = s[i]
            if !c.properties.isCaseIgnorable {
                before = c.properties.isCased
                break
            }
        }
        if !before { return false }
        i = at + 1
        while i < s.count {
            let c = s[i]
            i += 1
            if !c.properties.isCaseIgnorable { return !c.properties.isCased }
        }
        return true
    }

    /// `str::to_ascii_lowercase`: only `A`–`Z` change.
    static func asciiLowercase(_ s: Scalars) -> Scalars {
        s.map { $0.value >= 0x41 && $0.value <= 0x5A ? Unicode.Scalar($0.value + 32)! : $0 }
    }

    /// `str::to_ascii_uppercase`: only `a`–`z` change.
    static func asciiUppercase(_ s: Scalars) -> Scalars {
        s.map { $0.value >= 0x61 && $0.value <= 0x7A ? Unicode.Scalar($0.value - 32)! : $0 }
    }

    /// `s.split(|c: char| !c.is_alphanumeric())`, empty pieces included.
    static func splitWords(_ s: Scalars) -> [Scalars] { s.splitKeepingEmpty { !isAlphanumeric($0) } }

    /// [splitWords] without the empty pieces.
    static func words(_ s: Scalars) -> [Scalars] { splitWords(s).filter { !$0.isEmpty } }

    /// `str::lines`: splits on `\n`, dropping one `\r` before it; no piece after a final `\n`.
    static func lines(_ s: Scalars) -> [Scalars] {
        var lines = [Scalars]()
        var start = 0
        while start < s.count {
            guard let newline = s.firstIndex(ofScalar: "\n", from: start) else {
                lines.append(s.slice(start))
                break
            }
            let end = newline > start && s[newline - 1] == "\r" ? newline - 1 : newline
            lines.append(s.slice(start, end))
            start = newline + 1
        }
        return lines
    }

    private static let annotations: [Unicode.Scalar] = ["👤", "💾", "🌐", "⚙"]

    /// `s.split(['👤', '💾', '🌐', '⚙']).next()`: the text before any indexer annotation.
    static func beforeAnnotations(_ s: Scalars) -> Scalars {
        guard let cut = s.firstIndex(where: { annotations.contains($0) }) else { return s }
        return s.slice(0, cut)
    }

    /// `s.rsplit(['/', '\\']).next()`: the last path segment.
    static func basename(_ s: Scalars) -> Scalars {
        guard let at = s.lastIndex(where: { $0 == "/" || $0 == "\\" }) else { return s }
        return s.slice(at + 1)
    }

    /// `split_once(c)`.
    static func splitOnce(_ s: Scalars, _ c: Unicode.Scalar) -> (Scalars, Scalars)? {
        guard let i = s.firstIndex(of: c) else { return nil }
        return (s.slice(0, i), s.slice(i + 1))
    }

    /// Non-empty and only ASCII digits.
    static func isNumber(_ s: Scalars) -> Bool { s.isAsciiDigits }

    /// `u64::from_str`: an optional `+`, then ASCII digits only; nil on overflow.
    static func parseU64(_ s: Scalars) -> UInt64? {
        let digits = s.first == "+" ? s.slice(1) : s
        if !isNumber(digits) { return nil }
        var value: UInt64 = 0
        for c in digits {
            let (times, o1) = value.multipliedReportingOverflow(by: 10)
            let (sum, o2) = times.addingReportingOverflow(UInt64(c.value - 0x30))
            if o1 || o2 { return nil }
            value = sum
        }
        return value
    }

    /// `u32::from_str`, as [parseU64].
    static func parseU32(_ s: Scalars) -> Int? {
        guard let v = parseU64(s), v <= UInt64(UInt32.max) else { return nil }
        return Int(v)
    }

    /// Rust `str` order: by scalar value (UTF-8 bytes).
    static func compareCodePoints(_ a: String, _ b: String) -> Int {
        var i = a.unicodeScalars.makeIterator()
        var j = b.unicodeScalars.makeIterator()
        while true {
            switch (i.next(), j.next()) {
            case (nil, nil): return 0
            case (nil, _): return -1
            case (_, nil): return 1
            case let (x?, y?): if x != y { return x.value < y.value ? -1 : 1 }
            }
        }
    }

    /// `lo * 1000 / hi` without overflow, as Rust does it in `u128`.
    static func permille(_ lo: UInt64, _ hi: UInt64) -> Int {
        let product = lo.multipliedFullWidth(by: 1000)
        return Int(hi.dividingFullWidth(product).quotient)
    }
}
