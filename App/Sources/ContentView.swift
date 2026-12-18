import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView(columnVisibility: $model.columnVisibility) {
            LawList()
                .id(model.färgschema) // ritas om med det nya schemats färger
                .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 260)
                .toolbar(removing: .sidebarToggle) // ersatt av "Visa lagar" i menyn Innehåll (⌃⌘S)
        } content: {
            Group {
                if model.visarRattsfall {
                    RattsfallList().id(model.färgschema)
                } else if let law = model.selectedLaw {
                    ChapterList(law: law).id("\(law.id)|\(model.färgschema.rawValue)")
                } else {
                    ContentUnavailableView("Välj en lag", systemImage: "books.vertical")
                }
            }
            .navigationSplitViewColumnWidth(min: 230, ideal: 300, max: 420)
        } detail: {
            LawDetail()
        }
        .foregroundStyle(Theme.ink)
        .background(BookWindowStyle(schema: model.färgschema))
        .task { model.startaAutomatik() }
        .hidingToolbarTitle()
        .alert(
            "Lagen finns inte i Lagbok",
            isPresented: Binding(
                get: { model.missingLawID != nil },
                set: { if !$0 { model.missingLawID = nil } }
            ),
            presenting: model.missingLawID
        ) { lawID in
            if let url = model.riksdagenURL(for: lawID) {
                Button("Öppna hos Riksdagen") { NSWorkspace.shared.open(url) }
            }
            Button("OK", role: .cancel) {}
        } message: { lawID in
            Text("\(model.displayName(forMissingLaw: lawID)) ingår inte i appen ännu.")
        }
    }
}

// MARK: - Lagar

private struct LawList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Foten ligger under listan, inte som safeAreaInset: i sidopanelen räknades
        // insatsen inte in i listans skrollhöjd, så de sista lagarna hamnade bakom foten.
        VStack(spacing: 0) {
            lawList
            UpdateFooter()
        }
        .background(Theme.sidebarPaper)
        .overlay {
            if let error = model.loadError {
                ContentUnavailableView("Inga lagar", systemImage: "exclamationmark.triangle", description: Text(error))
            }
        }
        .navigationTitle("Lagbok")
    }

    private var lawList: some View {
        List(selection: Binding(
            get: { model.visarRattsfall ? Self.rattsfallTag : model.selectedLawID },
            set: { $0 == Self.rattsfallTag ? model.visaRattsfall() : model.selectLaw($0) }
        )) {
            Section {
                EmptyView()
            } header: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Lagbok")
                        .font(Theme.serifItalic(22))
                        .foregroundStyle(Theme.ink)
                    Rectangle()
                        .fill(Theme.ink)
                        .frame(width: 28, height: 0.5)
                }
                .padding(.bottom, 4)
            }
            if !model.rattsfallsår.isEmpty {
                Section {
                    RattsfallRow(antal: model.rattsfallsår.reduce(0) { $0 + $1.kapitel.count },
                                 nya: model.nyaFall.count)
                        .tag(Self.rattsfallTag)
                }
            }
            ForEach(lawGroups, id: \.title) { group in
                Section {
                    ForEach(group.laws) { law in
                        LawRow(law: law, ändrad: model.ändradeLagar.contains(law.id))
                            .tag(law.id)
                    }
                } header: {
                    Text(group.title)
                        .font(Theme.smallCaps(12.5))
                        .tracking(0.5)
                        .foregroundStyle(Theme.muted)
                        .padding(.top, 6)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }

    static let rattsfallTag = "rattsfall"

    /// Lagarna i index-ordning, grupperade efter "grupp". Rättsfallen nås via knappen Rättsfall.
    private var lawGroups: [(title: String, laws: [Law])] {
        var groups: [(title: String, laws: [Law])] = []
        for law in model.lagar {
            let title = law.grupp ?? "Lagar"
            if let i = groups.firstIndex(where: { $0.title == title }) {
                groups[i].laws.append(law)
            } else {
                groups.append((title, [law]))
            }
        }
        return groups
    }
}

/// Knappen Rättsfall överst i lagkolumnen.
private struct RattsfallRow: View {
    let antal: Int
    let nya: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "building.columns")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Rättsfall")
                    .font(Theme.serif(15))
                    .foregroundStyle(Theme.ink)
                Text("NJA · \(antal) avgöranden")
                    .font(Theme.serifItalic(11.5))
                    .foregroundStyle(Theme.muted)
                if nya > 0 {
                    Text(nya == 1 ? "1 nytt" : "\(nya) nya")
                        .font(Theme.serifItalic(11.5))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .help(Rattsfall.urval)
        .padding(.vertical, 3)
    }
}

