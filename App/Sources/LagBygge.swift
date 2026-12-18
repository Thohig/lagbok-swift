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

    static func bygg(id: String, text: String, kortnamn: String, idag: String) -> Resultat {
        let lag = tolka(dokId: id, text: text, kortnamn: kortnamn, idag: idag)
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
                let r = bygg(id: law.id, text: text, kortnamn: law.kortnamn, idag: idag)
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
