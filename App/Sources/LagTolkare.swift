import Foundation

// Swift-version av tolkaren i tools/lagbok.py. Den körs bara när användaren uppdaterar
// lagarna. Python-skriptet är facit: koden följer det funktion för funktion med samma
// reguljära uttryck, och `Lagbok --bygg-lagar` jämförs mot dess utdata (se README).

// MARK: - Reguljära uttryck med Pythons semantik

struct PyRegex {
    private let re: NSRegularExpression
    private let full: NSRegularExpression

    init(_ pattern: String) {
        re = try! NSRegularExpression(pattern: pattern)
        full = try! NSRegularExpression(pattern: "(?:\(pattern))\\z")
    }

    private static func range(_ s: NSString) -> NSRange { NSRange(location: 0, length: s.length) }

    /// re.match: matchning från början av strängen.
    func match(_ s: String) -> PyMatch? {
        let ns = s as NSString
        return re.firstMatch(in: s, options: .anchored, range: Self.range(ns)).map { PyMatch($0, ns) }
    }

    func fullmatch(_ s: String) -> PyMatch? {
        let ns = s as NSString
        return full.firstMatch(in: s, options: .anchored, range: Self.range(ns)).map { PyMatch($0, ns) }
    }

    func search(_ s: String) -> PyMatch? {
        let ns = s as NSString
        return re.firstMatch(in: s, range: Self.range(ns)).map { PyMatch($0, ns) }
    }

    func finditer(_ s: String) -> [PyMatch] {
        let ns = s as NSString
        return re.matches(in: s, range: Self.range(ns)).map { PyMatch($0, ns) }
    }

    func sub(_ s: String, _ replacement: (PyMatch) -> String) -> String {
        let ns = s as NSString
        var out = ""
        var pos = 0
        for m in finditer(s) {
            out += ns.substring(with: NSRange(location: pos, length: m.start - pos))
            out += replacement(m)
            pos = m.end
        }
        out += ns.substring(from: pos)
        return out
    }

    /// re.split: delarna mellan träffarna, med fångade grupper emellan.
    func split(_ s: String) -> [String] {
        let ns = s as NSString
        var out: [String] = []
        var pos = 0
        for m in finditer(s) {
            out.append(ns.substring(with: NSRange(location: pos, length: m.start - pos)))
            for i in stride(from: 1, to: m.result.numberOfRanges, by: 1) {
                out.append(m.group(i) ?? "")
            }
            pos = m.end
        }
        out.append(ns.substring(from: pos))
        return out
    }
}

struct PyMatch {
    let result: NSTextCheckingResult
    let string: NSString

    init(_ result: NSTextCheckingResult, _ string: NSString) {
        self.result = result
        self.string = string
    }

    func group(_ i: Int = 0) -> String? {
        let r = result.range(at: i)
        return r.location == NSNotFound ? nil : string.substring(with: r)
    }

    func group(_ name: String) -> String? {
        let r = result.range(withName: name)
        return r.location == NSNotFound ? nil : string.substring(with: r)
    }

    var start: Int { result.range.location }
    var end: Int { NSMaxRange(result.range) }
    func start(_ name: String) -> Int { result.range(withName: name).location }
}

extension String {
    /// Pythons str.strip()
    var strip: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Pythons str.rstrip()
    var rstrip: String {
        var s = Substring(self)
        while let last = s.unicodeScalars.last, CharacterSet.whitespacesAndNewlines.contains(last) {
            s = Substring(s.unicodeScalars.dropLast())
        }
        return String(s)
    }

    /// Längd som i Python (räknat i UTF-16, samma sak för lagtext).
    var pyLen: Int { (self as NSString).length }

    /// Pythons str.split() utan argument.
    var pyWords: [String] { split(whereSeparator: { $0.isWhitespace }).map(String.init) }
}

// MARK: - Datamodell (som i lagbok.py)

let REGERINGEN = "regeringen bestämmer"

final class Lydelse {
    var stycken: [String] = []
    var giltigFrån: String?
    var giltigTill: String?
    var ändradGenom: String?
    var gällande = false
    var ändradForm: String?  // "Förordning" om inte "Lag"

    init(giltigFrån: String? = nil, giltigTill: String? = nil) {
        self.giltigFrån = giltigFrån
        self.giltigTill = giltigTill
    }
}

