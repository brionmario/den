// Ported from android/.../core/MediaText.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

/// Rust's `char` and `str` rules used by the track and subtitle rules. Shares
/// its scalar rules with [ReleaseText].
enum MediaText {
    static func isWhitespace(_ c: Unicode.Scalar) -> Bool { ReleaseText.isWhitespace(c) }

    static func isAlphanumeric(_ c: Unicode.Scalar) -> Bool { ReleaseText.isAlphanumeric(c) }

    static func isAsciiDigit(_ c: Unicode.Scalar) -> Bool { c.isAsciiDigit }

    static func isAsciiAlphanumeric(_ c: Unicode.Scalar) -> Bool { c.isAsciiDigit || c.isAsciiLetter }

    /// `char::to_lowercase`: the full mapping, so 'İ' gives two scalars.
    static func lowercase(_ c: Unicode.Scalar) -> Scalars {
        if c.value < 0x80 { return [c.value >= 0x41 && c.value <= 0x5A ? Unicode.Scalar(c.value + 32)! : c] }
        return Array(c.properties.lowercaseMapping.unicodeScalars)
    }

    /// `str::trim`.
    static func trim(_ text: Scalars) -> Scalars { ReleaseText.trim(text) }

    /// `str::trim_end` (no predicate) or `trim_end_matches(predicate)`.
    static func trimEnd(_ text: Scalars, _ predicate: (Unicode.Scalar) -> Bool = ReleaseText.isWhitespace) -> Scalars {
        ReleaseText.trimEnd(text, predicate)
    }

    static func containsWhitespace(_ text: Scalars) -> Bool { text.contains(where: isWhitespace) }

    /// `str::to_ascii_lowercase`: only A-Z change.
    static func asciiLower(_ text: Scalars) -> Scalars { ReleaseText.asciiLowercase(text) }

    /// `str::to_ascii_uppercase`: only a-z change.
    static func asciiUpper(_ text: Scalars) -> Scalars { ReleaseText.asciiUppercase(text) }

    /// `str::eq_ignore_ascii_case`.
    static func eqIgnoreAsciiCase(_ a: Scalars, _ b: Scalars) -> Bool {
        a.count == b.count && asciiLower(a) == asciiLower(b)
    }

    static func eqIgnoreAsciiCase(_ a: String, _ b: String) -> Bool { eqIgnoreAsciiCase(a.scalars, b.scalars) }

    /// `str::len`: the UTF-8 byte length.
    static func utf8Length(_ text: Scalars) -> Int {
        text.reduce(0) { sum, c in
            sum + (c.value < 0x80 ? 1 : c.value < 0x800 ? 2 : c.value < 0x10000 ? 3 : 4)
        }
    }
}
