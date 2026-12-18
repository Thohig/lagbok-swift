import SwiftUI

@main
struct LagbokApp: App {
    @State private var model = AppModel()

    init() {
        // Testläge: bygg HTML ur rådata med Swift-tolkaren och avsluta, för jämförelse
        // med tools/lagbok.py. Lagbok --bygg-lagar <rådatamapp> <utmapp> <datum>
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--bygg-lagar"), args.count > i + 3 {
            exit(LagBygge.kommandorad(raw: URL(fileURLWithPath: args[i + 1]),
                                      ut: URL(fileURLWithPath: args[i + 2]),
                                      idag: args[i + 3]))
        }
        // Lagbok --bygg-rattsfall <nja.json> <lagkatalog> <utmapp> <datum>, jämförs med tools/rattsfall.py.
        if let i = args.firstIndex(of: "--bygg-rattsfall"), args.count > i + 4 {
            exit(Rattsfall.kommandorad(raw: URL(fileURLWithPath: args[i + 1]),
                                       lagkatalog: URL(fileURLWithPath: args[i + 2]),
                                       ut: URL(fileURLWithPath: args[i + 3]),
                                       idag: args[i + 4]))
        }
        // Lagbok --uppdatera-rattsfall <katalog> <datum>: som "Uppdatera lagar och rättsfall", men bara rättsfallen
        // och direkt i <katalog>. För test.
        if let i = args.firstIndex(of: "--uppdatera-rattsfall"), args.count > i + 2 {
            let katalog = URL(fileURLWithPath: args[i + 1]), idag = args[i + 2]
            let klar = DispatchSemaphore(value: 0)
            var kod: Int32 = 0
            Task.detached {
                do {
                    if let u = try await Rattsfall.uppdatera(katalog: katalog, lagkatalog: katalog, idag: idag) {
                        for (namn, html) in u.årsfiler {
                            try html.write(to: katalog.appending(path: namn), atomically: true, encoding: .utf8)
                        }
                        try u.index.write(to: katalog.appending(path: "rattsfall.json"))
                        try u.noterJS.write(to: katalog.appending(path: "rattsfall.js"), atomically: true, encoding: .utf8)
                        print("\(u.nya) nya avgöranden; byggde om \(u.årsfiler.keys.sorted().joined(separator: ", "))")
                    } else {
                        print("inga nya avgöranden")
                    }
                } catch {
                    FileHandle.standardError.write(Data("Fel: \(error)\n".utf8))
                    kod = 1
                }
                klar.signal()
            }
            klar.wait()
            exit(kod)
        }
    }

    var body: some Scene {
        Window("Lagbok", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 900, minHeight: 560)
        }
        .commands {
            LagbokCommands(model: model)
        }

        Settings {
            SettingsView()
                .environment(model)
        }

        Window("Om Lagbok", id: "om") {
            OmLagbokView()
                .environment(model)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 620, height: 720)
    }
}

struct LagbokCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("Om Lagbok") { openWindow(id: "om") }
        }
        CommandGroup(after: .appInfo) {
            Button("Uppdatera lagar och rättsfall…") { model.updateLaws() }
                .disabled(model.isUpdating)
            Button("Hämta om alla lagar") { model.updateLaws(force: true) }
                .disabled(model.isUpdating)
        }

        // Ersätter standardmenyn Sök så att ⌘F går till vår sökning i lagtexten.
        CommandGroup(replacing: .textEditing) {
            Button("Sök…") { model.showFind() }
                .keyboardShortcut("f")
            Button("Sök nästa") { model.find(backwards: false) }
                .keyboardShortcut("g")
            Button("Sök föregående") { model.find(backwards: true) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
        }

        CommandGroup(after: .toolbar) {
            Divider()
            Button(model.columnVisibility == .all ? "Dölj lagar" : "Visa lagar") { model.toggleLawList() }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Divider()
            Button("Större text") { model.increaseFontSize() }
                .keyboardShortcut("+")
            Button("Mindre text") { model.decreaseFontSize() }
                .keyboardShortcut("-")
            Button("Normal textstorlek") { model.resetFontSize() }
                .keyboardShortcut("0")
            Divider()
            Picker("Färgschema", selection: Binding(get: { model.färgschema }, set: { model.färgschema = $0 })) {
                ForEach(Färgschema.allCases) { Text($0.namn).tag($0) }
            }
            Divider()
        }

        CommandMenu("Gå") {
            Button("Tillbaka") { model.goBack() }
                .keyboardShortcut("[")
                .disabled(!model.canGoBack)
            Divider()
            ForEach(Array(model.lagar.prefix(9).enumerated()), id: \.element.id) { index, law in
                Button(law.kortnamn) { model.selectLaw(law.id) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
            }
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                LabeledContent("Textstorlek") {
                    HStack {
                        Text("A").font(.system(size: 11))
                        Slider(value: $model.fontSize, in: AppModel.fontSizeRange, step: 1)
                            .frame(width: 200)
                        Text("A").font(.system(size: 20))
                        Text("\(Int(model.fontSize)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                HStack {
                    Spacer()
                    Button("Återställ") { model.resetFontSize() }
                        .disabled(model.fontSize == AppModel.defaultFontSize)
                }
            } footer: {
                Text("Kortkommandon: ⌘+ större, ⌘− mindre, ⌘0 normal.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Färgschema", selection: $model.färgschema) {
                    ForEach(Färgschema.allCases) { Text($0.namn).tag($0) }
                }
            } footer: {
                Text("Klassisk följer systemets ljusa och mörka läge. Oxblod och Koppar är alltid mörka.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Uppdatera automatiskt", selection: $model.autoUppdatering) {
                    ForEach(AutoUppdatering.allCases) { Text($0.namn).tag($0) }
                }
                Toggle("Visa notis om nyheter", isOn: $model.visaNotis)
                    .disabled(model.autoUppdatering == .av)
            } footer: {
                Text("Lagbok kontrollerar själv om lagar har ändrats och om nya rättsfall har publicerats, "
                    + "en stund efter start och sedan med valt intervall, men inte via mobil hotspot eller i "
                    + "Lågdataläge. Nya rättsfall och ändrade lagar märks tills du har öppnat dem.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize()
    }
}