private struct LawRow: View {
    let law: Law
    var ändrad = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(law.kortnamn)
                .font(Theme.serif(15))
                .foregroundStyle(law.arUpphavd ? Theme.muted : Theme.ink)
                .strikethrough(law.arUpphavd, color: Theme.muted)
            Text(law.referensrad)
                .font(Theme.serifItalic(11.5))
                .foregroundStyle(Theme.muted)
            if ändrad {
                Text("Ändrad")
                    .font(Theme.serifItalic(11.5))
                    .foregroundStyle(Theme.accent)
                    .help("Lagen har ändrats vid den senaste uppdateringen")
            }
            if law.upphavd != nil {
                Text(law.arUpphavd ? "† Upphävd" : "† Upphävs \(law.upphavd ?? "")")
                    .font(Theme.serifItalic(11.5))
                    .foregroundStyle(Theme.accent)
            }
        }
        .help(law.upphavandeText ?? law.titel)
        .padding(.vertical, 3)
    }
}

/// Längst ned i lagkolumnen: när lagarna senast byggdes och knappen för att uppdatera.
private struct UpdateFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(Theme.rule).frame(height: 0.5)
            switch model.updateState {
            case .idle:
                if let date = model.lawsGenerated {
                    Text("Uppdaterad \(date)")
                        .font(Theme.serifItalic(11.5))
                        .foregroundStyle(Theme.muted)
                }
            case .running(let message):
                HStack(spacing: 6) {
                    Image(systemName: "hourglass")
                        .font(.system(size: 10, weight: .light))
                        .foregroundStyle(Theme.muted)
                    Text(message)
                        .font(Theme.serifItalic(11.5))
                        .foregroundStyle(Theme.muted)
                }
            case .done(let message), .failed(let message):
                // Kort text: en hög fot i den smala kolumnen trycker upp hela fönstrets innehåll.
                Text(message.text)
                    .font(Theme.serifItalic(11.5))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(3)
                    .onTapGesture { model.dismissUpdateMessage() }
                    .help(message.detail + "\n\nKlicka för att dölja.")
            }
            Button {
                model.updateLaws()
            } label: {
                Label("Uppdatera lagar och rättsfall", systemImage: "arrow.clockwise")
                    .font(Theme.smallCaps(13.5))
                    .tracking(0.4)
                    .foregroundStyle(model.isUpdating ? Theme.muted : Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain)
            .disabled(model.isUpdating)
            .help("Hämta ändrade lagar från Riksdagens öppna data och nya NJA-avgöranden från Domstolsverket")
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .background(Theme.sidebarPaper)
    }
}

// MARK: - Kapitel

