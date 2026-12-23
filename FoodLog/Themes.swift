import Foundation

/// The looks to pick from in Settings. Standard is iOS's own colors with a highlight color to choose; the others bring
/// all their colors, for light and for dark, a font, and their own way to draw rings and bars. No UI in here, so the check can read it.
nonisolated enum Theme: String, CaseIterable, Sendable {
    case standard, clementine, olive, fig, espresso, salt
    case citrus, smoothie, enamel, scale        // these draw the day as something else

    var name: String {
        switch self {
        case .salt: "Salt & Pepper"
        case .scale: "Kitchen Scale"
        default: rawValue.capitalized
        }
    }

    /// The font, or nil for the system's. Two themes have one for titles and numbers only.
    func font(title: Bool) -> String? {
        switch self {
        case .olive: "Avenir Next"
        case .salt: "Helvetica Neue"
        case .citrus: "Futura"
        case .enamel: "Gill Sans"
        case .scale: title ? "DIN Alternate" : nil
        default: nil
        }
    }

    /// Nil for Standard.
    var palettes: (light: Palette, dark: Palette)? {
        switch self {
        case .standard: nil
        case .clementine:
            (Palette(page: 0xFFF2E8, card: 0xFFFFFF, ink: 0x33190B, sub: 0x7C6051, line: 0xF3E2D5, accent: 0xC43F07, onAccent: 0xFFFFFF,
                     kcal: 0xF27A24, protein: 0x3F8F5F, carbs: 0xEDA51C, fat: 0xE0607A, good: 0x3F8F5F),
             Palette(page: 0x1C120C, card: 0x2A1C14, ink: 0xFBEBDF, sub: 0xBCA191, line: 0x443227, accent: 0xFF9A52, onAccent: 0x2E1403,
                     kcal: 0xFF8A3A, protein: 0x6FBF8C, carbs: 0xF5BE4F, fat: 0xF08A9E, good: 0x6FBF8C))
        case .olive:
            (Palette(page: 0xEFF2E4, card: 0xFDFEFA, ink: 0x29301A, sub: 0x616A4C, line: 0xE1E6D0, accent: 0x566A20, onAccent: 0xFFFFFF,
                     kcal: 0x73862F, protein: 0x44795A, carbs: 0xCFA42F, fat: 0xBD6E45, good: 0x44795A),
             Palette(page: 0x14170D, card: 0x1F2416, ink: 0xEEF2DF, sub: 0xA5AE8D, line: 0x363D28, accent: 0xB8CC6E, onAccent: 0x1E250C,
                     kcal: 0xA3B95A, protein: 0x7DB894, carbs: 0xE0BC57, fat: 0xD98F68, good: 0x7DB894))
        case .fig:
            (Palette(page: 0xF9F0F3, card: 0xFFFDFE, ink: 0x3B1B2C, sub: 0x7B5C6B, line: 0xEFDFE6, accent: 0x7D2C52, onAccent: 0xFFFFFF,
                     kcal: 0x8F3A62, protein: 0x7A9150, carbs: 0xD99A4B, fat: 0xD57F96, good: 0x7A9150),
             Palette(page: 0x1B1117, card: 0x291B23, ink: 0xF7E9F0, sub: 0xB79DAB, line: 0x44313B, accent: 0xE59BBD, onAccent: 0x3A1026,
                     kcal: 0xD4739F, protein: 0xA3BC78, carbs: 0xE6B36C, fat: 0xEDB0BF, good: 0xA3BC78))
        case .espresso:
            (Palette(page: 0xF3EAE0, card: 0xFFFBF6, ink: 0x2F2017, sub: 0x735F50, line: 0xE8DBCD, accent: 0x85501F, onAccent: 0xFFFFFF,
                     kcal: 0xA9682F, protein: 0x71894F, carbs: 0xD3A458, fat: 0xB9573A, good: 0x71894F),
             Palette(page: 0x1D1512, card: 0x2C221D, ink: 0xF6ECE1, sub: 0xAE9C8D, line: 0x43362E, accent: 0xE6B27A, onAccent: 0x2A1A0E,
                     kcal: 0xE6B27A, protein: 0xA9BD8B, carbs: 0xF0DFC6, fat: 0xCF7452, good: 0xA9BD8B))
        case .salt:
            (Palette(page: 0xFFFFFF, card: 0xFFFFFF, ink: 0x141414, sub: 0x6B6B6B, line: 0xE2E2E2, accent: 0x141414, onAccent: 0xFFFFFF,
                     kcal: 0x141414, protein: 0x141414, carbs: 0x8A8A8A, fat: 0xC4C4C4, good: 0x141414),
             Palette(page: 0x000000, card: 0x000000, ink: 0xF5F5F5, sub: 0xA0A0A0, line: 0x333333, accent: 0xF5F5F5, onAccent: 0x111111,
                     kcal: 0xF5F5F5, protein: 0xF5F5F5, carbs: 0x9A9A9A, fat: 0x5E5E5E, good: 0xF5F5F5))
        case .citrus:
            (Palette(page: 0xF7FADD, card: 0xFFFFFF, ink: 0x24380F, sub: 0x5E6E42, line: 0xE9EFCB, accent: 0xC43D15, onAccent: 0xFFFFFF,
                     kcal: 0xF8921F, protein: 0x7DB62A, carbs: 0xF3C71D, fat: 0xF0687A, good: 0x7DB62A),
             Palette(page: 0x151C08, card: 0x212B10, ink: 0xF3F8DF, sub: 0xAAB88A, line: 0x38461E, accent: 0xFF9466, onAccent: 0x331003,
                     kcal: 0xFFA23C, protein: 0x9CD04A, carbs: 0xF7D547, fat: 0xF78A98, good: 0x9CD04A))
        case .smoothie:
            (Palette(page: 0xFFF2F6, card: 0xFFFFFF, ink: 0x4A173B, sub: 0x82597A, line: 0xF8E0E9, accent: 0xC9286A, onAccent: 0xFFFFFF,
                     kcal: 0xF2577F, protein: 0xF2577F, carbs: 0xFFB43D, fat: 0x6F5BC7, good: 0xC9286A),
             Palette(page: 0x1F0F1A, card: 0x301A29, ink: 0xFFEAF2, sub: 0xC29DB3, line: 0x4D2E43, accent: 0xFF8DB4, onAccent: 0x45092A,
                     kcal: 0xFF7A9C, protein: 0xFF7A9C, carbs: 0xFFC164, fat: 0xA08CF0, good: 0xFF8DB4))
        case .enamel:
            (Palette(page: 0xEAF0F9, card: 0xFFFFFF, ink: 0x17275F, sub: 0x566590, line: 0xDCE4F3, accent: 0x2145A8, onAccent: 0xFFFFFF,
                     kcal: 0x2145A8, protein: 0x2F8163, carbs: 0xE2A515, fat: 0xD1422F, good: 0x2145A8),
             Palette(page: 0x0D1530, card: 0x172145, ink: 0xEAF0FB, sub: 0xA0AED0, line: 0x2E3C6B, accent: 0x9DB8F5, onAccent: 0x0F1B45,
                     kcal: 0x8FAEF5, protein: 0x6CC2A0, carbs: 0xF0C04A, fat: 0xF08A78, good: 0x8FAEF5))
        case .scale:
            (Palette(page: 0xE1F0EA, card: 0xFDFDF9, ink: 0x1C2D2A, sub: 0x55675F, line: 0xDDE7E0, accent: 0xB82F1D, onAccent: 0xFFFFFF,
                     kcal: 0x2F7F6D, protein: 0x2F7F6D, carbs: 0xD99B1F, fat: 0xD9725A, good: 0x2F7F6D),
             Palette(page: 0x10201C, card: 0x1A2D28, ink: 0xE9F3EE, sub: 0x9DB3AB, line: 0x304840, accent: 0xFF8370, onAccent: 0x3B0C05,
                     kcal: 0x6FC0AC, protein: 0x6FC0AC, carbs: 0xE9B84D, fat: 0xEE947E, good: 0x6FC0AC))
        }
    }

    /// The widgets' tablecloth, deep enough for white text by day and by night. Nil for Standard.
    var cloth: Int? { self == .scale ? palettes?.light.kcal : palettes?.light.accent }
}

