import SwiftUI
import OutpostCore

struct Preferences: View {
    let model: Model
    @Bindable var updates: Updates
    @AppStorage("appearance") private var appearance = "System"

    var body: some View {
        TabView {
            Form {
                Picker("Appearance", selection: $appearance) {
                    ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                }
                LabeledContent("Default source", value: model.source?.location ?? "Choose a folder")
                Button("Choose Folder…") { model.chooseSource() }
            }.tabItem { Label("General", systemImage: "gearshape") }
            Form {
                Text(model.adbStatus).textSelection(.enabled)
                HStack {
                    Button("Choose ADB…") { model.chooseADB() }
                    Button("Detect Automatically") { model.setADB("") }
                }
                Text("Install Android Platform Tools or run brew install --cask android-platform-tools in Terminal.")
                Text("On the handheld, open Settings → About device and tap Build number seven times. Enable USB debugging in Developer options. Connect a USB data cable, unlock the handheld and approve this Mac’s key.")
                ForEach(model.devices) { device in
                    LabeledContent(device.name, value: device.status.rawValue)
                }
            }.tabItem { Label("Devices", systemImage: "gamecontroller") }
            Form {
                Text("Outpost preserves paths relative to the ROM folder. Existing files are skipped. Each copy is checked by size before it appears at its final path.")
                Text("Mac metadata, hidden transfer folders, common saves, save states, settings and artwork are excluded. Check the review for the files you want to copy.")
            }.tabItem { Label("Transfers", systemImage: "arrow.right.circle") }
            Form {
                Text("Outpost " + version)
                Toggle("Automatically check for updates", isOn: Binding(get: { updates.automatic }, set: { updates.setAutomatic($0) }))
                Toggle("Include pre-release updates", isOn: $updates.prerelease)
                Button("Check for Updates…") { updates.check() }
                if !updates.available { Text("Updates require a provisioned Sparkle public key.") }
            }.disabled(!updates.available).tabItem { Label("Updates", systemImage: "arrow.triangle.2.circlepath") }
            Form {
                Text("Outpost " + version).font(.title2)
                Text("One library. Every handheld.")
                Link("Website", destination: URL(string: "https://matthewjrallen.github.io/outpost/")!)
                Link("GitHub", destination: URL(string: "https://github.com/matthewjrallen/outpost")!)
                Text("Updates by Sparkle 2. USB communication via Android Debug Bridge.")
            }.tabItem { Label("About", systemImage: "info.circle") }
        }.formStyle(.grouped).frame(width: 530, height: 370)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.1"
    }
}
