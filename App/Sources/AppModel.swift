import AppKit
import Foundation
import Network
import Observation
import SwiftUI
import UserNotifications

/// Hur ofta lagar och rättsfall kontrolleras automatiskt.
enum AutoUppdatering: String, CaseIterable, Identifiable {
    case av, dagligen, veckovis

    var id: String { rawValue }
    var namn: String {
        switch self {
        case .av: "Av"
        case .dagligen: "Dagligen"
        case .veckovis: "Varje vecka"
        }
    }
    var intervall: TimeInterval? {
        switch self {
        case .av: nil
        case .dagligen: 24 * 3600
        case .veckovis: 7 * 24 * 3600
        }
    }
}

@MainActor
@Observable
final class AppModel {
    static let defaultFontSize = 17.0
    static let fontSizeRange = 11.0...32.0

    private(set) var laws: [Law] = []
    private(set) var lawsDirectory: URL
    private(set) var loadError: String?
    /// Byts när lagfilerna har uppdaterats, så att webbvyn laddar om.
    private(set) var contentVersion = UUID()
    /// Datum då lagarna senast byggdes (i appen eller vid en uppdatering).
    private(set) var lawsGenerated: String?

    // Uppdatering från Riksdagen
    struct UpdateMessage: Equatable {
        let text: String     // kort, för foten i lagkolumnen
        let detail: String   // en rad per lag, som hjälptext
    }

    enum UpdateState: Equatable {
        case idle
        case running(String)
        case done(UpdateMessage)
        case failed(UpdateMessage)
    }
    private(set) var updateState = UpdateState.idle
    var isUpdating: Bool { if case .running = updateState { true } else { false } }

    private(set) var selectedLawID: Law.ID?
    private(set) var selectedChapterID: Chapter.ID?
    private(set) var scrollRequest: ScrollRequest?
    private(set) var history: [Location] = []

    /// Vilka kolumner som syns. Knappen för sidofältet är borttagen, så det styrs från menyn.
    var columnVisibility = NavigationSplitViewVisibility.all

    func toggleLawList() {
        columnVisibility = columnVisibility == .all ? .doubleColumn : .all
    }

    // Sökning
    var findVisible = false
    var findText = ""
    private(set) var findRequest: FindRequest?
    var findMatched: Bool?
    private(set) var findFocusToken = UUID()

    // Rättsfall: sökning och filter i rättsfallslistan
    var rattsfallSök = ""
    var rattsfallLag: Law.ID?

    /// Lag som en lagbok://-länk pekade på men som inte finns i appen.
    var missingLawID: String?

    var fontSize: Double {
        didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize") }
    }

    var färgschema: Färgschema {
        didSet {
            Theme.schema = färgschema
            UserDefaults.standard.set(färgschema.rawValue, forKey: "färgschema")
        }
    }

    // Automatisk uppdatering och märkning av nyheter
    var autoUppdatering: AutoUppdatering {
        didSet { UserDefaults.standard.set(autoUppdatering.rawValue, forKey: "autoUppdatering") }
    }
    var visaNotis: Bool {
        didSet {
            UserDefaults.standard.set(visaNotis, forKey: "visaNotis")
            if visaNotis { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        }
    }
    /// Rättsfall och lagar som tillkommit eller ändrats vid en uppdatering och inte öppnats än.
    private(set) var nyaFall: Set<String> {
        didSet { UserDefaults.standard.set(Array(nyaFall), forKey: "nyaFall") }
    }
    private(set) var ändradeLagar: Set<String> {
        didSet { UserDefaults.standard.set(Array(ändradeLagar), forKey: "ändradeLagar") }
    }

    init() {
        autoUppdatering = AutoUppdatering(rawValue: UserDefaults.standard.string(forKey: "autoUppdatering") ?? "") ?? .dagligen
        visaNotis = UserDefaults.standard.bool(forKey: "visaNotis")
        nyaFall = Set(UserDefaults.standard.stringArray(forKey: "nyaFall") ?? [])
        ändradeLagar = Set(UserDefaults.standard.stringArray(forKey: "ändradeLagar") ?? [])
        let stored = UserDefaults.standard.double(forKey: "fontSize")
        fontSize = stored > 0 ? stored : Self.defaultFontSize
        let schema = Färgschema(rawValue: UserDefaults.standard.string(forKey: "färgschema") ?? "") ?? .klassisk
        färgschema = schema
        Theme.schema = schema

        lawsDirectory = LawStore.activeDirectory()
        loadLaws()
        selectedLawID = laws.first?.id
        if let first = laws.first {
            scrollRequest = ScrollRequest(lawID: first.id, anchor: nil)
        }
    }

    private func loadLaws() {
        do {
            let data = try Data(contentsOf: lawsDirectory.appending(path: "index.json"))
            let index = try JSONDecoder().decode(LawIndex.self, from: data)
            // Rättsfallssamlingen (rattsfall.json) läggs efter lagarna i lagkolumnen.
            let rattsfall = (try? Data(contentsOf: lawsDirectory.appending(path: "rattsfall.json")))
                .flatMap { try? JSONDecoder().decode(LawIndex.self, from: $0) }
            laws = index.lagar + (rattsfall?.lagar ?? [])
            lawsGenerated = index.genererad
            loadError = nil
        } catch {
            laws = []
            loadError = "Kunde inte läsa index.json: \(error.localizedDescription)"
        }
    }

    // MARK: - Uppdatering

    /// Lagar och rättsfall hämtas högst en gång per spärrtid, så att upprepade tryck
    /// inte belastar Riksdagens och Domstolsverkets tjänster i onödan.
    static let spärrtid: TimeInterval = 30 * 60

    private var senastUppdaterad: Date? {
        get { UserDefaults.standard.object(forKey: "senastUppdaterad") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "senastUppdaterad") }
    }

