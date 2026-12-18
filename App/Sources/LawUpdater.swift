import Foundation

/// Var lagfilerna finns: i appens bundle, eller i Application Support efter en uppdatering.
enum LawStore {
    static var bundledDirectory: URL {
        Bundle.main.url(forResource: "Laws", withExtension: nil)
            ?? Bundle.main.bundleURL.appending(path: "Contents/Resources/Laws")
    }

    static var updatedDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Lagbok/Laws", directoryHint: .isDirectory)
    }

    static func index(in directory: URL) -> LawIndex? {
        guard let data = try? Data(contentsOf: directory.appending(path: "index.json")) else { return nil }
        return try? JSONDecoder().decode(LawIndex.self, from: data)
    }

    /// Uppdaterade filer används om de är minst lika nya som de i appen. CSS och JS kopieras
    /// alltid från appen, så att en ny version av appen också ger ny formgivning.
    static func activeDirectory() -> URL {
        let bundled = bundledDirectory
        let updated = updatedDirectory
        guard let updatedIndex = index(in: updated) else { return bundled }
        if let bundledIndex = index(in: bundled), bundledIndex.genererad > updatedIndex.genererad {
            return bundled
        }
        try? copyAssets(to: updated)
        return updated
    }

    static func copyAssets(to directory: URL) throws {
        let fm = FileManager.default
        for name in ["lagbok.css", "lagbok.js"] {
            let target = directory.appending(path: name)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.copyItem(at: bundledDirectory.appending(path: name), to: target)
        }
    }
}

/// Hämtar ny lagtext från Riksdagens öppna data och bygger om HTML-filerna med Swift-tolkaren.
enum LawUpdater {
    struct Report {
        var updated: [(id: String, name: String, sfs: String?)] = []
        var unchanged: [String] = []
        var failed: [(name: String, reason: String)] = []
        var repealed: [(name: String, text: String)] = []
        /// Antal nya NJA-avgöranden, och felet om rättsfallen inte kunde hämtas.
        var nyaRattsfall = 0
        var rattsfallFel: String?
    }

    enum UpdateError: LocalizedError {
        case http(Int)
        case badText
        case suspicious(String)

        var errorDescription: String? {
            switch self {
            case .http(let code): "Riksdagen svarade med felkod \(code)."
            case .badText: "Texten kunde inte läsas."
            case .suspicious(let why): why
            }
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.httpAdditionalHeaders = ["User-Agent": "Lagbok (macOS)"]
        return URLSession(configuration: config)
    }()

    private static func fetch(_ id: String, _ ext: String) async throws -> Data {
        let url = URL(string: "https://data.riksdagen.se/dokument/\(id).\(ext)")!
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw UpdateError.http(http.statusCode)
        }
        return data
    }

    /// Dokumentets metadata ("t.o.m. SFS …", upphävande), utan att hämta hela texten.
    private static func metadata(_ id: String) async throws -> LagBygge.Metadata {
        LagBygge.Metadata(json: try await fetch(id, "json"))
    }

    /// Antal paragrafer i en befintlig HTML-fil, för rimlighetskontrollen.
    private static func paragraphCount(in file: URL) -> Int {
        guard let html = try? String(contentsOf: file, encoding: .utf8) else { return 0 }
        return html.components(separatedBy: "<div class=\"paragraf\"").count - 1
    }