private struct ChapterList: View {
    @Environment(AppModel.self) private var model
    let law: Law

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: Binding(get: { model.selectedChapterID }, set: { model.selectChapter($0) })) {
                Section {
                    EmptyView()
                } header: {
                    VStack(spacing: 3) {
                        Text(law.kortnamn)
                            .font(Theme.display(19))
                            .foregroundStyle(Theme.ink)
                        Text(law.andradTom.map { "\(law.referensrad) · ändrad t.o.m. \($0)" } ?? law.referensrad)
                            .font(Theme.serifItalic(11.5))
                            .foregroundStyle(Theme.muted)
                        if let upphavande = law.upphavandeText {
                            Text(upphavande)
                                .font(Theme.serifItalic(11.5))
                                .foregroundStyle(Theme.accent)
                                .multilineTextAlignment(.center)
                        }
                        Rectangle()
                            .fill(Theme.ink)
                            .frame(width: 28, height: 0.5)
                            .padding(.top, 6)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                ForEach(law.sections) { section in
                    if let title = section.title {
                        Section {
                            rows(section.chapters)
                        } header: {
                            Text(title)
                                .font(Theme.smallCaps(13))
                                .tracking(0.6)
                                .foregroundStyle(Theme.muted)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 8)
                        }
                    } else {
                        Section { rows(section.chapters) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.listPaper)
            .onChange(of: model.selectedChapterID) { _, id in
                if let id { withAnimation { proxy.scrollTo(id) } }
            }
            .onAppear {
                // Vid lagbyte via länk är kapitlet redan valt när listan visas.
                if let id = model.selectedChapterID { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .navigationTitle(law.kortnamn)
    }

    @ViewBuilder
    private func rows(_ chapters: [Chapter]) -> some View {
        ForEach(chapters) { chapter in
            ChapterRow(chapter: chapter)
                .tag(chapter.id)
                .id(chapter.id)
                .listRowSeparatorTint(Theme.rule)
        }
    }
}

private struct ChapterRow: View {
    let chapter: Chapter
    var ny = false

    var body: some View {
        let ink = Theme.ink
        let muted = Theme.muted
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if !chapter.visning.isEmpty {
                Text(chapter.visning)
                    .font(Theme.serif(13))
                    .foregroundStyle(muted)
                    .frame(minWidth: 46, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(chapter.rubrik)
                    .font(Theme.serif(14.5))
                    .lineLimit(2)
                    .foregroundStyle(chapter.status == .kommande ? muted : ink)
                if ny {
                    Text("Nytt")
                        .font(Theme.serifItalic(11.5))
                        .foregroundStyle(Theme.accent)
                }
                switch chapter.status {
                case .kommande:
                    Text("† Kommande lydelse")
                        .font(Theme.serifItalic(11.5))
                        .foregroundStyle(muted)
                case .upphor:
                    Text("Upphör att gälla")
                        .font(Theme.serifItalic(11.5))
                        .foregroundStyle(muted)
                case .gallande:
                    EmptyView()
                }
            }
        }
        .padding(.vertical, 2)
        .help(chapter.etikett.map { "\(chapter.rubrik)\n\($0)" } ?? chapter.rubrik)
    }
}

// MARK: - Rättsfall

/// Mittkolumnen när Rättsfall är valt: alla avgöranden per årgång, med sökning och filter.
private struct RattsfallList: View {
    @Environment(AppModel.self) private var model
    @State private var visaUrval = false

    var body: some View {
        @Bindable var model = model
        let årgångar = filtrerade
        VStack(spacing: 0) {
            huvud
            filter
            Rectangle().fill(Theme.rule).frame(height: 0.5)
            ScrollViewReader { proxy in
                List(selection: Binding(get: { model.selectedChapterID }, set: { model.selectCase($0) })) {
                    ForEach(årgångar, id: \.law.id) { år in
                        Section {
                            ForEach(år.fall) { fall in
                                ChapterRow(chapter: fall, ny: model.nyaFall.contains(fall.id))
                                    .tag(fall.id)
                                    .id(fall.id)
                                    .listRowSeparatorTint(Theme.rule)
                            }
                        } header: {
                            Text(år.law.kortnamn)
                                .font(Theme.smallCaps(13))
                                .tracking(0.6)
                                .foregroundStyle(Theme.muted)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 6)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .overlay {
                    if årgångar.isEmpty {
                        ContentUnavailableView.search(text: model.rattsfallSök)
                    }
                }
                .onChange(of: model.selectedChapterID) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id) } }
                }
                .onAppear {
                    if let id = model.selectedChapterID { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .background(Theme.listPaper)
        .navigationTitle("Rättsfall")
    }

    private var huvud: some View {
        VStack(spacing: 3) {
            Text("Rättsfall")
                .font(Theme.display(19))
                .foregroundStyle(Theme.ink)
            Text(underrubrik)
                .font(Theme.serifItalic(11.5))
                .foregroundStyle(Theme.muted)
            // En ruta i stället för utfälld text: en högre rubrik i den smala kolumnen
            // trycker upp hela fönstrets innehåll.
            Button {
                visaUrval.toggle()
            } label: {
                Text("Om urvalet")
                    .font(Theme.serifItalic(11.5))
                    .foregroundStyle(Theme.accent)
                    .underline()
            }
            .buttonStyle(.plain)
            .popover(isPresented: $visaUrval, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Om urvalet")
                        .font(Theme.smallCaps(13))
                        .tracking(0.6)
                        .foregroundStyle(Theme.muted)
                    Text(Rattsfall.urval)
                        .font(Theme.serif(13.5))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(width: 320)
                .background(Theme.paper)
            }
            Rectangle()
                .fill(Theme.ink)
                .frame(width: 28, height: 0.5)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var underrubrik: String {
        let år = model.rattsfallsår.map(\.kortnamn).compactMap { Int($0.suffix(4)) }
        let antal = model.rattsfallsår.reduce(0) { $0 + $1.kapitel.count }
        guard let första = år.min(), let sista = år.max() else { return "Högsta domstolen" }
        return "Högsta domstolen · NJA \(första)–\(sista) · \(antal) avgöranden"
    }

    private var filter: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 2) {
                TextField("Sök namn, NJA-nummer, sökord, lagrum", text: $model.rattsfallSök)
                    .textFieldStyle(.plain)
                    .font(Theme.serif(14))
                Rectangle().fill(Theme.ink).frame(height: 0.5)
            }
            HStack(spacing: 12) {
                Menu {
                    Button("Alla lagar") { model.rattsfallLag = nil }
                    Divider()
                    ForEach(lagarMedFall, id: \.law.id) { post in
                        Button("\(post.law.kortnamn) (\(post.antal))") { model.rattsfallLag = post.law.id }
                    }
                } label: {
                    Text(model.rattsfallLag.flatMap { model.law(withID: $0)?.kortnamn } ?? "Alla lagar")
                        .font(Theme.serif(13))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Visa bara avgöranden som hänvisar till en viss lag")
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    /// Lagarna som minst ett avgörande hänvisar till, i lagkolumnens ordning.
    private var lagarMedFall: [(law: Law, antal: Int)] {
        var antal: [String: Int] = [:]
        for år in model.rattsfallsår {
            for fall in år.kapitel { for lag in fall.lagar { antal[lag, default: 0] += 1 } }
        }
        return model.lagar.compactMap { law in antal[law.id].map { (law, $0) } }
    }

    private var filtrerade: [(law: Law, fall: [Chapter])] {
        let ord = model.rattsfallSök.split(whereSeparator: \.isWhitespace).map(String.init)
        return model.rattsfallsår.compactMap { år in
            // Senaste avgörandet (högsta sidnumret) överst inom varje årgång.
            let fall = år.kapitel.reversed().filter { fall in
                if let lag = model.rattsfallLag, !fall.lagar.contains(lag) { return false }
                let text = fall.söktext ?? fall.rubrik
                return ord.allSatisfy { text.range(of: $0, options: .caseInsensitive) != nil }
            }
            return fall.isEmpty ? nil : (år, fall)
        }
    }
}

// MARK: - Lagtext

private struct LawDetail: View {
    @Environment(AppModel.self) private var model
    @State private var showChanges = false

    var body: some View {
        let _ = model.färgschema // ritas om när färgschemat byts
        if let law = model.selectedLaw {
            LawWebView(
                law: law,
                lawsDirectory: model.lawsDirectory,
                contentVersion: model.contentVersion,
                scrollRequest: model.scrollRequest,
                findRequest: model.findRequest,
                fontSize: model.fontSize,
                tema: model.färgschema.rawValue,
                onLagbokLink: { model.open($0) },
                onInternalAnchor: { model.didNavigateWithinLaw(toAnchor: $0) },
                onFindResult: { model.findMatched = $0 }
            )
            .safeAreaInset(edge: .top, spacing: 0) {
                if model.findVisible {
                    FindBar(lawName: law.kortnamn)
                }
            }
            .background(Theme.paper)
            .navigationTitle(law.titel)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    InkButton(systemImage: "chevron.backward", label: "Tillbaka", help: "Tillbaka (⌘[)") {
                        model.goBack()
                    }
                    .opacity(model.canGoBack ? 1 : 0.35)
                    .allowsHitTesting(model.canGoBack)
                }
                .bookToolbarItem()
                if !law.arRattsfall {
                ToolbarItem(placement: .primaryAction) {
                    InkButton(systemImage: "clock.arrow.circlepath", label: "Senaste ändringar",
                              help: "Senaste ändringar i \(law.kortnamn)") {
                        showChanges.toggle()
                    }
                    .popover(isPresented: $showChanges, arrowEdge: .bottom) {
                        ChangesView(law: law) { anchor in
                            showChanges = false
                            model.goToAnchor(anchor)
                        }
                    }
                }
                .bookToolbarItem()
                }
                ToolbarItem(placement: .primaryAction) {
                    InkButton(systemImage: "magnifyingglass", label: "Sök", help: "Sök i \(law.kortnamn) (⌘F)") {
                        model.showFind()
                    }
                }
                .bookToolbarItem()
            }
        } else {
            ContentUnavailableView("Ingen lag vald", systemImage: "text.book.closed")
        }
    }
}

/// "Senaste ändringar": ändrings-SFS:erna med paragrafer och övergångsbestämmelser.
private struct ChangesView: View {
    let law: Law
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 3) {
                Text("Senaste ändringar")
                    .font(Theme.display(18))
                Text(law.andradTom.map { "\(law.kortnamn) · ändrad t.o.m. SFS \($0)" } ?? law.kortnamn)
                    .font(Theme.serifItalic(12))
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            Rectangle().fill(Theme.rule).frame(height: 0.5)
            if law.andringar.isEmpty {
                Text("Inga ändringar hittades i lagtexten.")
                    .font(Theme.serifItalic(14))
                    .foregroundStyle(Theme.muted)
                    .padding(20)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(law.andringar) { a in
                            entry(a)
                            Rectangle().fill(Theme.rule).frame(height: 0.5)
                        }
                        Text("Ur ändringshänvisningarna och övergångsbestämmelserna i lagtexten. Riksdagens data innehåller ingen sammanfattning i sak; se förarbetena för det.")
                            .font(Theme.serifItalic(11.5))
                            .foregroundStyle(Theme.muted)
                            .padding(16)
                    }
                }
            }
        }
        .frame(width: 400)
        .frame(maxHeight: 560)
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
    }

    private func entry(_ a: Amendment) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text("SFS \(a.sfs)")
                    .font(Theme.serif(15.5))
                Spacer()
                if a.kommande {
                    Text("† Kommande")
                        .font(Theme.serifItalic(12))
                        .foregroundStyle(Theme.accent)
                }
            }
            if let ikraft = a.ikraftText {
                Text(ikraft)
                    .font(Theme.serifItalic(12.5))
                    .foregroundStyle(Theme.muted)
            }
            Text(a.sammanfattning)
                .font(Theme.serif(14))
                .fixedSize(horizontal: false, vertical: true)
            if !a.paragrafer.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), alignment: .leading)], alignment: .leading, spacing: 4) {
                    ForEach(a.paragrafer.prefix(30), id: \.id) { p in
                        Button { open(p.id) } label: {
                            Text(p.text)
                                .font(Theme.serif(12.5))
                                .foregroundStyle(p.typ == "upphävd" ? Theme.muted : Theme.accent)
                                .strikethrough(p.typ == "upphävd", color: Theme.muted)
                                .underline(p.typ != "upphävd", color: Theme.rule)
                        }
                        .buttonStyle(.plain)
                        .help(p.typ == "upphävd" ? "Upphävd" : (p.typ == "kommande" ? "Ny lydelse, ännu inte i kraft" : "Visa i lagtexten"))
                    }
                }
                if a.paragrafer.count > 30 {
                    Text("och \(a.paragrafer.count - 30) paragrafer till")
                        .font(Theme.serifItalic(12))
                        .foregroundStyle(Theme.muted)
                }
            }
            ForEach(a.overgang, id: \.self) { stycke in
                Text(stycke)
                    .font(Theme.serifItalic(12.5))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// En enkel knapp i bläckfärg utan ram eller bakgrund.
private struct InkButton: View {
    let systemImage: String
    let label: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .light))
                .foregroundStyle(hovering ? Theme.ink : Theme.muted)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(label)
        .help(help)
    }
}

