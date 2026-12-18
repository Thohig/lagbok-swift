import Foundation

/// Innehållet i Laws/index.json (genereras av tools/lagbok.py).
struct LawIndex: Decodable {
    let genererad: String
    let lagar: [Law]
}

struct Law: Decodable, Identifiable, Hashable {
    let id: String          // "sfs-1962-700"
    let titel: String       // "Brottsbalk (1962:700)"
    let kortnamn: String    // "Brottsbalken"
    let sfsNr: String       // "1962:700"
    let andradTom: String?  // "2026:1976"
    let fil: String         // "sfs-1962-700.html"
    let kapitel: [Chapter]

    enum CodingKeys: String, CodingKey {
        case id, titel, kortnamn, sfsNr, fil, kapitel
        case andradTom = "ändradTom"
    }

    /// Kapitlen grupperade per avdelning, i lagens ordning.
    var sections: [ChapterSection] {
        var result: [ChapterSection] = []
        for chapter in kapitel {
            if let last = result.last, last.title == chapter.avdelning {
                result[result.count - 1].chapters.append(chapter)
            } else {
                result.append(ChapterSection(index: result.count, title: chapter.avdelning, chapters: [chapter]))
            }
        }
        return result
    }

    /// Kapitlet som ett ankare ("k27-ny-p3", "k29-p2a", "k3") hör till.
    func chapterID(forAnchor anchor: String) -> Chapter.ID? {
        let chapterPart = anchor.components(separatedBy: "-p").first ?? anchor
        return kapitel.first { $0.id == chapterPart }?.id
    }
}

struct ChapterSection: Identifiable {
    let index: Int
    let title: String?
    var chapters: [Chapter]
    var id: Int { index }
}

struct Chapter: Decodable, Identifiable, Hashable {
    let id: String        // "k27", "k27-ny"
    let nummer: String    // "27", "3 a"
    let avdelning: String?
    let etikett: String?
    /// Datum ("2027-01-01") eller "regeringen bestämmer"; nil = ingen markering.
    let giltigFran: String?
    let giltigTill: String?
    /// Rubrikens versioner när rubriken byts ut vid ett visst datum.
    let rubriker: [Heading]
    private let byggRubrik: String

    struct Heading: Decodable, Hashable {
        let text: String
        let giltigFran: String?
        let giltigTill: String?

        enum CodingKeys: String, CodingKey {
            case text
            case giltigFran = "giltigFrån"
            case giltigTill
        }
    }

    enum Status: String, Decodable {
        case gallande = "gällande"
        case upphor = "upphör"
        case kommande
    }

    enum CodingKeys: String, CodingKey {
        case id, nummer, avdelning, etikett, giltigTill, rubriker
        case giltigFran = "giltigFrån"
        case byggRubrik = "rubrik"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        nummer = try c.decode(String.self, forKey: .nummer)
        avdelning = try c.decodeIfPresent(String.self, forKey: .avdelning)
        etikett = try c.decodeIfPresent(String.self, forKey: .etikett)
        giltigFran = try c.decodeIfPresent(String.self, forKey: .giltigFran)
        giltigTill = try c.decodeIfPresent(String.self, forKey: .giltigTill)
        rubriker = try c.decodeIfPresent([Heading].self, forKey: .rubriker) ?? []
        byggRubrik = try c.decode(String.self, forKey: .byggRubrik)
    }

    /// Status räknad mot dagens datum, inte mot dagen då filerna byggdes.
    var status: Status { status(on: Validity.today()) }

    func status(on day: String) -> Status {
        guard Validity.isInForce(from: giltigFran, until: giltigTill, on: day) else { return .kommande }
        return giltigTill == nil ? .gallande : .upphor
    }

    /// Rubriken som gäller i dag.
    var rubrik: String { rubrik(on: Validity.today()) }

    func rubrik(on day: String) -> String {
        rubriker.first { Validity.isInForce(from: $0.giltigFran, until: $0.giltigTill, on: day) }?.text ?? byggRubrik
    }
}

/// Speglar är_gällande() i tools/lagbok.py och gäller() i lagbok.js.
enum Validity {
    static let government = "regeringen bestämmer"

    static func isInForce(from: String?, until: String?, on day: String) -> Bool {
        if let from, from == government || from > day { return false }
        if let until, until != government, until <= day { return false }
        return true
    }

    /// Dagens datum som "ÅÅÅÅ-MM-DD" i lokal tid. För test kan ett annat datum sättas med
    /// `defaults write se.lagbok.Lagbok simuleratDatum 2027-07-01` (ta bort med `defaults delete`).
    static func today(_ date: Date = .now) -> String {
        if let simulated = UserDefaults.standard.string(forKey: "simuleratDatum"),
           simulated.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
            return simulated
        }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

/// En begäran om att visa ett ankare (eller början av lagen om anchor är nil).
/// `token` gör att samma ankare kan begäras flera gånger.
struct ScrollRequest: Equatable {
    let lawID: Law.ID
    let anchor: String?
    let token = UUID()
}

struct FindRequest: Equatable {
    let text: String
    let backwards: Bool
    let token = UUID()
}

/// En plats att gå tillbaka till.
struct Location: Equatable {
    let lawID: Law.ID
    let chapterID: Chapter.ID?
}