    /// Kontrollerar alla lagar i `laws` och bygger om dem som har ändrats sedan sist.
    /// De nya filerna skrivs till en ny mapp som ersätter den gamla först när allt är klart.
    static func run(
        laws: [Law],
        currentDirectory: URL,
        force: Bool = false,
        progress: @escaping @MainActor (String) -> Void
    ) async throws -> Report {
        var report = Report()
        var built: [String: LagBygge.Resultat] = [:]
        var repealed: [String: LagBygge.Metadata] = [:]
        let today = Validity.today()

        for (nr, law) in laws.enumerated() {
            // En kort paus mellan anropen, som i tools/lagbok.py, för att inte belasta Riksdagen.
            if nr > 0 { try await Task.sleep(for: .milliseconds(200)) }
            await progress("Kontrollerar \(law.kortnamn)…")
            do {
                let meta = try await metadata(law.id)
                let nyttUpphävande = meta.upphävd != nil
                    && (meta.upphävd != law.upphavd || meta.upphävdGenom != law.upphavdGenom)
                if nyttUpphävande {
                    // Lagen är upphävd (eller ska upphävas): texten behålls som den var,
                    // och bara uppgiften om upphävandet förs in i index.json.
                    repealed[law.id] = meta
                    let datum = meta.upphävd ?? ""
                    let verb = Validity.isInForce(from: nil, until: datum, on: today) ? "upphävs" : "upphävd"
                    report.repealed.append((law.kortnamn, "\(verb) \(datum)" + (meta.upphävdGenom.map { " genom SFS \($0)" } ?? "")))
                    continue
                }
                let omtryckDags = law.byggOm.map { Validity.isInForce(from: $0, until: nil, on: today) } ?? false
                if !force, !omtryckDags, let latest = meta.ändradTom, latest == law.andradTom {
                    report.unchanged.append(law.kortnamn)
                    continue
                }
                await progress("Hämtar \(law.kortnamn)…")
                let data = try await fetch(law.id, "text")
                guard let text = String(data: data, encoding: .utf8) else { throw UpdateError.badText }

                await progress("Tolkar \(law.kortnamn)…")
                let result = await Task.detached(priority: .userInitiated) {
                    LagBygge.bygg(id: law.id, text: text, kortnamn: law.kortnamn, grupp: law.grupp, metadata: meta, idag: today)
                }.value

                // Rimlighetskontroll: ett ändrat textformat hos Riksdagen får inte ge en trasig lag.
                let oldParagraphs = paragraphCount(in: currentDirectory.appending(path: law.fil))
                if result.antalKapitel < max(1, law.kapitel.count * 9 / 10) {
                    throw UpdateError.suspicious("Bara \(result.antalKapitel) kapitel hittades (förut \(law.kapitel.count)).")
                }
                if result.antalParagrafer < oldParagraphs * 9 / 10 {
                    throw UpdateError.suspicious("Bara \(result.antalParagrafer) paragrafer hittades (förut \(oldParagraphs)).")
                }
                built[law.id] = result
                report.updated.append((law.id, law.kortnamn, result.ändradTom))
            } catch {
                report.failed.append((law.kortnamn, error.localizedDescription))
            }
        }

        await progress("Hämtar rättsfall från Domstolsverket…")
        var rattsfall: Rattsfall.Uppdatering?
        do {
            rattsfall = try await Rattsfall.uppdatera(katalog: currentDirectory, lagkatalog: currentDirectory, idag: today)
            report.nyaRattsfall = rattsfall?.nya ?? 0
        } catch {
            report.rattsfallFel = error.localizedDescription
        }

        if !built.isEmpty || !repealed.isEmpty || rattsfall != nil {
            await progress("Sparar…")
            try install(built, repealed: repealed, rattsfall: rattsfall, laws: laws, from: currentDirectory, today: today)
        }
        return report
    }

    private static func install(
        _ built: [String: LagBygge.Resultat],
        repealed: [String: LagBygge.Metadata],
        rattsfall: Rattsfall.Uppdatering?,
        laws: [Law],
        from current: URL,
        today: String
    ) throws {
        let fm = FileManager.default
        let target = LawStore.updatedDirectory
        let staging = target.deletingLastPathComponent().appending(path: "Laws-ny", directoryHint: .isDirectory)
        if fm.fileExists(atPath: staging.path) { try fm.removeItem(at: staging) }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)

        try LawStore.copyAssets(to: staging)

        // index.json: oförändrade lagar behåller sina poster.
        let currentIndex = try JSONSerialization.jsonObject(with: Data(contentsOf: current.appending(path: "index.json"))) as? [String: Any]
        let oldPosts = (currentIndex?["lagar"] as? [[String: Any]]) ?? []
        var posts: [[String: Any]] = []
        for law in laws {
            if let result = built[law.id] {
                try result.html.write(to: staging.appending(path: law.fil), atomically: true, encoding: .utf8)
                posts.append(result.indexPost)
            } else {
                try fm.copyItem(at: current.appending(path: law.fil), to: staging.appending(path: law.fil))
                if var old = oldPosts.first(where: { $0["id"] as? String == law.id }) {
                    if let meta = repealed[law.id] {
                        old["upphävd"] = meta.upphävd ?? NSNull()
                        old["upphävdGenom"] = meta.upphävdGenom ?? NSNull()
                    }
                    posts.append(old)
                }
            }
        }
        try LagBygge.indexJSON(genererad: today, poster: posts).write(to: staging.appending(path: "index.json"))

        // Rättsfallen: nya årgångar och register, övriga filer som de var.
        let rattsfallsfiler = (try fm.contentsOfDirectory(atPath: current.path)).filter {
            ($0.hasPrefix("nja-") && $0.hasSuffix(".html")) || $0 == "rattsfall.json" || $0 == "rattsfall.js"
        }
        for namn in rattsfallsfiler where rattsfall?.årsfiler[namn] == nil {
            if rattsfall != nil, namn == "rattsfall.json" || namn == "rattsfall.js" { continue }
            try fm.copyItem(at: current.appending(path: namn), to: staging.appending(path: namn))
        }
        if let rattsfall {
            for (namn, html) in rattsfall.årsfiler {
                try html.write(to: staging.appending(path: namn), atomically: true, encoding: .utf8)
            }
            try rattsfall.index.write(to: staging.appending(path: "rattsfall.json"))
            try rattsfall.noterJS.write(to: staging.appending(path: "rattsfall.js"), atomically: true, encoding: .utf8)
        }

        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(target, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: target)
        }
    }
}
