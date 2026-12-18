import Foundation

// HTML och index.json, som till_html() och index_post() i tools/lagbok.py.

/// Namn som används i löptext → dokument-id, för länkar mellan lagar.
let LAGNAMN: [String: String] = [
    "brottsbalken": "sfs-1962-700",
    "rättegångsbalken": "sfs-1942-740",
    "utlänningslagen": "sfs-2005-716",
    "regeringsformen": "sfs-1974-152",
    "tryckfrihetsförordningen": "sfs-1949-105",
    "yttrandefrihetsgrundlagen": "sfs-1991-1469",
    "socialtjänstlagen": "sfs-2025-400",
    "polislagen": "sfs-1984-387",
    "upphovsrättslagen": "sfs-1960-729",
]

/// html.escape(s, quote=False)
func escText(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
}

/// html.escape(s)
func esc(_ s: String) -> String {
    escText(s)
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "'", with: "&#x27;")
}

private enum HX {
    static let NUM = #"\d+(?: [a-z](?![a-zåäö]))?"#
    static let NUMLISTA = "\(NUM)(?:(?:, | och | eller | resp\\. |\\s?[-–]\\s?)\(NUM))*"
    static let hänvisning = PyRegex(
        "(?<![\\d:(])(?:(?<kap>\(NUM)) kap\\.(?:\\s+(?<pkap>\(NUMLISTA))\\s+(?<s1>§§?))?"
            + "|(?<p>\(NUMLISTA))\\s+(?<s2>§§?))"
    )
    static let extern = PyRegex(
        #"^\s+(?:i\s+)?(?:lagen \((?<ar>\d{4}):(?<nr>\d+)\)|(?<namn>[a-zåäö]+(?:balken|formen|lagen|förordningen|grundlagen)))\b"#
    )
    static let lagRef = PyRegex(#"\b(lagen|förordningen) \((\d{4}):(\d+)\)"#)
    static let hårt = PyRegex(#"(\d)(?: ([a-z]))? (§§?|kap\.)(?![^<]*>)"#)
    static let num = PyRegex(NUM)
    static let numDela = PyRegex("(\(NUM))")
    static let punkt = PyRegex(#"^(\d+[.)]|[a-zåäö]\)|-|–)\s"#)
}

/// HTML-escapar text och gör om hänvisningar till länkar.
func länka(_ text: String, _ kapId: String?, _ ankare: Set<String>) -> String {
    let t = escText(text)
    let ns = t as NSString
    var out = ""
    var pos = 0
    for m in HX.hänvisning.finditer(t) {
        out += ns.substring(with: NSRange(location: pos, length: m.start - pos))
        pos = m.end
        let efter = ns.substring(from: m.end)
        var målLag: String?  // nil = denna lag
        if let ext = HX.extern.match(efter) {
            if let år = ext.group("ar") {
                målLag = "sfs-\(år)-\(ext.group("nr")!)"
            } else {
                målLag = LAGNAMN[ext.group("namn")!]
                if målLag == nil {
                    out += m.group(0)!
                    continue
                }
            }
        }
        out += byggLänk(m, kapId, ankare, målLag)
    }
    out += ns.substring(from: pos)
    // "lagen (2025:1053)" → länk till lagens början
    let medLagar = HX.lagRef.sub(out) { m in
        "<a class=\"extern\" href=\"lagbok://sfs-\(m.group(2)!)-\(m.group(3)!)\">\(m.group(0)!)</a>"
    }
    return hårdaMellanslag(medLagar)
}

/// "17 §", "2 a §", "3 kap." får aldrig brytas över två rader.
func hårdaMellanslag(_ t: String) -> String {
    HX.hårt.sub(t) { m in
        m.group(1)! + (m.group(2).map { "\u{00A0}" + $0 } ?? "") + "\u{00A0}" + m.group(3)!
    }
}

private func byggLänk(_ m: PyMatch, _ kapId: String?, _ ankare: Set<String>, _ målLag: String?) -> String {
    func href(_ frag: String) -> String? {
        if let målLag { return "lagbok://\(målLag)#\(frag)" }
        return ankare.contains(frag) ? "#\(frag)" : nil
    }
    func a(_ text: String, _ frag: String) -> String {
        guard let h = href(frag) else { return text }
        let cls = målLag != nil ? " class=\"extern\"" : ""
        return "<a\(cls) href=\"\(h)\">\(text)</a>"
    }
    func numlista(_ lista: String, _ kid: String?) -> String {
        guard let kid else { return lista }
        return HX.numDela.split(lista).map { d in
            HX.num.fullmatch(d) != nil ? a(d, "\(kid)-p\(numId(d))") : d
        }.joined()
    }

    let hel = m.group(0)!
    if let kap = m.group("kap") {
        let kid = "k\(numId(kap))"
        if let pkap = m.group("pkap"), HX.num.fullmatch(pkap) != nil {
            // "29 kap. 2 a §" → en länk till paragrafen
            return a(hel, "\(kid)-p\(numId(pkap))")
        }
        let kapText = a("\(kap) kap.", kid)
        if let pkap = m.group("pkap") {
            let från = kap.pyLen + 5
            let mellan = (hel as NSString).substring(with: NSRange(location: från, length: m.start("pkap") - m.start - från))
            return "\(kapText)\(mellan)\(numlista(pkap, kid)) \(m.group("s1")!)"
        }
        return kapText
    }
    // Paragrafer utan kapitel: inom aktuellt kapitel i denna lag
    if målLag != nil { return hel }  // "24 § lagen (…)" – lagen länkas separat
    let p = m.group("p")!
    if let kapId, HX.num.fullmatch(p) != nil {
        return a(hel, "\(kapId)-p\(numId(p))")
    }
    return "\(numlista(p, kapId)) \(m.group("s2")!)"
}

private func fmt(_ v: String) -> String { v == REGERINGEN ? "den dag regeringen bestämmer" : v }

func etikett(från: String?, till: String?, lagNr: String? = nil) -> String {
    var delar: [String] = []
    if let från, !från.isEmpty { delar.append("Träder i kraft: \(fmt(från))") }
    if let till, !till.isEmpty { delar.append("Upphör att gälla: \(fmt(till))") }
    var s = delar.joined(separator: " · ")
    if let lagNr, !lagNr.isEmpty { s += " (\(lagNr))" }
    return s
}

private func giltighetAttr(_ från: String?, _ till: String?) -> String {
    var s = ""
    if let från, !från.isEmpty { s += " data-fran=\"\(esc(från))\"" }
    if let till, !till.isEmpty { s += " data-till=\"\(esc(till))\"" }
    return s
}

private func htmlStycken(_ stycken: [String], _ kapId: String, _ ankare: Set<String>) -> String {
    stycken.map { s in
        let cls = HX.punkt.match(s) != nil ? " class=\"punkt\"" : ""
        return "<p\(cls)>\(länka(s, kapId, ankare))</p>"
    }.joined(separator: "\n")
}

private func htmlLydelse(_ lyd: Lydelse, _ kapId: String, _ ankare: Set<String>) -> String {
    var s = htmlStycken(lyd.stycken, kapId, ankare)
    if let ä = lyd.ändradGenom, !ä.isEmpty {
        let ref = "<span class=\"andrad\">Lag (\(ä)).</span>"
        if s.hasSuffix("</p>") {
            s = String(s.dropLast(4)) + " " + ref + "</p>"
        } else {
            s += "\n<p>\(ref)</p>"
        }
    }
    return s
}

private func htmlParagraf(_ p: Paragraf, _ kap: Kapitel, _ ankare: Set<String>, _ idag: String) -> String {
    let kapNamn = kap.nummer + (kap.id.hasSuffix("-ny") ? " (ny)" : "")
    var rader = [
        "<div class=\"paragraf\" id=\"\(p.id)\" data-kap=\"\(kapNamn)\" data-p=\"\(p.nummer)\">",
        "<a class=\"pnr\" href=\"#\(p.id)\">\(p.nummer) §</a>",
    ]
    if !p.brottsbeteckningar.isEmpty {
        let noter = p.brottsbeteckningar.map { "<span>\(esc($0))</span>" }.joined()
        rader.append("<aside class=\"marg\">\(noter)</aside>")
    }
    if p.upphävd {
        let genom = p.upphävdGenom.map { " genom lag (\($0))" } ?? ""
        rader.append("<p class=\"upphavd\">Har upphävts\(genom).</p>")
    }
    var visas: [Bool]
    if kap.gällande {
        visas = p.lydelser.map(\.gällande)
    } else {  // hela kapitlet ligger redan i en <details>; visa kapitlets "egen" lydelse direkt
        visas = p.lydelser.map { $0.giltigFrån == nil && $0.giltigTill == nil }
        if !p.lydelser.isEmpty && !visas.contains(true) {
            visas = p.lydelser.map { ärGällande(nil, $0.giltigTill, idag) }
        }
    }
    let numrerade = Array(p.lydelser.enumerated())
    let gällande = numrerade.filter { visas[$0.offset] }
    let övriga = numrerade.filter { !visas[$0.offset] }
    for (i, lyd) in gällande {
        let attr = giltighetAttr(lyd.giltigFrån, lyd.giltigTill)
        rader.append("<div class=\"lydelse gallande\" data-i=\"\(i)\"\(attr) data-etikett=\"\(esc(etikett(från: lyd.giltigFrån, till: lyd.giltigTill, lagNr: lyd.ändradGenom)))\">")
        if let till = lyd.giltigTill, !till.isEmpty {
            rader.append("<p class=\"status upphor\">\(esc(etikett(från: nil, till: till)))</p>")
        }
        rader.append(htmlLydelse(lyd, kap.id, ankare))
        rader.append("</div>")
    }
    if !p.lydelser.isEmpty {
        let dold = gällande.isEmpty ? "" : " hidden"
        rader.append("<p class=\"status kommande ej-ikraft\"\(dold)>Paragrafen har ännu inte trätt i kraft.</p>")
    }
    for (i, lyd) in övriga {
        let klass = (lyd.giltigFrån?.isEmpty == false) ? "kommande" : "upphord"
        let attr = giltighetAttr(lyd.giltigFrån, lyd.giltigTill)
        rader.append("<details class=\"lydelse \(klass)\" data-i=\"\(i)\"\(attr)>")
        rader.append("<summary>\(esc(etikett(från: lyd.giltigFrån, till: lyd.giltigTill, lagNr: lyd.ändradGenom)))</summary>")
        rader.append(htmlLydelse(lyd, kap.id, ankare))
        rader.append("</details>")
    }
    rader.append("</div>")
    return rader.joined(separator: "\n")
}

private func htmlKapitel(_ k: Kapitel, _ ankare: Set<String>, _ idag: String) -> String {
    var rader: [String] = []
    let klass = "kapitel" + (k.gällande ? "" : " ej-gallande")
    rader.append("<section class=\"\(klass)\" id=\"\(k.id)\"\(giltighetAttr(k.giltigFrån, k.giltigTill))>")
    rader.append("<h2 class=\"kaprubrik\"><span class=\"kapnr\">\(k.nummer) kap.</span> <span class=\"kaptitel\">\(esc(k.rubrik))</span></h2>")
    if (k.giltigFrån?.isEmpty == false) || (k.giltigTill?.isEmpty == false) {
        let sklass = k.gällande ? "upphor" : "kommande"
        rader.append("<p class=\"status kapitelstatus \(sklass)\">Kapitlet – \(esc(etikett(från: k.giltigFrån, till: k.giltigTill, lagNr: k.ändradGenom)))</p>")
    }
    for r in k.rubrikLydelser where !r.gällande {
        rader.append("<p class=\"status kommande\">Ny rubrik (\(esc(etikett(från: r.giltigFrån, till: r.giltigTill)))): \(esc(r.text))</p>")
    }
    var body: [String] = []
    for el in k.innehåll {
        switch el {
        case .rubrik(let r):
            let attr = giltighetAttr(r.giltigFrån, r.giltigTill)
            if r.gällande {
                let status = (r.giltigTill?.isEmpty == false)
                    ? " <span class=\"status\">\(esc(etikett(från: r.giltigFrån, till: r.giltigTill)))</span>" : ""
                body.append("<h3\(attr)>\(esc(r.text))\(status)</h3>")
            } else {
                body.append("<h3 class=\"kommande\"\(attr)>\(esc(r.text)) <span class=\"status\">\(esc(etikett(från: r.giltigFrån, till: r.giltigTill)))</span></h3>")
            }
        case .paragraf(let p):
            body.append(htmlParagraf(p, k, ankare, idag))
        case .text(let t):
            body.append("<p>\(länka(t, k.id, ankare))</p>")
        }
    }
    if k.gällande {
        rader += body
    } else {
        rader.append("<details class=\"kapitelinnehall\"><summary>Visa kapitlet (\(k.paragrafer.count) paragrafer)</summary>")
        rader += body
        rader.append("</details>")
    }
    rader.append("</section>")
    return rader.joined(separator: "\n")
}

private func samlaAnkare(_ lag: Lag) -> Set<String> {
    var a = Set<String>()
    for k in lag.allaKapitel {
        a.insert(k.id)
        for p in k.paragrafer { a.insert(p.id) }
    }
    return a
}

/// Pythons str.capitalize()
private func capitalize(_ s: String) -> String {
    s.prefix(1).uppercased() + s.dropFirst().lowercased()
}

func tillHTML(_ lag: Lag) -> String {
    let ankare = samlaAnkare(lag)
    let m = lag.metadata
    var info = ["SFS \(esc(lag.sfsNr))"]
    if let t = m["ändradTom"], !t.isEmpty { info.append("ändrad t.o.m. SFS \(esc(t))") }
    if let u = m["utfärdad"], !u.isEmpty { info.append("utfärdad \(esc(u))") }
    var delar = [
        "<!DOCTYPE html>",
        "<html lang=\"sv\">",
        "<head>",
        "<meta charset=\"utf-8\">",
        "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">",
        "<meta name=\"color-scheme\" content=\"light dark\">",
        "<title>\(esc(lag.titel))</title>",
        "<link rel=\"stylesheet\" href=\"lagbok.css\">",
        "<script src=\"lagbok.js\" defer></script>",
        "</head>",
        "<body data-lag=\"\(lag.id)\" data-byggdatum=\"\(lag.gällandeDatum)\">",
        "<div class=\"lopande\" aria-hidden=\"true\">",
        "<span class=\"lop-lag\">\(esc(lag.kortnamn))</span>",
        "<span class=\"lop-ref\"></span>",
        "<span class=\"lop-sfs\">SFS \(esc(lag.sfsNr))</span>",
        "</div>",
        "<article class=\"lag\">",
        "<header class=\"lagheader\">",
        "<h1>\(esc(lag.titel))</h1>",
        "<p class=\"meta\">\(info.joined(separator: " · "))</p>",
        "<p class=\"meta gallande-datum\">Gällande lydelse per \(lag.gällandeDatum). Källa: Riksdagens öppna data.</p>",
        "</header>",
    ]
    for avd in lag.avdelningar {
        if let nummer = avd.nummer {
            delar.append("<section class=\"avdelning\" id=\"\(avd.id ?? "")\">")
            delar.append("<h2 class=\"avdrubrik\"><span>\(esc(capitalize(nummer)))</span>\(esc(avd.rubrik ?? ""))</h2>")
        }
        for k in avd.kapitel { delar.append(htmlKapitel(k, ankare, lag.gällandeDatum)) }
        if avd.nummer != nil { delar.append("</section>") }
    }
    if !lag.övergångsbestämmelser.isEmpty {
        delar.append("<section class=\"overgang\" id=\"overgang\">")
        delar.append("<details><summary><h2>Övergångsbestämmelser</h2></summary>")
        for ö in lag.övergångsbestämmelser {
            delar.append("<div class=\"overgangspost\" id=\"og-\(ö.sfs.replacingOccurrences(of: ":", with: "-"))\"><h4>\(ö.sfs)</h4>")
            delar += ö.stycken.map { "<p>\(esc($0))</p>" }
            delar.append("</div>")
        }
        delar.append("</details></section>")
    }
    delar += ["</article>", "</body>", "</html>", ""]
    return delar.joined(separator: "\n")
}

/// En post i index.json, som index_post() i lagbok.py.
func indexPost(_ lag: Lag) -> [String: Any] {
    func val(_ s: String?) -> Any { s ?? NSNull() }
    var kapitel: [[String: Any]] = []
    for avd in lag.avdelningar {
        for k in avd.kapitel {
            let status: String
            if k.gällande && k.giltigTill != nil {
                status = "upphör"
            } else if !k.gällande {
                status = "kommande"
            } else {
                status = "gällande"
            }
            let et = etikett(från: k.giltigFrån, till: k.giltigTill, lagNr: k.ändradGenom)
            kapitel.append([
                "id": k.id,
                "nummer": k.nummer,
                "rubrik": k.rubrik,
                "avdelning": val(avd.rubrik),
                "status": status,
                "etikett": et.isEmpty ? NSNull() : et,
                "giltigFrån": val(k.giltigFrån),
                "giltigTill": val(k.giltigTill),
                "rubriker": k.rubrikLydelser.map {
                    ["text": $0.text, "giltigFrån": val($0.giltigFrån), "giltigTill": val($0.giltigTill)] as [String: Any]
                },
            ])
        }
    }
    return [
        "id": lag.id,
        "titel": lag.titel,
        "kortnamn": lag.kortnamn,
        "sfsNr": lag.sfsNr,
        "ändradTom": val(lag.metadata["ändradTom"]),
        "fil": "\(lag.id).html",
        "kapitel": kapitel,
    ]
}