final class Paragraf {
    let nummer: String
    let id: String
    var lydelser: [Lydelse] = []
    var upphävd = false
    var upphävdGenom: String?
    var brottsbeteckningar: [String] = []

    init(nummer: String, id: String) {
        self.nummer = nummer
        self.id = id
    }
}

final class Rubrik {
    let text: String
    let giltigFrån: String?
    let giltigTill: String?
    var gällande = true
    var id: String?  // ankare, bara i lagar utan kapitel

    init(_ text: String, _ giltigFrån: String? = nil, _ giltigTill: String? = nil) {
        self.text = text
        self.giltigFrån = giltigFrån
        self.giltigTill = giltigTill
    }
}

enum Innehåll {
    case rubrik(Rubrik)
    case paragraf(Paragraf)
    case text(String)
}

final class Kapitel {
    let nummer: String
    let id: String
    var rubrik: String
    var rubrikLydelser: [Rubrik] = []
    var giltigFrån: String?
    var giltigTill: String?
    var ändradGenom: String?
    var gällande = true
    var innehåll: [Innehåll] = []

    init(nummer: String, id: String, rubrik: String) {
        self.nummer = nummer
        self.id = id
        self.rubrik = rubrik
    }

    var paragrafer: [Paragraf] {
        innehåll.compactMap { if case .paragraf(let p) = $0 { p } else { nil } }
    }
}

final class Avdelning {
    let nummer: String?
    let rubrik: String?
    let id: String?
    var kapitel: [Kapitel] = []

    init(nummer: String?, rubrik: String?, id: String?) {
        self.nummer = nummer
        self.rubrik = rubrik
        self.id = id
    }
}

final class Övergång {
    let sfs: String
    var stycken: [String] = []
    init(sfs: String) { self.sfs = sfs }
}

enum BilageElement {
    case text(String)
    case status(String)
    case rubrik(nivå: Int, id: String, text: String)
    case artikel(Artikel)
}

final class Artikel {
    let nummer: String
    let id: String
    let titel: String
    var stycken: [String] = []
    init(nummer: String, id: String, titel: String) {
        self.nummer = nummer
        self.id = id
        self.titel = titel
    }
}

final class Lag {
    let id: String
    let titel: String
    let kortnamn: String
    var grupp: String?
    let sfsNr: String
    let metadata: [String: String]
    var avdelningar: [Avdelning] = []
    var övergångsbestämmelser: [Övergång] = []
    let gällandeDatum: String
    var bilaga: [BilageElement] = []
    var omtryckDatum: String?  // ett omtryck ersätter texten detta datum
    var upphävd: String?  // datum då hela lagen upphör, enligt Riksdagens metadata
    var upphävdGenom: String?  // "2014:406"

    init(id: String, titel: String, kortnamn: String, sfsNr: String, metadata: [String: String], gällandeDatum: String) {
        self.id = id
        self.titel = titel
        self.kortnamn = kortnamn
        self.sfsNr = sfsNr
        self.metadata = metadata
        self.gällandeDatum = gällandeDatum
    }

    var allaKapitel: [Kapitel] { avdelningar.flatMap(\.kapitel) }
}

// MARK: - Tolkning

