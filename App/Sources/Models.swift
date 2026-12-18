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
    let grupp: String?      // "Straffrätt"
    /// Ett omtryck ersätter lagtexten detta datum; lagen byggs då om vid nästa uppdatering.
    let byggOm: String?
    /// Datum då hela lagen upphör ("2014-07-01") och lagen som upphäver den ("2014:406").
    let upphavd: String?
    let upphavdGenom: String?
    /// De senaste ändrings-SFS:erna, nyast först.
    let andringar: [Amendment]
    /// Raden under namnet i stället för "SFS …", t.ex. "38 avgöranden" för en NJA-årgång.
    let undertitel: String?

    /// En årgång av rättsfallssamlingen (rattsfall.json), inte en lag.
    var arRattsfall: Bool { id.hasPrefix("nja-") }

    /// "SFS 1962:700" för en lag, "38 avgöranden" för en NJA-årgång.
    var referensrad: String { undertitel ?? "SFS \(sfsNr)" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        titel = try c.decode(String.self, forKey: .titel)
        kortnamn = try c.decode(String.self, forKey: .kortnamn)
        sfsNr = try c.decode(String.self, forKey: .sfsNr)
        andradTom = try c.decodeIfPresent(String.self, forKey: .andradTom)
        fil = try c.decode(String.self, forKey: .fil)
        kapitel = try c.decode([Chapter].self, forKey: .kapitel)
        grupp = try c.decodeIfPresent(String.self, forKey: .grupp)
        byggOm = try c.decodeIfPresent(String.self, forKey: .byggOm)
        upphavd = try c.decodeIfPresent(String.self, forKey: .upphavd)
        upphavdGenom = try c.decodeIfPresent(String.self, forKey: .upphavdGenom)
        andringar = try c.decodeIfPresent([Amendment].self, forKey: .andringar) ?? []
        undertitel = try c.decodeIfPresent(String.self, forKey: .undertitel)
    }

    enum CodingKeys: String, CodingKey {
        case id, titel, kortnamn, sfsNr, fil, kapitel, grupp, byggOm, undertitel
        case andringar = "ändringar"
        case andradTom = "ändradTom"
        case upphavd = "upphävd"
        case upphavdGenom = "upphävdGenom"
    }

    /// "Upphävd 2014-07-01 genom SFS 2014:406" eller "Upphävs …" om datumet inte har passerats.
    var upphavandeText: String? {
        guard let upphavd else { return nil }
        let verb = Validity.isInForce(from: nil, until: upphavd, on: Validity.today()) ? "Upphävs" : "Upphävd"
        return "\(verb) \(upphavd)" + (upphavdGenom.map { " genom SFS \($0)" } ?? "")
    }

    /// Lagen har upphört att gälla.
    var arUpphavd: Bool {
        upphavd.map { !Validity.isInForce(from: nil, until: $0, on: Validity.today()) } ?? false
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

    /// Posten i sidopanelen som ett ankare ("k27-ny-p3", "k3", "lagtext-p12", "lagtext-r2") hör till.
    func chapterID(forAnchor anchor: String) -> Chapter.ID? {
        if let exact = kapitel.first(where: { $0.id == anchor }) { return exact.id }
        if let section = kapitel.first(where: { $0.paragrafer.contains(anchor) }) { return section.id }
        let chapterPart = anchor.components(separatedBy: "-p").first ?? anchor
        return kapitel.first { $0.id == chapterPart }?.id
    }
}

/// En ändrings-SFS i "Senaste ändringar".
struct Amendment: Decodable, Hashable, Identifiable {
    let sfs: String
    /// "2027-01-01", "1 januari 2027" eller "den dag regeringen bestämmer"; nil = okänt.
    let ikraft: String?
    let kommande: Bool
    let sammanfattning: String
    let paragrafer: [Paragraph]
    let overgang: [String]
    var id: String { sfs }

    struct Paragraph: Decodable, Hashable {
        let id: String
        let text: String
        let typ: String  // gällande, kommande, upphör, upphävd
    }

    enum CodingKeys: String, CodingKey {
        case sfs, ikraft, kommande, sammanfattning, paragrafer
        case overgang = "övergång"
    }

    private static let månader = ["januari", "februari", "mars", "april", "maj", "juni", "juli",
                                  "augusti", "september", "oktober", "november", "december"]

    /// Ikraftträdandet som ÅÅÅÅ-MM-DD, om det är ett datum.
    var ikraftISO: String? {
        guard let ikraft else { return nil }
        if ikraft.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil { return ikraft }
        let delar = ikraft.split(separator: " ")
        guard delar.count == 3, let dag = Int(delar[0]), let år = Int(delar[2]),
              let månad = Self.månader.firstIndex(of: String(delar[1])) else { return nil }
        return String(format: "%04d-%02d-%02d", år, månad + 1, dag)
    }

    /// "Träder i kraft 1 januari 2027", "Trädde i kraft …" eller nil.
    var ikraftText: String? {
        guard let ikraft else { return nil }
        guard let iso = ikraftISO else { return "Träder i kraft \(ikraft)" }
        let delar = iso.split(separator: "-").compactMap { Int($0) }
        let svenskt = "\(delar[2]) \(Self.månader[delar[1] - 1]) \(delar[0])"
        return (iso > Validity.today() ? "Träder i kraft " : "Trädde i kraft ") + svenskt
    }
}

struct ChapterSection: Identifiable {
    let index: Int
    let title: String?
    var chapters: [Chapter]
    var id: Int { index }
}

struct Chapter: Decodable, Identifiable, Hashable {
    let id: String        // "k27", "k27-ny", "lagtext-r2"
    let nummer: String    // "27", "3 a"; tomt i lagar utan kapitel
    /// Det som står före rubriken i sidopanelen: "3 kap.", "12 §" eller tomt.
    let visning: String
    /// Lagar utan kapitel: paragrafernas ankare under den här rubriken.
    let paragrafer: [String]
    let avdelning: String?
    let etikett: String?
    /// Datum ("2027-01-01") eller "regeringen bestämmer"; nil = ingen markering.
    let giltigFran: String?
    let giltigTill: String?
    /// Rubrikens versioner när rubriken byts ut vid ett visst datum.
    let rubriker: [Heading]
    private let byggRubrik: String
    /// Rättsfall: text som sökfältet söker i, lagarna fallet hänvisar till och om det är prejudikat.
    let söktext: String?
    let lagar: [String]
    let prejudikat: Bool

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
        case id, nummer, avdelning, etikett, giltigTill, rubriker, visning, paragrafer, söktext, lagar, prejudikat
        case giltigFran = "giltigFrån"
        case byggRubrik = "rubrik"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        nummer = try c.decode(String.self, forKey: .nummer)
        visning = try c.decodeIfPresent(String.self, forKey: .visning) ?? (nummer.isEmpty ? "" : "\(nummer) kap.")
        paragrafer = try c.decodeIfPresent([String].self, forKey: .paragrafer) ?? []
        söktext = try c.decodeIfPresent(String.self, forKey: .söktext)
        lagar = try c.decodeIfPresent([String].self, forKey: .lagar) ?? []
        prejudikat = try c.decodeIfPresent(Bool.self, forKey: .prejudikat) ?? false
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