/// One side of a theme, as hex colors.
nonisolated struct Palette: Sendable {
    let page, card: Int                     // behind everything, and the rows on it
    let ink, sub, line: Int                 // text, quieter text, and the lines between rows
    let accent, onAccent: Int               // buttons, links and ticks, and a symbol on them
    let kcal, protein, carbs, fat: Int      // the same nutrient has the same color everywhere
    let good: Int                           // on target

    /// Any other nutrient has the color of being on target.
    func hue(_ key: String) -> Int {
        switch key {
        case "kcal": kcal
        case "protein": protein
        case "carbs": carbs
        case "fat": fat
        default: good
        }
    }

    /// Over a limit.
    var over: Int { Self.brightness(page) > 0.3 ? 0xC4302B : 0xFF8A7A }

    /// A switch that's on, or a chosen day in a calendar. What iOS draws on it is white, so a pale accent is toned down.
    var track: Int { Self.contrast(accent, 0xFFFFFF) < 3 ? toned(accent, toward: page) { Self.contrast($0, 0xFFFFFF) >= 3 } : accent }

    /// A color for words: pulled toward the text's until it can be read on a card.
    func text(_ color: Int) -> Int { toned(color, toward: ink) { Self.contrast($0, card) >= 4.5 } }

    private func toned(_ color: Int, toward end: Int, until fine: (Int) -> Bool) -> Int {
        stride(from: 0, through: 1, by: 0.05).lazy.map { Self.mix(color, end, $0) }.first(where: fine) ?? end
    }

    /// How well one color stands out on another, from 1 to 21. Text needs 4.5.
    static func contrast(_ a: Int, _ b: Int) -> Double {
        let (x, y) = (brightness(a), brightness(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private static func brightness(_ hex: Int) -> Double {
        zip([16, 8, 0], [0.2126, 0.7152, 0.0722]).reduce(0) { sum, c in
            let v = Double(hex >> c.0 & 255) / 255
            return sum + c.1 * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4))
        }
    }

    /// `a` with some of `b` in it.
    private static func mix(_ a: Int, _ b: Int, _ part: Double) -> Int {
        [16, 8, 0].reduce(0) { $0 | Int((Double(a >> $1 & 255) * (1 - part) + Double(b >> $1 & 255) * part).rounded()) << $1 }
    }
}
