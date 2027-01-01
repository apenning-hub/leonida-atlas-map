import SwiftUI

extension FocusedValues { @Entry var atlas: AtlasModel? }

/// The menu bar, on a Mac and on an iPad with a keyboard: everything the buttons do, with its shortcut.
struct AtlasCommands: Commands {
    @FocusedValue(\.atlas) private var atlas
    @AppStorage(MapStyle.key) private var style = MapStyle.atlas.rawValue
    @AppStorage(MapOverlay.outlinesKey) private var outlines = true

    var body: some Commands {
        CommandGroup(replacing: .appSettings) { Button("Settings…") { atlas?.showSettings = true }.keyboardShortcut(",").disabled(atlas == nil) }
        CommandGroup(after: .newItem) { Button("New Chat") { atlas?.newChat() }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(atlas?.chat.messages.isEmpty ?? true) }
        CommandGroup(after: .pasteboard) { Divider(); Button("Search or Ask") { atlas?.startTyping() }.keyboardShortcut("f").disabled(atlas == nil) }
        CommandGroup(before: .toolbar) {
            ForEach(Array(Mode.allCases.enumerated()), id: \.element) { n, m in
                Button(m.title) { withAnimation(.snappy) { atlas?.select(m, tucks: false) } }.keyboardShortcut(KeyEquivalent(Character("\(n + 1)"))).disabled(atlas == nil)
            }
            Button(atlas?.panelOpen == false ? "Show Sidebar" : "Hide Sidebar") { withAnimation(.snappy) { atlas?.panelOpen.toggle() } }.keyboardShortcut("s", modifiers: [.command, .control]).disabled(atlas == nil)
            Divider()
        }
        CommandMenu("Map") {
            Picker("Map Style", selection: $style) { ForEach(MapStyle.allCases) { Text($0.title).tag($0.rawValue) } }.pickerStyle(.inline)
            Toggle("Area Outlines", isOn: $outlines)
            Divider()
            Button("Show All of Leonida") { atlas?.mapCommand = MapCommand(kind: .home) }.keyboardShortcut("0")
            Button("Zoom In") { atlas?.mapCommand = MapCommand(kind: .zoomIn) }.keyboardShortcut("+")
            Button("Zoom Out") { atlas?.mapCommand = MapCommand(kind: .zoomOut) }.keyboardShortcut("-")
            Divider()
            Button("Put Me on the Map") { atlas?.goToMe() }
            Button("Circle an Area") { atlas?.circling = true }
            Button("Clear the Map") { atlas?.clearAll() }.disabled(!(atlas?.filtering ?? false))
        }
    }
}