private extension ToolbarContent {
    /// Tar bort macOS 26:s glasbakgrund bakom verktygsfältsknappar.
    @ToolbarContentBuilder
    func bookToolbarItem() -> some ToolbarContent {
        if #available(macOS 26.0, *) {
            self.sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

private struct FindBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    let lawName: String

    var body: some View {
        @Bindable var model = model
        let _ = model.färgschema
        HStack(spacing: 10) {
            Text("Sök")
                .font(Theme.smallCaps(14))
                .tracking(0.6)
                .foregroundStyle(Theme.muted)
            VStack(spacing: 2) {
                TextField("i \(lawName)", text: $model.findText)
                    .textFieldStyle(.plain)
                    .font(Theme.serif(15))
                    .focused($focused)
                    .onSubmit { model.find(backwards: false) }
                    .onChange(of: model.findText) { model.find(backwards: false) }
                Rectangle().fill(Theme.ink).frame(height: 0.5)
            }
            .frame(maxWidth: 300)
            if model.findMatched == false {
                Text("inga träffar")
                    .font(Theme.serifItalic(13))
                    .foregroundStyle(Theme.muted)
            }
            InkButton(systemImage: "chevron.up", label: "Föregående", help: "Föregående (⇧⌘G)") {
                model.find(backwards: true)
            }
            InkButton(systemImage: "chevron.down", label: "Nästa", help: "Nästa (⌘G)") {
                model.find(backwards: false)
            }
            Spacer()
            Button {
                model.hideFind()
            } label: {
                Text("Klar")
                    .font(Theme.smallCaps(14))
                    .tracking(0.6)
                    .foregroundStyle(Theme.ink)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.paper)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.rule).frame(height: 0.5)
        }
        .onAppear { focused = true }
        .onChange(of: model.findFocusToken) { focused = true }
    }
}
