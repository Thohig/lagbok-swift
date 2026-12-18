import Foundation

// Swift-version av tools/rattsfall.py: straffrättsliga NJA-avgöranden från 2011 och framåt.
// Python-skriptet är facit. `Lagbok --bygg-rattsfall` jämförs mot dess utdata i
// tools/test_swift_paritet.py. I appen används koden av "Uppdatera lagar och rättsfall".

enum Rattsfall {
    static let api = "https://rattspraxis.etjanst.domstol.se/api/v1"
    static let från = "2011-01-01"
    static let grupp = "Rättsfall · NJA"

    /// Hur urvalet är gjort, överst i rättsfallslistan och som hjälptext på knappen.
    static let urval = """
        Högsta domstolens referat i Nytt juridiskt arkiv (NJA) från 2011 och framåt, \
        som är brottmål (B-mål) eller hänvisar till appens straff- och processlagar \
        eller till rättegångsbalkens brottmålskapitel (19–31 och 45–51 kap.). \
        Avgöranden som ännu inte publicerats i NJA och notisfall ingår inte. \
        Källa: Domstolsverkets söktjänst för rättspraxis.
        """

    static let strafflagar: Set<String> = [
        "1962:700", "1964:163", "1968:64", "1951:649", "2000:1225", "1971:69", "2014:307",
        "2022:666", "2014:406", "1993:1617", "2026:408", "1964:167", "1991:2041", "1991:1137",
        "1991:1129", "2018:1251", "2025:1053", "2010:610", "1947:948", "1984:387", "2010:611",
        "1988:688", "2020:62", "1988:609", "1998:714", "1998:620", "1957:668", "2003:1156",
        "1988:254", "2007:612", "2018:1250", "1979:189",
    ]
    static let rbBrottmål = Set(19...31).union(45...51)

    /// Ordningen spelar roll: första träffen vinner, som i Pythons dict.
    static let lagnamn: [(String, String)] = [
        ("brottsbalken", "sfs-1962-700"),
        ("rättegångsbalken", "sfs-1942-740"),
        ("regeringsformen", "sfs-1974-152"),
        ("narkotikastrafflagen", "sfs-1968-64"),
        ("utlänningslagen", "sfs-2005-716"),
        ("polislagen", "sfs-1984-387"),
        ("skattebrottslagen", "sfs-1971-69"),
        ("terroristbrottslagen", "sfs-2022-666"),
        ("ordningslagen", "sfs-1993-1617"),
        ("fängelselagen", "sfs-2010-610"),
        ("häkteslagen", "sfs-2010-611"),
        ("rättshjälpslagen", "sfs-1996-1619"),
        ("vapenlagen", "sfs-2026-408"),
        ("offentlighets- och sekretesslagen", "sfs-2009-400"),
        ("skadeståndslagen", "sfs-1972-207"),
        ("delgivningslagen", "sfs-2010-1932"),
        ("bidragsbrottslagen", "sfs-2007-612"),
        ("körkortslagen", "sfs-1998-488"),
        ("bötesverkställighetslagen", "sfs-1979-189"),
    ]

    static let typnamn = [
        "PREJUDIKAT": "Prejudikat",
        "VAGLEDANDE_MEN_EJ_PREJUDICERANDE": "Vägledande",
        "PROVNINGSTILLSTAND": "Prövningstillstånd",
        "FORHANDSAVGORANDE": "Förhandsavgörande",
    ]

