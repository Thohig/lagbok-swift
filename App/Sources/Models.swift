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
    let rubrik: String
    let avdelning: String?
    let status: Status
    let etikett: String?

    enum Status: String, Decodable {
        case gallande = "gällande"
        case upphor = "upphör"
        case kommande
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
