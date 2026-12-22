import Foundation
import ImageIO
import Vision

/// What a photo of a nutrition label says, for the first amount it lists (a serving, or 100 g on most European ones).
/// What couldn't be read is missing, so it shows up empty instead of wrong.
nonisolated struct LabelReading: Equatable, Sendable {
    var values: [String: Double] = [:]
    var serving = ""            // "2 slices", when the label says
    var amount: Double?         // its size in g or mL
    var ml = false
}

/// Reads U.S., Canadian (English or French) and European labels. Apple's Vision framework finds the text on the iPhone
/// itself: no connection, and the photo is neither sent nor kept.
nonisolated enum LabelReader {
    /// Nil when there's no nutrition label in the photo.
    @concurrent static func read(_ photo: Data) async -> LabelReading? {
        let r = parse(text(photo))
        return r.values.count >= 3 ? r : nil
    }

    /// The photo's rows of text, top to bottom.
    static func text(_ photo: Data) -> [String] { upright(photo).map { rows(pieces(in: $0)) } ?? [] }

    // MARK: Photo to text

    /// A line of text and where it is, in pixels from the top left.
    struct Piece { var text: String; var x0, x1, y, height: Double }

    /// The photo turned the way it was taken.
    private static func upright(_ photo: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4032] as CFDictionary)
    }

    private static func pieces(in image: CGImage) -> [Piece] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US", "fr-FR"]
        request.usesLanguageCorrection = false          // it "corrects" numbers
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let (w, h) = (Double(image.width), Double(image.height))
        func pixel(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: (1 - p.y) * h) }
        let found = (request.results ?? []).compactMap { o in
            o.topCandidates(1).first.map { (text: $0.string, tl: pixel(o.topLeft), tr: pixel(o.topRight), bl: pixel(o.bottomLeft)) }
        }
        // Turn the text level, by the tilt of the middle line.
        let tilts = found.filter { $0.text.count > 5 }.map { atan2($0.tr.y - $0.tl.y, $0.tr.x - $0.tl.x) }.sorted()
        let tilt = tilts.isEmpty ? 0 : tilts[tilts.count / 2]
        func level(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * cos(tilt) + p.y * sin(tilt), y: p.y * cos(tilt) - p.x * sin(tilt)) }
        return straighten(found.map { f in
            let (tl, tr, bl) = (level(f.tl), level(f.tr), level(f.bl))
            let height = hypot(bl.x - tl.x, bl.y - tl.y)
            return (Piece(text: f.text, x0: tl.x, x1: tr.x, y: (tl.y + tr.y + height) / 2, height: height), (tr.y - tl.y) / max(tr.x - tl.x, 1))
        })
    }

    /// Lines on a can slope more towards its sides, and lines photographed at an angle more towards the top or bottom.
    /// Undoing both puts everything on one line of the label at the same height.
    private static func straighten(_ found: [(piece: Piece, slope: Double)]) -> [Piece] {
        let long = found.filter { $0.piece.text.count > 5 }.map { f in
            (x: (f.piece.x0 + f.piece.x1) / 2, y: f.piece.y, slope: f.slope, weight: f.piece.x1 - f.piece.x0)
        }
        let total = long.reduce(0) { $0 + $1.weight }
        guard long.count > 5, total > 0 else { return found.map(\.piece) }
        func mean(_ of: ((x: Double, y: Double, slope: Double, weight: Double)) -> Double) -> Double {
            long.reduce(0) { $0 + of($1) * $1.weight } / total
        }
        let (x, y, slope) = (mean(\.x), mean(\.y), mean(\.slope))
        let bend = mean { ($0.x - x) * ($0.slope - slope) } / max(mean { ($0.x - x) * ($0.x - x) }, 1)
        let slant = mean { ($0.y - y) * ($0.slope - slope) } / max(mean { ($0.y - y) * ($0.y - y) }, 1)
        return found.map { f in
            var p = f.piece
            let dx = (p.x0 + p.x1) / 2 - x
            p.y -= (slope + slant * (p.y - y)) * dx + bend * dx * dx / 2
            return p
        }
    }

    /// Pieces side by side make a row. Each is matched to its neighbour on the left.
    static func rows(_ pieces: [Piece]) -> [String] {
        func overlap(_ a: Piece, _ b: Piece) -> Double {
            (min(a.y + a.height / 2, b.y + b.height / 2) - max(a.y - a.height / 2, b.y - b.height / 2)) / min(a.height, b.height)
        }
        var rows: [[Piece]] = []
        for p in pieces.sorted(by: { $0.x0 < $1.x0 }) {
            let near = rows.indices.filter { rows[$0].last!.x1 < p.x0 + p.height && overlap(rows[$0].last!, p) > 0.5 }
            if let i = near.max(by: { overlap(rows[$0].last!, p) < overlap(rows[$1].last!, p) }) { rows[i].append(p) } else { rows.append([p]) }
        }
        return rows.sorted { $0[0].y < $1[0].y }.map { $0.map(\.text).joined(separator: " ") }
    }

    // MARK: Text to numbers

    /// The words before each number, in English and French. The first to match a place wins, so "saturated fat" isn't "fat".
    /// Some leave room for a misread letter. "" is for lines that aren't on the form, whose numbers belong to nothing else.
    private static let words: [(key: String, pattern: String)] = [
        ("", #"\bcal\w+ from fat|fat calories|(poly|mono)\W?(un|in)?satur\w+( fat)?|added sugars?|\bincl(udes|\.)?\b|sugar alcohols?|polyols?|omega|(in)?soluble fib\w+|\bstarch|\bamidon|vitamine?s?\b|\bvit\."#),
        ("satFat", #"\bsatur(ate[sd]|[ée]s)( fat)?\b|\bsat\.? fat\b"#),
        ("transFat", #"\btrans\b( fat)?"#),
        ("fat", #"\bfat\b|\blipides\b|\bmati[èe]res grasses\b"#),
        ("carbs", #"\bcarb\w*|\bglucides\b"#),
        ("fibre", #"\bfib(er|re)s?\b"#),
        ("sugars", #"\bsugars?\b|\bsucres?\b"#),
        ("protein", #"\bprot[eé]ine?s?\b"#),
        ("cholesterol", #"\bcholest\w*"#),
        ("sodium", #"\bsodium\b"#),
        ("salt", #"\bsalt\b|\bsel\b"#),
        ("potassium", #"\bpotas(sium)?\b"#),
        ("calcium", #"\bcalcium\b"#),
        ("iron", #"\b[il|1]ron\b|\bfer\b"#),
        ("kcal", #"\bcal[aeo]\w+|\bamount per serving\b|\benergy\b|\b[ée]nergie\b|\bvaleur [ée]nerg[ée]tique\b"#),
    ]
    private static let milligrams: Set = ["cholesterol", "sodium", "potassium", "calcium", "iron"]
    /// Below this are the notes about daily values, with numbers for a whole day.
    private static let notes = #"2[,. ]?000 ?(k?cal|\()|8 ?400 ?kj|daily values? (are|is|tells|may)|\b5 ?% or less|calories per gram|less than \d\d+ ?m?g"#
    /// Where the serving is: "2 slices" and "40 g" in "Serving size 2 slices (40 g)". Weight in brackets is preferred, as in
    /// "Per 125 mL (87 g)", but not across columns: "per 100 g  per can (200 g)" starts with 100 g.
    private static let servings = [#"\bserv\w*\.? ?size|\bper(?! cont)"#, #"\bpour|\bportion"#].map {
        "(?:\($0))" + #"\b[: ]*(?:((?:(?!\bp(?:er|our|ar)\b)[^()]){1,45}?) ?\(|(.{0,45}?)[( ]*)\b(\d+(?:[.,]\d+)?) ?(m[l1I]|g|9)\b"#
    } + [#"^(?!.*\b(?:net|poids)\b).*?()()\(\b(\d+(?:[.,]\d+)?) ?(m[l1I]|g|9)\b"#]      // the words before it are unreadable
    /// A faint decimal point can be lost: "1 5 g" is 1.5 g.
    private static let number = #"\d+(?:[.,]\d+| \d{1,2}(?= ?m?g))?"#

    static func parse(_ text: [String]) -> LabelReading {
        let text = text.map(\.precomposedStringWithCanonicalMapping)
        let rows = Array(text[..<(text.firstIndex { find(notes, in: $0) != nil } ?? text.count)])
        var out = LabelReading()
        let sizes = servings.lazy.map { s in rows.compactMap { groups(s, in: $0) } }.first { !$0.isEmpty } ?? []
        // Columns for 100 g and for a serving that didn't end up on one row: no telling which comes first, so neither.
        if let m = sizes.first, let n = Double(label: m[2]), n > 0, n == 100 || !sizes.contains(where: { $0[2] == "100" }) {
            let name = (m[0] + m[1]).trimmingCharacters(in: CharacterSet(charactersIn: " (/,"))
                .replacingOccurrences(of: #"(\d)\|(\d)"#, with: "$1/$2", options: .regularExpression)      // 2/3 cup
            (out.serving, out.amount, out.ml) = (["serving", "portion"].contains(name.lowercased()) ? "" : name, n, m[3].lowercased().hasPrefix("m"))
        }
        for (i, row) in rows.enumerated() {
            // Weights with no name beside them: the columns of a curved label slipped, so the lines below can't be trusted.
            if i > 0, find(#"^(\d+([.,]\d+)? ?(m?g|(?<=[.,]\d)9)[ ,]*)+$"#, in: row) != nil, find(#"\d"#, in: rows[i - 1]) != nil { break }
            let hits = words(in: row)
            for (n, hit) in hits.enumerated() where !hit.key.isEmpty && out.values[hit.key] == nil {
                let end = hits[n...].first { $0.key != hit.key }?.range.lowerBound ?? row.endIndex
                let rest = String(row[hit.range.upperBound..<end])
                func value(_ s: String) -> Double? { hit.key == "kcal" ? count(s) : amount(s, milligrams: milligrams.contains(hit.key)) }
                out.values[hit.key] = value(rest)
                // The number can be on the next line: a big calorie count, or a label written as one paragraph.
                if out.values[hit.key] == nil, end == row.endIndex, find(#"\d"#, in: rest) == nil, i + 1 < rows.count {
                    let next = rows[i + 1]
                    out.values[hit.key] = value(String(next[..<(words(in: next).first?.range.lowerBound ?? next.endIndex)]))
                }
            }
        }
        // Kilojoules only when no line has kilocalories.
        if out.values["kcal"] == nil {
            out.values["kcal"] = rows.lazy.compactMap { groups("(\(number)) ?kcal|kcal\\W{0,3}(\(number))", in: $0) }.first.flatMap { Double(label: $0[0] + $0[1]) }
                ?? rows.lazy.compactMap { groups("(\(number)) ?kj", in: $0) }.first.flatMap { Double(label: $0[0]) }.map { ($0 / 4.184).rounded() }
        }
        if let salt = out.values.removeValue(forKey: "salt"), out.values["sodium"] == nil { out.values["sodium"] = round3(salt * 400) }
        // More of something than there is food: misread.
        if let size = out.amount { out.values = out.values.filter { $0.key == "kcal" || $0.value <= size * (milligrams.contains($0.key) ? 1000 : 1) } }
        return out
    }

    private static func words(in row: String) -> [(key: String, range: Range<String.Index>)] {
        var hits: [(key: String, range: Range<String.Index>)] = []
        for w in words {
            var from = row.startIndex
            while let r = find(w.pattern, in: row, from: from) {
                if !hits.contains(where: { $0.range.overlaps(r) }) { hits.append((w.key, r)) }
                from = r.upperBound
            }
        }
        return hits.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// The first weight in the text, never a "% daily value". Small print turns "0g" into "Og" and "8g" into "89": a lone
    /// number that ends in 9 is grams, as every label prints the unit.
    private static func amount(_ s: String, milligrams: Bool) -> Double? {
        let units = milligrams ? "m[gq9]|g" : "m[gq9]|g|q|9"
        guard let m = groups("(<|less than|moins de)? ?(?<![a-z0-9.,])(\(number)|[oil|]) ?(\(units))(?![a-z0-9])", in: s) else { return nil }
        var n = Double(label: m[1]) ?? (m[1].lowercased() == "o" ? 0 : 1)
        if !m[0].isEmpty { n /= 2 }         // "less than 1 g": in the middle is the closest guess
        let inMilligrams = m[2].count == 2
        return round3(inMilligrams == milligrams ? n : milligrams ? n * 1000 : n / 1000)
    }

    /// The calorie count: a plain number, unlike a "10%" or "1592 kJ" beside it.
    private static func count(_ s: String) -> Double? {
        groups(#"(?<![\d.,])(\d+(?:[.,]\d+)?)(?!\d|[.,]\d| ?(?:kj|m?g|ml)\b)(?! ?%(?! ?(?:d|v)))"#, in: s)
            .flatMap { Double(label: $0[0]) }.flatMap { $0 <= 2000 ? $0 : nil }
    }

    /// What to look at again: numbers that can't be right together. Nil when they fit, or when there's too little to tell.
    static func doubt(_ v: [String: Double], amount: Double?) -> String? {
        let (fibre, trans) = (v["fibre"] ?? 0, v["transFat"] ?? 0)
        if let fat = v["fat"], let sat = v["satFat"], sat + trans > fat + 1 { return "There's more saturated and trans fat than fat. Check those lines." }
        if let carbs = v["carbs"], let sugars = v["sugars"], sugars > carbs + 1 { return "There's more sugar than carbohydrate. Check those lines." }
        guard let kcal = v["kcal"], let fat = v["fat"], let carbs = v["carbs"], let protein = v["protein"] else { return nil }
        if let amount, fat + carbs + protein > amount * 1.05 + 1 { return "The fat, carbs and protein weigh more than the serving. Check those lines." }
        // Fibre has fewer calories than other carbs, and European labels don't count it as one. The margins are tuned on the
        // built-in foods: 1 in 100 is flagged for no reason, mostly alcohol.
        let most = 4 * protein + 4 * carbs + 9 * fat + 2 * fibre, least = most - 6 * fibre
        return kcal > most * 1.15 + 10 || kcal < least * 0.85 - 10
            ? "The calories don't fit the fat, carbs and protein. Check those four (alcohol and sweeteners can also do this)." : nil
    }

    // MARK: Matching

    private static func find(_ pattern: String, in s: String, from: String.Index? = nil) -> Range<String.Index>? {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive], range: (from ?? s.startIndex)..<s.endIndex)
    }

    /// What each group matched the first time, "" for one that took no part.
    private static func groups(_ pattern: String, in s: String) -> [String]? {
        guard let m = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }
}

private extension Double {
    /// "1,5" and "1 5" are one and a half, "1,200" is twelve hundred.
    nonisolated init?(label s: String) {
        let thousands = s.range(of: #"^[1-9]\d*,\d{3}$"#, options: .regularExpression) != nil
        self.init(s.replacingOccurrences(of: "[, ]", with: thousands ? "" : ".", options: .regularExpression))
    }
}