    // MARK: Automatisk uppdatering

    private let nät = NWPathMonitor()
    /// Nätet är uppe och varken dyrt (mobil hotspot) eller begränsat (Lågdataläge).
    private var nätOK = true
    private var automatikStartad = false

    /// Startas när huvudfönstret visas. Efter en slumpmässig fördröjning, och sedan en gång i
    /// timmen, kontrolleras om det är dags enligt inställningen "Uppdatera automatiskt".
    func startaAutomatik() {
        guard !automatikStartad else { return }
        automatikStartad = true
        nät.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied && !path.isExpensive && !path.isConstrained
            Task { @MainActor in self?.nätOK = ok }
        }
        nät.start(queue: .main)
        // Slumpmässig fördröjning, så att inte alla appar frågar tjänsterna samtidigt.
        // Startargumentet -autoFördröjning <sekunder> ger en fast fördröjning (för test).
        let fast = UserDefaults.standard.double(forKey: "autoFördröjning")
        let fördröjning = fast > 0 ? fast : Double.random(in: 30...180)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(fördröjning))
            while true {
                self?.automatiskKontroll()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private func automatiskKontroll() {
        guard let intervall = autoUppdatering.intervall, nätOK, !isUpdating else { return }
        if let senast = senastUppdaterad, Date().timeIntervalSince(senast) < intervall { return }
        updateLaws(automatisk: true)
    }

    private func notis(_ text: String) {
        guard visaNotis else { return }
        let innehåll = UNMutableNotificationContent()
        innehåll.title = "Lagbok"
        innehåll.body = text
        let förfrågan = UNNotificationRequest(identifier: UUID().uuidString, content: innehåll, trigger: nil)
        UNUserNotificationCenter.current().add(förfrågan)
    }

    // MARK: Uppdatering

    /// Hämtar ändrade lagar från Riksdagens öppna data och nya rättsfall från Domstolsverket,
    /// och bygger om dem i appen. `automatisk` = startad av den automatiska kontrollen.
    func updateLaws(force: Bool = false, automatisk: Bool = false) {
        guard !isUpdating else { return }
        if let senast = senastUppdaterad, Date().timeIntervalSince(senast) < Self.spärrtid {
            if automatisk { return }
            let gått = Int(Date().timeIntervalSince(senast) / 60)
            let kvar = max(1, Int((Self.spärrtid - Date().timeIntervalSince(senast)) / 60))
            let när = gått < 1 ? "nyss" : (gått == 1 ? "för 1 minut sedan" : "för \(gått) minuter sedan")
            updateState = .done(UpdateMessage(
                text: "Kontrollerades \(när).",
                detail: "Lagar och rättsfall hämtas högst en gång per 30 minuter, för att inte belasta "
                    + "Riksdagens och Domstolsverkets tjänster. Nästa kontroll kan göras om \(kvar) min."))
            return
        }
        updateState = .running("Ansluter till Riksdagen…")
        let laws = self.laws.filter { !$0.arRattsfall }
        let current = lawsDirectory
        Task {
            do {
                let report = try await LawUpdater.run(laws: laws, currentDirectory: current, force: force) { [weak self] message in
                    self?.updateState = .running(message)
                }
                senastUppdaterad = Date()
                let föreFall = Set(rattsfallsår.flatMap { $0.kapitel.map(\.id) })
                if !report.updated.isEmpty || !report.repealed.isEmpty || report.nyaRattsfall > 0 { reloadAfterUpdate() }
                // Märk det som är nytt tills det har öppnats.
                let tillkomna = Set(rattsfallsår.flatMap { $0.kapitel.map(\.id) }).subtracting(föreFall)
                nyaFall.formUnion(tillkomna)
                ändradeLagar.formUnion(report.updated.map(\.id))
                if automatisk {
                    var delar: [String] = []
                    delar += report.updated.map { "\($0.name) ändrad" }
                    delar += report.repealed.map { "\($0.name) \($0.text)" }
                    if !tillkomna.isEmpty {
                        delar.append(tillkomna.count == 1 ? "1 nytt rättsfall i NJA" : "\(tillkomna.count) nya rättsfall i NJA")
                    }
                    if !delar.isEmpty { notis(delar.joined(separator: " · ")) }
                }
                updateState = Self.summary(report)
            } catch {
                updateState = .failed(UpdateMessage(text: "Uppdateringen misslyckades.", detail: error.localizedDescription))
            }
        }
    }

    private func reloadAfterUpdate() {
        lawsDirectory = LawStore.updatedDirectory
        loadLaws()
        contentVersion = UUID()
        if let id = selectedLawID, law(withID: id) != nil {
            scrollRequest = ScrollRequest(lawID: id, anchor: selectedChapterID)
        } else {
            selectedLawID = laws.first?.id
            selectedChapterID = nil
        }
    }

    private static func summary(_ r: LawUpdater.Report) -> UpdateState {
        func antal(_ n: Int) -> String { n == 1 ? "1 lag" : "\(n) lagar" }
        var details: [String] = []
        details += r.repealed.map { "\($0.name): \($0.text)" }
        details += r.updated.map { u in u.sfs.map { "\(u.name): uppdaterad t.o.m. SFS \($0)" } ?? "\(u.name): uppdaterad" }
        details += r.unchanged.map { "\($0): oförändrad" }
        details += r.failed.map { "\($0.name): \($0.reason)" }
        if let fel = r.rattsfallFel {
            details.append("Rättsfall: kunde inte hämtas (\(fel))")
        } else {
            details.append(r.nyaRattsfall == 0 ? "Rättsfall: inga nya" : "Rättsfall: \(r.nyaRattsfall) nya i NJA")
        }
        let detail = details.joined(separator: "\n")

        let lagar: String
        if !r.failed.isEmpty {
            lagar = "\(antal(r.failed.count)) kunde inte uppdateras."
        } else if !r.repealed.isEmpty {
            let upphävda = r.repealed.map(\.name).joined(separator: ", ")
            lagar = r.repealed.count == 1 ? "\(upphävda) är upphävd." : "\(antal(r.repealed.count)) är upphävda."
        } else if r.updated.isEmpty {
            lagar = "Lagarna är aktuella."
        } else {
            lagar = "\(antal(r.updated.count)) uppdaterade."
        }
        let rattsfall: String
        if r.rattsfallFel != nil {
            rattsfall = "Rättsfallen kunde inte hämtas."
        } else if r.nyaRattsfall == 0 {
            rattsfall = "Inga nya rättsfall."
        } else {
            rattsfall = r.nyaRattsfall == 1 ? "1 nytt rättsfall." : "\(r.nyaRattsfall) nya rättsfall."
        }
        let message = UpdateMessage(text: "\(lagar) \(rattsfall)", detail: detail)
        return r.failed.isEmpty && r.rattsfallFel == nil ? .done(message) : .failed(message)
    }

    func dismissUpdateMessage() {
        if !isUpdating { updateState = .idle }
    }

    var selectedLaw: Law? {
        laws.first { $0.id == selectedLawID }
    }

    /// Lagarna utan rättsfallsårgångarna, för lagkolumnen.
    var lagar: [Law] { laws.filter { !$0.arRattsfall } }

    /// NJA-årgångarna, nyast först.
    var rattsfallsår: [Law] { laws.filter(\.arRattsfall) }

    /// Rättsfallslistan visas när ett avgörande (en NJA-årgång) är valt.
    var visarRattsfall: Bool { selectedLaw?.arRattsfall ?? false }

    /// Knappen Rättsfall: visar det senaste avgörandet, eller det som redan är valt.
    func visaRattsfall() {
        guard !visarRattsfall, let år = rattsfallsår.first else { return }
        selectedLawID = år.id
        selectedChapterID = år.kapitel.last?.id  // det senaste, överst i listan
        if let fall = selectedChapterID { nyaFall.remove(fall) }
        scrollRequest = ScrollRequest(lawID: år.id, anchor: selectedChapterID)
    }

    /// Ett avgörande valt i rättsfallslistan, t.ex. "nja-2019-s1041".
    func selectCase(_ id: Chapter.ID?) {
        guard let id, let år = rattsfallsår.first(where: { id.hasPrefix($0.id + "-") }) else { return }
        nyaFall.remove(id)
        selectedLawID = år.id
        selectedChapterID = id
        scrollRequest = ScrollRequest(lawID: år.id, anchor: id)
    }

    func law(withID id: Law.ID) -> Law? {
        laws.first { $0.id == id }
    }

    // MARK: - Navigering

    /// Användaren valde en lag i sidopanelen.
    func selectLaw(_ id: Law.ID?) {
        guard let id, id != selectedLawID else { return }
        ändradeLagar.remove(id)
        selectedLawID = id
        selectedChapterID = nil
        scrollRequest = ScrollRequest(lawID: id, anchor: nil)
    }

    /// Användaren valde ett kapitel i listan.
    func selectChapter(_ id: Chapter.ID?) {
        guard let id, let lawID = selectedLawID else { return }
        selectedChapterID = id
        scrollRequest = ScrollRequest(lawID: lawID, anchor: id)
    }

    /// Visar en paragraf i den valda lagen, t.ex. från "Senaste ändringar".
    func goToAnchor(_ anchor: String) {
        guard let law = selectedLaw else { return }
        pushHistory()
        if let chapter = law.chapterID(forAnchor: anchor) { selectedChapterID = chapter }
        scrollRequest = ScrollRequest(lawID: law.id, anchor: anchor)
    }

    /// Webbvyn har följt en ankarlänk inom lagen: markera rätt kapitel utan att skrolla igen.
    func didNavigateWithinLaw(toAnchor anchor: String) {
        guard let law = selectedLaw, let chapter = law.chapterID(forAnchor: anchor) else { return }
        if chapter != selectedChapterID {
            pushHistory()
            selectedChapterID = chapter
        }
    }

    /// Öppnar en lagbok://-länk, t.ex. lagbok://sfs-1942-740#k58-p3.
    func open(_ url: URL) {
        guard url.scheme == "lagbok", let lawID = url.host(percentEncoded: false) else { return }
        let anchor = url.fragment(percentEncoded: false)
        guard let law = law(withID: lawID) else {
            missingLawID = lawID
            return
        }
        pushHistory()
        if law.arRattsfall {
            // Avgörandet ska synas i listan även om ett filter var påslaget.
            rattsfallSök = ""
            rattsfallLag = nil
        }
        selectedLawID = law.id
        selectedChapterID = anchor.flatMap { law.chapterID(forAnchor: $0) }
        if law.arRattsfall { if let fall = selectedChapterID { nyaFall.remove(fall) } } else { ändradeLagar.remove(law.id) }
        scrollRequest = ScrollRequest(lawID: law.id, anchor: anchor)
    }

    var canGoBack: Bool { !history.isEmpty }

    func goBack() {
        guard let location = history.popLast() else { return }
        selectedLawID = location.lawID
        selectedChapterID = location.chapterID
        scrollRequest = ScrollRequest(lawID: location.lawID, anchor: location.chapterID)
    }

    private func pushHistory() {
        guard let lawID = selectedLawID else { return }
        let here = Location(lawID: lawID, chapterID: selectedChapterID)
        if history.last != here { history.append(here) }
        if history.count > 50 { history.removeFirst() }
    }

    /// Webbadress hos Riksdagen för en lag som inte finns i appen.
    func riksdagenURL(for lawID: String) -> URL? {
        URL(string: "https://data.riksdagen.se/dokument/\(lawID).html")
    }

    func displayName(forMissingLaw lawID: String) -> String {
        // "sfs-2025-1053" → "SFS 2025:1053"
        let parts = lawID.split(separator: "-")
        guard parts.count == 3, parts[0] == "sfs" else { return lawID }
        return "SFS \(parts[1]):\(parts[2])"
    }

    // MARK: - Sökning

    func showFind() {
        findVisible = true
        findFocusToken = UUID()
        if !findText.isEmpty { find(backwards: false) }
    }

    func hideFind() {
        findVisible = false
        findMatched = nil
    }

    func find(backwards: Bool) {
        guard !findText.isEmpty else {
            findMatched = nil
            return
        }
        if !findVisible { findVisible = true }
        findRequest = FindRequest(text: findText, backwards: backwards)
    }

    // MARK: - Textstorlek

    func increaseFontSize() { fontSize = min(fontSize + 1, Self.fontSizeRange.upperBound) }
    func decreaseFontSize() { fontSize = max(fontSize - 1, Self.fontSizeRange.lowerBound) }
    func resetFontSize() { fontSize = Self.defaultFontSize }
}