    private enum R {
        static let nja = PyRegex(#"^NJA (\d{4}) s\. (\d+)$"#)
        static let njaIText = PyRegex(#"NJA (\d{4}) s\. (\d+)"#)
        static let sfs = PyRegex(#"\((\d{4}):(\d+)\)"#)
        static let num = #"\d+(?: [a-z])?"#
        static let kapPar = PyRegex("(\(num)) kap\\. ((?:\(num))(?:(?:, | och )\(num))*) §")
        static let kap = PyRegex("(\(num)) kap\\.")
        static let par = PyRegex("^((?:\(num))(?:(?:, | och )\(num))*) §")
        static let listdelare = PyRegex(", | och ")
        static let ekmr = PyRegex("europakonventionen|europeiska konventionen angående skydd för de mänskliga")
        static let artikel = PyRegex(#"(?i)^artikel (\d+)"#)
        static let protokoll = PyRegex(#"(?i)protokoll(?:et)? nr (\d+)"#)
        static let rbKap = PyRegex(#"^\s*(\d+)\s*kap\..*rättegångsbalken"#)
        static let skript = PyRegex(#"(?si)<(script|style|iframe|object)\b[^>]*>.*?</\1\s*>"#)
        static let kommentar = PyRegex(#"(?s)<!--.*?-->"#)
        static let tagg = PyRegex(#"<(/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>"#)
        static let indrag = PyRegex(#"margin-left\s*:\s*[1-9]"#)
        static let instans = PyRegex(
            #"<p>((?:[A-ZÅÄÖ][\w\- ]{0,40} )?(?:tingsrätt|hovrätt)|Hovrätten (?:för|över) [\w ]{1,40}|Högsta domstolen)</p>"#)
        static let domskäl = PyRegex(#"<p>(Domskäl|Domslut|Skäl|Beslut|Bakgrund|Domskälen|Skälen för avgörandet)</p>"#)
        static let id = PyRegex(#"\sid="([^"]+)""#)
    }

    static let ekmr = "sfs-1994-1219"
    static let tillåtna: Set<String> = ["h1", "h2", "h3", "h4", "p", "i", "em", "b", "strong", "u", "br", "ul", "ol",
                                        "li", "table", "thead", "tbody", "tr", "td", "th", "blockquote", "sup", "sub"]
    static let rubriknivå = ["h1": "h3", "h2": "h4", "h3": "h5", "h4": "h5"]

    typealias Publicering = [String: Any]
    typealias Lagankare = [String: Set<String>]

    // MARK: - Hjälp

    private static func str(_ p: Publicering, _ key: String) -> String { p[key] as? String ?? "" }
    private static func strängar(_ p: Publicering, _ key: String) -> [String] { p[key] as? [String] ?? [] }
    private static func lista(_ p: Publicering, _ key: String) -> [[String: Any]] { p[key] as? [[String: Any]] ?? [] }

    /// " ".join(s.split())
    static func normalisera(_ s: String) -> String {
        s.unicodeScalars.split(whereSeparator: { $0.properties.isWhitespace })
            .map { String(String.UnicodeScalarView($0)) }
            .joined(separator: " ")
    }

    // MARK: - Urval

    static func njaNummer(_ p: Publicering) -> (Int, Int)? {
        for r in strängar(p, "referatNummerLista") {
            if let m = R.nja.match(r.strip), let år = Int(m.group(1)!), let sida = Int(m.group(2)!) {
                return (år, sida)
            }
        }
        return nil
    }

    static func straffrättsligt(_ p: Publicering) -> Bool {
        if strängar(p, "malNummerLista").contains(where: { $0.strip.uppercased().hasPrefix("B") }) { return true }
        for l in lista(p, "lagrumLista") {
            if strafflagar.contains((l["sfsNummer"] as? String ?? "").strip) { return true }
            if let m = R.rbKap.match(l["referens"] as? String ?? ""), let k = Int(m.group(1)!), rbBrottmål.contains(k) {
                return true
            }
        }
        return false
    }

    /// Straffrättsliga NJA-referat från `från`, utan dubbletter (API:et kan ge samma publicering två gånger).
    static func urval(_ publiceringar: [Publicering], från: String = Rattsfall.från) -> [Publicering] {
        var sedda = Set<String>()
        var ut: [Publicering] = []
        for p in publiceringar where !sedda.contains(str(p, "id")) {
            if str(p, "publiceringsform") == "REFERAT" && str(p, "avgorandedatum") >= från
                && njaNummer(p) != nil && straffrättsligt(p) {
                sedda.insert(str(p, "id"))
                ut.append(p)
            }
        }
        return ut.sorted { njaNummer($0)! < njaNummer($1)! }
    }

    static func fallID(_ p: Publicering) -> String {
        let (år, sida) = njaNummer(p)!
        return "nja-\(år)-s\(sida)"
    }

    // MARK: - Lagrum → ankare

    private static func numID(_ n: String) -> String { n.replacingOccurrences(of: " ", with: "") }

    static func lagFör(_ lagrum: [String: Any], _ lagar: Lagankare) -> String? {
        let ref = (lagrum["referens"] as? String ?? "").lowercased()
        var sfs = (lagrum["sfsNummer"] as? String ?? "").strip
        if sfs.isEmpty, let m = R.sfs.search(ref) { sfs = "\(m.group(1)!):\(m.group(2)!)" }
        if !sfs.isEmpty {
            let kandidat = "sfs-" + sfs.replacingOccurrences(of: ":", with: "-")
            return lagar[kandidat] != nil ? kandidat : nil
        }
        if R.ekmr.search(ref) != nil, lagar[ekmr] != nil { return ekmr }
        for (namn, lagID) in lagnamn where ref.contains(namn) && lagar[lagID] != nil {
            return lagID
        }
        return nil
    }

    static func ankareFör(_ lagrum: [String: Any], _ lagar: Lagankare) -> [(String, String)] {
        guard let lagID = lagFör(lagrum, lagar), let ankare = lagar[lagID] else { return [] }
        let ref = (lagrum["referens"] as? String ?? "").strip
        if lagID == ekmr {
            guard let m = R.artikel.match(ref) else { return [] }
            let prot = R.protokoll.search(ref)
            let mål = (prot.map { "p\($0.group(1)!)-" } ?? "") + "art\(m.group(1)!)"
            return ankare.contains(mål) ? [(lagID, mål)] : []
        }
        if let m = R.kapPar.search(ref) {
            let kid = "k\(numID(m.group(1)!))"
            let träffar = R.listdelare.split(m.group(2)!)
                .map { "\(kid)-p\(numID($0))" }
                .filter { ankare.contains($0) }
                .map { (lagID, $0) }
            if !träffar.isEmpty { return träffar }
            return ankare.contains(kid) ? [(lagID, kid)] : []
        }
        if let m = R.kap.search(ref) {
            let kid = "k\(numID(m.group(1)!))"
            return ankare.contains(kid) ? [(lagID, kid)] : []
        }
        if let m = R.par.match(ref) {
            return R.listdelare.split(m.group(1)!)
                .map { "lagtext-p\(numID($0))" }
                .filter { ankare.contains($0) }
                .map { (lagID, $0) }
        }
        return []
    }

    /// Alla id:n i varje lags HTML-fil.
    static func lagankare(_ katalog: URL) throws -> Lagankare {
        let index = try JSONDecoder().decode(LawIndex.self, from: Data(contentsOf: katalog.appending(path: "index.json")))
        var ut: Lagankare = [:]
        for lag in index.lagar {
            let html = try String(contentsOf: katalog.appending(path: lag.fil), encoding: .utf8)
            ut[lag.id] = Set(R.id.finditer(html).map { $0.group(1)! })
        }
        return ut
    }

    // MARK: - HTML

    static func städa(_ innehåll: String) -> String {
        var t = R.skript.sub(innehåll) { _ in "" }
        t = R.kommentar.sub(t) { _ in "" }
        t = R.tagg.sub(t) { m in
            let slut = m.group(1) ?? "", attr = m.group(3) ?? ""
            var namn = m.group(2)!.lowercased()
            guard tillåtna.contains(namn) else { return "" }
            namn = rubriknivå[namn] ?? namn
            if slut.isEmpty, namn == "p", R.indrag.search(attr) != nil { return #"<p class="indrag">"# }
            return "<\(slut)\(namn)>"
        }.strip
        t = R.instans.sub(t) { "<h3>\($0.group(1)!)</h3>" }
        return R.domskäl.sub(t) { "<h4>\($0.group(1)!)</h4>" }
    }

    static func länkaNJA(_ t: String, _ finns: Set<String>) -> String {
        R.njaIText.sub(t) { m in
            let fid = "nja-\(m.group(1)!)-s\(m.group(2)!)"
            guard finns.contains(fid) else { return m.group(0)! }
            return #"<a class="extern" href="lagbok://nja-\#(m.group(1)!)#\#(fid)">\#(m.group(0)!)</a>"#
        }
    }

    /// utdrag() i rattsfall.py
    static func utdrag(_ text0: String, _ max: Int = 90) -> String {
        let text = normalisera(text0)
        let tecken = Array(text.unicodeScalars)
        guard tecken.count > max else { return text }
        var kort = String(String.UnicodeScalarView(tecken[..<max]))
        if let mellanslag = kort.range(of: " ", options: .backwards) {
            kort = String(kort[..<mellanslag.lowerBound])
        }
        while let sista = kort.unicodeScalars.last, " ,;:–-".unicodeScalars.contains(sista) {
            kort = String(String.UnicodeScalarView(kort.unicodeScalars.dropLast()))
        }
        return kort + "…"
    }

    static func lagrumHTML(_ p: Publicering, _ lagar: Lagankare) -> String {
        var delar: [String] = []
        for l in lista(p, "lagrumLista") {
            let ref = normalisera(l["referens"] as? String ?? "")
            if ref.isEmpty { continue }
            if let (lagID, ankare) = ankareFör(l, lagar).first {
                delar.append(#"<a class="extern" href="lagbok://\#(lagID)#\#(ankare)">\#(esc(ref))</a>"#)
            } else {
                delar.append(esc(ref))
            }
        }
        return delar.joined(separator: "; ")
    }

    static func fallHTML(_ p: Publicering, _ lagar: Lagankare, _ finns: Set<String>) -> String {
        let (år, sida) = njaNummer(p)!
        let fid = fallID(p)
        var meta = ["Högsta domstolen", str(p, "avgorandedatum")]
        meta += strängar(p, "malNummerLista").map(\.strip)
        meta += strängar(p, "referatNummerLista").map(\.strip).filter { R.nja.match($0) == nil }
        if let typ = typnamn[str(p, "typ")] { meta.append(typ) }
        var rader = [#"<section class="rattsfall" id="\#(fid)" data-sida="\#(sida)">"#,
                     #"<header class="rf-huvud">"#,
                     "<h2>NJA \(år) s. \(sida)</h2>"]
        let namn = str(p, "benamning").strip
        if !namn.isEmpty { rader.append(#"<p class="rf-namn">\#(esc(namn))</p>"#) }
        rader.append(#"<p class="meta">\#(esc(meta.filter { !$0.isEmpty }.joined(separator: " · ")))</p>"#)
        rader.append("</header>")
        let sf = normalisera(str(p, "sammanfattning"))
        if !sf.isEmpty { rader.append(#"<p class="rf-sammanfattning">\#(länkaNJA(esc(sf), finns))</p>"#) }
        var fakta: [String] = []
        let lr = lagrumHTML(p, lagar)
        if !lr.isEmpty { fakta.append("<dt>Lagrum</dt><dd>\(lr)</dd>") }
        let ord = strängar(p, "nyckelordLista").filter { !$0.strip.isEmpty }.map(normalisera)
        if !ord.isEmpty { fakta.append("<dt>Sökord</dt><dd>\(esc(ord.joined(separator: ", ")))</dd>") }
        let hänv = lista(p, "hanvisadePubliceringarLista").map { normalisera($0["fritext"] as? String ?? "") }.filter { !$0.isEmpty }
        if !hänv.isEmpty { fakta.append("<dt>Rättsfall</dt><dd>\(länkaNJA(esc(hänv.joined(separator: "; ")), finns))</dd>") }
        if !fakta.isEmpty { rader.append(#"<dl class="rf-fakta">"# + fakta.joined() + "</dl>") }
        let inn = str(p, "innehall")
        if !inn.isEmpty { rader.append("<div class=\"rf-referat\">\n\(länkaNJA(städa(inn), finns))\n</div>") }
        rader.append("</section>")
        return rader.joined(separator: "\n")
    }

    static func årHTML(_ år: Int, _ fall: [Publicering], _ lagar: Lagankare, _ finns: Set<String>, _ genererad: String) -> String {
        let huvud = """
        <!DOCTYPE html>
        <html lang="sv">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="light dark">
        <title>NJA \(år)</title>
        <link rel="stylesheet" href="lagbok.css">
        <script src="lagbok.js" defer></script>
        </head>
        <body data-lag="nja-\(år)" data-byggdatum="\(genererad)">
        <div class="lopande" aria-hidden="true">
        <span class="lop-lag">Nytt juridiskt arkiv</span>
        <span class="lop-ref"></span>
        <span class="lop-sfs">NJA \(år)</span>
        </div>
        <article class="lag rattsfallsamling">
        <header class="lagheader">
        <h1>Nytt juridiskt arkiv \(år)</h1>
        <p class="meta">Högsta domstolens straffrättsliga avgöranden · \(fall.count) referat</p>
        <p class="meta gallande-datum">Hämtat \(genererad). Källa: Domstolsverkets rättspraxis.</p>
        </header>

        """
        let kropp = fall.map { fallHTML($0, lagar, finns) }.joined(separator: "\n")
        return huvud + kropp + "\n</article>\n</body>\n</html>\n"
    }

    // MARK: - Index och noter

    /// söktext() i rattsfall.py
    static func söktext(_ p: Publicering) -> String {
        let (år, sida) = njaNummer(p)!
        var delar = ["NJA \(år) s. \(sida)", str(p, "benamning")]
        delar += strängar(p, "malNummerLista")
        delar += strängar(p, "nyckelordLista")
        delar += lista(p, "lagrumLista").map { $0["referens"] as? String ?? "" }
        delar.append(str(p, "sammanfattning"))
        return normalisera(delar.joined(separator: " "))
    }

    static func årPost(_ år: Int, _ fall: [Publicering], _ lagar: Lagankare) -> [String: Any] {
        let kapitel: [[String: Any]] = fall.map { p in
            let (_, sida) = njaNummer(p)!
            let namn = str(p, "benamning").strip
            let falletsLagar = Set(lista(p, "lagrumLista").compactMap { lagFör($0, lagar) }).sorted()
            return [
                "id": fallID(p), "nummer": "", "visning": "s. \(sida)",
                "rubrik": namn.isEmpty ? utdrag(str(p, "sammanfattning")) : namn,
                "avdelning": NSNull(), "etikett": NSNull(), "giltigFrån": NSNull(), "giltigTill": NSNull(),
                "rubriker": [Any](), "paragrafer": [Any](),
                "söktext": söktext(p), "lagar": falletsLagar, "prejudikat": str(p, "typ") == "PREJUDIKAT",
            ]
        }
        return [
            "id": "nja-\(år)", "titel": "Nytt juridiskt arkiv \(år)", "kortnamn": "NJA \(år)",
            "sfsNr": "", "undertitel": "\(fall.count) avgöranden", "ändradTom": NSNull(),
            "fil": "nja-\(år).html", "grupp": grupp, "kapitel": kapitel,
        ]
    }

    /// En not: [referat, dokument-id, fall-id, namn].
    typealias Not = [String]
    typealias Noter = [String: [String: [Not]]]

    static func noter(_ fall: [Publicering], _ lagar: Lagankare) -> Noter {
        var ut: Noter = [:]
        for p in fall.sorted(by: { njaNummer($0)! > njaNummer($1)! }) {
            let (år, sida) = njaNummer(p)!
            let post = ["NJA \(år) s. \(sida)", "nja-\(år)", fallID(p), str(p, "benamning").strip]
            for l in lista(p, "lagrumLista") {
                for (lagID, ankare) in ankareFör(l, lagar) {
                    var noter = ut[lagID, default: [:]][ankare, default: []]
                    if !noter.contains(post) { noter.append(post) }
                    ut[lagID, default: [:]][ankare] = noter
                }
            }
        }
        return ut
    }

    static func noterJS(_ noter: Noter) throws -> String {
        let json = try JSONSerialization.data(withJSONObject: noter, options: [.sortedKeys, .withoutEscapingSlashes])
        return "window.LAGBOK_RATTSFALL = " + String(decoding: json, as: UTF8.self) + ";\n"
    }

    static func indexJSON(genererad: String, senastPublicerad: String, poster: [[String: Any]]) throws -> Data {
        let index: [String: Any] = ["genererad": genererad, "senastPublicerad": senastPublicerad, "lagar": poster]
        return try JSONSerialization.data(withJSONObject: index, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Den senaste publiceringstiden bland avgörandena, t.ex. "2026-12-11T09:00:00".
    static func senastPublicerad(_ fall: [Publicering]) -> String {
        fall.map { str($0, "publiceringstid") }.max() ?? ""
    }

    struct Bygge {
        var årsfiler: [Int: String] = [:]
        var poster: [Int: [String: Any]] = [:]
        var noter: Noter = [:]
    }

    /// Bygger årgångarna för de valda avgörandena. `finns` är alla fall som kan länkas till.
    static func bygg(_ fall: [Publicering], _ lagar: Lagankare, finns: Set<String>, genererad: String) -> Bygge {
        var perÅr: [Int: [Publicering]] = [:]
        for p in fall { perÅr[njaNummer(p)!.0, default: []].append(p) }
        var b = Bygge()
        for (år, lista) in perÅr {
            b.årsfiler[år] = årHTML(år, lista, lagar, finns, genererad)
            b.poster[år] = årPost(år, lista, lagar)
        }
        b.noter = noter(fall, lagar)
        return b
    }

    // MARK: - Hämtning

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120
        config.httpAdditionalHeaders = ["User-Agent": "Lagbok (macOS)"]
        return URLSession(configuration: config)
    }()

    /// Högsta domstolens publiceringar, nyast först efter `fält` ("avgorandedatum" eller
    /// "publiceringstid"), tills fältet är före `från`.
    static func hämta(från: String, fält: String = "avgorandedatum") async throws -> [Publicering] {
        var ut: [Publicering] = []
        var sida = 0
        while true {
            var req = URLRequest(url: URL(string: "\(api)/sok")!)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            let body: [String: Any] = [
                "antalPerSida": 100, "asc": false, "sidIndex": sida, "sortorder": fält,
                "filter": ["domstolKodLista": ["HDO"], "datumFran": "", "datumTill": ""],
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await session.data(for: req)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw LawUpdater.UpdateError.http(http.statusCode)
            }
            let svar = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let lista = svar?["publiceringLista"] as? [Publicering] ?? []
            ut += lista.filter { str($0, fält) >= från }
            if lista.isEmpty || str(lista.last!, fält) < från { return ut }
            sida += 1
            try await Task.sleep(for: .milliseconds(300))
        }
    }

    // MARK: - Uppdatering

    struct Uppdatering {
        var nya: Int
        var årsfiler: [String: String]   // filnamn → HTML
        var index: Data
        var noterJS: String
    }

    /// Marginal bakåt från den senaste kända publiceringen när nya avgöranden söks.
    static let marginalDagar = 14

    /// Söker nya avgöranden och bygger om de årgångar de hör till; äldre årgångar i `katalog`
    /// behålls. Returnerar nil om inget nytt har publicerats.
    ///
    /// Steg 1 hämtar bara det som publicerats sedan den senaste kända publiceringen (minus
    /// marginalen), sorterat på publiceringstid, oftast en enda sida. Först om det finns nya
    /// NJA-avgöranden hämtas de berörda årgångarna i sin helhet (steg 2), eftersom en årgång
    /// byggs om från alla sina avgöranden.
    static func uppdatera(katalog: URL, lagkatalog: URL, idag: String) async throws -> Uppdatering? {
        let gamla = (try? Data(contentsOf: katalog.appending(path: "rattsfall.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let gamlaPoster = gamla?["lagar"] as? [[String: Any]] ?? []
        let gamlaFall = Set(gamlaPoster.flatMap { ($0["kapitel"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String } })
        let gammalSenast = gamla?["senastPublicerad"] as? String ?? ""

        // Steg 1: vad har publicerats sedan sist?
        let årNu = Int(idag.prefix(4)) ?? 2026
        let sökFrån = sökgräns(senastPublicerad: gammalSenast) ?? "\(årNu - 1)-01-01"
        let nyligen = urval(try await hämta(från: sökFrån, fält: "publiceringstid"))
        let nyaÅr = Set(nyligen.filter { !gamlaFall.contains(fallID($0)) }.map { njaNummer($0)!.0 })
        guard let förstaÅr = nyaÅr.min() else { return nil }

        // Steg 2: hela årgångarna från det äldsta år som har ett nytt avgörande. NJA-året är
        // nästan alltid avgörandets år; med en månads marginal kommer även undantagen med.
        try await Task.sleep(for: .milliseconds(300))
        let fall = urval(try await hämta(från: "\(förstaÅr - 1)-12-01"))
            .filter { njaNummer($0)!.0 >= förstaÅr }
        let nyaFall = fall.map(fallID)
        let antalNya = Set(nyaFall).subtracting(gamlaFall).count
        if antalNya == 0 { return nil }

        let lagar = try lagankare(lagkatalog)
        let byggda = Set(fall.map { njaNummer($0)!.0 })
        let behållna = gamlaPoster.filter { post in
            guard let id = post["id"] as? String, let år = Int(id.dropFirst(4)) else { return false }
            return !byggda.contains(år)
        }
        let finns = Set(behållna.flatMap { ($0["kapitel"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String } })
            .union(nyaFall)
        let b = bygg(fall, lagar, finns: finns, genererad: idag)

        // Noter: behåll de äldre årgångarnas, lägg till de nya, nyast först.
        var noter = gamlaNoter(katalog)
        for (lag, perAnkare) in noter {
            for (ankare, lista) in perAnkare {
                noter[lag]![ankare] = lista.filter { not in
                    not.count > 1 && !byggda.contains(Int(not[1].dropFirst(4)) ?? 0)
                }
            }
        }
        for (lag, perAnkare) in b.noter {
            for (ankare, lista) in perAnkare {
                noter[lag, default: [:]][ankare, default: []] += lista
            }
        }
        for (lag, perAnkare) in noter {
            for (ankare, lista) in perAnkare {
                noter[lag]![ankare] = lista.sorted { nyckel($0) > nyckel($1) }
                if noter[lag]![ankare]!.isEmpty { noter[lag]![ankare] = nil }
            }
        }

        var poster = behållna
        for år in b.poster.keys { poster.append(b.poster[år]!) }
        poster.sort { ($0["id"] as? String ?? "") > ($1["id"] as? String ?? "") }
        return Uppdatering(
            nya: antalNya,
            årsfiler: Dictionary(uniqueKeysWithValues: b.årsfiler.map { ("nja-\($0.key).html", $0.value) }),
            index: try indexJSON(genererad: idag, senastPublicerad: max(gammalSenast, senastPublicerad(fall)), poster: poster),
            noterJS: try noterJS(noter)
        )
    }

    /// "2026-12-11T09:00:00" minus marginalen → "2026-11-27". nil om datumet saknas.
    static func sökgräns(senastPublicerad: String) -> String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Stockholm")
        f.dateFormat = "yyyy-MM-dd"
        guard senastPublicerad.count >= 10, let datum = f.date(from: String(senastPublicerad.prefix(10))),
              let gräns = Calendar(identifier: .gregorian).date(byAdding: .day, value: -marginalDagar, to: datum)
        else { return nil }
        return f.string(from: gräns)
    }

    private static func nyckel(_ not: Not) -> (Int, Int) {
        guard let m = R.nja.match(not.first ?? "") else { return (0, 0) }
        return (Int(m.group(1)!) ?? 0, Int(m.group(2)!) ?? 0)
    }

    private static func gamlaNoter(_ katalog: URL) -> Noter {
        guard let text = try? String(contentsOf: katalog.appending(path: "rattsfall.js"), encoding: .utf8),
              let start = text.firstIndex(of: "{"), let slut = text.lastIndex(of: "}") else { return [:] }
        let json = Data(text[start...slut].utf8)
        return (try? JSONSerialization.jsonObject(with: json) as? Noter) ?? [:]
    }

    // MARK: - Kommandorad

    /// `Lagbok --bygg-rattsfall <nja.json> <lagkatalog> <utmapp> <datum>`, för jämförelse med rattsfall.py.
    static func kommandorad(raw: URL, lagkatalog: URL, ut: URL, idag: String) -> Int32 {
        do {
            let publiceringar = try JSONSerialization.jsonObject(with: Data(contentsOf: raw)) as? [Publicering] ?? []
            let fall = urval(publiceringar)
            let b = bygg(fall, try lagankare(lagkatalog), finns: Set(fall.map(fallID)), genererad: idag)
            try FileManager.default.createDirectory(at: ut, withIntermediateDirectories: true)
            for (år, html) in b.årsfiler {
                try html.write(to: ut.appending(path: "nja-\(år).html"), atomically: true, encoding: .utf8)
            }
            let poster = b.poster.keys.sorted(by: >).map { b.poster[$0]! }
            try indexJSON(genererad: idag, senastPublicerad: senastPublicerad(fall), poster: poster)
                .write(to: ut.appending(path: "rattsfall.json"))
            try noterJS(b.noter).write(to: ut.appending(path: "rattsfall.js"), atomically: true, encoding: .utf8)
            print("\(fall.count) avgöranden i \(b.årsfiler.count) årgångar")
            return 0
        } catch {
            FileHandle.standardError.write(Data("Fel: \(error)\n".utf8))
            return 1
        }
    }
}
