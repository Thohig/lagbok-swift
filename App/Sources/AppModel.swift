import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    static let defaultFontSize = 17.0
    static let fontSizeRange = 11.0...32.0

    let laws: [Law]
    let lawsDirectory: URL
    private(set) var loadError: String?

    private(set) var selectedLawID: Law.ID?
    private(set) var selectedChapterID: Chapter.ID?
    private(set) var scrollRequest: ScrollRequest?
    private(set) var history: [Location] = []

    // Sökning
    var findVisible = false
    var findText = ""
    private(set) var findRequest: FindRequest?
    var findMatched: Bool?
    private(set) var findFocusToken = UUID()

    /// Lag som en lagbok://-länk pekade på men som inte finns i appen.
    var missingLawID: String?

    var fontSize: Double {
        didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize") }
    }

    init(bundle: Bundle = .main) {
        let stored = UserDefaults.standard.double(forKey: "fontSize")
        fontSize = stored > 0 ? stored : Self.defaultFontSize

        let dir = bundle.url(forResource: "Laws", withExtension: nil)
            ?? bundle.bundleURL.appending(path: "Contents/Resources/Laws")
        lawsDirectory = dir
        do {
            let data = try Data(contentsOf: dir.appending(path: "index.json"))
            laws = try JSONDecoder().decode(LawIndex.self, from: data).lagar
        } catch {
            laws = []
            loadError = "Kunde inte läsa index.json: \(error.localizedDescription)"
        }
        selectedLawID = laws.first?.id
        if let first = laws.first {
            scrollRequest = ScrollRequest(lawID: first.id, anchor: nil)
        }
    }

    var selectedLaw: Law? {
        laws.first { $0.id == selectedLawID }
    }

    func law(withID id: Law.ID) -> Law? {
        laws.first { $0.id == id }
    }

    // MARK: - Navigering

    /// Användaren valde en lag i sidopanelen.
    func selectLaw(_ id: Law.ID?) {
        guard let id, id != selectedLawID else { return }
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
        selectedLawID = law.id
        selectedChapterID = anchor.flatMap { law.chapterID(forAnchor: $0) }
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