enum RX {
    static let NUM = #"\d+(?: [a-z](?![a-zåäö]))?"#
    static let avdelning = PyRegex(#"^[A-ZÅÄÖ]+ AVDELNINGEN$"#)
    static let avdelningRomersk = PyRegex(#"^AVDELNING ([IVXLC]+)\.\s+(.*)$"#)
    static let omtryckUt = PyRegex(#"^/Ersätts genom omtryck U:(.+)/$"#)
    static let omtryckIn = PyRegex(#"^/Omtryck träder i kraft I:(.+)/$"#)
    static let kapitelEnsamt = PyRegex("^(\(NUM)) kap\\.$")
    static let kapitel = PyRegex("^(\(NUM)) kap\\.\\s+(\\S.*)$")
    static let paragraf = PyRegex("^(\(NUM)) §(?:\\s+(.*))?$")
    static let paragrafDelad = PyRegex("^(\(NUM))\\s+(/.+/)\\s*$")
    static let markering = PyRegex(#"^/[^/]+/$"#)
    static let upphör = PyRegex(#"[Uu]pphör att gälla U:(.+?)(?: genom lag \((\d{4}:\d+)\)\.?)?/"#)
    static let träder = PyRegex(#"[Tt]räder i kraft I:(.+?)(?: genom lag \((\d{4}:\d+)\)\.?)?/"#)
    static let lagSist = PyRegex(#"\s*(Lag|Förordning|Kungörelse) \((\d{4}:\d+)\)\.\s*$"#)
    static let upphävd = PyRegex(
        #"^(?:har|Har) (?:up?phävts|upphört att gälla)"#
            + #"(?: (?:genom|enligt) (?:[Ll]ag|[Ff]örordning) \((\d{4}:\d+)\))?\.?\s*$"#
    )
    static let övergångSfs = PyRegex(#"^(\d{4}:\d+)\.?(?:\s+(.*))?$"#)

    static let huvudrad = PyRegex(#"^([^:]{2,40}):\s*(.*)$"#)
    static let sfs = PyRegex(#"(\d{4}:\d+)"#)
    static let versal = PyRegex("[A-ZÅÄÖ]")
    static let siffra = PyRegex(#"\d"#)
    static let gemen = PyRegex("[a-zåäö]")
    static let avstavning = PyRegex("[a-zåäö]-$")
    static let konjunktion = PyRegex(#"(och|eller|samt|resp|respektive|till)\b"#)
    static let skiljetecken = PyRegex("[.,:;]$")
    static let mm = PyRegex(#"\bm\. ?(m|fl)\.$"#)
    static let paragrafRestStart = PyRegex("[A-ZÅÄÖ\"”–-]")
    static let markeringOchText = PyRegex(#"^(/[^/]+/)\s*(.*)$"#)

    static let artikel = PyRegex(#"^Artikel (\d+)(?:\s*-\s*(.*?))?\s*$"#)
    static let protokoll = PyRegex(#"^(?:\S+\t)?((?:Tilläggsprotokoll|Protokoll nr (\d+)) till konventionen\b.*)$"#)
    static let konvAvd = PyRegex(#"^AVDELNING ([IVX]+) - (.+)$"#)
}

struct NumNyckel: Comparable {
    let tal: Int
    let bokstav: String

    init(_ nummer: String) {
        let delar = nummer.pyWords
        tal = Int(delar.first ?? "") ?? 0
        bokstav = delar.count > 1 ? delar[1] : ""
    }

    init(tal: Int, bokstav: String) {
        self.tal = tal
        self.bokstav = bokstav
    }

    static let ingen = NumNyckel(tal: -1, bokstav: "")

    static func < (a: NumNyckel, b: NumNyckel) -> Bool {
        a.tal != b.tal ? a.tal < b.tal : a.bokstav < b.bokstav
    }
}

func numId(_ nummer: String) -> String { nummer.replacingOccurrences(of: " ", with: "") }

func normaliseraDatum(_ v: String) -> String {
    var v = v.strip
    while v.hasSuffix(".") { v.removeLast() }
    return v.contains("regeringen bestämmer") ? REGERINGEN : v
}

func ärGällande(_ från: String?, _ till: String?, _ idag: String) -> Bool {
    if let från, från == REGERINGEN || från > idag { return false }
    if let till, till != REGERINGEN, till <= idag { return false }
    return true
}

private struct Markeringar {
    var från: String?
    var till: String?
    var lag: String?
    var kapitlet = false
    var rubriken = false

    var finns: Bool { från != nil || till != nil }

    mutating func läs(_ s: String) {
        if let m = RX.upphör.search(s) {
            till = normaliseraDatum(m.group(1)!)
            lag = lag ?? m.group(2)
        }
        if let m = RX.träder.search(s) {
            från = normaliseraDatum(m.group(1)!)
            lag = lag ?? m.group(2)
        }
        if s.hasPrefix("/Kapitlet") { kapitlet = true }
        if s.hasPrefix("/Rubriken") { rubriken = true }
    }
}

private func skalaMarkeringarI(_ block: [String]) -> (Markeringar, [String]) {
    var mk = Markeringar()
    var i = 0
    while i < block.count, RX.markering.match(block[i].strip) != nil {
        mk.läs(block[i].strip)
        i += 1
    }
    return (mk, Array(block[i...]))
}

/// Slår ihop hårt radbrutna rader till ett stycke.
func fogaRader(_ rader: [String]) -> String {
    var out = ""
    for rad in rader {
        let r = rad.strip
        if r.isEmpty { continue }
        if out.isEmpty {
            out = r
        } else if RX.avstavning.search(out) != nil, RX.gemen.match(r) != nil, RX.konjunktion.match(r) == nil {
            out = String(out.dropLast()) + r  // "till-\ntalades" → "tilltalades"
        } else {
            out += " " + r
        }
    }
    return out
}

private func delaBlock(_ rader: [String]) -> [[String]] {
    var block: [[String]] = []
    var aktuell: [String] = []
    for r in rader {
        if !r.strip.isEmpty {
            aktuell.append(r.rstrip)
        } else if !aktuell.isEmpty {
            block.append(aktuell)
            aktuell = []
        }
    }
    if !aktuell.isEmpty { block.append(aktuell) }
    return block
}

private func tolkaHuvud(_ rader: [String]) -> ([String: String], Int) {
    let nycklar = [
        "SFS nr": "sfsNr",
        "Departement/myndighet": "departement",
        "Utfärdad": "utfärdad",
        "Omtryck": "omtryck",
        "Ändrad": "ändrad",
        "Övrig text": "övrigText",
        "Källa": "källa",
        "Upphävd": "upphävd",
        "Ikraft": "ikraft",
    ]
    var meta: [String: String] = ["titel": (rader.first ?? "").strip]
    var i = 1
    while i < rader.count {
        let r = rader[i]
        if let m = RX.huvudrad.match(r), let nyckel = nycklar[m.group(1)!.strip] {
            let v = m.group(2)!.strip
            if !v.isEmpty { meta[nyckel] = v }
            i += 1
            if m.group(1)!.strip == "Källa" { break }
        } else if r.strip.isEmpty || i < 3 {
            i += 1
        } else {
            break
        }
    }
    if let ändrad = meta["ändrad"], let m = RX.sfs.search(ändrad) {
        meta["ändradTom"] = m.group(1)
    }
    return (meta, i)
}

final class Tolkare {
    let dokId: String
    let idag: String
    private let meta: [String: String]
    private let block: [[String]]
    private var omtryckDatum: String?

    init(dokId: String, text: String, idag: String) {
        self.dokId = dokId
        self.idag = idag
        var text = text
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let rader = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        let (meta, start) = tolkaHuvud(rader)
        self.meta = meta
        var kropp = Array(rader[min(start, rader.count)...])
        // Omtryck: hela lagen finns två gånger, före och efter ett datum (regeringsformen).
        if let ny = kropp.firstIndex(where: { RX.omtryckIn.match($0.strip) != nil }) {
            let datum = normaliseraDatum(RX.omtryckIn.match(kropp[ny].strip)!.group(1)!)
            if ärGällande(datum, nil, idag) {
                kropp = Array(kropp[(ny + 1)...])
            } else {
                kropp = kropp[..<ny].filter { RX.omtryckUt.match($0.strip) == nil }
                omtryckDatum = datum
            }
        }
        self.block = delaBlock(kropp)
    }

    // -- klassificering av block -----------------------------------------------

    private func skalaMarkeringar(_ block: [String]) -> (Markeringar, [String]) { skalaMarkeringarI(block) }

    private func kapitelKandidat(_ rader: [String]) -> (String, String)? {
        guard let första = rader.first, let m = RX.kapitel.match(första.strip) else { return nil }
        let titel = fogaRader([m.group(2)!] + rader.dropFirst())
        if titel.contains("§") || RX.versal.match(titel) == nil || titel.pyLen > 200 { return nil }
        return (m.group(1)!, titel)
    }

    /// (nummer, titel) om blocket bara är "22 kap." och nästa block är en rubrik.
    private func ensamtKapitel(_ idx: Int, _ rader: [String]) -> (String, String)? {
        guard rader.count == 1, let m = RX.kapitelEnsamt.match(rader[0].strip) else { return nil }
        guard idx + 1 < block.count else { return nil }
        let nästa = block[idx + 1]
        if RX.markering.match(nästa[0].strip) != nil || !rubrikform(nästa) { return nil }
        return (m.group(1)!, fogaRader(nästa))
    }

    /// (nummer, rest-rader) om blocket inleder en paragraf.
    private func paragrafKandidat(_ rader: [String]) -> (String, [String])? {
        guard let första = rader.first?.strip else { return nil }
        if let m = RX.paragraf.match(första) {
            let rest = (m.group(2) ?? "").strip
            if !rest.isEmpty,
               !(rest.hasPrefix("/") || RX.paragrafRestStart.match(rest) != nil || RX.upphävd.match(rest) != nil) {
                return nil  // t.ex. "5 § första stycket gäller …" i löptext
            }
            return (m.group(1)!, (rest.isEmpty ? [] : [rest]) + rader.dropFirst())
        }
        if let m = RX.paragrafDelad.match(första), rader.count > 1, rader[1].strip.hasPrefix("§") {
            let andra = String(rader[1].strip.dropFirst()).strip
            return (m.group(1)!, [m.group(2)!] + (andra.isEmpty ? [] : [andra]) + rader.dropFirst(2))
        }
        return nil
    }

    private func rubrikform(_ rader: [String]) -> Bool {
        if rader.count > 2 { return false }
        let t = fogaRader(rader)
        return t.pyLen > 0 && t.pyLen <= 140
            && RX.versal.match(t) != nil
            && (RX.skiljetecken.search(t) == nil || RX.mm.search(t) != nil)
            && RX.siffra.match(t) == nil
    }

    private func ärStrukturstart(_ idx: Int) -> Bool {
        if idx >= block.count { return true }
        let (mk, rader) = skalaMarkeringar(block[idx])
        if mk.finns || mk.kapitlet || mk.rubriken { return true }
        if let f = rader.first, RX.avdelning.match(f.strip) != nil || RX.avdelningRomersk.match(f.strip) != nil { return true }
        return kapitelKandidat(rader) != nil || ensamtKapitel(idx, rader) != nil || paragrafKandidat(rader) != nil
    }

    private func ärRubrik(_ idx: Int, djup: Int = 0) -> Bool {
        let (mk, rader) = skalaMarkeringar(block[idx])
        if !rubrikform(rader) { return false }
        if mk.rubriken { return true }
        if djup > 3 { return false }
        return ärStrukturstart(idx + 1) || (idx + 1 < block.count && ärRubrik(idx + 1, djup: djup + 1))
    }

    // -- huvudloop ---------------------------------------------------------------

    func tolka(kortnamn: String) -> Lag {
        var meta = self.meta
        let titel = meta.removeValue(forKey: "titel") ?? ""
        let lag = Lag(id: dokId, titel: titel, kortnamn: kortnamn, sfsNr: meta["sfsNr"] ?? "",
                      metadata: meta, gällandeDatum: idag)
        lag.omtryckDatum = omtryckDatum
        var avd = Avdelning(nummer: nil, rubrik: nil, id: nil)
        lag.avdelningar.append(avd)
        var kap: Kapitel?
        var par: Paragraf?
        var lyd: Lydelse?
        var upptagnaId = Set<String>()

        // Övergångsbestämmelser: sista blocket som bara är ordet.
        var slut = block.count
        for i in stride(from: block.count - 1, through: 0, by: -1)
        where block[i].map(\.strip) == ["Övergångsbestämmelser"] {
            slut = i
            break
        }

        // Lag utan kapitel: paragraferna läggs i ett osynligt kapitel med id "lagtext".
        let harKapitel = (0..<slut).contains { j in
            let r = skalaMarkeringar(block[j]).1
            return kapitelKandidat(r) != nil || ensamtKapitel(j, r) != nil
        }
        if !harKapitel {
            let k = Kapitel(nummer: "", id: "lagtext", rubrik: "")
            avd.kapitel.append(k)
            kap = k
        }

        var i = 0
        while i < slut {
            let (mk, rader) = skalaMarkeringar(block[i])

            // Avdelning i formen "AVDELNING I. RUBRIK"
            if let f = rader.first, let m = RX.avdelningRomersk.match(f.strip), rader.count <= 3 {
                let titel = fogaRader([m.group(2)!] + rader.dropFirst())
                let n = lag.avdelningar.filter { $0.nummer != nil }.count + 1
                avd = Avdelning(nummer: "Avdelning \(m.group(1)!)", rubrik: titel.prefix(1) + titel.dropFirst().lowercased(), id: "avd\(n)")
                if lag.avdelningar[0].kapitel.isEmpty && lag.avdelningar[0].nummer == nil {
                    lag.avdelningar[0] = avd
                } else {
                    lag.avdelningar.append(avd)
                }
                kap = nil; par = nil; lyd = nil
                i += 1
                continue
            }

            // Avdelning
            if let f = rader.first, RX.avdelning.match(f.strip) != nil, rader.count == 1 {
                var avdTitel: String?
                if i + 1 < slut, rubrikform(block[i + 1]) {
                    avdTitel = fogaRader(block[i + 1])
                    i += 1
                }
                let n = lag.avdelningar.filter { $0.nummer != nil }.count + 1
                avd = Avdelning(nummer: f.strip, rubrik: avdTitel, id: "avd\(n)")
                if lag.avdelningar[0].kapitel.isEmpty && lag.avdelningar[0].nummer == nil {
                    lag.avdelningar[0] = avd
                } else {
                    lag.avdelningar.append(avd)
                }
                kap = nil; par = nil; lyd = nil
                i += 1
                continue
            }

            // Kapitel
            var hoppa = 1
            var kk = kapitelKandidat(rader)
            if kk == nil, let e = ensamtKapitel(i, rader) {
                kk = e
                hoppa = 2  // rubriken i nästa block hör till kapitlet
            }
            if let (nummer, kapTitel) = kk {
                let nyckel = NumNyckel(nummer)
                let förra = kap.map { NumNyckel($0.nummer) } ?? .ingen
                if nyckel > förra || (nyckel == förra && (mk.kapitlet || mk.rubriken)) {
                    if let k = kap, nyckel == förra, mk.rubriken, !mk.kapitlet {
                        // Alternativ kapitelrubrik
                        if k.rubrikLydelser.isEmpty { k.rubrikLydelser.append(Rubrik(k.rubrik)) }
                        k.rubrikLydelser.append(Rubrik(kapTitel, mk.från, mk.till))
                    } else if kap != nil, nyckel == förra, mk.rubriken {
                        // inget
                    } else {
                        var kid = "k\(numId(nummer))"
                        if upptagnaId.contains(kid) { kid += "-ny" }
                        upptagnaId.insert(kid)
                        let k = Kapitel(nummer: nummer, id: kid, rubrik: kapTitel)
                        if mk.rubriken && !mk.kapitlet {
                            k.rubrikLydelser.append(Rubrik(kapTitel, mk.från, mk.till))
                        } else {
                            k.giltigFrån = mk.från
                            k.giltigTill = mk.till
                            k.ändradGenom = mk.lag
                        }
                        avd.kapitel.append(k)
                        kap = k
                    }
                    par = nil; lyd = nil
                    i += hoppa
                    continue
                }
            }

            // Paragraf
            if let k = kap, let (nummer, rest0) = paragrafKandidat(rader) {
                var rest = rest0
                let nyckel = NumNyckel(nummer)
                // Senaste paragrafen i kapitlet, även om en mellanrubrik kommit emellan.
                par = k.paragrafer.last
                var förra = par.map { NumNyckel($0.nummer) } ?? .ingen
                var pmk = Markeringar(från: mk.från, till: mk.till, lag: mk.lag)
                while let r0 = rest.first?.strip, RX.markering.match(r0) == nil, r0.hasPrefix("/") {
                    // "/Träder i kraft …/ Text på samma rad"
                    guard let m = RX.markeringOchText.match(r0) else { break }
                    pmk.läs(m.group(1)!)
                    let efter = m.group(2) ?? ""
                    rest = (efter.isEmpty ? [] : [efter]) + rest.dropFirst()
                }
                while let r0 = rest.first?.strip, RX.markering.match(r0) != nil {
                    pmk.läs(r0)
                    rest.removeFirst()
                }
                if let p = par, nyckel == förra, !pmk.finns, p.upphävd, p.lydelser.isEmpty, !rest.isEmpty,
                   RX.upphävd.match(fogaRader(rest)) == nil {
                    // Numret återanvänds: "3 c § Har upphävts …" följs av en ny 3 c §.
                    if let idx = k.innehåll.firstIndex(where: { if case .paragraf(let x) = $0 { x === p } else { false } }) {
                        k.innehåll.remove(at: idx)
                    }
                    par = k.paragrafer.last
                    förra = par.map { NumNyckel($0.nummer) } ?? .ingen
                }
                let nyVersion = par != nil && nyckel == förra && pmk.finns
                if par != nil, nyckel == förra, !pmk.finns, !rest.isEmpty, RX.upphävd.match(fogaRader(rest)) != nil {
                    // Kvarglömd rad "11 § Har upphävts …" efter en gällande 11 §.
                    i += 1
                    continue
                }
                if nyckel > förra || nyVersion {
                    if !nyVersion {
                        let p = Paragraf(nummer: nummer, id: "\(k.id)-p\(numId(nummer))")
                        k.innehåll.append(.paragraf(p))
                        par = p
                    }
                    let upph = rest.isEmpty ? nil : RX.upphävd.match(fogaRader(rest))
                    if let upph, !nyVersion {
                        par!.upphävd = true
                        par!.upphävdGenom = upph.group(1)
                        lyd = nil
                    } else {
                        let l = Lydelse(giltigFrån: pmk.från, giltigTill: pmk.till)
                        if !rest.isEmpty { l.stycken.append(fogaRader(rest)) }
                        par!.lydelser.append(l)
                        lyd = l
                    }
                    i += 1
                    continue
                }
            }

            // Mellanrubrik
            if let k = kap, ärRubrik(i) {
                k.innehåll.append(.rubrik(Rubrik(fogaRader(rader), mk.från, mk.till)))
                par = nil; lyd = nil
                i += 1
                continue
            }

            // Fortsättning av löptext
            let text = fogaRader(rader)
            if let lyd {
                lyd.stycken.append(text)
            } else if let k = kap {
                k.innehåll.append(rubrikform(rader) ? .rubrik(Rubrik(text)) : .text(text))
            }
            i += 1
        }

        // Övergångsbestämmelser
        var aktuell: Övergång?
        if slut + 1 < block.count {
            var efter = Array(block[(slut + 1)...])
            if let bIdx = efter.firstIndex(where: { $0.map(\.strip) == ["Bilaga"] }) {
                lag.bilaga = tolkaBilaga(Array(efter[(bIdx + 1)...]), dokId: dokId)
                efter = Array(efter[..<bIdx])
            }
            for b in efter {
                if let m = RX.övergångSfs.match(b[0].strip) {
                    let ö = Övergång(sfs: m.group(1)!)
                    lag.övergångsbestämmelser.append(ö)
                    aktuell = ö
                    let efter = m.group(2) ?? ""
                    let rest = (efter.isEmpty ? [] : [efter]) + b.dropFirst()
                    if !rest.isEmpty { ö.stycken.append(fogaRader(rest)) }
                } else if let aktuell {
                    aktuell.stycken.append(fogaRader(b))
                }
            }
        }

        efterbearbeta(lag)
        return lag
    }

    private func efterbearbeta(_ lag: Lag) {
        for kap in lag.allaKapitel {
            if kap.nummer.isEmpty {  // lag utan kapitel: mellanrubrikerna blir ankare i sidopanelen
                var n = 0
                for case .rubrik(let r) in kap.innehåll {
                    n += 1
                    r.id = "\(kap.id)-r\(n)"
                }
            }
            kap.gällande = ärGällande(kap.giltigFrån, kap.giltigTill, idag)
            if !kap.rubrikLydelser.isEmpty {
                for r in kap.rubrikLydelser { r.gällande = ärGällande(r.giltigFrån, r.giltigTill, idag) }
                kap.rubrik = (kap.rubrikLydelser.first { $0.gällande } ?? kap.rubrikLydelser[0]).text
            }
            for el in kap.innehåll {
                switch el {
                case .rubrik(let r):
                    r.gällande = ärGällande(r.giltigFrån, r.giltigTill, idag)
                case .paragraf(let p):
                    for l in p.lydelser {
                        if let sista = l.stycken.last, let m = RX.lagSist.search(sista) {
                            l.ändradGenom = m.group(2)
                            l.ändradForm = m.group(1) == "Lag" ? nil : m.group(1)
                            l.stycken[l.stycken.count - 1] = (sista as NSString).substring(to: m.start).rstrip
                            if l.stycken.last!.isEmpty { l.stycken.removeLast() }
                        }
                        l.gällande = kap.gällande && ärGällande(l.giltigFrån, l.giltigTill, idag)
                    }
                    if !p.lydelser.isEmpty {
                        let egna = p.lydelser.filter { ärGällande($0.giltigFrån, $0.giltigTill, idag) }
                        p.brottsbeteckningar = brottsbeteckningar((egna.first ?? p.lydelser[0]))
                    }
                case .text:
                    break
                }
            }
        }
    }
}

private let EKMR_SVENSK_START = "Europeiska konventionen om skydd för de mänskliga rättigheterna"

/// Bilagan till en lag. Europakonventionen får artiklar; övriga blir stycken.
private func tolkaBilaga(_ block0: [[String]], dokId: String) -> [BilageElement] {
    var ut: [BilageElement] = []
    var block = block0
    var konvention = dokId == "sfs-1994-1219"
    if konvention {
        // Bara den svenska översättningen; engelska och franska originaltexter hoppas över.
        if let start = block.firstIndex(where: { $0[0].strip.hasPrefix(EKMR_SVENSK_START) }) {
            ut.append(.rubrik(nivå: 2, id: "konventionen", text: fogaRader(block[start])))
            block = Array(block[(start + 1)...])
        } else {
            konvention = false
        }
    }
    var prefix = ""
    var artikel: Artikel?
    for b in block {
        let (mk, rader) = skalaMarkeringarI(b)
        if mk.finns {
            ut.append(.status(etikett(från: mk.från, till: mk.till)))
            artikel = nil
        }
        guard let första = rader.first?.strip else { continue }
        if konvention {
            if let m = RX.konvAvd.match(första) {
                let titel = fogaRader([m.group(2)!] + rader.dropFirst())
                ut.append(.rubrik(nivå: 3, id: "\(prefix)avd\(m.group(1)!)", text: "Avdelning \(m.group(1)!) – " + pyCapitalize(titel)))
                artikel = nil
                continue
            }
            if let m = RX.protokoll.match(första) {
                let nr = m.group(2) ?? "1"
                prefix = "p\(nr)-"
                ut.append(.rubrik(nivå: 2, id: "protokoll\(nr)", text: fogaRader([m.group(1)!] + rader.dropFirst())))
                artikel = nil
                continue
            }
            if let m = RX.artikel.match(första) {
                let titelRader = ((m.group(2) ?? "").isEmpty ? [] : [m.group(2)!]) + rader.dropFirst()
                let a = Artikel(nummer: m.group(1)!, id: "\(prefix)art\(m.group(1)!)", titel: fogaRader(titelRader))
                ut.append(.artikel(a))
                artikel = a
                continue
            }
        }
        let text = fogaRader(rader)
        if let artikel {
            artikel.stycken.append(text)
        } else {
            ut.append(.text(text))
        }
    }
    return ut
}

/// Pythons str.capitalize()
func pyCapitalize(_ s: String) -> String {
    s.prefix(1).uppercased() + s.dropFirst().lowercased()
}

private let RE_BROTT = PyRegex(
    #"\b(?:döms|dömes|dömas)(?: det)?(?:,[^,.]{1,80},)? för "#
        + #"((?:[a-zåäö-]+ ){0,7}?[a-zåäö-]+)"#
        + #"(?= till (?:fängelse|böter|penningböter|dagsböter|livstid|påföljd|straff|samma|ansvar)\b"#
        + #"| enligt\b| även\b| också\b| om\b|,|\.|;)"#
)
private let RE_BROTT_DELA = PyRegex(#" eller (?=(?:grov|grovt|ringa|synnerligen)\b)"#)
private let BROTT_INTE: Set<String> = [
    "försök", "förberedelse", "stämpling", "medverkan", "underlåtenhet", "brott", "ansvar",
    "det", "detta", "sådant", "sådan", "samma", "gärningen", "varje", "annat", "annan", "den", "dem",
    "brottet", "brotten", "upprepad",
]

/// Brottsnamn ur löptexten ("döms för grov stöld till fängelse" → "Grov stöld").
func brottsbeteckningar(_ lyd: Lydelse) -> [String] {
    var namn: [String] = []
    for m in RE_BROTT.finditer(lyd.stycken.joined(separator: " ")) {
        let x = m.group(1)!
        if BROTT_INTE.contains(x.pyWords.first ?? "") || x.hasSuffix(" brott") || x.contains(" som ") || x.pyLen > 60 {
            continue
        }
        for del in RE_BROTT_DELA.split(x) {
            let d = del.prefix(1).uppercased() + del.dropFirst()
            if !namn.contains(d) { namn.append(d) }
        }
    }
    return Array(namn.prefix(3))
}

func tolka(dokId: String, text: String, kortnamn: String, idag: String) -> Lag {
    Tolkare(dokId: dokId, text: text, idag: idag).tolka(kortnamn: kortnamn)
}
