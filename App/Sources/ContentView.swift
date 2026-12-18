import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            LawList()
                .navigationSplitViewColumnWidth(min: 150, ideal: 190, max: 260)
        } content: {
            Group {
                if let law = model.selectedLaw {
                    ChapterList(law: law).id(law.id)
                } else {
                    ContentUnavailableView("Välj en lag", systemImage: "books.vertical")
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 290, max: 420)
        } detail: {
            LawDetail()
        }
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
        List(selection: Binding(get: { model.selectedLawID }, set: { model.selectLaw($0) })) {
            Section("Lagar") {
                ForEach(model.laws) { law in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(law.kortnamn)
                        Text("SFS \(law.sfsNr)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .tag(law.id)
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if let error = model.loadError {
                ContentUnavailableView("Inga lagar", systemImage: "exclamationmark.triangle", description: Text(error))
            }
        }
        .navigationTitle("Lagbok")
    }
}

// MARK: - Kapitel

private struct ChapterList: View {
    @Environment(AppModel.self) private var model
    let law: Law

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: Binding(get: { model.selectedChapterID }, set: { model.selectChapter($0) })) {
                ForEach(law.sections) { section in
                    if let title = section.title {
                        Section(title) { rows(section.chapters) }
                    } else {
                        Section { rows(section.chapters) }
                    }
                }
            }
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
        }
    }
}

private struct ChapterRow: View {
    let chapter: Chapter

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(chapter.nummer) kap.")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 48, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(chapter.rubrik)
                    .lineLimit(2)
                    .foregroundStyle(chapter.status == .kommande ? .secondary : .primary)
                switch chapter.status {
                case .kommande:
                    Label("Kommande", systemImage: "arrow.forward.circle")
                        .font(.caption)
                        .foregroundStyle(.blue)
                case .upphor:
                    Label("Upphör", systemImage: "hourglass")
                        .font(.caption)
                        .foregroundStyle(.orange)
                case .gallande:
                    EmptyView()
                }
            }
        }
        .padding(.vertical, 1)
        .help(chapter.etikett.map { "\(chapter.rubrik)\n\($0)" } ?? chapter.rubrik)
    }
}

// MARK: - Lagtext

private struct LawDetail: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let law = model.selectedLaw {
            LawWebView(
                law: law,
                lawsDirectory: model.lawsDirectory,
                scrollRequest: model.scrollRequest,
                findRequest: model.findRequest,
                fontSize: model.fontSize,
                onLagbokLink: { model.open($0) },
                onInternalAnchor: { model.didNavigateWithinLaw(toAnchor: $0) },
                onFindResult: { model.findMatched = $0 }
            )
            .safeAreaInset(edge: .top, spacing: 0) {
                if model.findVisible {
                    FindBar(lawName: law.kortnamn)
                }
            }
            .navigationTitle(law.titel)
            .navigationSubtitle(law.andradTom.map { "Ändrad t.o.m. SFS \($0)" } ?? "")
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        model.goBack()
                    } label: {
                        Label("Tillbaka", systemImage: "chevron.backward")
                    }
                    .disabled(!model.canGoBack)
                    .help("Tillbaka (⌘[)")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.showFind()
                    } label: {
                        Label("Sök", systemImage: "magnifyingglass")
                    }
                    .help("Sök i \(law.kortnamn) (⌘F)")
                }
            }
        } else {
            ContentUnavailableView("Ingen lag vald", systemImage: "text.book.closed")
        }
    }
}

private struct FindBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    let lawName: String

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Sök i \(lawName)", text: $model.findText)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .frame(maxWidth: 320)
                .onSubmit { model.find(backwards: false) }
                .onChange(of: model.findText) { model.find(backwards: false) }
            if model.findMatched == false {
                Text("Inga träffar")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ControlGroup {
                Button { model.find(backwards: true) } label: { Image(systemName: "chevron.up") }
                    .help("Föregående (⇧⌘G)")
                Button { model.find(backwards: false) } label: { Image(systemName: "chevron.down") }
                    .help("Nästa (⌘G)")
            }
            .fixedSize()
            .disabled(model.findText.isEmpty)
            Spacer()
            Button("Klar") { model.hideFind() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .onAppear { focused = true }
        .onChange(of: model.findFocusToken) { focused = true }
    }
}
