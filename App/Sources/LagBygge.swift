import Foundation

/// Bygger HTML och index-poster ur Riksdagens råtext med Swift-tolkaren.
enum LagBygge {
    struct Resultat {
        let html: String
        let indexPost: [String: Any]
        let antalKapitel: Int
        let antalParagrafer: Int
        let ändradTom: String?
    }

    /// Det appen behöver ur dokumentets metadata (dokumentstatus i {id}.json).
    struct Metadata: Equatable {
        var ändradTom: String?
        var upphävd: String?
        var upphävdGenom: String?

        /// Som upphävande() i lagbok.py, plus "t.o.m. SFS …" ur subtitel.
        init(json data: Data) {
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let status = json["dokumentstatus"] as? [String: Any] else { return }
            if let subtitel = (status["dokument"] as? [String: Any])?["subtitel"] as? String {
                ändradTom = PyRegex(#"(\d{4}:\d+)"#).search(subtitel)?.group(1)
            }
            let uppgiftsfält = (status["dokuppgift"] as? [String: Any])?["uppgift"]
            let uppgifter = (uppgiftsfält as? [[String: Any]]) ?? ((uppgiftsfält as? [String: Any]).map { [$0] } ?? [])
            var fält: [String: String] = [:]
            for u in uppgifter {
                if let kod = u["kod"] as? String { fält[kod] = ((u["text"] as? String) ?? "").strip }
            }
            let datum = String((fält["upphavd"] ?? "").prefix(10))
            upphävd = datum.isEmpty ? nil : datum
            let genom = PyRegex(#"^SFS\s*"#).sub(fält["upphnr"] ?? "") { _ in "" }
            upphävdGenom = genom.isEmpty ? nil : genom
        }

        init() {}
    }

    static func bygg(id: String, text: String, kortnamn: String, grupp: String?, metadata: Metadata, idag: String) -> Resultat {
        let lag = tolka(dokId: id, text: text, kortnamn: kortnamn, idag: idag)
        lag.grupp = grupp
        lag.upphävd = metadata.upphävd
        lag.upphävdGenom = metadata.upphävdGenom
        return Resultat(
            html: tillHTML(lag),
            indexPost: indexPost(lag),
            antalKapitel: lag.allaKapitel.count,
            antalParagrafer: lag.allaKapitel.reduce(0) { $0 + $1.paragrafer.count },
            ändradTom: lag.metadata["ändradTom"]
        )
    }

    static func indexJSON(genererad: String, poster: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: ["genererad": genererad, "lagar": poster] as [String: Any],
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
    }

    /// `Lagbok --bygg-lagar <rådatamapp> <utmapp> <datum>`: bygger alla lagar i appens
    /// index.json från <rådatamapp>/{id}.text, för jämförelse med tools/lagbok.py.
    static func kommandorad(raw: URL, ut: URL, idag: String) -> Int32 {
        do {
            guard let laws = Bundle.main.url(forResource: "Laws", withExtension: nil) else { return 2 }
            let index = try JSONDecoder().decode(LawIndex.self, from: Data(contentsOf: laws.appending(path: "index.json")))
            try FileManager.default.createDirectory(at: ut, withIntermediateDirectories: true)
            var poster: [[String: Any]] = []
            for law in index.lagar {
                let start = Date()
                let text = try String(contentsOf: raw.appending(path: "\(law.id).text"), encoding: .utf8)
                let meta = (try? Data(contentsOf: raw.appending(path: "\(law.id).json"))).map { Metadata(json: $0) } ?? Metadata()
                let r = bygg(id: law.id, text: text, kortnamn: law.kortnamn, grupp: law.grupp, metadata: meta, idag: idag)
                try r.html.write(to: ut.appending(path: "\(law.id).html"), atomically: true, encoding: .utf8)
                poster.append(r.indexPost)
                print("\(law.kortnamn): \(r.antalKapitel) kapitel, \(r.antalParagrafer) paragrafer, \(String(format: "%.2f", Date().timeIntervalSince(start))) s")
            }
            try indexJSON(genererad: idag, poster: poster).write(to: ut.appending(path: "index.json"))
            return 0
        } catch {
            FileHandle.standardError.write(Data("Fel: \(error)\n".utf8))
            return 1
        }
    }
}
