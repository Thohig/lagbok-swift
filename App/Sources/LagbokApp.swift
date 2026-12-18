import SwiftUI

@main
struct LagbokApp: App {
    @State private var model = AppModel()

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
    }
}

struct LagbokCommands: Commands {
    let model: AppModel

    var body: some Commands {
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
            Button("Större text") { model.increaseFontSize() }
                .keyboardShortcut("+")
            Button("Mindre text") { model.decreaseFontSize() }
                .keyboardShortcut("-")
            Button("Normal textstorlek") { model.resetFontSize() }
                .keyboardShortcut("0")
            Divider()
        }

        CommandMenu("Gå") {
            Button("Tillbaka") { model.goBack() }
                .keyboardShortcut("[")
                .disabled(!model.canGoBack)
            Divider()
            ForEach(Array(model.laws.prefix(9).enumerated()), id: \.element.id) { index, law in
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
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize()
    }
}
