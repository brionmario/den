// Ported from android/.../core/SubtitleLanguages.kt at 5570daf.
// Ported from Kinema (Apache-2.0); see NOTICE.

import Foundation

// The user's ordered subtitle language preference.
//
// Codes are ISO 639-1, lowercase. Input may use three-letter aliases (`eng`,
// `fre`/`fra`), any case, or a region tag (`pt-BR`, which keeps the base
// language). Unknown codes are rejected rather than guessed.

/// Languages offered for selection, in display order: ISO 639-1 code and its
/// three-letter aliases (bibliographic and terminology forms).
let SUBTITLE_LANGUAGES: [(String, [String])] = [
    ("en", ["eng"]),
    ("es", ["spa"]),
    ("fr", ["fre", "fra"]),
    ("de", ["ger", "deu"]),
    ("it", ["ita"]),
    ("pt", ["por"]),
    ("nl", ["dut", "nld"]),
    ("sv", ["swe"]),
    ("no", ["nor"]),
    ("da", ["dan"]),
    ("fi", ["fin"]),
    ("is", ["ice", "isl"]),
    ("pl", ["pol"]),
    ("cs", ["cze", "ces"]),
    ("sk", ["slo", "slk"]),
    ("sl", ["slv"]),
    ("hr", ["hrv"]),
    ("sr", ["srp"]),
    ("bs", ["bos"]),
    ("bg", ["bul"]),
    ("ro", ["rum", "ron"]),
    ("hu", ["hun"]),
    ("el", ["gre", "ell"]),
    ("tr", ["tur"]),
    ("ru", ["rus"]),
    ("uk", ["ukr"]),
    ("lt", ["lit"]),
    ("lv", ["lav"]),
    ("et", ["est"]),
    ("sq", ["alb", "sqi"]),
    ("ca", ["cat"]),
    ("eu", ["baq", "eus"]),
    ("gl", ["glg"]),
    ("ar", ["ara"]),
    ("he", ["heb"]),
    ("fa", ["per", "fas"]),
    ("hi", ["hin"]),
    ("bn", ["ben"]),
    ("ta", ["tam"]),
    ("te", ["tel"]),
    ("ml", ["mal"]),
    ("kn", ["kan"]),
    ("mr", ["mar"]),
    ("gu", ["guj"]),
    ("pa", ["pan"]),
    ("ur", ["urd"]),
    ("ne", ["nep"]),
    ("si", ["sin"]),
    ("zh", ["chi", "zho"]),
    ("ja", ["jpn"]),
    ("ko", ["kor"]),
    ("th", ["tha"]),
    ("vi", ["vie"]),
    ("id", ["ind"]),
    ("ms", ["may", "msa"]),
    ("tl", ["fil", "tgl"]),
    ("sw", ["swa"]),
    ("af", ["afr"]),
]

/// Canonical ISO 639-1 code for [input], or nil when it is not a known language.
func normalizeLanguageCode(_ input: String) -> String? {
    let base = MediaText.asciiLower(MediaText.trim(input.scalars).splitKeepingEmpty { $0 == "-" || $0 == "_" }[0])
    return SUBTITLE_LANGUAGES.first { code, aliases in base.equals(code) || aliases.contains { base.equals($0) } }?.0
}

/// Readable English name for a code ("English"); the capitalized code if unnamed.
func languageDisplayName(_ code: String) -> String {
    languageNameOf(code) ?? MediaText.asciiUpper(code.scalars).string
}

/// A checked subtitle language list, or why it was rejected.
enum SubtitleLanguages: Sendable, Hashable {
    /// Validated, deduplicated, ordered, nonempty; first is most wanted.
    case valid([String])
    case rejectedEmpty
    case rejectedUnknown

    static let DEFAULT: SubtitleLanguages = .valid(["en"])

    /// The codes of a valid list; nil when rejected.
    var codes: [String]? {
        if case let .valid(codes) = self { return codes }
        return nil
    }

    /// Normalizes each entry, drops later duplicates and keeps the order.
    static func of(_ codes: some Sequence<String>) -> SubtitleLanguages {
        var list = [String]()
        for input in codes {
            guard let code = normalizeLanguageCode(input) else { return .rejectedUnknown }
            if !list.contains(code) { list.append(code) }
        }
        return list.isEmpty ? .rejectedEmpty : .valid(list)
    }
}
